# Knob

Menu bar app that controls an external display's **brightness, contrast and volume** over DDC/CI
(Apple Silicon, macOS 14+), with global keyboard shortcuts and an on-screen indicator.

## Build & run

    ./build.sh            # builds build/Knob.app
    ./build.sh --install  # also copies it to ~/Applications and launches it

## Default shortcuts (change them in Settings…)

| Action            | Shortcut |
|-------------------|----------|
| Brightness up/down| ⌃⌥⌘ ↑ / ↓ |
| Contrast up/down  | ⌃⌥⌘ → / ← |
| Volume up/down    | ⌃⌥⌘ ] / [ |
| Mute / unmute     | ⌃⌥⌘ \\    |

Hold a shortcut to auto-repeat. Shortcuts apply to every connected external display.

## How it works

- `Sources/CIOAV` declares Apple's private `IOAVService` I2C functions (the same API MonitorControl uses).
- `DDC.swift` finds external `DCPAVServiceProxy` services and sends MCCS VCP get/set packets
  (0x10 brightness, 0x12 contrast, 0x62 volume). Slider writes are coalesced so the monitor isn't flooded.
- `HotkeyManager.swift` uses Carbon `RegisterEventHotKey`, so no Accessibility permission is needed.
