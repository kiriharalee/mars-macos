#!/usr/bin/env bash
set -euo pipefail

# Build, verify, and publish a GitHub Release for MARS for macOS.
# Usage:
#   ./scripts/release.sh <tag> [--skip-build] [--draft] [--dry-run]
# Example:
#   ./scripts/release.sh v4.5.1

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
DIST_DIR="$ROOT_DIR/dist"
APP_BUNDLE="$DIST_DIR/MARS.app"
DMG_PATH="$DIST_DIR/MARS-macOS.dmg"
SUMS_PATH="$DIST_DIR/SHA256SUMS.txt"

usage() {
    echo "Usage: $0 <version-tag> [--skip-build] [--draft] [--dry-run]" >&2
    echo "Example: $0 v4.5.1" >&2
    exit 1
}

[ $# -ge 1 ] || usage

TAG="$1"
shift

SKIP_BUILD=0
DRAFT_FLAG=""
DRY_RUN=0

while [ $# -gt 0 ]; do
    case "$1" in
        --skip-build) SKIP_BUILD=1 ;;
        --draft)      DRAFT_FLAG="--draft" ;;
        --dry-run)    DRY_RUN=1 ;;
        -h|--help)    usage ;;
        *)            echo "Unknown option: $1" >&2; usage ;;
    esac
    shift
done

BUNDLE_VERSION="${TAG#v}"
SHORT_VERSION="$(echo "$BUNDLE_VERSION" | awk -F. '{ print $1 "." $2 }')"

if [ "$SKIP_BUILD" -eq 0 ]; then
    echo "=== Building MARS.app (${BUNDLE_VERSION}) ==="
    MARS_BUNDLE_VERSION="$BUNDLE_VERSION" MARS_SHORT_VERSION="$SHORT_VERSION" "$ROOT_DIR/scripts/build_app.sh"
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

echo "=== Generating SHA256SUMS.txt ==="
(cd "$DIST_DIR" && shasum -a 256 "MARS-macOS.dmg" > "SHA256SUMS.txt")
cat "$SUMS_PATH"

DMG_SIZE="$(ls -lh "$DMG_PATH" | awk '{ print $5 }')"
DMG_SHA="$(awk '{ print $1 }' "$SUMS_PATH")"
REPO_SLUG="$(gh repo view --json nameWithOwner -q .nameWithOwner 2>/dev/null || echo "kiriharalee/mars-macos")"

NOTES_FILE="$(mktemp /tmp/mars-release-notes.XXXXXX.md)"
trap 'rm -f "$NOTES_FILE"' EXIT

cat > "$NOTES_FILE" <<EOF
## MARS for macOS ${TAG}

Native Apple Silicon macOS redesign of **MARS 4.5** (MIPS Assembler & Runtime Simulator), built with SwiftUI & Liquid Glass on top of the official MARS 4.5 engine — with a **bundled OpenJDK 21 runtime** so no separate Java installation is required.

### Fastest Install (Recommended — One Command, No Gatekeeper Prompts)

Open **Terminal** and run:

\`\`\`bash
curl -fsSL https://raw.githubusercontent.com/${REPO_SLUG}/main/scripts/install-release.sh | bash
\`\`\`

This downloads \`MARS-macOS.dmg\`, verifies its SHA-256 checksum, installs \`MARS.app\` to \`/Applications\`, and registers \`.asm\`, \`.s\`, and \`.mips\` file associations.

### Direct DMG Download

1. Download **\`MARS-macOS.dmg\`** (${DMG_SIZE}) below.
2. Open the disk image and drag **MARS.app** into **Applications**.
3. **First launch:** Because MARS for macOS is open-source and ad-hoc signed without an Apple Developer ID, macOS may block opening a browser-downloaded copy. If prompted, run:
   \`\`\`bash
   xattr -dr com.apple.quarantine /Applications/MARS.app
   \`\`\`
   or open **System Settings → Privacy & Security** and click **Open Anyway**.

### Requirements

- **Mac:** Apple Silicon (\`arm64\` — M1 or newer)
- **macOS:** macOS 26.0 (Tahoe) or newer
- **Java:** None required (stripped Apple Silicon OpenJDK 21 runtime is bundled inside \`MARS.app\`)

### Verification

\`\`\`text
SHA-256 (MARS-macOS.dmg): ${DMG_SHA}
\`\`\`
EOF

if [ "$DRY_RUN" -eq 1 ]; then
    echo "=== Dry run complete ==="
    echo "Artifacts ready:"
    ls -lh "$DMG_PATH" "$SUMS_PATH"
    exit 0
fi

echo "=== Publishing GitHub Release ${TAG} ==="
if gh release view "$TAG" >/dev/null 2>&1; then
    gh release upload "$TAG" "$DMG_PATH" "$SUMS_PATH" --clobber
    gh release edit "$TAG" --title "MARS for macOS ${TAG}" --notes-file "$NOTES_FILE"
else
    # shellcheck disable=SC2086
    gh release create "$TAG" "$DMG_PATH" "$SUMS_PATH" \
        --title "MARS for macOS ${TAG}" \
        --notes-file "$NOTES_FILE" \
        --latest \
        $DRAFT_FLAG
fi

echo "=== Release published! ==="
gh release view "$TAG" --json url -q .url
