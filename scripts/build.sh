#!/usr/bin/env bash
set -euo pipefail

DIR="$( cd "$( dirname "${BASH_SOURCE[0]}" )/.." && pwd )"
cd "$DIR"

APP_NAME="Mac Assistant"
EXECUTABLE="MacAssistant"
# ARCH=universal (default) builds for Apple silicon and Intel; ARCH=arm64 or ARCH=x86_64 builds one.
ARCH="${ARCH:-universal}"
if [ "$ARCH" = "universal" ]; then
    ARCH_FLAGS=(--arch arm64 --arch x86_64)
else
    ARCH_FLAGS=(--arch "$ARCH")
fi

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
swift build -c release "${ARCH_FLAGS[@]}"
BIN_DIR="$(swift build -c release "${ARCH_FLAGS[@]}" --show-bin-path)"
cp "$BIN_DIR/$EXECUTABLE" "$MACOS_DIR/$EXECUTABLE"

echo "3. Code signing bundle (ad-hoc)..."
codesign --force --deep --sign - "$APP_DIR"

rm -rf "$DIR/$APP_NAME.app"
cp -R "$APP_DIR" "$DIR/$APP_NAME.app"

echo "=== Build Complete! ==="
echo "Application created at: $DIR/$APP_NAME.app"
