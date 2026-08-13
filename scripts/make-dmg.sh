#!/bin/zsh
# Builds dist/PRWatch-<version>.dmg from the bundle in dist/
set -e
cd "$(dirname "$0")/.."

./build.sh

APP="dist/PR Watch.app"
VERSION=$(defaults read "$PWD/$APP/Contents/Info.plist" CFBundleShortVersionString)
DMG="dist/PRWatch-$VERSION.dmg"
STAGE=$(mktemp -d)

cp -R "$APP" "$STAGE/"
ln -s /Applications "$STAGE/Applications"
cp INSTALL.txt "$STAGE/Read me first.txt"

rm -f "$DMG"
hdiutil create \
    -volname "PR Watch $VERSION" \
    -srcfolder "$STAGE" \
    -ov -format UDZO \
    -quiet \
    "$DMG"

rm -rf "$STAGE"

echo "OK: $DMG ($(du -h "$DMG" | cut -f1))"
