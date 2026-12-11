<p align="center">
  <img src="assets/icon/AppIcon-1024.png" width="128" height="128" alt="MARS app icon">
</p>

<h1 align="center">MARS for macOS and Windows</h1>

<p align="center">
  Write, assemble and debug MIPS programs with the MARS 4.5 engine.<br>
  Native apps for Windows x64 and Apple Silicon Macs. Both include a Java runtime.
</p>

<p align="center">
  <a href="https://github.com/kiriharalee/mars-macos/releases/latest"><img src="https://img.shields.io/github/v/release/kiriharalee/mars-macos?style=flat-square&label=Release&color=FF5A36" alt="Latest Release"></a>
  <img src="https://img.shields.io/badge/Windows-x64-0078D4?style=flat-square" alt="Windows x64">
  <img src="https://img.shields.io/badge/macOS-26%2B-000000?style=flat-square&logo=apple" alt="macOS 26+">
  <img src="https://img.shields.io/badge/Apple%20Silicon-arm64-0071E3?style=flat-square" alt="Apple Silicon">
  <img src="https://img.shields.io/badge/Zero%20Dependencies-Bundled%20JRE-5E5CE6?style=flat-square" alt="Zero Dependencies">
  <img src="https://img.shields.io/badge/Engine-MARS%204.5-FF5A36?style=flat-square" alt="MARS 4.5">
  <img src="https://img.shields.io/badge/License-MIT-34C759?style=flat-square" alt="MIT License">
</p>

<p align="center">
  <a href="https://github.com/kiriharalee/mars-macos/releases/latest/download/MARS-Windows-x64.zip"><img src="https://img.shields.io/badge/Download-Windows%20x64%20ZIP-0078D4?style=for-the-badge" alt="Download MARS for Windows x64"></a>
  <a href="https://github.com/kiriharalee/mars-macos/releases/latest/download/MARS-macOS.dmg"><img src="https://img.shields.io/badge/Download-MARS--macOS.dmg-0071E3?style=for-the-badge&logo=apple&logoColor=white" alt="Download MARS-macOS.dmg"></a>
</p>

<p align="center">
  <a href="#windows-visual-refresh">Windows visual refresh</a> ·
  <a href="#install">Install</a> ·
  <a href="#highlights">Highlights</a> ·
  <a href="#lightweight-by-design">Lightweight by Design</a> ·
  <a href="#documentation">Documentation</a> ·
  <a href="#license">License</a>
</p>

---

## Windows visual refresh

[![MARS for Windows stepping through Fibonacci.asm, with the current instruction and changed registers highlighted](docs/windows/Step.png)](docs/WINDOWS-GALLERY.md)

