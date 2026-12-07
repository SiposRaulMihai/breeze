import Foundation

enum TempUnit: String, Codable, CaseIterable, Identifiable {
    case celsius, fahrenheit
    var id: String { rawValue }
    var label: String { self == .celsius ? "Celsius" : "Fahrenheit" }
    func convert(_ c: Double) -> Double { self == .celsius ? c : c * 9 / 5 + 32 }
    func format(_ c: Double?) -> String {
        guard let c else { return "–°" }
        return "\(Int(convert(c).rounded()))°"
    }
}

enum SensorGroup: String, CaseIterable, Codable {
    case cpu, gpu, soc, storage, battery, board, other

    var title: String {
        switch self {
        case .cpu: "CPU"
        case .gpu: "Graphics"
        case .soc: "Chip"
        case .storage: "Storage"
        case .battery: "Battery"
        case .board: "Body & board"
        case .other: "Other sensors"
        }
    }

    var symbol: String {
        switch self {
        case .cpu: "cpu"
        case .gpu: "square.stack.3d.up"
        case .soc: "memorychip"
        case .storage: "internaldrive"
        case .battery: "battery.75percent"
        case .board: "laptopcomputer"
        case .other: "thermometer.medium"
        }
    }
}

struct Sensor: Identifiable, Hashable {
    let id: String
    let name: String
    let group: SensorGroup
    var value: Double // Celsius
}

struct Fan: Identifiable, Hashable {
    let id: Int
    var name: String
    var rpm: Double
    var minRPM: Double
    var maxRPM: Double

    var fraction: Double {
        guard maxRPM > minRPM else { return 0 }
        return max(0, min(1, (rpm - minRPM) / (maxRPM - minRPM)))
    }
    func rpm(forFraction f: Double) -> Double { minRPM + (maxRPM - minRPM) * max(0, min(1, f)) }
}

/// What a fan should do. Same three modes as Macs Fan Control: system auto,
/// a constant speed, or a speed that follows a temperature sensor.
enum FanRule: Codable, Hashable {
    case auto
    case constant(fraction: Double)
    case sensor(id: String, from: Double, to: Double)

    enum Kind: String, CaseIterable, Identifiable {
        case auto = "Auto", constant = "Fixed", sensor = "Curve"
        var id: String { rawValue }
    }

    var kind: Kind {
        switch self {
        case .auto: .auto
        case .constant: .constant
        case .sensor: .sensor
        }
    }
}

struct Preset: Codable, Identifiable, Hashable {
    var id: UUID = UUID()
    var name: String
    var symbol: String
    /// Rules per fan id. Key -1 applies to every fan without its own entry.
    var rules: [Int: FanRule]
    var builtIn = false

    func rule(for fan: Int) -> FanRule { rules[fan] ?? rules[-1] ?? .auto }

    static let builtIns: [Preset] = [
        Preset(id: UUID(uuidString: "00000000-0000-0000-0000-000000000001")!, name: "Auto", symbol: "sparkles",
               rules: [-1: .auto], builtIn: true),
        Preset(id: UUID(uuidString: "00000000-0000-0000-0000-000000000002")!, name: "Quiet", symbol: "moon.zzz",
               rules: [-1: .sensor(id: VirtualSensor.cpu, from: 60, to: 90)], builtIn: true),
        Preset(id: UUID(uuidString: "00000000-0000-0000-0000-000000000003")!, name: "Cool", symbol: "snowflake",
               rules: [-1: .sensor(id: VirtualSensor.cpu, from: 45, to: 75)], builtIn: true),
        Preset(id: UUID(uuidString: "00000000-0000-0000-0000-000000000004")!, name: "Full blast", symbol: "tornado",
               rules: [-1: .constant(fraction: 1)], builtIn: true),
    ]
}

enum VirtualSensor {
    static let cpu = "virtual:cpu"
    static let gpu = "virtual:gpu"
    static let hottest = "virtual:hottest"
    static let all: [(id: String, name: String)] = [
        (cpu, "CPU · hottest core"), (gpu, "GPU · hottest"), (hottest, "Hottest sensor"),
    ]
}
