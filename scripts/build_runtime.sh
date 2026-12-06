#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
BUILD_TOOLS_DIR="$ROOT_DIR/.build-tools"
JDK_CACHE_DIR="$BUILD_TOOLS_DIR/temurin-jdk-21-arm64"
RUNTIME_DIR="$ROOT_DIR/MarsApp/Resources/runtime"
JAR_PATH="$ROOT_DIR/MarsApp/Resources/mars-backend.jar"
TEMURIN_URL="https://api.adoptium.net/v3/binary/latest/21/ga/mac/aarch64/jdk/hotspot/normal/eclipse"

BASE_MODULES=(
    "java.base"
    "java.desktop"
    "java.prefs"
    "java.xml"
    "java.logging"
    "java.datatransfer"
)

FORCE=0
JDK_ONLY=0

for arg in "$@"; do
    case "$arg" in
        --force)
            FORCE=1
            ;;
        --jdk-only)
            JDK_ONLY=1
            ;;
        -h|--help)
            cat <<'USAGE'
Usage: build_runtime.sh [--force] [--jdk-only]

Downloads and caches Eclipse Temurin 21 LTS (arm64 macOS) into
.build-tools/temurin-jdk-21-arm64/ and builds a stripped, self-contained
OpenJDK runtime image via jlink at MarsApp/Resources/runtime.

Options:
  --force     Rebuild MarsApp/Resources/runtime even if the cached runtime is valid
  --jdk-only  Only download/cache Temurin 21 JDK (skip jlink runtime build)
USAGE
            exit 0
            ;;
        *)
            echo "Unknown option: $arg" >&2
            exit 1
            ;;
    esac
done

TMP_TAR=""
TMP_EXTRACT=""
STAGING_DIR=""

cleanup() {
    if [ -n "$TMP_TAR" ]; then rm -f "$TMP_TAR"; fi
    if [ -n "$TMP_EXTRACT" ]; then rm -rf "$TMP_EXTRACT"; fi
    if [ -n "$STAGING_DIR" ]; then rm -rf "$STAGING_DIR"; fi
}
trap cleanup EXIT

find_cached_jdk_home() {
    if [ ! -d "$JDK_CACHE_DIR" ]; then
        return 1
    fi

    if [ -x "$JDK_CACHE_DIR/Contents/Home/bin/java" ] && [ -x "$JDK_CACHE_DIR/Contents/Home/bin/jlink" ]; then
        echo "$JDK_CACHE_DIR/Contents/Home"
        return 0
    fi

    local candidate
    while IFS= read -r candidate; do
        if [ -x "$candidate/bin/java" ] && [ -x "$candidate/bin/jlink" ]; then
            echo "$candidate"
            return 0
        fi
    done < <(find "$JDK_CACHE_DIR" -maxdepth 3 -type d -path "*/Contents/Home" 2>/dev/null | sort)

    return 1
}

ensure_temurin_jdk() {
    local existing_home
    if existing_home="$(find_cached_jdk_home)"; then
        JDK_HOME="$existing_home"
        return 0
    fi

    mkdir -p "$BUILD_TOOLS_DIR"
    TMP_TAR="$(mktemp "$BUILD_TOOLS_DIR/temurin-21-arm64.tar.gz.XXXXXX")"
    TMP_EXTRACT="$(mktemp -d "$BUILD_TOOLS_DIR/temurin-extract.XXXXXX")"

    echo "Downloading Eclipse Temurin 21 LTS (arm64 macOS)..."
    curl -fsSL -o "$TMP_TAR" "$TEMURIN_URL"

    echo "Extracting Temurin 21 JDK into $JDK_CACHE_DIR..."
    tar -xzf "$TMP_TAR" -C "$TMP_EXTRACT"
    rm -f "$TMP_TAR"
    TMP_TAR=""

    rm -rf "$JDK_CACHE_DIR"
    mv "$TMP_EXTRACT" "$JDK_CACHE_DIR"
    TMP_EXTRACT=""

    if ! JDK_HOME="$(find_cached_jdk_home)"; then
        echo "ERROR: Downloaded Temurin archive did not contain Contents/Home/bin/jlink" >&2
        exit 1
    fi
}

