import Foundation
import CSMC

enum SMC {
    static func number(_ key: String) -> Double? {
        var v = 0.0
        return smc_read_number(key, &v) == 0 ? v : nil
    }

    static func bytes(_ key: String) -> [UInt8]? {
        var type = [CChar](repeating: 0, count: 5)
        var size: UInt32 = 0
        var bytes = [UInt8](repeating: 0, count: 32)
        guard smc_read(key, &type, &size, &bytes) == 0 else { return nil }
        return Array(bytes.prefix(Int(size)))
    }

    static func allKeys() -> [String] {
        let n = smc_key_count()
        var out: [String] = []
        out.reserveCapacity(Int(n))
        var buf = [CChar](repeating: 0, count: 5)
        for i in 0..<n where smc_key_at(i, &buf) == 0 {
            out.append(String(cString: buf))
        }
        return out
    }
}

/// Reads temperatures and fans. Apple Silicon temperatures come from the HID
/// sensor hub (friendly names); everything else comes from SMC keys.
final class HardwareReader {
    struct SMCTemp { let key: String; let name: String; let group: SensorGroup; let known: Bool }

    let fanCount: Int
    private(set) var fanNames: [String] = []
    private var smcTemps: [SMCTemp] = []

    init() {
        _ = smc_open()
        fanCount = Int(SMC.number("FNum") ?? 0)
        fanNames = (0..<fanCount).map { i in Self.fanName(i, count: fanCount) }
        for key in SMC.allKeys() where key.hasPrefix("T") {
            guard let v = SMC.number(key), v > 1, v < 130 else { continue }
            if let known = Self.knownSMC[key] {
                smcTemps.append(SMCTemp(key: key, name: known.0, group: known.1, known: true))
            } else {
                smcTemps.append(SMCTemp(key: key, name: "SMC \(key)", group: .other, known: false))
            }
        }
    }

    func readSensors(includeRaw: Bool) -> [Sensor] {
        var out: [Sensor] = []

        // Apple Silicon HID sensors
        let maxCount = 160
        var names = [CChar](repeating: 0, count: maxCount * 64)
        var values = [Double](repeating: 0, count: maxCount)
        let n = Int(hid_temperatures(&names, &values, Int32(maxCount)))
        var seen: [String: Int] = [:]
        var hidRaw: [(String, Double)] = []
        names.withUnsafeBufferPointer { p in
            for i in 0..<n { hidRaw.append((String(cString: p.baseAddress! + i * 64), values[i])) }
        }
        hidRaw.sort { $0.0.localizedStandardCompare($1.0) == .orderedAscending }
        let smcHasBattery = smcTemps.contains { $0.group == .battery }
        for (raw, value) in hidRaw {
            guard value > 1, value < 130, let (name, group) = Self.describeHID(raw) else { continue }
            if group == .battery && smcHasBattery { continue }
            let count = (seen[raw] ?? 0) + 1
            seen[raw] = count
            out.append(Sensor(id: "hid:\(raw)#\(count)", name: count > 1 ? "\(name) \(count)" : name, group: group, value: value))
        }
        let hidGroups = Set(out.map(\.group))

        // SMC sensors
        for t in smcTemps {
            if t.known && hidGroups.contains(t.group) && t.group != .battery { continue }
            if !t.known && !includeRaw { continue }
            guard let v = SMC.number(t.key), v > 1, v < 130 else { continue }
            out.append(Sensor(id: "smc:\(t.key)", name: t.name, group: t.group, value: v))
        }
        return out
    }

    func readFans() -> [Fan] {
        (0..<fanCount).map { i in
            Fan(id: i, name: fanNames[i],
                rpm: SMC.number("F\(i)Ac") ?? 0,
                minRPM: SMC.number("F\(i)Mn") ?? 0,
                maxRPM: SMC.number("F\(i)Mx") ?? 0)
        }
    }

    // MARK: - Naming

