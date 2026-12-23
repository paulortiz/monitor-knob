import AppKit
import Carbon

/// System-wide hotkeys via Carbon's RegisterEventHotKey (no Accessibility permission required).
/// Holding a shortcut auto-repeats, like the built-in brightness/volume keys.
@MainActor
final class HotkeyManager {
    static let shared = HotkeyManager()
    private static let signature: OSType = 0x4B4E_4F42 // 'KNOB'

    private var refs: [EventHotKeyRef] = []
    private var handlerInstalled = false
    private var suspendCount = 0
    private var repeatTimer: Timer?

    /// Temporarily disables hotkeys (while recording a new shortcut).
    func suspend() { suspendCount += 1; reload() }
    func resume() { suspendCount = max(0, suspendCount - 1); reload() }

    func reload() {
        installHandlerIfNeeded()
        refs.forEach { UnregisterEventHotKey($0) }
        refs.removeAll()
        stopRepeat()
        guard suspendCount == 0 else { return }

        var failed = Set<HotkeyAction>()
        for action in HotkeyAction.allCases {
            guard let shortcut = ShortcutStore.shared.shortcuts[action] else { continue }
            var ref: EventHotKeyRef?
            let id = EventHotKeyID(signature: Self.signature, id: action.carbonID)
            let status = RegisterEventHotKey(shortcut.keyCode, shortcut.carbonModifiers, id,
                                             GetApplicationEventTarget(), 0, &ref)
            if status == noErr, let ref { refs.append(ref) } else { failed.insert(action) }
        }
        if ShortcutStore.shared.failed != failed { ShortcutStore.shared.failed = failed }
    }

    private func installHandlerIfNeeded() {
        guard !handlerInstalled else { return }
        handlerInstalled = true
        var specs = [
            EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed)),
            EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyReleased)),
        ]
        InstallEventHandler(GetApplicationEventTarget(), { _, event, _ -> OSStatus in
            guard let event else { return OSStatus(eventNotHandledErr) }
            var hotKeyID = EventHotKeyID()
            let status = GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
                                           nil, MemoryLayout<EventHotKeyID>.size, nil, &hotKeyID)
            guard status == noErr, hotKeyID.signature == HotkeyManager.signature else { return OSStatus(eventNotHandledErr) }
            let pressed = GetEventKind(event) == UInt32(kEventHotKeyPressed)
            MainActor.assumeIsolated { HotkeyManager.shared.handle(id: hotKeyID.id, pressed: pressed) }
            return noErr
        }, specs.count, &specs, nil, nil)
    }

    private func handle(id: UInt32, pressed: Bool) {
        guard let action = HotkeyAction.allCases.first(where: { $0.carbonID == id }) else { return }
        guard pressed else { stopRepeat(); return }

        AppState.shared.perform(action)
        guard action.repeats, let keyCode = ShortcutStore.shared.shortcuts[action]?.keyCode else { return }
        stopRepeat()
        repeatTimer = Timer.scheduledTimer(withTimeInterval: 0.4, repeats: false) { _ in
            MainActor.assumeIsolated { HotkeyManager.shared.startRepeating(action, keyCode: keyCode) }
        }
    }

    private func startRepeating(_ action: HotkeyAction, keyCode: UInt32) {
        repeatTimer = Timer.scheduledTimer(withTimeInterval: 0.08, repeats: true) { _ in
            MainActor.assumeIsolated {
                // Guard against a missed "released" event.
                guard CGEventSource.keyState(.combinedSessionState, key: CGKeyCode(keyCode)) else {
                    HotkeyManager.shared.stopRepeat()
                    return
                }
                AppState.shared.perform(action)
            }
        }
    }

    private func stopRepeat() {
        repeatTimer?.invalidate()
        repeatTimer = nil
    }
}
