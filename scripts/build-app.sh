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

if [ ! -f "$scratch/AppIcon.icns" ] || [ scripts/make-icon.swift -nt "$scratch/AppIcon.icns" ]; then
    swift scripts/make-icon.swift "$scratch/AppIcon.iconset"
    iconutil -c icns "$scratch/AppIcon.iconset" -o "$scratch/AppIcon.icns"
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
