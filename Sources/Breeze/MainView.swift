import Charts
import SwiftUI

struct MainView: View {
    @Environment(AppModel.self) private var model
    @State private var showSettings = false

    var body: some View {
        ZStack {
            GlassBackdrop()
            HStack(alignment: .top, spacing: Theme.gap) {
                ScrollView(showsIndicators: false) {
                    VStack(spacing: Theme.gap) {
                        HeroCard(showSettings: $showSettings)
                        FansSection()
                    }
                    .padding(.bottom, 20)
                }
                .frame(width: 420)

                SensorsPanel()
            }
            .padding(.horizontal, 20)
            .padding(.top, 34)
        }
        .frame(minWidth: 880, minHeight: 620)
        .sheet(isPresented: $showSettings) {
            SettingsView().environment(model).frame(width: 460, height: 560)
        }
    }
}

// MARK: - Hero

struct HeroCard: View {
    @Environment(AppModel.self) private var model
    @Binding var showSettings: Bool

    var body: some View {
        let cpu = model.value(of: VirtualSensor.cpu)
        let color = Theme.temperature(cpu)
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Label("Breeze", systemImage: "wind")
                    .font(.system(size: 13, weight: .semibold, design: .rounded))
                    .foregroundStyle(.secondary)
                Spacer()
                Button { showSettings = true } label: {
                    Image(systemName: "gearshape.fill").font(.system(size: 13))
                        .frame(width: 28, height: 28)
                        .background(Circle().fill(.white.opacity(0.15)))
                }
                .buttonStyle(.plain)
                .help("Settings")
            }

            HStack(alignment: .lastTextBaseline, spacing: 10) {
                Text(model.unit.format(cpu))
                    .font(Theme.number(64, .bold))
                    .foregroundStyle(color.gradient)
                    .contentTransition(.numericText())
                    .animation(.snappy, value: cpu)
                VStack(alignment: .leading, spacing: 2) {
                    Text("CPU").font(.system(size: 12, weight: .semibold, design: .rounded)).foregroundStyle(.secondary)
                    Text(Theme.mood(cpu)).font(.system(size: 15, weight: .medium, design: .rounded))
                }
            }

            TempChart(values: model.history[VirtualSensor.cpu] ?? [], color: color, unit: model.unit)
                .frame(height: 70)

            HStack(spacing: 8) {
                if let g = model.value(of: VirtualSensor.gpu) {
                    Chip(symbol: "square.stack.3d.up.fill", title: "GPU", value: model.unit.format(g), color: Theme.temperature(g))
                }
                if let s = model.average(.storage) {
                    Chip(symbol: "internaldrive.fill", title: "SSD", value: model.unit.format(s), color: Theme.temperature(s))
                }
                if let b = model.average(.battery) {
                    Chip(symbol: "battery.75percent", title: "Battery", value: model.unit.format(b), color: Theme.temperature(b))
                }
            }
        }
        .glass(tint: color)
    }
}

struct TempChart: View {
    var values: [Double]
    var color: Color
    var unit: TempUnit

    var body: some View {
        let pts = values.enumerated().map { (i: $0.offset, v: unit.convert($0.element)) }
        let lo = (pts.map(\.v).min() ?? 0) - 3, hi = (pts.map(\.v).max() ?? 1) + 3
        Chart(pts, id: \.i) { p in
            AreaMark(x: .value("t", p.i), yStart: .value("lo", lo), yEnd: .value("v", p.v))
                .interpolationMethod(.catmullRom)
                .foregroundStyle(LinearGradient(colors: [color.opacity(0.45), color.opacity(0.02)], startPoint: .top, endPoint: .bottom))
            LineMark(x: .value("t", p.i), y: .value("v", p.v))
                .interpolationMethod(.catmullRom)
                .foregroundStyle(color)
                .lineStyle(StrokeStyle(lineWidth: 2, lineCap: .round))
        }
        .chartXScale(domain: 0...max(AppModel.historyLength - 1, pts.count - 1))
        .chartYScale(domain: lo...hi)
        .chartXAxis(.hidden)
        .chartYAxis(.hidden)
    }
}

