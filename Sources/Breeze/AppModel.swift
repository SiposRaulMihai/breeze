import AppKit
import Observation
import ServiceManagement
import SwiftUI

@Observable
final class AppModel {
    static let shared = AppModel()

    // Live readings
    var sensors: [Sensor] = []
    var fans: [Fan] = []
    var history: [String: [Double]] = [:]
    static let historyLength = 90

    // Helper state
    var helperInstalled = HelperClient.isInstalled
    var helperProblem: String?
    var needsHelperPrompt = false

    // Settings (persisted)
    var rules: [Int: FanRule] { didSet { save(rules, "rules") } }
    var customPresets: [Preset] { didSet { save(customPresets, "presets") } }
    var activePresetID: UUID? { didSet { defaults.set(activePresetID?.uuidString, forKey: "activePreset") } }
    var unit: TempUnit { didSet { defaults.set(unit.rawValue, forKey: "unit") } }
    var refreshInterval: Double { didSet { defaults.set(refreshInterval, forKey: "refresh"); startTimer() } }
    var menuBarSensorID: String { didSet { defaults.set(menuBarSensorID, forKey: "menuSensor") } }
    var menuBarShowsFan: Bool { didSet { defaults.set(menuBarShowsFan, forKey: "menuFan") } }
    var showRawSensors: Bool { didSet { defaults.set(showRawSensors, forKey: "raw"); tick() } }
    var hideDockIcon: Bool { didSet { defaults.set(hideDockIcon, forKey: "hideDock"); applyDockPolicy() } }
    var demoFans: Bool { didSet { defaults.set(demoFans, forKey: "demo"); simFans = []; tick() } }

    var launchAtLogin: Bool {
        get { SMAppService.mainApp.status == .enabled }
        set {
            do { newValue ? try SMAppService.mainApp.register() : try SMAppService.mainApp.unregister() }
            catch { helperProblem = "Launch at login: \(error.localizedDescription)" }
        }
    }

    @ObservationIgnored private let reader = HardwareReader()
    @ObservationIgnored private let defaults = UserDefaults.standard
    @ObservationIgnored private var timer: Timer?
    @ObservationIgnored private var manualFans = Set<Int>()
    @ObservationIgnored private var simFans: [Fan] = []

    var hasRealFans: Bool { reader.fanCount > 0 }
    var isFanless: Bool { fans.isEmpty }
    var allPresets: [Preset] { Preset.builtIns + customPresets }

    private init() {
        rules = Self.load("rules") ?? [:]
        customPresets = Self.load("presets") ?? []
        activePresetID = defaults.string(forKey: "activePreset").flatMap(UUID.init) ?? Preset.builtIns[0].id
        unit = TempUnit(rawValue: defaults.string(forKey: "unit") ?? "") ?? .celsius
        refreshInterval = defaults.object(forKey: "refresh") as? Double ?? 2
        menuBarSensorID = defaults.string(forKey: "menuSensor") ?? VirtualSensor.cpu
        menuBarShowsFan = defaults.object(forKey: "menuFan") as? Bool ?? true
        showRawSensors = defaults.bool(forKey: "raw")
        hideDockIcon = defaults.bool(forKey: "hideDock")
        demoFans = defaults.bool(forKey: "demo")
        tick()
        startTimer()
    }

    // MARK: - Loop

