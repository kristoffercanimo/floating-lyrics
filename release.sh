#!/bin/zsh
# Builds the Mac and Windows apps and zips them together for a GitHub Release:
#   dist/Floating-Lyrics-<version>.zip  →  Floating Lyrics <version>/Mac/…  and  …/Windows/…
# Needs Apple's Command Line Tools and the .NET 8 SDK (dotnet, or ~/.dotnet/dotnet).
set -e
cd "${0:A:h}"
VERSION=$(/usr/libexec/PlistBuddy -c "Print CFBundleShortVersionString" mac/Info.plist)
DOTNET=$(command -v dotnet || echo "$HOME/.dotnet/dotnet")
export DOTNET_CLI_TELEMETRY_OPTOUT=1 DOTNET_NOLOGO=1

# Both apps must carry the same version.
grep -q "<Version>$VERSION</Version>" windows/FloatingLyrics.csproj ||
  { echo "windows/FloatingLyrics.csproj <Version> isn't $VERSION"; exit 1; }

./mac/build.sh
rm -rf dist/win
"$DOTNET" publish windows -c Release -o dist/win

STAGE="dist/stage/Floating Lyrics $VERSION"
rm -rf dist/stage
mkdir -p "$STAGE/Mac" "$STAGE/Windows"
ditto "mac/Floating Lyrics.app" "$STAGE/Mac/Floating Lyrics.app"
cp docs/Mac-README.txt "$STAGE/Mac/Read Me.txt"
cp dist/win/FloatingLyrics.exe "$STAGE/Windows/"
cp docs/Windows-README.txt "$STAGE/Windows/Read Me.txt"

ZIP="dist/Floating-Lyrics-$VERSION.zip"
rm -f "$ZIP"
ditto -c -k --norsrc --keepParent "$STAGE" "$ZIP"
rm -rf dist/stage
echo "Release zip: $PWD/$ZIP"
echo "Upload it to a new GitHub Release tagged v$VERSION."
