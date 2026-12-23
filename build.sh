#!/bin/bash
# Builds "Knob.app" into ./build. Pass --install to copy it to ~/Applications and launch it.
set -euo pipefail
cd "$(dirname "$0")"

swift build -c release

APP="build/Knob.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp .build/release/Knob "$APP/Contents/MacOS/Knob"
cp Resources/Info.plist "$APP/Contents/Info.plist"
codesign --force --sign - "$APP"
echo "Built $APP"

if [[ "${1:-}" == "--install" ]]; then
    mkdir -p "$HOME/Applications"
    pkill -x Knob 2>/dev/null || true
    rm -rf "$HOME/Applications/Knob.app"
    cp -R "$APP" "$HOME/Applications/"
    open "$HOME/Applications/Knob.app"
    echo "Installed to ~/Applications and launched"
fi