    private func startTimer() {
        timer?.invalidate()
        let t = Timer(timeInterval: refreshInterval, repeats: true) { [weak self] _ in self?.tick() }
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    func tick() {
        sensors = reader.readSensors(includeRaw: showRawSensors)
        if hasRealFans {
            fans = reader.readFans()
        } else if demoFans {
            stepSimulation()
            fans = simFans
        } else {
            fans = []
        }
        recordHistory()
        applyRules()
    }

    private func recordHistory() {
        var h = history
        func push(_ id: String, _ v: Double?) {
            guard let v else { return }
            var arr = h[id] ?? []
            arr.append(v)
            if arr.count > Self.historyLength { arr.removeFirst(arr.count - Self.historyLength) }
            h[id] = arr
        }
        for s in sensors { push(s.id, s.value) }
        for v in VirtualSensor.all { push(v.id, value(of: v.id)) }
        for f in fans { push("fan:\(f.id)", f.rpm) }
        history = h
    }

    // MARK: - Sensors

    func value(of id: String) -> Double? {
        switch id {
        // Raw, unidentified SMC keys (.other) never feed the virtual sensors: some read
        // 10-15° hotter than the real chip and would pin a fan curve at full speed.
        case VirtualSensor.cpu: maxOf(.cpu) ?? maxOf(.soc) ?? identified.map(\.value).max()
        case VirtualSensor.gpu: maxOf(.gpu)
        case VirtualSensor.hottest: identified.map(\.value).max()
        default: sensors.first { $0.id == id }?.value
        }
    }

    private var identified: [Sensor] { sensors.filter { $0.group != .other } }
    private func maxOf(_ g: SensorGroup) -> Double? { sensors.filter { $0.group == g }.map(\.value).max() }

    func sensorName(_ id: String) -> String {
        VirtualSensor.all.first { $0.id == id }?.name ?? sensors.first { $0.id == id }?.name ?? "Sensor"
    }

    func average(_ group: SensorGroup) -> Double? {
        let v = sensors.filter { $0.group == group }.map(\.value)
        return v.isEmpty ? nil : v.reduce(0, +) / Double(v.count)
    }

    var menuBarText: String {
        var s = unit.format(value(of: menuBarSensorID))
        if menuBarShowsFan, let f = fans.first { s += "  \(Int(f.rpm))" }
        return s
    }

    // MARK: - Fan rules

    func rule(for fan: Int) -> FanRule { rules[fan] ?? .auto }

    func setRule(_ rule: FanRule, for fan: Int) {
        rules[fan] = rule
        activePresetID = nil
        applyRules()
    }

    func apply(_ preset: Preset) {
        var r: [Int: FanRule] = [:]
        for f in fans { r[f.id] = preset.rule(for: f.id) }
        rules = r
        activePresetID = preset.id
        applyRules()
    }

    func saveCurrentAsPreset(named name: String) {
        var r: [Int: FanRule] = [:]
        for f in fans { r[f.id] = rule(for: f.id) }
        let p = Preset(name: name, symbol: "star", rules: r)
        customPresets.append(p)
        activePresetID = p.id
    }

    func deletePreset(_ p: Preset) {
        customPresets.removeAll { $0.id == p.id }
        if activePresetID == p.id { activePresetID = nil }
    }

    func targetRPM(for fan: Fan) -> Double? {
        switch rule(for: fan.id) {
        case .auto: return nil
        case .constant(let f): return fan.rpm(forFraction: f)
        case .sensor(let id, let from, let to):
            guard let t = value(of: id) else { return fan.maxRPM } // sensor gone: be safe
            let f = to > from ? (t - from) / (to - from) : 1
            return fan.rpm(forFraction: f)
        }
    }

    private func applyRules() {
        guard !fans.isEmpty, hasRealFans else { return }
        var commands: [String] = []
        for fan in fans {
            if let target = targetRPM(for: fan) {
                commands.append("SET \(fan.id) \(Int(target.rounded()))")
                manualFans.insert(fan.id)
            } else if manualFans.contains(fan.id) {
                commands.append("AUTO \(fan.id)")
                manualFans.remove(fan.id)
            }
        }
        guard !commands.isEmpty else { return }
        guard helperInstalled else {
            needsHelperPrompt = true
            return
        }
        HelperClient.send(commands) { [weak self] reply in
            guard let self else { return }
            if reply == nil {
                helperProblem = "The fan helper isn't responding. Try reinstalling it in Settings."
            } else if let err = reply?.split(separator: "\n").first(where: { $0.hasPrefix("ERR") }) {
                helperProblem = String(err.dropFirst(4)).capitalized
            } else {
                helperProblem = nil
            }
        }
    }

    /// Called on quit: hand every fan back to macOS.
    func restoreAutomatic() {
        guard hasRealFans, helperInstalled, !manualFans.isEmpty else { return }
        _ = HelperClient.sendSync(["AUTOALL"])
    }

    // MARK: - Helper

    func installHelper() {
        do {
            try HelperClient.install()
            helperInstalled = HelperClient.isInstalled
            helperProblem = nil
            needsHelperPrompt = false
            applyRules()
        } catch {
            helperProblem = error.localizedDescription
        }
    }

    func uninstallHelper() {
        do {
            try HelperClient.uninstall()
            manualFans.removeAll()
        } catch {
            helperProblem = error.localizedDescription
        }
        helperInstalled = HelperClient.isInstalled
    }

    // MARK: - Demo fans (for fanless Macs, to try the controls)

    private func stepSimulation() {
        if simFans.isEmpty {
            simFans = [Fan(id: 0, name: "Left fan", rpm: 1200, minRPM: 1200, maxRPM: 6000),
                       Fan(id: 1, name: "Right fan", rpm: 1300, minRPM: 1300, maxRPM: 6500)]
        }
        for i in simFans.indices {
            let fan = simFans[i]
            let auto = fan.rpm(forFraction: max(0, ((value(of: VirtualSensor.cpu) ?? 40) - 50) / 40))
            let target = targetRPM(for: fan) ?? auto
            simFans[i].rpm = fan.rpm + (target - fan.rpm) * 0.45
        }
    }

    // MARK: - Misc

    func applyDockPolicy() {
        NSApp?.setActivationPolicy(hideDockIcon ? .accessory : .regular)
    }

    private func save<T: Encodable>(_ value: T, _ key: String) {
        if let data = try? JSONEncoder().encode(value) { defaults.set(data, forKey: key) }
    }

    private static func load<T: Decodable>(_ key: String) -> T? {
        guard let data = UserDefaults.standard.data(forKey: key) else { return nil }
        return try? JSONDecoder().decode(T.self, from: data)
    }
}
