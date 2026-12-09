#!/usr/bin/env bash
set -euo pipefail

DIR="$( cd "$( dirname "${BASH_SOURCE[0]}" )/.." && pwd )"
cd "$DIR"

APP_NAME="Noteskart MacCare"
EXECUTABLE="MacCare"

echo "=== Installing $APP_NAME to Applications ==="

if [ ! -d "$APP_NAME.app" ]; then
    ./scripts/build.sh
fi

TARGET_DIR="/Applications"
if [ ! -w "$TARGET_DIR" ]; then
    TARGET_DIR="$HOME/Applications"
    mkdir -p "$TARGET_DIR"
fi

rm -rf "$TARGET_DIR/$APP_NAME.app"
cp -R "$APP_NAME.app" "$TARGET_DIR/$APP_NAME.app"
echo "Installed successfully to: $TARGET_DIR/$APP_NAME.app"

for OLD in "CloseAll.app" "Mac Assistant.app"; do
    if [ -d "$TARGET_DIR/$OLD" ]; then
        echo "Note: the old $OLD is still in $TARGET_DIR. Your settings were imported; you can delete it."
    fi
done

# CLI shortcuts: maccare (new) and closeall (kept as an alias)
BIN="$TARGET_DIR/$APP_NAME.app/Contents/MacOS/$EXECUTABLE"
for CLI_DIR in /usr/local/bin "$HOME/.local/bin"; do
    if [ -d "$CLI_DIR" ] && [ -w "$CLI_DIR" ]; then
        ln -sf "$BIN" "$CLI_DIR/maccare"
        # Older command names keep working.
        ln -sf "$BIN" "$CLI_DIR/macassistant"
        ln -sf "$BIN" "$CLI_DIR/closeall"
        echo "Created CLI shortcuts: $CLI_DIR/maccare (plus macassistant and closeall aliases)"
        break
    fi
done

echo ""
echo "You can now:"
echo "1. Open $TARGET_DIR/$APP_NAME.app — it lives in your menu bar and opens its main window from the Dock."
echo "2. Run 'maccare --quit-now' or 'maccare --undo' from your terminal."
