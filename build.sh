#!/bin/zsh
# Builds a universal Insomniac.app.
#   --install  copy it to /Applications and launch it
#   --dmg      also package dist/Insomniac.dmg for sharing
set -euo pipefail
cd "${0:A:h}"

APP=build/Insomniac.app
rm -rf build
mkdir -p "$APP/Contents/MacOS"
cp Info.plist "$APP/Contents/Info.plist"

source scripts/swift-env.sh
swift_env "$PWD/build/swift"
[[ -f Resources/AppIcon.icns ]] || ./scripts/make-icon.sh
mkdir -p "$APP/Contents/Resources"
cp Resources/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"

# Universal binary so it runs on both Apple Silicon and Intel Macs.
for ARCH in arm64 x86_64; do
  swiftc -O -swift-version 5 -target "$ARCH-apple-macos14.0" "${SWIFT_EXTRA[@]}" \
    Sources/*.swift \
    -framework IOKit -framework ServiceManagement \
    -o "build/Insomniac-$ARCH"
done
lipo -create build/Insomniac-arm64 build/Insomniac-x86_64 -output "$APP/Contents/MacOS/Insomniac"

codesign --force --sign - "$APP"
echo "Built $PWD/$APP"

if [[ " $* " == *" --dmg "* ]]; then
  STAGE=build/dmg
  mkdir -p "$STAGE" dist
  cp -R "$APP" "$STAGE/"
  ln -s /Applications "$STAGE/Applications"
  cp "How to open.txt" "$STAGE/"
  rm -f dist/Insomniac.dmg
  hdiutil create -volname Insomniac -srcfolder "$STAGE" -ov -format UDZO dist/Insomniac.dmg >/dev/null
  echo "Packaged $PWD/dist/Insomniac.dmg"
fi

if [[ " $* " == *" --install "* ]]; then
  pkill -x Insomniac 2>/dev/null && sleep 1 || true
  rm -rf /Applications/Insomniac.app
  cp -R "$APP" /Applications/
  open /Applications/Insomniac.app
  echo "Installed to /Applications and launched. Look for the moon in your menu bar."
fi
