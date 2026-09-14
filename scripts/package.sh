#!/usr/bin/env bash
set -e

DIR="$( cd "$( dirname "${BASH_SOURCE[0]}" )/.." && pwd )"
cd "$DIR"

echo "=== Packaging CloseAll for Distribution ==="

# 1. Build app
./scripts/build.sh

VERSION="1.0.0"
DIST_DIR="$DIR/dist"
mkdir -p "$DIST_DIR"

echo "1. Creating .dmg (Disk Image)..."
DMG_TEMP="$DIST_DIR/dmg_temp"
rm -rf "$DMG_TEMP" "$DIST_DIR/CloseAll.dmg"
mkdir -p "$DMG_TEMP"
cp -R "CloseAll.app" "$DMG_TEMP/"
ln -sf /Applications "$DMG_TEMP/Applications"
hdiutil create -volname "CloseAll" -srcfolder "$DMG_TEMP" -ov -format UDZO "$DIST_DIR/CloseAll.dmg"
rm -rf "$DMG_TEMP"

echo "2. Creating .pkg (Installer Package)..."
rm -f "$DIST_DIR/CloseAll.pkg"
pkgbuild --component "CloseAll.app" --install-location /Applications "$DIST_DIR/CloseAll.pkg"

echo "3. Creating .zip (Direct Download Archive)..."
rm -f "$DIST_DIR/CloseAll-v${VERSION}.zip"
zip -r -y -q "$DIST_DIR/CloseAll-v${VERSION}.zip" "CloseAll.app"

echo "4. Generating SHA256 Checksums..."
cd "$DIST_DIR"
shasum -a 256 CloseAll.dmg CloseAll.pkg "CloseAll-v${VERSION}.zip" > checksums.txt
cat checksums.txt

echo ""
echo "=== Distribution Assets Created Successfully ==="
echo "Artifacts located in: $DIST_DIR"
ls -lh "$DIST_DIR"
