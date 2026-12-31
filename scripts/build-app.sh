#!/bin/bash
# Builds build/Cullio.app. Needs only the Xcode Command Line Tools.
# Set CODESIGN_IDENTITY to sign with a certificate instead of ad hoc.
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

codesign --force --sign "${CODESIGN_IDENTITY:--}" --entitlements Support/Cullio.entitlements "$app"
codesign --verify --strict "$app"
echo "Built $PWD/$app"
