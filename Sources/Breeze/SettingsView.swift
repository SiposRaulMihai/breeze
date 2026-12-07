import SwiftUI

struct SettingsView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        @Bindable var model = model
        VStack(spacing: 0) {
            HStack {
                Text("Settings").font(.system(size: 17, weight: .semibold, design: .rounded))
                Spacer()
                Button("Done") { dismiss() }.keyboardShortcut(.defaultAction)
            }
            .padding([.horizontal, .top], 20)

            Form {
                Section("Display") {
                    Picker("Temperature", selection: $model.unit) {
                        ForEach(TempUnit.allCases) { Text($0.label).tag($0) }
                    }
                    Picker("Refresh every", selection: $model.refreshInterval) {
                        Text("1 second").tag(1.0)
                        Text("2 seconds").tag(2.0)
                        Text("5 seconds").tag(5.0)
                    }
                    Toggle("Show every raw SMC sensor", isOn: $model.showRawSensors)
                }

                Section("Menu bar") {
                    Picker("Show", selection: $model.menuBarSensorID) {
                        ForEach(VirtualSensor.all, id: \.id) { Text($0.name).tag($0.id) }
                        Divider()
                        ForEach(model.sensors) { Text($0.name).tag($0.id) }
                    }
                    Toggle("Also show fan speed", isOn: $model.menuBarShowsFan)
                        .disabled(model.fans.isEmpty)
                    Toggle("Hide Dock icon", isOn: $model.hideDockIcon)
                    Toggle("Open at login", isOn: Binding(get: { model.launchAtLogin }, set: { model.launchAtLogin = $0 }))
                }

                Section("Fan control") {
                    if model.hasRealFans {
                        LabeledContent("Helper") {
                            Text(model.helperInstalled ? "Installed" : "Not installed")
                                .foregroundStyle(model.helperInstalled ? Theme.mint : .secondary)
                        }
                        if model.helperInstalled {
                            Button("Reinstall helper") { model.installHelper() }
                            Button("Uninstall helper", role: .destructive) { model.uninstallHelper() }
                        } else {
                            Button("Install helper") { model.installHelper() }
                        }
                        Text("The helper runs as root only to write fan speeds. If Breeze quits or stops answering for 15 seconds, it hands the fans back to macOS.")
                            .font(.caption).foregroundStyle(.secondary)
                    } else {
                        Text("This Mac has no fans.").foregroundStyle(.secondary)
                        Toggle("Demo fans (simulated)", isOn: $model.demoFans)
                    }
                    if let p = model.helperProblem {
                        Text(p).font(.caption).foregroundStyle(Theme.coral)
                    }
                }

                Section {
                    LabeledContent("Breeze", value: "1.0.1")
                }
            }
            .formStyle(.grouped)
            .scrollContentBackground(.hidden)
        }
        .background(.ultraThinMaterial)
    }
}