**[v4.5.4](https://github.com/kiriharalee/mars-macos/releases/tag/v4.5.4)** brings the graphite and warm orange colors of Martian Obsidian to Windows. The toolbar groups Assemble, Run and stepping controls together. Hover over a run control to see its shortcut. Use the three pane buttons at the top right to show or hide Explorer, the console and Registers.

In the default theme, the orange row in Execute marks the program counter. Green highlights show changed registers, and blue marks the last memory write. Switch between Hex, Decimal and ASCII directly above the data segment.

[See the editor, quick tour and themes](docs/WINDOWS-GALLERY.md) · [Windows shortcuts](docs/WINDOWS.md) · [Download checksums](https://github.com/kiriharalee/mars-macos/releases/latest/download/SHA256SUMS.txt)

## Install

### Windows x64

[Download the Windows ZIP](https://github.com/kiriharalee/mars-macos/releases/latest/download/MARS-Windows-x64.zip), choose **Extract All**, and launch **MARS.exe** inside the extracted folder. The runtime is included. Keep the folder together. This build is unsigned.

**Try it out.** Choose **File → New from template → Fibonacci.asm**. Press **F3** to assemble, **F7** to step forward, and **F8** to step back. Press **F5** to run the program and read the sequence in **Run I/O**.

[Windows installation and build guide](docs/WINDOWS.md)

### macOS

**Requirements:** Apple Silicon Mac (`arm64`) · macOS 26+ · **No Java installation required** (OpenJDK 21 runtime is bundled)

### Option 1: One-Line Install (Recommended — Fastest, No Gatekeeper Prompts)

Open **Terminal** and run:

```bash
curl -fsSL https://raw.githubusercontent.com/kiriharalee/mars-macos/main/scripts/install-release.sh | bash
```

This downloads the latest `MARS-macOS.dmg` from [GitHub Releases](https://github.com/kiriharalee/mars-macos/releases/latest), verifies its SHA-256 checksum, installs `MARS.app` into `/Applications`, clears macOS quarantine flags, and registers `.asm`, `.s`, and `.mips` file associations.

### Option 2: Direct DMG Download

1. Download **[`MARS-macOS.dmg`](https://github.com/kiriharalee/mars-macos/releases/latest/download/MARS-macOS.dmg)** (or browse all versions on the **[Releases page](https://github.com/kiriharalee/mars-macos/releases)**).
2. Open the `.dmg` and drag **MARS.app** into **Applications**.
3. **First launch:** Because MARS for macOS is open-source and ad-hoc signed (not notarized with a paid Apple Developer account), macOS may warn when opening a browser-downloaded copy. If prompted, run:
   ```bash
   xattr -dr com.apple.quarantine /Applications/MARS.app
   ```
   or open **System Settings → Privacy & Security** and click **Open Anyway**.

### Option 3: Build from Source

Requires Xcode Command Line Tools (Swift 6) — Temurin 21 is downloaded and bundled automatically:

```bash
git clone https://github.com/kiriharalee/mars-macos.git
cd mars-macos
./scripts/install.sh
```

Want to build a `.dmg` installer, inspect the bundled runtime, or run the test suite? See the **[Install & Build Guide](docs/INSTALL.md)**.

---

## Highlights

Both apps use the original [MARS 4.5 assembler and simulator](https://github.com/dpetersanderson/MARS). You can work in multiple tabs, set breakpoints, inspect integer and floating-point registers, and step back through a program. Both include a searchable instruction reference, hardware tools, seven built-in dark themes and Theme Studio.

| | Windows | macOS |
| --- | --- | --- |
| Interface | Rust, Native Shell, Direct2D and Scintilla | SwiftUI, AppKit and Liquid Glass |
| Editor | MIPS completion, diagnostics, quick fixes and formatting | Incremental highlighting, inline completion, diagnostics and quick fixes |
| Debugger | Text and data segments, registers, labels and Run I/O | Disassembly, memory grid, register inspector and console drawer |
| Tools | Bitmap display, digital lab, MMIO, IEEE 754 and cache statistics | Bitmap display, digital lab, MMIO, IEEE 754 and cache statistics |
| Learn more | [Windows guide](docs/WINDOWS.md) | [macOS features and shortcuts](docs/FEATURES.md) |

## Lightweight by Design

Both apps bundle a stripped Java 21 runtime. The Windows build uses a native Rust interface with no WebView. The macOS build uses SwiftUI, AppKit and QuartzCore with no external Swift packages. The measurements below are for macOS.

| Metric | Measured Footprint | How it stays this light |
| --- | --- | --- |
| **Installer DMG** | **~40 MB** | Single compressed drag-to-Applications image with everything included |
| **Installed `MARS.app`** | **~58 MB total** | Native `arm64` Swift binary + **2.2 MB** MARS 4.5 backend + **49 MB** custom runtime |
| **Bundled OpenJDK 21** | **49 MB** (~85% smaller than a full JDK) | Custom `jlink` image containing only the 6 required modules (`java.base`, `java.datatransfer`, `java.desktop`, `java.logging`, `java.prefs`, `java.xml`) with debug info, headers, and man pages stripped |
| **Idle CPU** | **0.0%** (UI + Engine) | GPU-composited Core Animation caret pulse, on-demand ProMotion `CADisplayLink` that stops immediately when typing settles, and zero background polling timers |
| **Idle Memory (RSS)** | **~47 MB combined** | ~37 MB native macOS UI + ~10 MB MARS 4.5 Java engine at rest |
| **Swift Dependencies** | **0 external packages** | Pure SwiftUI, AppKit, and QuartzCore—fast builds, tiny binary, instant launch |

---

## Documentation

| Guide | What's inside |
| --- | --- |
| **[Windows guide](docs/WINDOWS.md)** | Portable installation, keyboard shortcuts, preferences, native Rust UI and build instructions |
| **[Install & Build Guide](docs/INSTALL.md)** | Zero-dependency requirements, bundled OpenJDK 21 runtime, building `MARS.app`, creating `MARS-macOS.dmg`, tests, and troubleshooting |
| **[Features & Shortcuts](docs/FEATURES.md)** | Full breakdown of the editor, themes, cursor effects, debugger, syscalls, tools, settings, and keyboard shortcuts |
| **[Architecture & Performance](docs/ARCHITECTURE.md)** | Repository layout, SwiftUI ↔ MARS 4.5 Java bridge, and Apple Silicon performance engineering |
| **[macOS Design Guidelines](docs/apple-macos-design-guidelines/README.md)** | Apple HIG & Liquid Glass reference notes used in the app |

---

## License

Released under the [MIT License](LICENSE).  
Built on top of **MARS 4.5** © 2003–2014 Pete Sanderson & Kenneth Vollmar (MIT License).