// MARK: - Fans

struct FansSection: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        VStack(spacing: Theme.gap) {
            if model.isFanless {
                FanlessCard()
            } else {
                PresetBar()
                if model.needsHelperPrompt && !model.helperInstalled { HelperBanner() }
                if let problem = model.helperProblem {
                    Label(problem, systemImage: "exclamationmark.triangle.fill")
                        .font(.system(size: 12, design: .rounded))
                        .foregroundStyle(Theme.coral)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .glass(radius: Theme.smallRadius, padding: 12, tint: Theme.coral)
                }
                ForEach(model.fans) { FanCard(fan: $0) }
                if !model.hasRealFans {
                    Text("Demo fans: simulated so you can try the controls. This Mac has no fans.")
                        .font(.system(size: 11, design: .rounded)).foregroundStyle(.secondary)
                }
            }
        }
    }
}

struct FanlessCard: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        VStack(spacing: 10) {
            Image(systemName: "leaf.fill")
                .font(.system(size: 30))
                .foregroundStyle(Theme.mint.gradient)
                .frame(width: 64, height: 64)
                .background(Circle().fill(Theme.mint.opacity(0.15)))
            Text("This Mac is fanless")
                .font(.system(size: 17, weight: .semibold, design: .rounded))
            Text("It cools passively, so there's nothing to spin. Breeze keeps watch over every sensor instead.")
                .font(.system(size: 12, design: .rounded))
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
            Button("Try the fan controls with demo fans") { model.demoFans = true }
                .buttonStyle(.plain)
                .font(.system(size: 12, weight: .semibold, design: .rounded))
                .foregroundStyle(Theme.sky)
                .padding(.top, 2)
        }
        .frame(maxWidth: .infinity)
        .glass(tint: Theme.mint)
    }
}

struct HelperBanner: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: "lock.shield.fill").font(.system(size: 20)).foregroundStyle(Theme.lilac)
            VStack(alignment: .leading, spacing: 2) {
                Text("One-time setup").font(.system(size: 13, weight: .semibold, design: .rounded))
                Text("Changing fan speed needs a small helper with admin rights.")
                    .font(.system(size: 11, design: .rounded)).foregroundStyle(.secondary)
            }
            Spacer()
            Button("Enable") { model.installHelper() }
                .buttonStyle(.borderedProminent).tint(Theme.lilac).controlSize(.small)
        }
        .glass(radius: Theme.smallRadius + 4, padding: 14, tint: Theme.lilac)
    }
}

struct PresetBar: View {
    @Environment(AppModel.self) private var model
    @State private var naming = false
    @State private var name = ""

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(model.allPresets) { p in
                    let on = model.activePresetID == p.id
                    Button { withAnimation(.snappy) { model.apply(p) } } label: {
                        Label(p.name, systemImage: p.symbol)
                            .font(.system(size: 12, weight: on ? .semibold : .medium, design: .rounded))
                            .padding(.horizontal, 12).padding(.vertical, 7)
                            .background(Capsule().fill(on ? AnyShapeStyle(Theme.sky.opacity(0.35)) : AnyShapeStyle(.ultraThinMaterial)))
                            .overlay(Capsule().strokeBorder(.white.opacity(on ? 0.8 : 0.4), lineWidth: 0.75))
                    }
                    .buttonStyle(.plain)
                    .contextMenu {
                        if !p.builtIn { Button("Delete preset", role: .destructive) { model.deletePreset(p) } }
                    }
                }
                Button { name = ""; naming = true } label: {
                    Image(systemName: "plus").font(.system(size: 11, weight: .bold))
                        .frame(width: 28, height: 28)
                        .background(Circle().fill(.ultraThinMaterial))
                        .overlay(Circle().strokeBorder(.white.opacity(0.4), lineWidth: 0.75))
                }
                .buttonStyle(.plain)
                .help("Save current fan settings as a preset")
                .popover(isPresented: $naming) {
                    VStack(alignment: .leading, spacing: 10) {
                        Text("Save as preset").font(.system(size: 13, weight: .semibold, design: .rounded))
                        TextField("Name", text: $name).textFieldStyle(.roundedBorder).frame(width: 200)
                            .onSubmit(save)
                        HStack { Spacer(); Button("Save", action: save).disabled(name.isEmpty) }
                    }
                    .padding(14)
                }
            }
            .padding(2)
        }
    }

    private func save() {
        guard !name.isEmpty else { return }
        model.saveCurrentAsPreset(named: name)
        naming = false
    }
}

