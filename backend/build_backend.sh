#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
MARS_DIR="$ROOT_DIR/MARS"
BACKEND_DIR="$ROOT_DIR/backend"
ECJ_JAR="$ROOT_DIR/.build-tools/ecj.jar"
CLASSES_DIR="$BACKEND_DIR/build/classes"
OUT_JAR="$ROOT_DIR/MarsApp/Resources/mars-backend.jar"

mkdir -p "$CLASSES_DIR" "$(dirname "$OUT_JAR")"

if [ ! -d "$MARS_DIR/mars" ]; then
    echo "Cloning official upstream MARS 4.5 repository (dpetersanderson/MARS)..."
    git clone https://github.com/dpetersanderson/MARS.git "$MARS_DIR"
    git -C "$MARS_DIR" checkout --detach ac3d34ea65c3b8349c4f6c00306bade9e3fec5c9
fi

if [ ! -f "$ECJ_JAR" ]; then
    echo "Downloading Eclipse ECJ (Java 8 compatible compiler)..."
    mkdir -p "$(dirname "$ECJ_JAR")"
    curl -fsSL -o "$ECJ_JAR" "https://repo1.maven.org/maven2/org/eclipse/jdt/ecj/3.26.0/ecj-3.26.0.jar"
fi

is_valid_java() {
    [ -n "${1:-}" ] && [ -x "$1" ] && "$1" -version >/dev/null 2>&1
}

find_cached_temurin_java() {
    local cache_dir="$ROOT_DIR/.build-tools/temurin-jdk-21-arm64"
    if [ -x "$cache_dir/Contents/Home/bin/java" ]; then
        echo "$cache_dir/Contents/Home/bin/java"
        return 0
    fi
    if [ -d "$cache_dir" ]; then
        local candidate
        while IFS= read -r candidate; do
            if [ -x "$candidate/bin/java" ]; then
                echo "$candidate/bin/java"
                return 0
            fi
        done < <(find "$cache_dir" -maxdepth 3 -type d -path "*/Contents/Home" 2>/dev/null | sort)
    fi
    return 1
}

resolve_java_bin() {
    if [ -n "${JAVA_HOME:-}" ] && is_valid_java "$JAVA_HOME/bin/java"; then
        echo "$JAVA_HOME/bin/java"
        return 0
    fi

    if [ -x "/usr/libexec/java_home" ]; then
        local sys_home
        if sys_home="$(/usr/libexec/java_home 2>/dev/null)" && is_valid_java "$sys_home/bin/java"; then
            echo "$sys_home/bin/java"
            return 0
        fi
    fi

    local path_java
    if path_java="$(command -v java 2>/dev/null)" && [ "$path_java" != "/usr/bin/java" ] && is_valid_java "$path_java"; then
        echo "$path_java"
        return 0
    fi

    if [ ! -x "/usr/libexec/java_home" ] && is_valid_java "/usr/bin/java"; then
        echo "/usr/bin/java"
        return 0
    fi

    local temurin_java
    if temurin_java="$(find_cached_temurin_java)" && is_valid_java "$temurin_java"; then
        echo "$temurin_java"
        return 0
    fi

    echo "No valid system Java found; downloading cached Eclipse Temurin 21 JDK..." >&2
    "$ROOT_DIR/scripts/build_runtime.sh" --jdk-only >&2
    if temurin_java="$(find_cached_temurin_java)" && is_valid_java "$temurin_java"; then
        echo "$temurin_java"
        return 0
    fi

    echo "ERROR: Unable to locate or download a Java runtime to compile mars-backend.jar." >&2
    return 1
}

JAVA_BIN="$(resolve_java_bin)"
echo "Compiling MarsBridge + MARS I/O hooks against upstream MARS using: $JAVA_BIN"
JAVA_FILES=$(find "$BACKEND_DIR/src" -name "*.java" | sort)
"$JAVA_BIN" -jar "$ECJ_JAR" -source 1.8 -target 1.8 -encoding UTF-8 -nowarn \
    -cp "$MARS_DIR" \
    -d "$CLASSES_DIR" \
    $JAVA_FILES

echo "Packaging $OUT_JAR..."
python3 "$BACKEND_DIR/notices.py" "$BACKEND_DIR/build"
python3 - "$MARS_DIR" "$CLASSES_DIR" "$OUT_JAR" <<'PY'
import os, sys, zipfile

mars_dir, classes_dir, out_jar = sys.argv[1], sys.argv[2], sys.argv[3]
added = set()

with zipfile.ZipFile(out_jar, "w", compression=zipfile.ZIP_DEFLATED) as zf:
    def ensure_dirs(rel_path):
        parts = rel_path.split("/")[:-1]
        cur = ""
        for p in parts:
            cur = f"{cur}{p}/"
            if cur not in added:
                zf.writestr(cur, "")
                added.add(cur)

    # Manifest
    ensure_dirs("META-INF/MANIFEST.MF")
    manifest = "Manifest-Version: 1.0\nMain-Class: mars.bridge.MarsBridge\n"
    zf.writestr("META-INF/MANIFEST.MF", manifest)
    added.add("META-INF/MANIFEST.MF")

    zf.write(os.path.join(os.path.dirname(mars_dir), "LICENSE"), "META-INF/LICENSE")
    zf.write(os.path.join(os.path.dirname(classes_dir), "MARS-credits.txt"), "META-INF/MARS-credits.txt")

    # 1. Add our compiled bridge & I/O hooks FIRST so they override SystemIO & Dialog syscalls
    for root, _, files in os.walk(classes_dir):
        for fn in sorted(files):
            if fn.endswith(".class"):
                full = os.path.join(root, fn)
                rel = os.path.relpath(full, classes_dir).replace(os.sep, "/")
                ensure_dirs(rel)
                zf.write(full, rel)
                added.add(rel)

    # 2. Add original MARS classes and resources
    top_files = [
        "PseudoOps.txt", "Config.properties", "Syscall.properties",
        "Settings.properties", "MARSlicense.txt", "mainclass.txt",
        "MipsXRayOpcode.xml", "registerDatapath.xml", "controlDatapath.xml",
        "ALUcontrolDatapath.xml", "Mars.class"
    ]
    for fn in top_files:
        full = os.path.join(mars_dir, fn)
        if os.path.isfile(full) and fn not in added:
            zf.write(full, fn)
            added.add(fn)

    for sub in ["mars", "help", "images"]:
        sub_path = os.path.join(mars_dir, sub)
        for root, _, files in os.walk(sub_path):
            for fn in sorted(files):
                if fn.endswith(".java") or fn.startswith("."):
                    continue
                full = os.path.join(root, fn)
                rel = os.path.relpath(full, mars_dir).replace(os.sep, "/")
                if rel not in added:
                    ensure_dirs(rel)
                    zf.write(full, rel)
                    added.add(rel)

print(f"Packaged {len(added)} entries into {out_jar} ({os.path.getsize(out_jar) // 1024} KB)")
PY
