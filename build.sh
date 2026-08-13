#!/bin/zsh
# Compila e monta o bundle "Meus PRs.app" em ./dist
# Com --install, substitui a cópia em ~/Applications e reabre o app.
set -e
cd "$(dirname "$0")"

swift build -c release

APP="dist/Meus PRs.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"

cp .build/release/Vigia "$APP/Contents/MacOS/Vigia"
cp Resources/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"

cat > "$APP/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleExecutable</key>
    <string>Vigia</string>
    <key>CFBundleIdentifier</key>
    <string>com.artemis.vigia</string>
    <key>CFBundleName</key>
    <string>Meus PRs</string>
    <key>CFBundleDisplayName</key>
    <string>Meus PRs</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleIconFile</key>
    <string>AppIcon</string>
    <key>CFBundleShortVersionString</key>
    <string>1.1</string>
    <key>CFBundleVersion</key>
    <string>2</string>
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
    DEST="$HOME/Applications/Meus PRs.app"
    pkill -f "Meus PRs.app/Contents/MacOS/Vigia" 2>/dev/null || true
    rm -rf "$DEST"
    mkdir -p "$HOME/Applications"
    cp -R "$APP" "$DEST"
    open "$DEST"
    echo "OK: $DEST"
fi
