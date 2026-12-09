#!/usr/bin/env bash
set -euo pipefail

DIR="$( cd "$( dirname "${BASH_SOURCE[0]}" )/.." && pwd )"
cd "$DIR"

APP_NAME="Mac Assistant"
EXECUTABLE="MacAssistant"
ARCH="${ARCH:-arm64}"

echo "=== Building $APP_NAME for macOS ($ARCH) ==="

APP_DIR="$DIR/build/$APP_NAME.app"
MACOS_DIR="$APP_DIR/Contents/MacOS"
RESOURCES_DIR="$APP_DIR/Contents/Resources"

rm -rf "$APP_DIR"
mkdir -p "$MACOS_DIR" "$RESOURCES_DIR"

echo "1. Generating icon if needed..."
if [ ! -f "Resources/AppIcon.icns" ]; then
    mkdir -p Resources/AppIcon.iconset
    for size in 16 32 128 256 512; do
        sips -z $size $size Resources/AppIcon.png --out "Resources/AppIcon.iconset/icon_${size}x${size}.png"
        sips -z $((size*2)) $((size*2)) Resources/AppIcon.png --out "Resources/AppIcon.iconset/icon_${size}x${size}@2x.png"
    done
    iconutil -c icns Resources/AppIcon.iconset -o Resources/AppIcon.icns
fi

cp "Resources/AppIcon.icns" "$RESOURCES_DIR/AppIcon.icns"
cp "Resources/Info.plist" "$APP_DIR/Contents/Info.plist"

echo "2. Compiling Swift package (release)..."
swift build -c release --arch "$ARCH"
BIN_DIR="$(swift build -c release --arch "$ARCH" --show-bin-path)"
cp "$BIN_DIR/$EXECUTABLE" "$MACOS_DIR/$EXECUTABLE"

echo "3. Code signing bundle (ad-hoc)..."
codesign --force --deep --sign - "$APP_DIR"

rm -rf "$DIR/$APP_NAME.app"
cp -R "$APP_DIR" "$DIR/$APP_NAME.app"

echo "=== Build Complete! ==="
echo "Application created at: $DIR/$APP_NAME.app"
