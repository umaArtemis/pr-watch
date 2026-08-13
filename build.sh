#!/bin/zsh
# Builds "PR Watch.app" into ./dist
# With --install, replaces the copy in ~/Applications and relaunches the app.
set -e
cd "$(dirname "$0")"

swift build -c release

APP="dist/PR Watch.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"

cp .build/release/PRWatch "$APP/Contents/MacOS/PRWatch"
cp Resources/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"

cat > "$APP/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleExecutable</key>
    <string>PRWatch</string>
    <key>CFBundleIdentifier</key>
    <string>com.artemis.prwatch</string>
    <key>CFBundleName</key>
    <string>PR Watch</string>
    <key>CFBundleDisplayName</key>
    <string>PR Watch</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleIconFile</key>
    <string>AppIcon</string>
    <key>CFBundleShortVersionString</key>
    <string>1.4</string>
    <key>CFBundleVersion</key>
    <string>5</string>
    <key>LSMinimumSystemVersion</key>
    <string>14.0</string>
    <key>LSUIElement</key>
    <true/>
    <key>NSHumanReadableCopyright</key>
    <string>MIT.</string>
</dict>
</plist>
PLIST

codesign --force --sign - "$APP"

echo "OK: $APP"

if [[ "$1" == "--install" ]]; then
    DEST="$HOME/Applications/PR Watch.app"
    pkill -f "PR Watch.app/Contents/MacOS/PRWatch" 2>/dev/null || true
    rm -rf "$DEST"
    mkdir -p "$HOME/Applications"
    cp -R "$APP" "$DEST"
    open "$DEST"
    echo "OK: $DEST"
fi
