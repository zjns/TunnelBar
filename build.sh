#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
app=build/TunnelBar.app
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources" build/TunnelBar.iconset
cp Info.plist "$app/Contents/"
swift Tools/Icon.swift build/TunnelBar.iconset
iconutil -c icns build/TunnelBar.iconset -o "$app/Contents/Resources/TunnelBar.icns"
swiftc -swift-version 5 -target arm64-apple-macosx14.0 -O Sources/*.swift -o "$app/Contents/MacOS/TunnelBar"
codesign --force --sign - "$app"
codesign --verify --strict "$app"
ditto -c -k --keepParent "$app" build/TunnelBar.zip
