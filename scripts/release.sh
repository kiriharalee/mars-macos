#!/usr/bin/env bash
set -euo pipefail

# Build, verify, and publish a GitHub release for macOS and Windows.
# Usage:
#   ./scripts/release.sh <tag> [--skip-build] [--draft] [--dry-run]
# Example:
#   ./scripts/release.sh v4.5.5

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
DIST_DIR="$ROOT_DIR/dist"
APP_BUNDLE="$DIST_DIR/MARS.app"
DMG_PATH="$DIST_DIR/MARS-macOS.dmg"

usage() {
    echo "Usage: $0 <version-tag> [--skip-build] [--draft] [--dry-run]" >&2
    echo "Example: $0 v4.5.5" >&2
    exit 1
}

[ $# -ge 1 ] || usage

TAG="$1"
[[ "$TAG" =~ ^v[0-9]+\.[0-9]+\.[0-9]+$ ]] || usage
STAGE="$DIST_DIR/$TAG"
shift

SKIP_BUILD=0
RELEASE_FLAG="--latest"
DRY_RUN=0

while [ $# -gt 0 ]; do
    case "$1" in
        --skip-build) SKIP_BUILD=1 ;;
        --draft)      RELEASE_FLAG="--draft" ;;
        --dry-run)    DRY_RUN=1 ;;
        -h|--help)    usage ;;
        *)            echo "Unknown option: $1" >&2; usage ;;
    esac
    shift
done

BUNDLE_VERSION="${TAG#v}"

if [ "$SKIP_BUILD" -eq 0 ]; then
    echo "=== Building MARS.app (${BUNDLE_VERSION}) ==="
    MARS_BUNDLE_VERSION="$BUNDLE_VERSION" MARS_SHORT_VERSION="$BUNDLE_VERSION" "$ROOT_DIR/scripts/build_app.sh"
fi

echo "=== Verifying MARS.app code signature ==="
codesign --verify --deep --strict --verbose=2 "$APP_BUNDLE"

echo "=== Running MARS backend verification suite ==="
python3 "$ROOT_DIR/scripts/verify_backend.py" \
    --java "$APP_BUNDLE/Contents/Resources/runtime/bin/java" \
    "$APP_BUNDLE/Contents/Resources/mars-backend.jar"

if [ "$SKIP_BUILD" -eq 0 ] || [ ! -f "$DMG_PATH" ]; then
    echo "=== Creating installer DMG ==="
    "$ROOT_DIR/scripts/create_dmg.sh"
fi

mkdir -p "$STAGE"
cp "$DMG_PATH" "$STAGE/"
cd "$STAGE"
assets=(MARS-macOS.dmg)

# Keep a Mac-only dry run available while the Windows job is running.
if [ "$DRY_RUN" -eq 0 ] || [ -f MARS-Windows-x64.zip ]; then
    version="$(plutil -extract CFBundleVersion raw "$APP_BUNDLE/Contents/Info.plist")"
    [ "$version" = "$BUNDLE_VERSION" ] || { echo "Wrong macOS version: $version" >&2; exit 1; }
    unzip -p MARS-Windows-x64.zip MARS/ReadMe.txt | grep -F "MARS for Windows $version "
    unzip -p MARS-Windows-x64.zip MARS/LICENSE | tr -d '\r' | cmp - "$ROOT_DIR/LICENSE"
    cmp "$APP_BUNDLE/Contents/Resources/licenses/LICENSE" "$ROOT_DIR/LICENSE"

    # Both platforms use the same Temurin build. Ship its corresponding source.
    java_version="$("$APP_BUNDLE/Contents/Resources/runtime/bin/java" -version 2>&1 |
        sed -n 's/.*Temurin-\([0-9.]*\)+\([0-9]*\).*/\1_\2/p' | head -1)"
    [ -n "$java_version" ] || { echo "Could not identify Temurin build" >&2; exit 1; }
    unzip -p MARS-Windows-x64.zip MARS/runtime/release | grep -F "JAVA_VERSION=\"${java_version%_*}\""
    source_archive="OpenJDK21U-jdk-sources_${java_version}.tar.gz"
    [ -s "$source_archive" ] || { echo "Missing $STAGE/$source_archive" >&2; exit 1; }
    assets+=(MARS-Windows-x64.zip "$source_archive")
fi

shasum -a 256 "${assets[@]}" > SHA256SUMS.txt
shasum -a 256 -c SHA256SUMS.txt
if [ "$DRY_RUN" -eq 1 ]; then
    echo "Dry run complete in $STAGE"
    exit 0
fi

notes="$STAGE/notes.md"
if [ ! -s "$notes" ]; then
    cat > "$notes" <<EOF
Open the DMG on Apple Silicon (macOS 26+) and drag MARS to Applications.
On Windows x64, extract the entire ZIP and run MARS.exe. Both builds include Java.
The matching OpenJDK source archive is an optional download.

I built this unofficial MARS side project for fun. It comes as is, without warranty.
Use it at your own risk. To the extent permitted by law, I’m not responsible
for incorrect results, lost work, or other damage caused by using it.

[Licenses and credits](https://github.com/kiriharalee/mars-macos/blob/$TAG/THIRD_PARTY.md)
EOF
fi
# Create a fresh release at the verified commit. Never overwrite a published tag.
gh release create "$TAG" "${assets[@]}" SHA256SUMS.txt \
    --target "$(git rev-parse HEAD)" --title "MARS $TAG" --notes-file "$notes" \
    "$RELEASE_FLAG"
