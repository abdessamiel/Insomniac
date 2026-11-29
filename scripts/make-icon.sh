#!/bin/zsh
# Regenerates Resources/AppIcon.icns (and AppIcon.png) from scripts/make-icon.swift.
set -euo pipefail
cd "${0:A:h}/.."
source scripts/swift-env.sh

WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
swift_env "$WORK/swift"
swiftc -swift-version 5 "${SWIFT_EXTRA[@]}" scripts/make-icon.swift -o "$WORK/make-icon"

mkdir -p Resources
"$WORK/make-icon" Resources/AppIcon.png

SET="$WORK/AppIcon.iconset"
mkdir -p "$SET"
for size in 16 32 128 256 512; do
  sips -z $size $size Resources/AppIcon.png --out "$SET/icon_${size}x${size}.png" >/dev/null
  sips -z $((size * 2)) $((size * 2)) Resources/AppIcon.png --out "$SET/icon_${size}x${size}@2x.png" >/dev/null
done
iconutil -c icns "$SET" -o Resources/AppIcon.icns
echo "Wrote Resources/AppIcon.icns"
