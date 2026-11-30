<p align="center">
  <img src="assets/icon/AppIcon-1024.png" width="128" height="128" alt="MARS for macOS Liquid Glass App Icon">
</p>

# MARS for macOS (Apple Silicon • Liquid Glass Edition)

A complete native **Apple Silicon (`arm64`)** macOS visual rewrite of **MARS 4.5** (MIPS Assembler and Runtime Simulator), engineered in **SwiftUI + AppKit** for macOS 26/27 (**Liquid Glass**) while wrapping the official **MARS 4.5 Java backend** (`dpetersanderson/MARS`) for 100% assembler, pseudo-instruction, macro, syscall, memory map, dump format, and MarsTool compatibility.

## Repository Layout

- `MarsApp/` — Native Apple Silicon SwiftUI + AppKit macOS 26/27 application featuring Liquid Glass navigation/controls, custom 120Hz ProMotion MIPS editor, Smart IDE static analyzer, Execute debugger, Registers Inspector, Interactive First-Launch Tour, Settings, Help Reference, and native Hardware Tools.
- `backend/` — Thin Java 8 JSON-RPC bridge (`MarsBridge`) and I/O hooks wrapping the official MARS 4.5 engine (`dpetersanderson/MARS`, auto-cloned on build) into `mars-backend.jar`.
- `scripts/` — Automated 3-layer Liquid Glass icon generator (`generate_icon.swift`), Apple Silicon `.app` bundle builder (`build_app.sh`), drag-to-Applications DMG installer creator (`create_dmg.sh`), one-command installer (`install.sh`), and end-to-end backend test suite (`verify_backend.py`).
- `docs/apple-macos-design-guidelines/` — Official Apple macOS Human Interface Guidelines and Adopting Liquid Glass documentation fetched from `developer.apple.com`.
- `assets/icon/` — High-resolution macOS 27 Liquid Glass app icon preview.

## Key Features (Full MARS Parity + Native Apple Silicon UX)

- **Apple Silicon (`arm64`) Performance Engineering**: Compiled strictly for `arm64` (`-O`, whole-module & cross-module optimization, `-dead_strip`, stripped binary ~2.5 MB), native 120Hz ProMotion `CADisplayLink` dirty-rect cursor overlay (0% idle CPU), incremental edited-line syntax highlighting, off-main-thread Smart IDE analysis, 60Hz `Run I/O` coalescing, O(1) zero-allocation JVM instruction telemetry, and `rgba_base64` accelerated Bitmap Display transfers.
- **Interactive First-Launch Quick Tour**: Guides new users around every toolbar button, sidebar section, Execute debugger, Registers Inspector, and Hardware Tool on first launch (replayable anytime via `Help → Welcome & Quick Tour` / `⌥⌘?`).
- **Liquid Glass macOS 26/27 Architecture & Modern Icon**: Native `NavigationSplitView` sidebar, grouped Liquid Glass toolbar with `ToolbarSpacer(.fixed)`, trailing `.inspector` for registers, scroll-edge effects, native macOS sheets/popovers, and a 3-layer Liquid Glass macOS 27 `AppIcon.icon` / `AppIcon.icns`.
- **7 All-Dark Liquid Glass Themes**: *Martian Obsidian*, *Midnight Glass*, *Cyberpunk Neon*, *Tokyo Night*, *Nordic Frost*, *Solar Ember*, and *Emerald Terminal* — switchable from the toolbar popover, `View → Dark Theme`, or `⌘,` Settings.
- **Visual Typing & Cursor Effects (Toggleable)**: 90fps smooth gliding cursor, cursor comet trail, subtle keystroke glow & micro-sparks, active line glow, 4 cursor shapes (*Bar*, *Bold Pill*, *Terminal Block*, *Underline*), and 3 blink styles (*Smooth Breathe*, *Classic Blink*, *Solid*).
- **Global UI Scale (85%–150%) & Monospace Font Picker**: One-click scale button (`%`) in the toolbar + `⌘+` / `⌘-` / `⌘0` shortcuts cleanly scale the entire IDE (sidebar, editor, execute tables, registers, console, tools, and dialogs) without layout breakage, paired with any installed macOS monospace font.
- **Dual Suggestions Modes (Smart IDE vs. Original MARS)**:
  - **Smart IDE (VS Code-style)**: Live static bug detection with wavy underlines, gutter badges, Problems popover, and 1-click Quick Fixes (misaligned `lw`/`sw`, `$zero` writes, `add`/`addi` & `la`/`li` mismatches, undefined/duplicate labels with typo suggestions, odd double FP registers, `$sp` imbalance, unsaved `$ra` across `jal`, missing syscall setup) plus context-aware opcode, directive, `$register`, and label completions.
  - **Original MARS**: Classic MARS opcode and directive popup suggestions with zero diagnostic squiggles.
