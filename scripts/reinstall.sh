#!/bin/sh
# Rebuilds and reinstalls Air Nudges on a USB-attached, unlocked iPhone.
# Run weekly: free Apple ID signing expires after 7 days. Nudges and the device
# key survive, because it's the same app.
# Team: AIR_DEVELOPMENT_TEAM, or saved once in .private/team (gitignored).
set -eu
cd "$(dirname "$0")/.."
team="${AIR_DEVELOPMENT_TEAM:-$(cat .private/team 2>/dev/null || true)}"
: "${team:?Set AIR_DEVELOPMENT_TEAM to your Xcode team identifier (saved after the first run)}"
mkdir -p .private && printf '%s\n' "$team" > .private/team
bundle="${AIR_BUNDLE_ID:-com.pebble.air.$team}"
cmake_bin="${CMAKE_BIN:-$(command -v cmake || echo /opt/homebrew/bin/cmake)}"

device="${AIR_DEVICE:-$(xcrun devicectl list devices 2>/dev/null | awk '/physical/ && /available/ { for (i = 1; i <= NF; i++) if ($i ~ /^[0-9A-F]{8}-[0-9A-F]{16}$/) { print $i; exit } }')}"
[ -n "$device" ] || { echo "No iPhone found. Plug it in, unlock it, and trust this Mac." >&2; exit 1; }

if [ ! -d .private/ios-project/Pebble.xcodeproj ]; then
    "$cmake_bin" -S App -B .private/ios-project -G Xcode \
        -DCMAKE_SYSTEM_NAME=iOS -DCMAKE_OSX_DEPLOYMENT_TARGET=18.0 \
        -DCMAKE_OSX_ARCHITECTURES=arm64 -DCMAKE_TRY_COMPILE_TARGET_TYPE=STATIC_LIBRARY \
        "-DAIR_DEVELOPMENT_TEAM=$team" "-DAIR_BUNDLE_ID=$bundle"
fi

echo "Building…"
xcodebuild -project .private/ios-project/Pebble.xcodeproj -scheme Pebble -configuration Debug \
    -destination "id=$device" -allowProvisioningUpdates -derivedDataPath .private/dd -quiet build
echo "Installing…"
xcrun devicectl device install app --device "$device" .private/ios-project/Debug-iphoneos/Pebble.app >/dev/null
xcrun devicectl device process launch --device "$device" "$bundle" >/dev/null 2>&1 \
    && echo "Installed and opened. Good for 7 days." \
    || echo "Installed. Unlock the phone and open Air Nudges."
