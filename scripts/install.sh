#!/usr/bin/env bash
set -e

DIR="$( cd "$( dirname "${BASH_SOURCE[0]}" )/.." && pwd )"
cd "$DIR"

echo "=== Installing CloseAll to Applications ==="

# Build first if not already built
if [ ! -d "CloseAll.app" ]; then
    ./scripts/build.sh
fi

TARGET_DIR="/Applications"
if [ ! -w "$TARGET_DIR" ]; then
    TARGET_DIR="$HOME/Applications"
    mkdir -p "$TARGET_DIR"
fi

rm -rf "$TARGET_DIR/CloseAll.app"
cp -R "CloseAll.app" "$TARGET_DIR/CloseAll.app"

echo "Installed successfully to: $TARGET_DIR/CloseAll.app"

# Optional symlink for CLI usage
CLI_DIR="/usr/local/bin"
if [ -w "$CLI_DIR" ]; then
    ln -sf "$TARGET_DIR/CloseAll.app/Contents/MacOS/CloseAll" "$CLI_DIR/closeall"
    echo "Created CLI shortcut: $CLI_DIR/closeall"
elif [ -d "$HOME/.local/bin" ]; then
    ln -sf "$TARGET_DIR/CloseAll.app/Contents/MacOS/CloseAll" "$HOME/.local/bin/closeall"
    echo "Created CLI shortcut: $HOME/.local/bin/closeall"
fi

echo ""
echo "You can now:"
echo "1. Drag $TARGET_DIR/CloseAll.app to your macOS Dock for 1-Click Quit All from the Dock!"
echo "2. Open $TARGET_DIR/CloseAll.app to run it in your top Menu Bar."
echo "3. Run 'closeall --quit-now' or 'closeall --undo' from your terminal."
