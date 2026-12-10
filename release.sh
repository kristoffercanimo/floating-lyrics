#!/bin/zsh
# Builds the app and zips it for a GitHub Release: dist/Floating-Lyrics-<version>.zip
set -e
cd "${0:A:h}"
./build.sh
VERSION=$(/usr/libexec/PlistBuddy -c "Print CFBundleShortVersionString" Info.plist)
mkdir -p dist
ZIP="dist/Floating-Lyrics-$VERSION.zip"
rm -f "$ZIP"
ditto -c -k --sequesterRsrc --keepParent "Floating Lyrics.app" "$ZIP"
echo "Release zip: $PWD/$ZIP"
echo "Upload it to a new GitHub Release tagged v$VERSION."
