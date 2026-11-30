#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
APP_BUNDLE="$ROOT_DIR/dist/MARS.app"
DEST="/Applications/MARS.app"

if [ ! -d "$APP_BUNDLE" ]; then
    "$ROOT_DIR/scripts/build_app.sh"
fi

echo "Installing MARS.app to $DEST..."
rm -rf "$DEST"
cp -R "$APP_BUNDLE" "$DEST"

# Register with LaunchServices so Finder/Spotlight/document types (.asm, .s) pick it up immediately
/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister -f "$DEST" 2>/dev/null || true

echo "MARS installed to $DEST!"
echo "You can now open MARS from Spotlight, Applications, or by running: open -a MARS"
