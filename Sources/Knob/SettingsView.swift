import SwiftUI
import ServiceManagement

struct SettingsView: View {
    @EnvironmentObject private var state: AppState
    @EnvironmentObject private var store: ShortcutStore
    @State private var launchAtLogin = SMAppService.mainApp.status == .enabled
    @State private var loginError: String?

    var body: some View {
        Form {
            Section("Keyboard Shortcuts") {
                ForEach(HotkeyAction.allCases) { action in
                    LabeledContent {
                        HStack(spacing: 6) {
                            if store.failed.contains(action) {
                                Image(systemName: "exclamationmark.triangle.fill")
                                    .foregroundStyle(.yellow)
                                    .help("This shortcut is already used by another app or by macOS.")
                            }
                            ShortcutRecorder(action: action)
                        }
                    } label: {
                        Text(action.title)
                    }
                }
                HStack {
                    Text("Click a shortcut, then press the new key combination. Esc cancels.")
                        .font(.caption).foregroundStyle(.secondary)
                    Spacer()
                    Button("Restore Defaults") { store.restoreDefaults() }
                }
            }

            Section("Behavior") {
                Stepper(value: $state.stepPercent, in: 1...25) {
                    LabeledContent("Step per key press", value: "\(state.stepPercent)%")
                }
                Picker("Shortcuts adjust", selection: $state.targetMonitorUnderPointer) {
                    Text("Monitor under the pointer").tag(true)
                    Text("All external monitors").tag(false)
                }
                Toggle("Show on-screen indicator", isOn: $state.showOSD)
                Toggle("Launch at login", isOn: $launchAtLogin)
                    .onChange(of: launchAtLogin) { _, enabled in
                        do {
                            if enabled { try SMAppService.mainApp.register() }
                            else { try SMAppService.mainApp.unregister() }
                            loginError = nil
                        } catch {
                            loginError = error.localizedDescription
                            launchAtLogin = SMAppService.mainApp.status == .enabled
                        }
                    }
                if let loginError {
                    Text(loginError).font(.caption).foregroundStyle(.red)
                }
            }
        }
        .formStyle(.grouped)
        .frame(width: 460)
        .fixedSize(horizontal: false, vertical: true)
    }
}

/// Click to record a new global shortcut.
struct ShortcutRecorder: View {
    let action: HotkeyAction
    @EnvironmentObject private var store: ShortcutStore
    @State private var recording = false
    @State private var monitor: Any?

    var body: some View {
        HStack(spacing: 4) {
            Button {
                recording ? stopRecording() : startRecording()
            } label: {
                Text(recording ? "Press keys…" : (store.shortcuts[action]?.display ?? "None"))
                    .font(.body.monospaced())
                    .foregroundStyle(recording ? Color.accentColor : (store.shortcuts[action] == nil ? .secondary : .primary))
                    .frame(minWidth: 110)
            }
            Button {
                store.set(action, nil)
            } label: {
                Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
            }
            .buttonStyle(.borderless)
            .help("Clear shortcut")
            .opacity(store.shortcuts[action] == nil || recording ? 0 : 1)
            .disabled(store.shortcuts[action] == nil || recording)
        }
        .onDisappear { stopRecording() }
    }

    private func startRecording() {
        guard !recording else { return }
        recording = true
        HotkeyManager.shared.suspend()
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            if event.keyCode == 53 { // Esc
                stopRecording()
                return nil
            }
            let flags = event.modifierFlags.intersection(Shortcut.relevantFlags)
            if flags.isEmpty && !Shortcut.isFunctionKey(event.keyCode) {
                NSSound.beep() // require a modifier so plain typing isn't hijacked
                return nil
            }
            stopRecording()
            store.set(action, Shortcut(keyCode: UInt32(event.keyCode), flags: flags))
            return nil
        }
    }

    private func stopRecording() {
        guard recording else { return }
        recording = false
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
        HotkeyManager.shared.resume()
    }
}