struct FanCard: View {
    @Environment(AppModel.self) private var model
    let fan: Fan

    var body: some View {
        let rule = model.rule(for: fan.id)
        let color = rule.kind == .auto ? Theme.sky : (rule.kind == .constant ? Theme.lilac : Theme.mint)
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 14) {
                SpinningFan(rpm: fan.rpm, color: color)
                VStack(alignment: .leading, spacing: 2) {
                    Text(fan.name).font(.system(size: 13, weight: .medium, design: .rounded)).foregroundStyle(.secondary)
                    HStack(alignment: .lastTextBaseline, spacing: 4) {
                        Text("\(Int(fan.rpm))").font(Theme.number(28)).monospacedDigit()
                            .contentTransition(.numericText()).animation(.snappy, value: Int(fan.rpm))
                        Text("rpm").font(.system(size: 12, weight: .medium, design: .rounded)).foregroundStyle(.secondary)
                    }
                }
                Spacer()
                VStack(alignment: .trailing, spacing: 4) {
                    Text("\(Int(fan.minRPM))–\(Int(fan.maxRPM))")
                        .font(.system(size: 11, design: .rounded)).foregroundStyle(.secondary).monospacedDigit()
                    if let t = model.targetRPM(for: fan) {
                        Text("→ \(Int(t))").font(Theme.number(12)).foregroundStyle(color).monospacedDigit()
                    }
                }
            }

            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(.primary.opacity(0.07))
                    Capsule().fill(color.gradient).frame(width: max(6, geo.size.width * fan.fraction))
                        .animation(.smooth, value: fan.fraction)
                }
            }
            .frame(height: 6)

            GlassSegmented(options: FanRule.Kind.allCases, selection: kindBinding(rule)) { $0.rawValue }

            switch rule {
            case .auto:
                Text("macOS decides. Breeze just watches.")
                    .font(.system(size: 11, design: .rounded)).foregroundStyle(.secondary)
            case .constant(let f):
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text("Fixed speed").font(.system(size: 12, weight: .medium, design: .rounded))
                        Spacer()
                        Text("\(Int(fan.rpm(forFraction: f))) rpm").font(Theme.number(12)).monospacedDigit()
                    }
                    Slider(value: Binding(get: { f }, set: { model.setRule(.constant(fraction: $0), for: fan.id) }), in: 0...1)
                        .tint(color)
                }
            case .sensor(let id, let from, let to):
                CurveEditor(fan: fan, sensorID: id, from: from, to: to, color: color)
            }
        }
        .glass(tint: color)
    }

    private func kindBinding(_ rule: FanRule) -> Binding<FanRule.Kind> {
        Binding(get: { rule.kind }, set: { kind in
            switch kind {
            case .auto: model.setRule(.auto, for: fan.id)
            case .constant: model.setRule(.constant(fraction: max(fan.fraction, 0.4)), for: fan.id)
            case .sensor: model.setRule(.sensor(id: VirtualSensor.cpu, from: 50, to: 80), for: fan.id)
            }
        })
    }
}