- **Auto-Save Toggle & Native Editor**: Multi-tab editing, project folder browser, debounced Auto-Save (toolbar/tab-bar pill, `File → Auto-Save`, Settings), live MIPS syntax highlighting, pixel-aligned line-number & diagnostic gutter, auto-indent, Find & Replace (`⌘F` / `⌘G` / `⇧⌘G`), Go to Line (`⌘L`), starter templates, and Print (`⌘P`).
- **Complete Execute Debugger**:
  - Text Segment disassembly (breakpoints, click-to-jump, toggle/clear all, delay-slot highlighting, editable machine code for self-modifying code, Program Arguments `$a0/$a1`).
  - Data Segment 16×8 hex/decimal/ASCII grid with all 8 base address presets (`.data`, `$gp`, `$sp`, `heap`, `.extern`, `.kdata`, `MMIO`, `.text`), prev/next paging, jump-to-address, inline cell editing, and live write auto-paging/highlighting.
  - Optional Labels (Symbol Table) pane with sorting, filtering, and click-to-jump.
  - Registers Inspector: General Purpose (`$zero`–`$ra`, `pc`, `hi`, `lo`), Coprocessor 1 (`$f0`–`$f31` float & double pairs + 8 editable Condition Flags), and Coprocessor 0 (`vaddr`, `status`, `cause`, `epc`), with quick `HEX`/`DEC` toggle and inline editing.
  - Run speed control (0.05 inst/s to Unlimited), Step, Backstep, Pause, Stop, Reset, and all classic MARS function-key bindings (`F1`, `F3`, `F5`, `F7`, `F8`, `F9`, `F11`, `F12`).
- **All Syscalls & Memory Dump Formats**: Inline Run I/O stdin + optional native Popup Input sheets (syscalls 5, 6, 7, 8, 12), native Liquid Glass Confirm/Input/Message dialogs (syscalls 50–59), file I/O, MIDI audio, and all 6 active MARS 4.5 Dump Memory formats (`HexText`, `Binary`, `BinaryText`, `AsciiText`, `IntelHex`, `SegmentWindow`).
- **All MARS Settings**: Native `⌘,` Settings window + quick-toggle menu covering all 21 MARS preferences, Exception Handler selection, and all 3 Memory Configurations (`Default`, `CompactDataAtZero`, `CompactTextAtZero`).
- **Native Hardware & Telemetry Tools + Classic MARS Tools**:
  - Native Liquid Glass **Bitmap Display**, **Keyboard & Display MMIO Simulator**, **Digital Lab Sim** (7-segment LEDs + hex keypad), **Floating Point Representation** (interactive IEEE 754 bit inspector), **Instruction Counter & Statistics**, **Data Cache Simulator**, and **Memory Reference Visualization**.
  - Dynamic discovery & one-click launch of classic `MarsTool` extensions (**MIPS X-Ray**, **BHT Simulator**, **Mars Bot**, **ScavengerHunt**, **Screen Magnifier**, **Intro to Tools**, etc.) connected to the same live MARS engine.
- **Built-in Help & MIPS Reference**: Searchable Basic Instructions (155), Extended/Pseudo Instructions (388), Directives (20), Operand Key, plus all official MARS HTML guides (Syscalls, Macros, Exceptions, IDE, Debugging, Limits, History, Bug Reporting, Acknowledgements, License).

## Build & Install

```bash
# Build MARS.app bundle
./scripts/build_app.sh

# Create drag-to-Applications installer DMG (dist/MARS-macOS.dmg)
./scripts/create_dmg.sh

# Or install directly to /Applications/MARS.app
./scripts/install.sh
```
