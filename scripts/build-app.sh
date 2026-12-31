#!/bin/bash
# Builds build/Cullio.app. Needs only the Xcode Command Line Tools.
# Signs with CODESIGN_IDENTITY, or the "Cullio Local Signing" certificate if there is one, or else ad hoc.
# macOS keeps Photos access across rebuilds only when they are signed with the same certificate.
set -euo pipefail
cd "$(dirname "$0")/.."

scratch=.build/app
swift build -c release --product Cullio --scratch-path "$scratch"
app=build/Cullio.app
rm -rf "$app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp "$(swift build -c release --scratch-path "$scratch" --show-bin-path)/Cullio" "$app/Contents/MacOS/"
cp Support/Info.plist "$app/Contents/"

if [ ! -f "$scratch/AppIcon.icns" ] || [ Support/AppIcon.png -nt "$scratch/AppIcon.icns" ] ||
    [ scripts/build-app.sh -nt "$scratch/AppIcon.icns" ]; then
    iconset=$scratch/AppIcon.iconset
    rm -rf "$iconset"
    mkdir -p "$iconset"
    # Nothing below 64 pixels: macOS doesn't recognize the shape there, and puts the icon in a gray frame.
    for name in 32x32@2x:64 128x128:128 128x128@2x:256 256x256:256 256x256@2x:512 512x512:512 512x512@2x:1024; do
        size=${name#*:}
        sips -z "$size" "$size" Support/AppIcon.png --out "$iconset/icon_${name%:*}.png" >/dev/null
    done
    iconutil -c icns "$iconset" -o "$scratch/AppIcon.icns"
fi
cp "$scratch/AppIcon.icns" "$app/Contents/Resources/"

identity=${CODESIGN_IDENTITY:-}
if [ -z "$identity" ]; then
    # Self-signed, so it is listed only without -v, which hides untrusted certificates.
    identity=$(security find-identity -p codesigning | awk '/"Cullio Local Signing"/ { print $2; exit }')
fi
codesign --force --sign "${identity:--}" --entitlements Support/Cullio.entitlements "$app"
codesign --verify --strict "$app"
echo "Built $PWD/$app"
