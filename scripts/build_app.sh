#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
DIST_DIR="$ROOT_DIR/dist"
APP_BUNDLE="$DIST_DIR/MARS.app"
CONTENTS="$APP_BUNDLE/Contents"

echo "=== 1/4 Generating macOS Liquid Glass AppIcon ==="
swift "$ROOT_DIR/scripts/generate_icon.swift" "$ROOT_DIR"

echo "=== 2/4 Building MARS 4.5 Java Backend (mars-backend.jar) ==="
"$ROOT_DIR/backend/build_backend.sh"

echo "=== 3/4 Building Native Apple Silicon (arm64) SwiftUI Liquid Glass App (Release) ==="
cd "$ROOT_DIR/MarsApp"
swift build -c release --arch arm64
BIN_PATH="$(swift build -c release --arch arm64 --show-bin-path)/MarsApp"

echo "=== 4/4 Packaging $APP_BUNDLE ==="
rm -rf "$APP_BUNDLE"
mkdir -p "$CONTENTS/MacOS" "$CONTENTS/Resources"

cp "$BIN_PATH" "$CONTENTS/MacOS/MARS"
strip -x "$CONTENTS/MacOS/MARS" 2>/dev/null || true
chmod +x "$CONTENTS/MacOS/MARS"

cp "$ROOT_DIR/MarsApp/Resources/mars-backend.jar" "$CONTENTS/Resources/mars-backend.jar"
cp "$ROOT_DIR/MarsApp/Resources/AppIcon.icns" "$CONTENTS/Resources/AppIcon.icns"
cp -R "$ROOT_DIR/MarsApp/Resources/AppIcon.icon" "$CONTENTS/Resources/AppIcon.icon"

cat > "$CONTENTS/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleName</key>
    <string>MARS</string>
    <key>CFBundleDisplayName</key>
    <string>MARS</string>
    <key>CFBundleIdentifier</key>
    <string>edu.mars.mips.macos</string>
    <key>CFBundleVersion</key>
    <string>4.5.1</string>
    <key>CFBundleShortVersionString</key>
    <string>4.5</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleExecutable</key>
    <string>MARS</string>
    <key>CFBundleIconFile</key>
    <string>AppIcon</string>
    <key>CFBundleIconName</key>
    <string>AppIcon</string>
    <key>LSMinimumSystemVersion</key>
    <string>26.0</string>
    <key>LSArchitecturePriority</key>
    <array>
        <string>arm64</string>
    </array>
    <key>LSApplicationCategoryType</key>
    <string>public.app-category.developer-tools</string>
    <key>NSHighResolutionCapable</key>
    <true/>
    <key>NSSupportsAutomaticGraphicsSwitching</key>
    <true/>
    <key>NSPrincipalClass</key>
    <string>NSApplication</string>
    <key>NSHumanReadableCopyright</key>
    <string>MARS 4.5 Engine © 2003–2014 Pete Sanderson and Kenneth Vollmar (MIT License)</string>
    <key>CFBundleDocumentTypes</key>
    <array>
        <dict>
            <key>CFBundleTypeName</key>
            <string>MIPS Assembly Source</string>
            <key>CFBundleTypeRole</key>
            <string>Editor</string>
            <key>LSHandlerRank</key>
            <string>Alternate</string>
            <key>CFBundleTypeExtensions</key>
            <array>
                <string>asm</string>
                <string>s</string>
                <string>mips</string>
            </array>
            <key>LSItemContentTypes</key>
            <array>
                <string>edu.mars.mips.assembly-source</string>
                <string>public.assembly-source</string>
                <string>public.plain-text</string>
            </array>
        </dict>
    </array>
    <key>UTImportedTypeDeclarations</key>
    <array>
        <dict>
            <key>UTTypeIdentifier</key>
            <string>edu.mars.mips.assembly-source</string>
            <key>UTTypeDescription</key>
            <string>MIPS Assembly Source File</string>
            <key>UTTypeConformsTo</key>
            <array>
                <string>public.source-code</string>
                <string>public.plain-text</string>
            </array>
            <key>UTTypeTagSpecification</key>
            <dict>
                <key>public.filename-extension</key>
                <array>
                    <string>asm</string>
                    <string>s</string>
                    <string>mips</string>
                </array>
            </dict>
        </dict>
    </array>
</dict>
</plist>
PLIST

printf "APPLMARS" > "$CONTENTS/PkgInfo"

echo "Signing $APP_BUNDLE (ad-hoc)..."
codesign --force --deep --sign - "$APP_BUNDLE"

echo "Built $APP_BUNDLE successfully!"
du -sh "$APP_BUNDLE"
