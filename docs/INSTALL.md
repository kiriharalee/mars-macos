# Install & Build Guide

MARS for macOS is compiled natively for **Apple Silicon (`arm64`)** and ships as a **zero-dependency** app bundle containing both the adapted **MARS 4.5** engine (`mars-backend.jar`) and a stripped, self-contained **Eclipse Temurin OpenJDK 21** runtime (`jlink`) inside `MARS.app`.

End users do **not** need Java installed on their Mac to run `MARS.app`.

---

## Requirements

### Running `MARS.app`

| Requirement | Details |
| --- | --- |
| **Mac** | Apple Silicon (`arm64` — M1 or newer) |
| **macOS** | macOS 26.0 (Tahoe) or newer |
| **Java** | **None required** — `MARS.app` includes a self-contained OpenJDK 21 runtime (`Contents/Resources/runtime`) |

### Building from Source

| Requirement | Details |
| --- | --- |
| **Build Tools** | Xcode Command Line Tools with Swift 6 (`xcode-select --install`) |
| **First-Build Utilities** | `git`, `curl`, and `python3` (used once to fetch upstream MARS 4.5, Eclipse ECJ, and Eclipse Temurin 21 arm64) |
| **System Java** | **Optional** — `backend/build_backend.sh` automatically uses the cached Eclipse Temurin 21 JDK if no system Java is installed |

---

## Quick Install (Prebuilt Release — Recommended)

### Option 1: One-Line Terminal Install (No Gatekeeper Prompts)

```bash
curl -fsSL https://raw.githubusercontent.com/kiriharalee/mars-macos/main/scripts/install-release.sh | bash
```

