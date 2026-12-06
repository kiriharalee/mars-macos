<p align="center">
  <img src="assets/icon/AppIcon-1024.png" width="128" height="128" alt="MARS for macOS App Icon">
</p>

<h1 align="center">MARS for macOS</h1>

<p align="center">
  A native Apple Silicon macOS redesign of <strong>MARS 4.5</strong> (MIPS Assembler &amp; Runtime Simulator),<br>
  built with SwiftUI &amp; Liquid Glass on top of the official MARS 4.5 engine.
</p>

<p align="center">
  <img src="https://img.shields.io/badge/macOS-26%2B-000000?style=flat-square&logo=apple" alt="macOS 26+">
  <img src="https://img.shields.io/badge/Apple%20Silicon-arm64-0071E3?style=flat-square" alt="Apple Silicon">
  <img src="https://img.shields.io/badge/Zero%20Dependencies-Bundled%20JRE-5E5CE6?style=flat-square" alt="Zero Dependencies">
  <img src="https://img.shields.io/badge/Engine-MARS%204.5-FF5A36?style=flat-square" alt="MARS 4.5">
  <img src="https://img.shields.io/badge/License-MIT-34C759?style=flat-square" alt="MIT License">
</p>

<p align="center">
  <a href="#highlights">Highlights</a> ·
  <a href="#lightweight-by-design">Lightweight by Design</a> ·
  <a href="#quick-start">Quick Start</a> ·
  <a href="#documentation">Documentation</a> ·
  <a href="#license">License</a>
</p>

---

## Highlights

- **Zero Dependencies** — Ships with a stripped, self-contained Apple Silicon OpenJDK 21 runtime (`jlink`) inside `MARS.app`, so it runs out of the box on Macs that have never installed Java.
- **100% MARS 4.5 Compatible** — Powered directly by the official [`dpetersanderson/MARS`](https://github.com/dpetersanderson/MARS) engine, so every instruction, macro, syscall, memory map, dump format, and classic tool works identically.
- **Native Liquid Glass Design & Theme Studio** — Built natively in SwiftUI + AppKit for macOS 26+ on Apple Silicon, with 7 built-in dark themes, a live **Theme Studio** to customize or create your own themes, monospace font support, and global UI scaling (`85%–150%`).
- **Smart MIPS Editor** — Incremental syntax highlighting, classic caret-anchored inline autocomplete (`Tab` accepts immediately), multi-tab editing with preserved undo/scroll state, Auto-Save, and real-time static bug detection with 1-click Quick Fixes (plus an Original MARS mode with zero squiggles).
- **Complete Visual Debugger** — Disassembly with breakpoints, step & backstep execution, live Data Segment hex/ASCII grid, Symbol Table, and a full Registers Inspector (GPR, CP1, CP0).
- **Hardware Tools & Built-in Reference** — Native Bitmap Display, MMIO Keyboard & Display, Digital Lab Sim, IEEE 754 inspector, Cache & Instruction telemetry, classic MARS tools, and searchable MIPS documentation.
- **First-Launch Quick Tour** — Interactive walkthrough on first launch (replayable anytime via `Help → Welcome & Quick Tour`).

---

## Lightweight by Design

Despite bundling its own Apple Silicon Java 21 runtime for true zero-dependency installation, **MARS for macOS** stays dramatically lighter than Electron/web-based editors and uses **zero third-party Swift packages**—only native Apple frameworks (SwiftUI, AppKit, and QuartzCore).

| Metric | Measured Footprint | How it stays this light |
| --- | --- | --- |
| **Installer DMG** | **38 MB** | Single compressed drag-to-Applications image with everything included |
| **Installed `MARS.app`** | **56 MB total** | **4.2 MB** native `arm64` Swift binary + **2.1 MB** MARS 4.5 backend + **49 MB** custom runtime |
| **Bundled OpenJDK 21** | **49 MB** (~85% smaller than a full JDK) | Custom `jlink` image containing only the 6 required modules (`java.base`, `java.datatransfer`, `java.desktop`, `java.logging`, `java.prefs`, `java.xml`) with debug info, headers, and man pages stripped |
| **Idle CPU** | **0.0%** (UI + Engine) | GPU-composited Core Animation caret pulse, on-demand ProMotion `CADisplayLink` that stops immediately when typing settles, and zero background polling timers |
| **Idle Memory (RSS)** | **~47 MB combined** | ~37 MB native macOS UI + ~10 MB MARS 4.5 Java engine at rest |
| **Swift Dependencies** | **0 external packages** | Pure SwiftUI, AppKit, and QuartzCore—fast builds, tiny binary, instant launch |

---

## Quick Start

**To run `MARS.app`:** Apple Silicon Mac · macOS 26+ · **No Java installation required** (OpenJDK 21 runtime is bundled)  
**To build from source:** Xcode Command Line Tools (Swift 6) — Temurin 21 is downloaded and bundled automatically.

```bash
git clone https://github.com/kiriharalee/mars-macos.git
cd mars-macos
./scripts/install.sh
```

This builds a self-contained `MARS.app` (with bundled OpenJDK 21 runtime) and installs it to `/Applications/MARS.app`.

Want to build a `.dmg` installer, inspect the bundled runtime, or run the test suite? See the **[Install & Build Guide](docs/INSTALL.md)**.

---

## Documentation

| Guide | What's inside |
| --- | --- |
| **[Install & Build Guide](docs/INSTALL.md)** | Zero-dependency requirements, bundled OpenJDK 21 runtime, building `MARS.app`, creating `MARS-macOS.dmg`, tests, and troubleshooting |
| **[Features & Shortcuts](docs/FEATURES.md)** | Full breakdown of the editor, themes, cursor effects, debugger, syscalls, tools, settings, and keyboard shortcuts |
| **[Architecture & Performance](docs/ARCHITECTURE.md)** | Repository layout, SwiftUI ↔ MARS 4.5 Java bridge, and Apple Silicon performance engineering |
| **[macOS Design Guidelines](docs/apple-macos-design-guidelines/README.md)** | Apple HIG & Liquid Glass reference notes used in the app |

---

## License

Released under the [MIT License](LICENSE).  
Built on top of **MARS 4.5** © 2003–2014 Pete Sanderson & Kenneth Vollmar (MIT License).
