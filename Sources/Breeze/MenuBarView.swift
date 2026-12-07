import SwiftUI

struct MenuBarLabel: View {
    let model: AppModel
    var body: some View {
        HStack(spacing: 4) {
            Image(systemName: model.fans.isEmpty ? "thermometer.medium" : "fanblades.fill")
            Text(model.menuBarText).monospacedDigit()
        }
    }
}

struct MenuBarView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        let cpu = model.value(of: VirtualSensor.cpu)
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .center) {
                Text(model.unit.format(cpu))
                    .font(Theme.number(40, .bold))
                    .foregroundStyle(Theme.temperature(cpu).gradient)
                    .contentTransition(.numericText())
                VStack(alignment: .leading, spacing: 0) {
                    Text("CPU").font(.system(size: 11, weight: .semibold, design: .rounded)).foregroundStyle(.secondary)
                    Text(Theme.mood(cpu)).font(.system(size: 13, weight: .medium, design: .rounded))
                }
                Spacer()
            }

            TempChart(values: model.history[VirtualSensor.cpu] ?? [], color: Theme.temperature(cpu), unit: model.unit)
                .frame(height: 40)

            if !model.fans.isEmpty {
                VStack(spacing: 6) {
                    ForEach(model.fans) { fan in
                        HStack(spacing: 10) {
                            SpinningFan(rpm: fan.rpm, size: 26)
                            Text(fan.name).font(.system(size: 12, design: .rounded))
                            Spacer()
                            Text("\(Int(fan.rpm)) rpm").font(Theme.number(12)).monospacedDigit()
                        }
                    }
                }
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(model.allPresets) { p in
                            let on = model.activePresetID == p.id
                            Button { model.apply(p) } label: {
                                Label(p.name, systemImage: p.symbol)
                                    .font(.system(size: 11, weight: on ? .semibold : .regular, design: .rounded))
                                    .padding(.horizontal, 9).padding(.vertical, 5)
                                    .background(Capsule().fill(on ? Theme.sky.opacity(0.35) : .primary.opacity(0.06)))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }

            Divider().opacity(0.5)

            VStack(spacing: 3) {
                ForEach(topSensors) { s in
                    HStack {
                        Circle().fill(Theme.temperature(s.value)).frame(width: 6, height: 6)
                        Text(s.name).font(.system(size: 12, design: .rounded)).lineLimit(1)
                        Spacer()
                        Text(model.unit.format(s.value)).font(Theme.number(12)).monospacedDigit()
                    }
                }
            }

            HStack {
                Button("Open Breeze") {
                    openWindow(id: "main")
                    NSApp.activate(ignoringOtherApps: true)
                }
                Spacer()
                Button("Quit") { NSApp.terminate(nil) }
            }
            .buttonStyle(.plain)
            .font(.system(size: 12, weight: .medium, design: .rounded))
            .foregroundStyle(.secondary)
        }
        .padding(16)
        .frame(width: 300)
    }

    private var topSensors: [Sensor] {
        // One representative per group: the hottest.
        SensorGroup.allCases.compactMap { g in model.sensors.filter { $0.group == g }.max { $0.value < $1.value } }
            .filter { $0.group != .other }
    }
}
