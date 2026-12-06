#!/usr/bin/env bash
set -euo pipefail

# One-line installer for MARS for macOS (Apple Silicon, macOS 26+)
# Usage:
#   curl -fsSL https://raw.githubusercontent.com/kiriharalee/mars-macos/main/scripts/install-release.sh | bash
# Optional environment variables:
#   MARS_VERSION=v4.5.1          Install a specific release tag (default: latest)
#   MARS_INSTALL_DIR=/Applications  Destination directory (default: /Applications)
#   MARS_OPEN=1                  Open MARS automatically after installing

REPO="${MARS_REPO:-kiriharalee/mars-macos}"
VERSION="${MARS_VERSION:-${1:-latest}}"
INSTALL_DIR="${MARS_INSTALL_DIR:-/Applications}"
DMG_NAME="MARS-macOS.dmg"
SUMS_NAME="SHA256SUMS.txt"

info()  { printf "\033[1;34m==>\033[0m %s\n" "$*"; }
ok()    { printf "\033[1;32m==>\033[0m %s\n" "$*"; }
warn()  { printf "\033[1;33mWarning:\033[0m %s\n" "$*" >&2; }
error() { printf "\033[1;31mError:\033[0m %s\n" "$*" >&2; exit 1; }

# 1. Platform & architecture checks
if [ "$(uname -s)" != "Darwin" ]; then
    error "MARS for macOS only runs on macOS."
fi

ARCH="$(uname -m)"
HAS_ARM64="$(sysctl -n hw.optional.arm64 2>/dev/null || echo 0)"
if [ "$ARCH" != "arm64" ] && [ "$HAS_ARM64" != "1" ]; then
    error "MARS for macOS requires an Apple Silicon Mac (M1 or newer)."
fi

MACOS_VERSION="$(sw_vers -productVersion)"
MACOS_MAJOR="${MACOS_VERSION%%.*}"
if [ "${MARS_SKIP_OS_CHECK:-0}" != "1" ] && [ "$MACOS_MAJOR" -lt 26 ] 2>/dev/null; then
    error "MARS for macOS requires macOS 26.0 (Tahoe) or newer (detected macOS $MACOS_VERSION)."
fi

# 2. Resolve release download URLs
if [ "$VERSION" = "latest" ]; then
    BASE_URL="https://github.com/${REPO}/releases/latest/download"
    LABEL="latest release"
else
    BASE_URL="https://github.com/${REPO}/releases/download/${VERSION}"
    LABEL="release ${VERSION}"
fi

DMG_URL="${BASE_URL}/${DMG_NAME}"
SUMS_URL="${BASE_URL}/${SUMS_NAME}"

# 3. Prepare temporary workspace with guaranteed cleanup
TMP_DIR="$(cd "$(mktemp -d /tmp/mars-install.XXXXXX)" && pwd -P)"
MOUNT_DIR="${TMP_DIR}/mnt"
DMG_PATH="${TMP_DIR}/${DMG_NAME}"
SUMS_PATH="${TMP_DIR}/${SUMS_NAME}"
MOUNTED=0
mkdir -p "$MOUNT_DIR"

cleanup() {
    if [ "$MOUNTED" -eq 1 ]; then
        hdiutil detach "$MOUNT_DIR" -quiet 2>/dev/null || hdiutil detach "$MOUNT_DIR" -force -quiet 2>/dev/null || true
        MOUNTED=0
    fi
    rm -rf "$TMP_DIR"
}
trap cleanup EXIT

# 4. Download DMG and verify SHA-256 checksum
info "Downloading MARS for macOS (${LABEL})..."
if ! curl -fSL --progress-bar "$DMG_URL" -o "$DMG_PATH"; then
    error "Failed to download ${DMG_URL}. Check your internet connection or release tag."
fi

if curl -fsSL "$SUMS_URL" -o "$SUMS_PATH" 2>/dev/null; then
    EXPECTED_SHA="$(awk -v name="$DMG_NAME" '$2 == name || $2 == "*" name { print $1; exit }' "$SUMS_PATH")"
    if [ -n "$EXPECTED_SHA" ]; then
        ACTUAL_SHA="$(shasum -a 256 "$DMG_PATH" | awk '{ print $1 }')"
        if [ "$ACTUAL_SHA" != "$EXPECTED_SHA" ]; then
            error "SHA-256 checksum mismatch! Expected ${EXPECTED_SHA}, got ${ACTUAL_SHA}."
        fi
        info "Verified SHA-256 checksum."
    fi
fi

# 5. Mount DMG quietly
info "Extracting MARS.app..."
hdiutil attach "$DMG_PATH" -nobrowse -readonly -noverify -quiet -mountpoint "$MOUNT_DIR"
MOUNTED=1

if [ ! -d "${MOUNT_DIR}/MARS.app" ]; then
    error "MARS.app was not found inside ${DMG_NAME}."
fi

# 6. Choose writable install location
if [ "$INSTALL_DIR" = "/Applications" ] && [ ! -w "/Applications" ]; then
    INSTALL_DIR="${HOME}/Applications"
    warn "/Applications is not writable without admin rights; installing to ${INSTALL_DIR} instead."
fi
mkdir -p "$INSTALL_DIR"

DEST="${INSTALL_DIR}/MARS.app"

if pgrep -x "MARS" >/dev/null 2>&1; then
    warn "MARS is currently running. Quit and reopen it after installation to use the updated version."
fi

info "Installing to ${DEST}..."
rm -rf "$DEST"
ditto "${MOUNT_DIR}/MARS.app" "$DEST"

hdiutil detach "$MOUNT_DIR" -quiet 2>/dev/null || hdiutil detach "$MOUNT_DIR" -force -quiet 2>/dev/null || true
MOUNTED=0

# Remove any quarantine attribute and register file associations (.asm, .s, .mips)
xattr -dr com.apple.quarantine "$DEST" 2>/dev/null || true
/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister -f "$DEST" 2>/dev/null || true

ok "MARS for macOS installed to ${DEST}!"
printf "   No Java installation required (OpenJDK 21 runtime is bundled).\n"
printf "   Launch from Spotlight, Applications, or run: open -a \"%s\"\n" "$DEST"

if [ "${MARS_OPEN:-0}" = "1" ]; then
    open -a "$DEST"
fi
