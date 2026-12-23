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

Hold a shortcut to auto-repeat.

## Multiple monitors

Every external monitor with DDC/CI gets its own sliders in the menu. Shortcuts adjust the monitor
under the mouse pointer (or all external monitors if the pointer is on the built-in display); you can
switch to "All external monitors" in Settings.

Monitors are matched to macOS screens by the vendor/model/serial in their EDID. To see the matching:

    ~/Applications/Knob.app/Contents/MacOS/Knob --list-displays

Identical monitors that don't report a serial number can't be told apart and are matched in order.

## Requirements

- Apple Silicon Mac, macOS 14+
- DDC/CI enabled in the monitor's on-screen menu
- A direct USB-C/Thunderbolt/DisplayPort/HDMI connection (some docks don't pass DDC; DisplayLink never does)

## How it works

- `Sources/CIOAV` declares Apple's private `IOAVService` I2C functions (the same API MonitorControl uses).
- `DDC.swift` finds external `DCPAVServiceProxy` services and sends MCCS VCP get/set packets
  (0x10 brightness, 0x12 contrast, 0x62 volume). Slider writes are coalesced so the monitor isn't flooded.
- `HotkeyManager.swift` uses Carbon `RegisterEventHotKey`, so no Accessibility permission is needed.