runtime_cache_is_valid() {
    local java_bin="$RUNTIME_DIR/bin/java"
    [ -x "$java_bin" ] || return 1
    "$java_bin" -version >/dev/null 2>&1 || return 1

    local listed_modules
    listed_modules="$("$java_bin" --list-modules 2>/dev/null)" || return 1

    local mod
    for mod in "${BASE_MODULES[@]}"; do
        if ! printf '%s\n' "$listed_modules" | grep -q "^${mod}@"; then
            return 1
        fi
    done
    return 0
}

if [ "$JDK_ONLY" -eq 1 ]; then
    ensure_temurin_jdk
    echo "Cached Temurin 21 JDK Home: $JDK_HOME"
    exit 0
fi

if [ "$FORCE" -eq 0 ] && runtime_cache_is_valid; then
    echo "Using cached self-contained OpenJDK 21 runtime at $RUNTIME_DIR (pass --force to rebuild)."
    du -sh "$RUNTIME_DIR"
    exit 0
fi

ensure_temurin_jdk
echo "Using Temurin 21 JDK at: $JDK_HOME"

# Collect base modules + any extra modules detected by jdeps on mars-backend.jar
ALL_MODULES=("${BASE_MODULES[@]}")
if [ -f "$JAR_PATH" ]; then
    echo "Analyzing $JAR_PATH module dependencies with jdeps..."
    JDEPS_RAW="$("$JDK_HOME/bin/jdeps" --print-module-deps --ignore-missing-deps "$JAR_PATH" 2>/dev/null || true)"
    if [ -n "$JDEPS_RAW" ]; then
        echo "jdeps detected modules: $JDEPS_RAW"
        IFS=',' read -r -a JDEPS_LIST <<< "$(printf '%s' "$JDEPS_RAW" | tr -d '[:space:]')"
        for m in "${JDEPS_LIST[@]}"; do
            if [[ "$m" =~ ^[a-zA-Z0-9._]+$ ]]; then
                ALL_MODULES+=("$m")
            fi
        done
    fi
else
    echo "Note: $JAR_PATH not found yet; using default MARS module set."
fi

# Deduplicate and sort modules cleanly
MODULES_CSV="$(printf '%s\n' "${ALL_MODULES[@]}" | sort -u | paste -sd ',' -)"
echo "Building custom OpenJDK 21 runtime with modules: $MODULES_CSV"

if "$JDK_HOME/bin/jlink" --help 2>&1 | grep -q 'zip-'; then
    COMPRESS_FLAG="--compress=zip-6"
else
    COMPRESS_FLAG="--compress=2"
fi

mkdir -p "$(dirname "$RUNTIME_DIR")"
STAGING_DIR="$RUNTIME_DIR.staging.$$"
rm -rf "$STAGING_DIR"

"$JDK_HOME/bin/jlink" \
    --add-modules "$MODULES_CSV" \
    --strip-debug \
    --no-man-pages \
    --no-header-files \
    "$COMPRESS_FLAG" \
    --output "$STAGING_DIR"

# Remove unnecessary CLI launchers from runtime/bin/ other than java
# (keep runtime/lib/jspawnhelper and all runtime libraries intact)
find "$STAGING_DIR/bin" -mindepth 1 -maxdepth 1 ! -name "java" -exec rm -rf {} +

if [ -x "$STAGING_DIR/lib/jspawnhelper" ]; then
    echo "Verified runtime/lib/jspawnhelper is intact."
fi

# Quick smoke check of the staged runtime before swapping into place
"$STAGING_DIR/bin/java" -version >/dev/null 2>&1

rm -rf "$RUNTIME_DIR"
mv "$STAGING_DIR" "$RUNTIME_DIR"
STAGING_DIR=""

echo "Built self-contained OpenJDK 21 runtime at $RUNTIME_DIR"
echo "Included modules:"
"$RUNTIME_DIR/bin/java" --list-modules | sed 's/^/  - /'
echo -n "Final uncompressed runtime size: "
du -sh "$RUNTIME_DIR"