struct CurveEditor: View {
    @Environment(AppModel.self) private var model
    let fan: Fan
    let sensorID: String
    let from: Double
    let to: Double
    let color: Color

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Follow").font(.system(size: 12, weight: .medium, design: .rounded))
                Picker("", selection: Binding(get: { sensorID }, set: { update(id: $0) })) {
                    ForEach(VirtualSensor.all, id: \.id) { Text($0.name).tag($0.id) }
                    Divider()
                    ForEach(SensorGroup.allCases, id: \.self) { g in
                        let items = model.sensors.filter { $0.group == g }
                        if !items.isEmpty {
                            Section(g.title) { ForEach(items) { Text($0.name).tag($0.id) } }
                        }
                    }
                }
                .labelsHidden()
                Text(model.unit.format(model.value(of: sensorID)))
                    .font(Theme.number(12)).foregroundStyle(Theme.temperature(model.value(of: sensorID)))
            }

            tempSlider("Quiet up to", value: from, range: 25...(to - 5)) { update(from: $0) }
            tempSlider("Full speed at", value: to, range: (from + 5)...105) { update(to: $0) }

            Text("Below \(model.unit.format(from)) the fan stays at \(Int(fan.minRPM)) rpm, then ramps smoothly to \(Int(fan.maxRPM)) rpm by \(model.unit.format(to)).")
                .font(.system(size: 11, design: .rounded)).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func tempSlider(_ title: String, value: Double, range: ClosedRange<Double>, set: @escaping (Double) -> Void) -> some View {
        HStack {
            Text(title).font(.system(size: 12, design: .rounded)).frame(width: 90, alignment: .leading)
            Slider(value: Binding(get: { value }, set: { set($0.rounded()) }), in: range).tint(color)
            Text(model.unit.format(value)).font(Theme.number(12)).monospacedDigit().frame(width: 40, alignment: .trailing)
        }
    }

    private func update(id: String? = nil, from: Double? = nil, to: Double? = nil) {
        model.setRule(.sensor(id: id ?? sensorID, from: from ?? self.from, to: to ?? self.to), for: fan.id)
    }
}

// MARK: - Sensors

struct SensorsPanel: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text("Sensors").font(.system(size: 17, weight: .semibold, design: .rounded))
                Spacer()
                Text("\(model.sensors.count)").font(Theme.number(12)).foregroundStyle(.secondary)
            }
            .padding(.bottom, 10)

            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 18) {
                    ForEach(SensorGroup.allCases, id: \.self) { group in
                        let items = model.sensors.filter { $0.group == group }
                        if !items.isEmpty {
                            VStack(alignment: .leading, spacing: 4) {
                                Label(group.title, systemImage: group.symbol)
                                    .font(.system(size: 11, weight: .semibold, design: .rounded))
                                    .foregroundStyle(.secondary)
                                    .padding(.bottom, 2)
                                ForEach(items) { SensorRow(sensor: $0) }
                            }
                        }
                    }
                }
                .padding(.bottom, 16)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .glass()
        .padding(.bottom, 20)
    }
}

struct SensorRow: View {
    @Environment(AppModel.self) private var model
    let sensor: Sensor

    var body: some View {
        let color = Theme.temperature(sensor.value)
        HStack(spacing: 10) {
            Circle().fill(color).frame(width: 7, height: 7)
            Text(sensor.name).font(.system(size: 12.5, design: .rounded)).lineLimit(1)
            Spacer(minLength: 8)
            Sparkline(values: model.history[sensor.id] ?? [], color: color.opacity(0.9))
                .frame(width: 60, height: 16)
            Text(model.unit.format(sensor.value))
                .font(Theme.number(13)).monospacedDigit()
                .frame(width: 40, alignment: .trailing)
        }
        .padding(.vertical, 5).padding(.horizontal, 8)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(.white.opacity(0.06)))
    }
}
