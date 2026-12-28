#!/bin/bash
# Builds the app and packs it for a release: a zip and its checksum in release/.
set -euo pipefail
cd "$(dirname "$0")"
./build.sh
VERSION=$(/usr/libexec/PlistBuddy -c 'Print CFBundleShortVersionString' Info.plist)
APP=build/SqueezeJam.app
ZIP="SqueezeJam-$VERSION-beta.zip"
# A release must not contain this Mac's user name or home folder.
if grep -rqaF "$HOME" "$APP"; then echo "error: the app contains the path of your home folder" >&2; exit 1; fi
mkdir -p release
rm -f "release/$ZIP"
ditto -c -k --norsrc --keepParent "$APP" "release/$ZIP"
(cd release && shasum -a 256 "$ZIP" > "$ZIP.sha256")
echo "Packed release/$ZIP"
