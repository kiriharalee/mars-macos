# Architecture & Performance

This document outlines the repository structure, how the native macOS UI communicates with the official MARS 4.5 engine, and the Apple Silicon performance optimizations built into the app.

---

## Repository Layout

| Path | Description |
| --- | --- |
| [`MarsApp/`](../MarsApp/) | Native Apple Silicon (`arm64`) SwiftUI + AppKit macOS 26+ application: Liquid Glass navigation/controls, custom 120Hz ProMotion MIPS editor, Smart IDE static analyzer, Execute debugger, Registers Inspector, Interactive First-Launch Tour, Settings, Help Reference, and native Hardware Tools. |
| [`backend/`](../backend/) | Thin Java 8 JSON-RPC bridge (`MarsBridge`) and MARS I/O + Dialog syscall hooks (`BridgeIO`, `SystemIO`, `Syscall*Dialog*`) that wrap upstream `dpetersanderson/MARS` into `mars-backend.jar`. |
| [`scripts/`](../scripts/) | Build and verification scripts include the `.app` bundle builder (`build_app.sh`), drag-to-Applications DMG creator (`create_dmg.sh`), one-command installer (`install.sh`), and end-to-end backend test suite (`verify_backend.py`). |
| [`docs/`](./) | User and technical documentation, including [`apple-macos-design-guidelines/`](./apple-macos-design-guidelines/README.md) (official Apple macOS HIG and Adopting Liquid Glass reference docs). |
| [`assets/icon/`](../assets/icon/) | Apex preview (`AppIcon-1024.png`). The macOS build uses `MarsApp/Resources/AppIcon.icns` and `AppIcon.icon`. Windows embeds `windows/mars.ico`. |
| `MARS/` *(auto-cloned)* | Upstream [`dpetersanderson/MARS`](https://github.com/dpetersanderson/MARS) checkout, automatically cloned on first build and gitignored from this repository. |

---

## System Architecture

```text
┌──────────────────────────────────────────────────────────┐
│  MARS.app (Native Apple Silicon SwiftUI + AppKit)        │
│  • NavigationSplitView, Liquid Glass Toolbar, Inspector  │
│  • ProMotion MIPS Editor + Off-Main-Thread Smart IDE     │
│  • Execute Debugger, Native Tools, Settings, Help        │
└───────────────────────────┬──────────────────────────────┘
                            │ JSON-line RPC over private stdio pipes
                            │ (java -Dapple.awt.UIElement=true -jar mars-backend.jar)
┌───────────────────────────▼──────────────────────────────┐
│  mars-backend.jar (Java 8 Bridge + Official MARS 4.5)    │
│  • MarsBridge & JsonCodec (RPC dispatcher + event stream)│
│  • Custom SystemIO & Dialog hooks (native UI callbacks)  │
│  • Unmodified MARS 4.5 assembler, simulator & MarsTools  │
└──────────────────────────────────────────────────────────┘
```

### Native Liquid Glass UI (macOS 26+)

- Built against the macOS 26/27 SDK using native SwiftUI + AppKit components:
  - `NavigationSplitView` floating sidebar
  - Grouped Liquid Glass toolbar clusters separated with `ToolbarSpacer(.fixed)`
  - Trailing `.inspector` panel for the Registers Inspector
  - Native scroll-edge effects, sheets, and popovers
  - Apex app icon packaged as both `AppIcon.icon` and Retina `AppIcon.icns`
- See [`docs/apple-macos-design-guidelines/README.md`](./apple-macos-design-guidelines/README.md) for the exact Apple HIG principles applied across the UI.

### MARS 4.5 Java Bridge (`backend/`)

- Compiles `MarsBridge`, `BridgeIO`, `JsonCodec`, and custom overrides of `SystemIO` and `Syscall*Dialog*` against upstream `dpetersanderson/MARS` using Eclipse ECJ targeting Java 8 bytecode (`-source 1.8 -target 1.8`).
- Packages the compiled bridge classes ahead of the original MARS classes and resources (`PseudoOps.txt`, `Config.properties`, `Syscall.properties`, `help/`, `images/`, etc.) inside a single `mars-backend.jar`.
- Preserves 100% compatibility with MARS 4.5's assembler, pseudo-instructions, macros, syscalls, memory maps, dump formats, and classic Java `MarsTool` extensions.

---

## Apple Silicon (`arm64`) Performance Engineering

- **Lean `arm64` Release Binary**: Compiled strictly for Apple Silicon (`--arch arm64`) with `-O`, `-whole-module-optimization`, `-cross-module-optimization`, `-dead_strip`, and post-build `strip -x` (~2.5 MB native binary).
- **Cursor overlay** uses a `CADisplayLink` for movement and short-lived effects. `MarsCursorMotion` calculates the path from the currently displayed cell and snaps to distant targets. The display link stops when the effects finish. Core Animation handles idle blinking.
- **Incremental Syntax Highlighting**: Re-highlights edited lines incrementally instead of re-tokenizing the entire buffer on every keystroke.
- **Off-Main-Thread Static Analysis**: Smart IDE diagnostics and Quick Fix computation run off the main actor so typing stays responsive on large assembly files.
- **60Hz Run I/O Coalescing**: Coalesces rapid `syscall` console output bursts to 60Hz UI updates so tight output loops don't starve SwiftUI layout.
- **O(1) Zero-Allocation Telemetry**: Instruction counter and cache statistics track metrics in constant time without per-instruction object allocation on the JVM hot path.
- **Accelerated Bitmap Display**: Transfers framebuffer updates using `rgba_base64` payloads instead of per-pixel JSON arrays.

---

← [Back to README](../README.md) · [Install & Build Guide](./INSTALL.md) · [Features & Shortcuts](./FEATURES.md)