This downloads the latest `MARS-macOS.dmg` from [GitHub Releases](https://github.com/kiriharalee/mars-macos/releases/latest), verifies its SHA-256 checksum, installs `MARS.app` to `/Applications/MARS.app` (falling back to `~/Applications/MARS.app` if `/Applications` is not writable), strips macOS quarantine attributes, and registers `.asm`, `.s`, and `.mips` file associations.

Optional environment variables:
- `MARS_VERSION=v4.5.1` — Install a specific release tag instead of `latest`
- `MARS_INSTALL_DIR=~/Applications` — Override the destination directory
- `MARS_OPEN=1` — Launch MARS automatically after installation

### Option 2: Direct `.dmg` Download

1. Download **[`MARS-macOS.dmg`](https://github.com/kiriharalee/mars-macos/releases/latest/download/MARS-macOS.dmg)** from the [Releases page](https://github.com/kiriharalee/mars-macos/releases/latest).
2. Open the disk image and drag **MARS.app** into **Applications**.
3. If macOS blocks the first launch because the build is ad-hoc signed, run:
   ```bash
   xattr -dr com.apple.quarantine /Applications/MARS.app
   ```
   or open **System Settings → Privacy & Security** and click **Open Anyway**.

---

## Build & Install from Source

Clone the repository and run the source build installer:

```bash
git clone https://github.com/kiriharalee/mars-macos.git
cd mars-macos
./scripts/install.sh
```

This builds `dist/MARS.app`, copies it to `/Applications/MARS.app`, and registers `.asm`, `.s`, and `.mips` file associations with LaunchServices. You can then launch MARS from Spotlight, `/Applications`, or Terminal:

```bash
open -a MARS
```

---

## Build Options

### Build `MARS.app` Only

```bash
./scripts/build_app.sh
```

The build script runs four steps.

1. **Java Backend** — Runs `backend/build_backend.sh`, which clones `dpetersanderson/MARS` (if not present), downloads Eclipse ECJ (`3.26.0`) to compile the Java 8 JSON-RPC bridge (`MarsBridge`) and I/O hooks (using system Java or auto-downloading cached Temurin 21), and packages `MarsApp/Resources/mars-backend.jar`.
2. **Bundled OpenJDK 21 Runtime** — Runs `scripts/build_runtime.sh`, which caches Eclipse Temurin 21 LTS (`arm64` macOS) in `.build-tools/temurin-jdk-21-arm64/`, inspects `mars-backend.jar` with `jdeps`, and builds a stripped ~49 MB custom runtime image with `jlink` (`java.base`, `java.desktop`, `java.prefs`, `java.xml`, `java.logging`, `java.datatransfer`) at `MarsApp/Resources/runtime` (cached for fast incremental builds; pass `--force` to rebuild).
3. **Native Swift App** — Compiles `MarsApp` in release mode strictly for `arm64` (`swift build -c release --arch arm64`).
4. **Bundle & Sign** — Assembles `dist/MARS.app` with the Apex icon (`AppIcon.icon` and `AppIcon.icns`), `mars-backend.jar`, and `Contents/Resources/runtime`, strips the native binary, writes `Info.plist`, and ad-hoc signs nested runtime Mach-O binaries, `Contents/MacOS/MARS`, and `MARS.app` inside-out.

### Create a Distributable `.dmg` Installer

```bash
./scripts/create_dmg.sh
```

Builds `MARS.app` if needed and packages a drag-to-Applications disk image with a custom dark installer background at:

```text
dist/MARS-macOS.dmg
```

### Publish a New GitHub Release

Use a new version tag and authenticate with the [GitHub CLI](https://cli.github.com/). For example, to stage version 4.5.5, place these files in `dist/v4.5.5/` before running the release script.

- `MARS-Windows-x64.zip` from the successful Windows workflow for the release code.
- The matching `OpenJDK21U-jdk-sources_*.tar.gz` from [Temurin 21](https://github.com/adoptium/temurin21-binaries/releases). Verify its SHA-256 against the upstream release and confirm the same Java build on both platforms.
- Optional `notes.md` with the changes, installation instructions, side-project disclaimer and link to the third-party notices.

```bash
./scripts/release.sh v4.5.5 --dry-run
./scripts/release.sh v4.5.5 --skip-build --draft
```

The dry run builds and verifies the Mac app and writes checksums in the version folder. It can run before the Windows ZIP is ready. Publishing requires both packages and the runtime source. Review the draft and checksums before marking the release as latest.

---

## Running Backend Tests

After building `mars-backend.jar` and the bundled runtime (via `./backend/build_backend.sh && ./scripts/build_runtime.sh`, or `./scripts/build_app.sh`), you can run the end-to-end backend test suite:

```bash
python3 scripts/verify_backend.py --java MarsApp/Resources/runtime/bin/java
```

You can also pass `MARS_JAVA_BIN` via environment variable or a custom JAR path as the positional argument:

```bash
MARS_JAVA_BIN=MarsApp/Resources/runtime/bin/java python3 scripts/verify_backend.py dist/MARS.app/Contents/Resources/mars-backend.jar
```

---

## Troubleshooting

### "MARS's bundled Java runtime is missing and no fallback Java Runtime (JRE 8+) was found"

At launch, MARS prioritizes its **bundled zero-dependency runtime** first (with `JAVA_HOME` isolated to the bundled runtime root) before ever checking system Java:

1. Bundled runtime inside `MARS.app/Contents/Resources/runtime/bin/java`
2. Dev tree runtime at `MarsApp/Resources/runtime/bin/java` (when running from a local Swift build)
3. Legacy bundled JRE inside `MARS.app/Contents/Resources/jre/` (if present)
4. Fallback system Java: `$JAVA_HOME/bin/java`, Homebrew Apple Silicon OpenJDK (`/opt/homebrew/opt/openjdk`, `openjdk@21`, `openjdk@17`), `/Library/Java/JavaVirtualMachines/`, `/usr/libexec/java_home`, and legacy plugins

If you see this error:
- **End users:** Reinstall `MARS.app` so `MARS.app/Contents/Resources/runtime` is intact.
- **Local source builds:** Run `./scripts/build_runtime.sh` (or install an Apple Silicon fallback JDK with `brew install openjdk`).

### Opening on Another Mac (Ad-Hoc Signed Builds)

Builds created locally by `build_app.sh` are ad-hoc signed rather than notarized with an Apple Developer ID. If macOS blocks launching a `.app` or `.dmg` copied from another machine, open **System Settings → Privacy & Security** and click **Open Anyway**, or remove the quarantine attribute:

```bash
xattr -dr com.apple.quarantine /Applications/MARS.app
```

---

← [Back to README](../README.md) · [Features & Shortcuts](./FEATURES.md) · [Architecture & Performance](./ARCHITECTURE.md)
