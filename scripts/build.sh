#!/usr/bin/env bash
set -e

DIR="$( cd "$( dirname "${BASH_SOURCE[0]}" )/.." && pwd )"
cd "$DIR"

echo "=== Building CloseAll for macOS (Apple Silicon Native) ==="

APP_DIR="$DIR/build/CloseAll.app"
MACOS_DIR="$APP_DIR/Contents/MacOS"
RESOURCES_DIR="$APP_DIR/Contents/Resources"

mkdir -p "$MACOS_DIR"
mkdir -p "$RESOURCES_DIR"

echo "1. Generating icon if needed..."
if [ ! -f "Resources/AppIcon.icns" ]; then
    mkdir -p Resources/AppIcon.iconset
    sips -z 16 16     Resources/AppIcon.png --out Resources/AppIcon.iconset/icon_16x16.png
    sips -z 32 32     Resources/AppIcon.png --out Resources/AppIcon.iconset/icon_16x16@2x.png
    sips -z 32 32     Resources/AppIcon.png --out Resources/AppIcon.iconset/icon_32x32.png
    sips -z 64 64     Resources/AppIcon.png --out Resources/AppIcon.iconset/icon_32x32@2x.png
    sips -z 128 128   Resources/AppIcon.png --out Resources/AppIcon.iconset/icon_128x128.png
    sips -z 256 256   Resources/AppIcon.png --out Resources/AppIcon.iconset/icon_128x128@2x.png
    sips -z 256 256   Resources/AppIcon.png --out Resources/AppIcon.iconset/icon_256x256.png
    sips -z 512 512   Resources/AppIcon.png --out Resources/AppIcon.iconset/icon_256x256@2x.png
    sips -z 512 512   Resources/AppIcon.png --out Resources/AppIcon.iconset/icon_512x512.png
    sips -z 1024 1024 Resources/AppIcon.png --out Resources/AppIcon.iconset/icon_512x512@2x.png
    iconutil -c icns Resources/AppIcon.iconset -o Resources/AppIcon.icns
fi

cp "Resources/AppIcon.icns" "$RESOURCES_DIR/AppIcon.icns"
cp "Resources/Info.plist" "$APP_DIR/Contents/Info.plist"

echo "2. Compiling Swift sources..."
SDK_PATH=$(xcrun --show-sdk-path)

swiftc -O \
    -sdk "$SDK_PATH" \
    -target arm64-apple-macos13.0 \
    Sources/SettingsManager.swift \
    Sources/Views/QuickHUDView.swift \
    Sources/AppManager.swift \
    Sources/Views/MenuBarView.swift \
    Sources/Views/SettingsView.swift \
    Sources/Main.swift \
    -o "$MACOS_DIR/CloseAll"

echo "3. Code signing bundle (ad-hoc)..."
codesign --force --deep --sign - "$APP_DIR"

rm -rf "$DIR/CloseAll.app"
cp -R "$APP_DIR" "$DIR/CloseAll.app"

echo "=== Build Complete! ==="
echo "Application created at: $DIR/CloseAll.app"