    private static func fanName(_ i: Int, count: Int) -> String {
        // Intel Macs store a label in FxID (bytes 4...); Apple Silicon usually doesn't.
        if let b = SMC.bytes("F\(i)ID"), b.count > 4 {
            let s = String(decoding: b.dropFirst(4).prefix { $0 != 0 }, as: UTF8.self)
                .trimmingCharacters(in: .whitespacesAndNewlines.union(.controlCharacters))
            if s.count >= 2, s.allSatisfy({ $0.isASCII }) { return s.capitalized }
        }
        if count == 2 { return i == 0 ? "Left fan" : "Right fan" }
        return count == 1 ? "Fan" : "Fan \(i + 1)"
    }

    private static func trailingNumber(_ s: String) -> String {
        String(s.reversed().prefix { $0.isNumber }.reversed())
    }

    static func describeHID(_ raw: String) -> (String, SensorGroup)? {
        let n = trailingNumber(raw)
        let num = n.isEmpty ? "" : " \(n)"
        switch true {
        case raw.hasPrefix("pACC"): return ("Performance core\(num)", .cpu)
        case raw.hasPrefix("eACC"): return ("Efficiency core\(num)", .cpu)
        case raw.hasPrefix("GPU"): return ("GPU\(num)", .gpu)
        case raw.hasPrefix("ANE"): return ("Neural Engine", .soc)
        case raw.hasPrefix("ISP"): return ("Image processor", .soc)
        case raw.hasPrefix("SOC MTR"): return ("SoC\(num)", .soc)
        case raw.hasPrefix("PMGR"): return ("Power manager\(num)", .soc)
        // On-die sensors. M2/M3/M4 expose no per-core pACC/eACC sensors, so these are the CPU reading there.
        case raw.hasPrefix("PMU2 tdie"): return ("CPU die\(num) (cluster 2)", .cpu)
        case raw.hasPrefix("PMU tdie"): return ("CPU die\(num)", .cpu)
        case raw.contains("tcal"): return nil
        case raw.hasPrefix("NAND"): return ("SSD", .storage)
        case raw.hasPrefix("gas gauge"): return ("Battery", .battery)
        case raw.hasPrefix("PMU2 tdev"): return ("PMU 2 device\(num)", .board)
        case raw.hasPrefix("PMU tdev"): return ("PMU device\(num)", .board)
        default: return (raw, .other)
        }
    }

    static let knownSMC: [String: (String, SensorGroup)] = {
        var m: [String: (String, SensorGroup)] = [
            "TB0T": ("Battery", .battery), "TB1T": ("Battery cell 1", .battery), "TB2T": ("Battery cell 2", .battery),
            "TW0P": ("Wi-Fi", .board), "TH0x": ("SSD", .storage), "TH0a": ("SSD", .storage), "TH0P": ("SSD", .storage),
            "Ts0P": ("Palm rest", .board), "Ts1P": ("Palm rest 2", .board), "TA0P": ("Ambient", .board),
            "TaLP": ("Airflow left", .board), "TaRF": ("Airflow right", .board), "TaLC": ("Airflow left", .board),
            "TC0P": ("CPU proximity", .cpu), "TC0D": ("CPU die", .cpu), "TC0E": ("CPU die (virtual)", .cpu),
            "TC0F": ("CPU die (filtered)", .cpu), "TCXC": ("CPU PECI", .cpu), "TC0H": ("CPU heatsink", .cpu),
            "TG0P": ("GPU proximity", .gpu), "TG0D": ("GPU die", .gpu), "TCGC": ("Integrated GPU", .gpu),
            "TG0H": ("GPU heatsink", .gpu), "TM0P": ("Memory proximity", .board), "Tm0P": ("Mainboard", .board),
            "TPCD": ("Platform controller", .board), "TI0P": ("Thunderbolt", .board), "TL0P": ("Display", .board),
        ]
        for i in 1...16 { m[String(format: "TC%XC", i)] = ("CPU core \(i)", .cpu) }
        return m
    }()
}
