#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
DIST_DIR="$ROOT_DIR/dist"
APP_BUNDLE="$DIST_DIR/MARS.app"
CONTENTS="$APP_BUNDLE/Contents"

echo "=== 1/4 Building MARS 4.5 Java Backend (mars-backend.jar) ==="
"$ROOT_DIR/backend/build_backend.sh"

echo "=== 2/4 Building Self-Contained Apple Silicon OpenJDK 21 Runtime ==="
"$ROOT_DIR/scripts/build_runtime.sh"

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
cp -R "$ROOT_DIR/MarsApp/Resources/runtime" "$CONTENTS/Resources/runtime"
cp "$ROOT_DIR/MarsApp/Resources/AppIcon.icns" "$CONTENTS/Resources/AppIcon.icns"
cp -R "$ROOT_DIR/MarsApp/Resources/AppIcon.icon" "$CONTENTS/Resources/AppIcon.icon"

mkdir -p "$CONTENTS/Resources/licenses"
cp "$ROOT_DIR/LICENSE" "$ROOT_DIR/THIRD_PARTY.md" "$ROOT_DIR/MARS/MARSlicense.txt" \
    "$ROOT_DIR/backend/build/MARS-credits.txt" "$CONTENTS/Resources/licenses/"

MARS_SHORT_VERSION="${MARS_SHORT_VERSION:-4.5.6}"
MARS_BUNDLE_VERSION="${MARS_BUNDLE_VERSION:-4.5.6}"

cat > "$CONTENTS/Info.plist" <<PLIST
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
    <string>${MARS_BUNDLE_VERSION}</string>
    <key>CFBundleShortVersionString</key>
    <string>${MARS_SHORT_VERSION}</string>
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
    <string>© 2026 kiriharalee. MARS 4.5 © 2003–2013 Pete Sanderson and Kenneth Vollmar.</string>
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

echo "Signing bundled OpenJDK 21 runtime Mach-O binaries & libraries (ad-hoc)..."
while IFS= read -r -d '' bin; do
    if file -b "$bin" | grep -q "Mach-O"; then
        codesign --force --sign - "$bin"
    fi
done < <(find "$CONTENTS/Resources/runtime" -type f \( -name "*.dylib" -o -name "*.so" -o -perm +111 \) -print0)

echo "Signing $CONTENTS/MacOS/MARS (ad-hoc)..."
codesign --force --sign - "$CONTENTS/MacOS/MARS"

echo "Signing $APP_BUNDLE (ad-hoc)..."
codesign --force --sign - "$APP_BUNDLE"

echo "Built $APP_BUNDLE successfully!"
du -sh "$APP_BUNDLE"
