#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
configuration="${SCANDROP_BUILD:-debug}"
swift build -j 3 -c "$configuration" -Xswiftc -warnings-as-errors
bin="$(swift build -c "$configuration" --show-bin-path)"
app="$PWD/.build/ScanDrop.app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
icon="$app/Contents/Resources/ScanDrop.icns"
if [[ ! -f "$icon" || scripts/Icon.swift -nt "$icon" ]]; then
    mkdir -p .build/ScanDrop.iconset
    swift scripts/Icon.swift .build/ScanDrop.iconset
    iconutil -c icns .build/ScanDrop.iconset -o "$icon"
fi
cp scripts/Info.plist "$app/Contents/"
for language in de en fr zh-Hans; do
    ditto "Resources/$language.lproj" "$app/Contents/Resources/$language.lproj"
done
rm -f "$app/Contents/MacOS/scanagent"
install -m 755 "$bin/ScanDrop" "$app/Contents/MacOS/ScanDrop"
codesign --force --sign - "$app"
if [[ "${1:-}" != "--build-only" ]]; then
    open "$app"
fi
