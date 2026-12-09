#!/usr/bin/env bash
set -euo pipefail

DIR="$( cd "$( dirname "${BASH_SOURCE[0]}" )/.." && pwd )"
cd "$DIR"

APP_NAME="Mac Assistant"
ASSET="MacAssistant"
VERSION="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' Resources/Info.plist)"

echo "=== Packaging $APP_NAME $VERSION for Distribution ==="

./scripts/build.sh

DIST_DIR="$DIR/dist"
mkdir -p "$DIST_DIR"

echo "1. Creating .dmg (Disk Image)..."
DMG_TEMP="$DIST_DIR/dmg_temp"
rm -rf "$DMG_TEMP" "$DIST_DIR/$ASSET.dmg"
mkdir -p "$DMG_TEMP"
cp -R "$APP_NAME.app" "$DMG_TEMP/"
ln -sf /Applications "$DMG_TEMP/Applications"
hdiutil create -volname "$APP_NAME" -srcfolder "$DMG_TEMP" -ov -format UDZO "$DIST_DIR/$ASSET.dmg"
rm -rf "$DMG_TEMP"

echo "2. Creating .pkg (Installer Package)..."
rm -f "$DIST_DIR/$ASSET.pkg"
pkgbuild --component "$APP_NAME.app" --install-location /Applications "$DIST_DIR/$ASSET.pkg"

echo "3. Creating .zip (Direct Download Archive)..."
rm -f "$DIST_DIR/$ASSET-v${VERSION}.zip"
zip -r -y -q "$DIST_DIR/$ASSET-v${VERSION}.zip" "$APP_NAME.app"

echo "4. Generating SHA256 Checksums..."
cd "$DIST_DIR"
shasum -a 256 "$ASSET.dmg" "$ASSET.pkg" "$ASSET-v${VERSION}.zip" > checksums.txt
cat checksums.txt

echo ""
echo "=== Distribution Assets Created Successfully ==="
echo "Artifacts located in: $DIST_DIR"
ls -lh "$DIST_DIR"
