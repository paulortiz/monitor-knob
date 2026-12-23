import SwiftUI
import AppKit

@main
struct KnobApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @StateObject private var state = AppState.shared
    @StateObject private var shortcuts = ShortcutStore.shared

    init() {
        // Diagnostic: `Knob.app/Contents/MacOS/Knob --list-displays`
        if CommandLine.arguments.contains("--list-displays") {
            MainActor.assumeIsolated { AppState.shared.printDisplays() }
            exit(0)
        }
    }

    var body: some Scene {
        MenuBarExtra("Knob", systemImage: "display") {
            MenuView()
                .environmentObject(state)
                .environmentObject(shortcuts)
        }
        .menuBarExtraStyle(.window)

        Settings {
            SettingsView()
                .environmentObject(state)
                .environmentObject(shortcuts)
        }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
        MainActor.assumeIsolated {
            AppState.shared.start()
            HotkeyManager.shared.reload()
        }
    }
}
