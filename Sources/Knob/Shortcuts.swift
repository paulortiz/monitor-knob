import AppKit
import Carbon

enum HotkeyAction: String, CaseIterable, Identifiable, Codable {
    case brightnessUp, brightnessDown, contrastUp, contrastDown, volumeUp, volumeDown, volumeMute

    var id: String { rawValue }
    var carbonID: UInt32 { UInt32(Self.allCases.firstIndex(of: self)! + 1) }
    var repeats: Bool { self != .volumeMute }

    var title: String {
        switch self {
        case .brightnessUp: return "Brightness Up"
        case .brightnessDown: return "Brightness Down"
        case .contrastUp: return "Contrast Up"
        case .contrastDown: return "Contrast Down"
        case .volumeUp: return "Volume Up"
        case .volumeDown: return "Volume Down"
        case .volumeMute: return "Mute / Unmute"
        }
    }

    var defaultShortcut: Shortcut {
        let hyper: NSEvent.ModifierFlags = [.control, .option, .command]
        switch self {
        case .brightnessUp: return Shortcut(keyCode: UInt32(kVK_UpArrow), flags: hyper)
        case .brightnessDown: return Shortcut(keyCode: UInt32(kVK_DownArrow), flags: hyper)
        case .contrastUp: return Shortcut(keyCode: UInt32(kVK_RightArrow), flags: hyper)
        case .contrastDown: return Shortcut(keyCode: UInt32(kVK_LeftArrow), flags: hyper)
        case .volumeUp: return Shortcut(keyCode: UInt32(kVK_ANSI_RightBracket), flags: hyper)
        case .volumeDown: return Shortcut(keyCode: UInt32(kVK_ANSI_LeftBracket), flags: hyper)
        case .volumeMute: return Shortcut(keyCode: UInt32(kVK_ANSI_Backslash), flags: hyper)
        }
    }
}

struct Shortcut: Codable, Equatable, Hashable {
    var keyCode: UInt32
    var modifiers: UInt  // NSEvent.ModifierFlags raw value (device-independent bits only)

    static let relevantFlags: NSEvent.ModifierFlags = [.control, .option, .shift, .command]

    init(keyCode: UInt32, flags: NSEvent.ModifierFlags) {
        self.keyCode = keyCode
        self.modifiers = flags.intersection(Self.relevantFlags).rawValue
    }

    var flags: NSEvent.ModifierFlags { NSEvent.ModifierFlags(rawValue: modifiers) }

    var carbonModifiers: UInt32 {
        var m = 0
        if flags.contains(.command) { m |= cmdKey }
        if flags.contains(.option) { m |= optionKey }
        if flags.contains(.control) { m |= controlKey }
        if flags.contains(.shift) { m |= shiftKey }
        return UInt32(m)
    }

    var display: String {
        var s = ""
        if flags.contains(.control) { s += "⌃" }
        if flags.contains(.option) { s += "⌥" }
        if flags.contains(.shift) { s += "⇧" }
        if flags.contains(.command) { s += "⌘" }
        return s + Self.keyName(keyCode)
    }

    static func isFunctionKey(_ code: UInt16) -> Bool { functionKeys[UInt32(code)] != nil }

    private static let functionKeys: [UInt32: String] = [
        UInt32(kVK_F1): "F1", UInt32(kVK_F2): "F2", UInt32(kVK_F3): "F3", UInt32(kVK_F4): "F4",
        UInt32(kVK_F5): "F5", UInt32(kVK_F6): "F6", UInt32(kVK_F7): "F7", UInt32(kVK_F8): "F8",
        UInt32(kVK_F9): "F9", UInt32(kVK_F10): "F10", UInt32(kVK_F11): "F11", UInt32(kVK_F12): "F12",
        UInt32(kVK_F13): "F13", UInt32(kVK_F14): "F14", UInt32(kVK_F15): "F15", UInt32(kVK_F16): "F16",
        UInt32(kVK_F17): "F17", UInt32(kVK_F18): "F18", UInt32(kVK_F19): "F19", UInt32(kVK_F20): "F20",
    ]

    private static let specialKeys: [UInt32: String] = [
        UInt32(kVK_LeftArrow): "←", UInt32(kVK_RightArrow): "→", UInt32(kVK_UpArrow): "↑", UInt32(kVK_DownArrow): "↓",
        UInt32(kVK_Space): "Space", UInt32(kVK_Return): "↩", UInt32(kVK_Tab): "⇥", UInt32(kVK_Delete): "⌫",
        UInt32(kVK_ForwardDelete): "⌦", UInt32(kVK_Escape): "⎋", UInt32(kVK_Home): "↖", UInt32(kVK_End): "↘",
        UInt32(kVK_PageUp): "⇞", UInt32(kVK_PageDown): "⇟",
    ]

    static func keyName(_ code: UInt32) -> String {
        if let name = functionKeys[code] ?? specialKeys[code] { return name }
        guard let source = TISCopyCurrentKeyboardLayoutInputSource()?.takeRetainedValue(),
              let ptr = TISGetInputSourceProperty(source, kTISPropertyUnicodeKeyLayoutData) else {
            return "Key \(code)"
        }
        let data = Unmanaged<CFData>.fromOpaque(ptr).takeUnretainedValue() as Data
        var deadKeys: UInt32 = 0
        var chars = [UniChar](repeating: 0, count: 4)
        var length = 0
        let status = data.withUnsafeBytes { raw -> OSStatus in
            let layout = raw.baseAddress!.assumingMemoryBound(to: UCKeyboardLayout.self)
            return UCKeyTranslate(layout, UInt16(code), UInt16(kUCKeyActionDisplay), 0, UInt32(LMGetKbdType()),
                                  OptionBits(kUCKeyTranslateNoDeadKeysBit), &deadKeys, chars.count, &length, &chars)
        }
        guard status == noErr, length > 0 else { return "Key \(code)" }
        return String(utf16CodeUnits: chars, count: length).uppercased()
    }
}

/// Persists the user's shortcut assignments.
@MainActor
final class ShortcutStore: ObservableObject {
    static let shared = ShortcutStore()
    private static let key = "shortcuts.v1"

    @Published private(set) var shortcuts: [HotkeyAction: Shortcut] = [:]
    /// Actions whose shortcut couldn't be registered (usually taken by another app).
    @Published var failed: Set<HotkeyAction> = []

    private init() {
        if let data = UserDefaults.standard.data(forKey: Self.key),
           let stored = try? JSONDecoder().decode([String: Shortcut].self, from: data) {
            for (k, v) in stored { if let a = HotkeyAction(rawValue: k) { shortcuts[a] = v } }
        } else {
            restoreDefaults(save: false)
        }
    }

    func set(_ action: HotkeyAction, _ shortcut: Shortcut?) {
        if let shortcut {
            // A combo can only drive one action.
            for (other, existing) in shortcuts where other != action && existing == shortcut {
                shortcuts[other] = nil
            }
        }
        shortcuts[action] = shortcut
        save()
    }

    func restoreDefaults(save shouldSave: Bool = true) {
        shortcuts = Dictionary(uniqueKeysWithValues: HotkeyAction.allCases.map { ($0, $0.defaultShortcut) })
        if shouldSave { save() }
    }

    private func save() {
        let raw = Dictionary(uniqueKeysWithValues: shortcuts.map { ($0.key.rawValue, $0.value) })
        if let data = try? JSONEncoder().encode(raw) { UserDefaults.standard.set(data, forKey: Self.key) }
        HotkeyManager.shared.reload()
    }
}
