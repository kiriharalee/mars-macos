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
    git clone --depth 1 https://github.com/dpetersanderson/MARS.git "$MARS_DIR"
fi

if [ ! -f "$ECJ_JAR" ]; then
    echo "Downloading Eclipse ECJ (Java 8 compatible compiler)..."
    mkdir -p "$(dirname "$ECJ_JAR")"
    curl -fsSL -o "$ECJ_JAR" "https://repo1.maven.org/maven2/org/eclipse/jdt/ecj/3.26.0/ecj-3.26.0.jar"
fi

echo "Compiling MarsBridge + MARS I/O hooks against upstream MARS..."
JAVA_FILES=$(find "$BACKEND_DIR/src" -name "*.java" | sort)
java -jar "$ECJ_JAR" -source 1.8 -target 1.8 -encoding UTF-8 -nowarn \
    -cp "$MARS_DIR" \
    -d "$CLASSES_DIR" \
    $JAVA_FILES

echo "Packaging $OUT_JAR..."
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
