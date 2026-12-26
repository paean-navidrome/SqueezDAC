#!/bin/bash
# Builds "SqueezDAC.app" with btpipe inside. Set SIGN_ID to a code-signing identity to
# keep macOS permissions between rebuilds; the default signature makes macOS ask again.
set -euo pipefail
cd "$(dirname "$0")"
BTPIPE=btpipe/source/target/release/btpipe
if [ ! -x "$BTPIPE" ] || [ btpipe/volume.patch -nt "$BTPIPE" ] || [ btpipe/build.sh -nt "$BTPIPE" ]; then btpipe/build.sh; fi
swift build -c release --product LDACSwitch
APP="build/SqueezDAC.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/"{MacOS,Helpers,Resources}
cp .build/release/LDACSwitch "$APP/Contents/MacOS/"
strip -S "$APP/Contents/MacOS/LDACSwitch"   # debug info names the folders it was built in
cp Info.plist "$APP/Contents/"
cp design/AppIcon.icns "$APP/Contents/Resources/"
cp "$BTPIPE" "$APP/Contents/Helpers/btpipe"
cp LICENSE CREDITS.md "$APP/Contents/Resources/"
cp btpipe/LICENSE "$APP/Contents/Resources/btpipe-LICENSE"
cp btpipe/volume.patch "$APP/Contents/Resources/btpipe-changes.patch"
cp -R btpipe/licenses "$APP/Contents/Resources/third-party-licenses"
chmod -R u+w "$APP"
codesign --force --sign "${SIGN_ID:--}" "$APP/Contents/Helpers/btpipe"
codesign --force --sign "${SIGN_ID:--}" "$APP"
codesign --verify --strict --deep "$APP"
echo "Built $PWD/$APP"
