import SwiftUI

struct SettingsView: View {
    @EnvironmentObject private var store: SettingsStore

    var body: some View {
        TabView {
            generalTab
                .tabItem { Label("General", systemImage: "gearshape") }

            hotkeysTab
                .tabItem { Label("Hotkeys", systemImage: "command") }

            aboutTab
                .tabItem { Label("About", systemImage: "info.circle") }
        }
        .frame(width: 480, height: 320)
        .padding()
    }

    private var generalTab: some View {
        Form {
            Section("Capture") {
                Stepper(
                    "Default frame rate: \(store.defaultFPS) fps",
                    value: $store.defaultFPS,
                    in: 15...60,
                    step: 5
                )
            }

            Section("Pin window") {
                HStack {
                    Text("Default opacity")
                    Slider(value: $store.defaultOpacity, in: 0.3...1.0)
                    Text(String(format: "%.0f%%", store.defaultOpacity * 100))
                        .monospacedDigit()
                        .frame(width: 44, alignment: .trailing)
                }

                Toggle("Pins float on top of all windows", isOn: $store.alwaysOnTop)
            }
        }
        .formStyle(.grouped)
    }

    private var hotkeysTab: some View {
        Form {
            Section("Global shortcuts") {
                LabeledContent("Pin a region", value: "⌘⇧P")
                LabeledContent("Toggle click-through", value: "⌘⇧C")
                LabeledContent("Hold to disengage click-through", value: "⌥")
            }

            Section {
                Text("Hold ⌥ while click-through is on to temporarily make pins catch the mouse — release to go back to click-through. Requires Accessibility access.")
                    .foregroundStyle(.secondary)
                    .font(.callout)
                Text("Customizable hotkeys are coming soon.")
                    .foregroundStyle(.secondary)
                    .font(.callout)
            }
        }
        .formStyle(.grouped)
    }

    private var aboutTab: some View {
        VStack(spacing: 12) {
            Image(systemName: "pin.fill")
                .font(.system(size: 48))
                .foregroundStyle(.tint)
            Text("Portal")
                .font(.title2.bold())
            Text("Version \(Bundle.main.shortVersion) (\(Bundle.main.bundleVersion))")
                .foregroundStyle(.secondary)
                .monospacedDigit()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

private extension Bundle {
    var shortVersion: String {
        (infoDictionary?["CFBundleShortVersionString"] as? String) ?? "0.0.0"
    }
    var bundleVersion: String {
        (infoDictionary?["CFBundleVersion"] as? String) ?? "0"
    }
}
