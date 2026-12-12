#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
support="$HOME/Library/Application Support"
app=
case "${1:-}" in
    hhkb)
        label=local.hhkb.battery-keyboard
        source=hhkb/publish.m
        folder="$support/HHKB Battery"
        executable="$folder/publish"
        ;;
    atk)
        label=local.atk.mouse-battery
        source=atk/receiver.m
        folder="$support/ATK Mouse Battery"
        app="$HOME/Applications/ATK Mouse Battery.app"
        executable="$app/Contents/MacOS/receiver"
        ;;
    *)
        echo "Usage: $0 hhkb|atk" >&2
        exit 2
        ;;
esac
agent="$HOME/Library/LaunchAgents/$label.plist"
if [[ -e "$agent" || -e "$executable" || ( -n "$app" && -e "$app" ) ]]; then
    echo "An installation already exists. Follow the README uninstall instructions before reinstalling." >&2
    exit 1
fi

stage="$(mktemp -d)"
trap 'rm -rf -- "$stage"' EXIT
xcrun clang -fobjc-arc -Wall -framework Foundation -framework IOKit "$source" -o "$stage/binary"

plist="$stage/agent.plist"
plutil -create xml1 "$plist"
plutil -insert Label -string "$label" "$plist"
plutil -insert ProgramArguments -json '[]' "$plist"
plutil -insert ProgramArguments.0 -string "$executable" "$plist"
plutil -insert RunAtLoad -bool YES "$plist"
plutil -insert KeepAlive -bool YES "$plist"
plutil -insert ThrottleInterval -integer 20 "$plist"

mkdir -p "$folder" "$HOME/Library/LaunchAgents"
if [[ -n "$app" ]]; then
    staged_app="$stage/ATK Mouse Battery.app"
    mkdir -p "$staged_app/Contents/MacOS" "$HOME/Applications"
    install -m 755 "$stage/binary" "$staged_app/Contents/MacOS/receiver"
    info="$staged_app/Contents/Info.plist"
    plutil -create xml1 "$info"
    plutil -insert CFBundleIdentifier -string "$label" "$info"
    plutil -insert CFBundleExecutable -string receiver "$info"
    plutil -insert CFBundleName -string 'ATK Mouse Battery' "$info"
    plutil -insert CFBundlePackageType -string APPL "$info"
    plutil -insert CFBundleVersion -string 1 "$info"
    plutil -insert LSUIElement -bool YES "$info"
    codesign --sign - "$staged_app"
    codesign --verify --strict "$staged_app"
    ditto "$staged_app" "$app"
    plutil -insert ProgramArguments.1 -string --publish "$plist"
    plutil -insert StandardErrorPath -string "$folder/receiver.log" "$plist"
else
    install -m 755 "$stage/binary" "$executable"
fi
plutil -lint "$plist"
install -m 644 "$plist" "$agent"
launchctl bootstrap "gui/$(id -u)" "$agent"
