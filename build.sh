#!/bin/zsh
# Builds Floating Lyrics.app next to this script and ad-hoc signs it.
set -e
cd "${0:A:h}"
swift build -c release
APP="Floating Lyrics.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp .build/release/FloatingLyrics "$APP/Contents/MacOS/"
cp Info.plist "$APP/Contents/"
cp Resources/AppIcon.icns "$APP/Contents/Resources/"
codesign --force --sign - "$APP"
echo "Built $PWD/$APP"
