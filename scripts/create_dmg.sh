#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
DIST_DIR="$ROOT_DIR/dist"
APP_BUNDLE="$DIST_DIR/MARS.app"
DMG_STAGING="$DIST_DIR/dmg-staging"
RW_DMG="$DIST_DIR/MARS-temp.dmg"
FINAL_DMG="$DIST_DIR/MARS-macOS.dmg"
VOL_NAME="Install MARS"

if [ ! -d "$APP_BUNDLE" ]; then
    "$ROOT_DIR/scripts/build_app.sh"
fi

echo "Preparing DMG staging folder..."
MOUNT_DIR="$(mktemp -d /tmp/mars-dmg-mount.XXXXXX)"
cleanup_dmg_mount() {
    hdiutil detach "$MOUNT_DIR" -force -quiet 2>/dev/null || true
    rmdir "$MOUNT_DIR" 2>/dev/null || true
}
trap cleanup_dmg_mount EXIT
rm -rf "$DMG_STAGING" "$RW_DMG" "$FINAL_DMG"
mkdir -p "$DMG_STAGING/.background"

cp -R "$APP_BUNDLE" "$DMG_STAGING/MARS.app"
ln -s /Applications "$DMG_STAGING/Applications"

# Generate clean macOS Installer DMG background with CoreGraphics
swift - "$DMG_STAGING/.background/installer-bg.png" <<'SWIFT'
import Foundation
import CoreGraphics
import ImageIO
import UniformTypeIdentifiers

let outURL = URL(fileURLWithPath: CommandLine.arguments[1])
let w = 660, h = 420
let cs = CGColorSpace(name: CGColorSpace.displayP3) ?? CGColorSpaceCreateDeviceRGB()
let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: cs, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!

func rgba(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ a: CGFloat = 1.0) -> CGColor {
    CGColor(colorSpace: cs, components: [r, g, b, a])!
}

let bg = CGGradient(colorsSpace: cs, colors: [rgba(0.11, 0.05, 0.08), rgba(0.06, 0.03, 0.06)] as CFArray, locations: [0, 1])!
ctx.drawLinearGradient(bg, start: CGPoint(x: 0, y: CGFloat(h)), end: CGPoint(x: CGFloat(w), y: 0), options: [])

let glow = CGGradient(colorsSpace: cs, colors: [rgba(0.92, 0.34, 0.18, 0.22), rgba(0.92, 0.34, 0.18, 0.0)] as CFArray, locations: [0, 1])!
ctx.drawRadialGradient(glow, startCenter: CGPoint(x: 185, y: 225), startRadius: 10, endCenter: CGPoint(x: 185, y: 225), endRadius: 230, options: [])

// Draw sleek center arrow pointing from MARS.app (left) to Applications (right)
ctx.setStrokeColor(rgba(1, 0.92, 0.88, 0.72))
ctx.setLineWidth(5)
ctx.setLineCap(.round)
ctx.setLineJoin(.round)
ctx.move(to: CGPoint(x: 286, y: 210))
ctx.addLine(to: CGPoint(x: 374, y: 210))
ctx.move(to: CGPoint(x: 354, y: 228))
ctx.addLine(to: CGPoint(x: 376, y: 210))
ctx.addLine(to: CGPoint(x: 354, y: 192))
ctx.strokePath()

if let img = ctx.makeImage(), let dest = CGImageDestinationCreateWithURL(outURL as CFURL, UTType.png.identifier as CFString, 1, nil) {
    CGImageDestinationAddImage(dest, img, nil)
    CGImageDestinationFinalize(dest)
}
SWIFT

# Create read-write DMG
hdiutil create -volname "$VOL_NAME" -srcfolder "$DMG_STAGING" -ov -format UDRW "$RW_DMG"

# Mount at unique private mountpoint (never collides with user-mounted Install MARS!)
hdiutil attach -readwrite -noverify -noautoopen "$RW_DMG" -mountpoint "$MOUNT_DIR"

# Copy volume icon so mounted DMG shows the MARS icon in Finder
cp "$ROOT_DIR/MarsApp/Resources/AppIcon.icns" "$MOUNT_DIR/.VolumeIcon.icns"
SetFile -c icnC "$MOUNT_DIR/.VolumeIcon.icns" 2>/dev/null || true
SetFile -a C "$MOUNT_DIR" 2>/dev/null || true

osascript <<APPLESCRIPT
set installerRoot to POSIX file "$MOUNT_DIR" as alias
tell application "Finder"
    set installerDisk to get folder installerRoot
    tell installerDisk
        open
        delay 1
        set current view of container window to icon view
        set toolbar visible of container window to false
        set statusbar visible of container window to false
        set the bounds of container window to {200, 140, 860, 560}
        set viewOptions to the icon view options of container window
        set arrangement of viewOptions to not arranged
        set icon size of viewOptions to 112
        set background picture of viewOptions to file ".background:installer-bg.png"
        set position of item "MARS.app" of container window to {180, 210}
        set position of item "Applications" of container window to {480, 210}
        close
        open
        update without registering applications
        delay 1
        close
    end tell
end tell
APPLESCRIPT

sync
hdiutil detach "$MOUNT_DIR" -quiet || hdiutil detach "$MOUNT_DIR" -force -quiet

# Compress to distribution UDZO DMG
hdiutil convert "$RW_DMG" -format UDZO -imagekey zlib-level=9 -o "$FINAL_DMG"
rm -rf "$RW_DMG" "$DMG_STAGING"

echo "Created macOS installer DMG: $FINAL_DMG"
ls -lh "$FINAL_DMG"
