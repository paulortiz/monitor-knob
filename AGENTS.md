# AGENTS.md

Guidance for AI coding agents working in this repository.

## Commits and pull requests

- **Do not add AI attribution.** No `Co-Authored-By: Claude ...` (or any other AI) trailers in commit
  messages, and no "Generated with ..." lines in pull request descriptions. Commits are authored by the
  repository owner only.

## Project

Knob is a macOS menu bar app (Swift, SwiftUI, Swift Package Manager) that controls external monitors'
brightness, contrast and volume over DDC/CI on Apple Silicon, with global keyboard shortcuts.

- `Sources/CIOAV/` declares Apple's private `IOAVService` I2C functions.
- `Sources/Knob/DDC.swift` finds external displays and sends MCCS VCP get/set packets.
- `Sources/Knob/HotkeyManager.swift` registers global shortcuts with Carbon `RegisterEventHotKey`.
- `Sources/Knob/AppState.swift` matches monitors to screens and routes shortcut actions.

## Build and test

    swift build -c release    # compile check
    ./build.sh                # builds build/Knob.app
    ./build.sh --install      # installs to ~/Applications and launches
    ~/Applications/Knob.app/Contents/MacOS/Knob --list-displays   # show detected monitors

- Requires an Apple Silicon Mac on macOS 14+. There is no test suite; verify on real hardware.
- Writing DDC values changes the user's real monitor. If you change a setting to test, read the value first
  and restore exactly that value afterwards.
