# Features & Keyboard Shortcuts

MARS for macOS pairs a modified **MARS 4.5** MIPS engine with a native **macOS Liquid Glass** workspace.

---

## Editor & Smart IDE

- **Dual Suggestions Modes** (switchable in `View → Suggestions Mode` or Settings):
  - **Smart IDE (VS Code-style)**: Live static bug detection with wavy underlines, gutter badges, Problems popover, 1-click Quick Fixes, and context-aware completions for opcodes, directives, `$registers`, and labels. Built-in static checks catch:
    - Misaligned `lw` / `sw` offsets
    - Accidental writes to `$zero`
    - `add`/`addi` and `la`/`li` mismatches
    - Undefined or duplicate labels (with typo suggestions)
    - Odd double-precision floating-point register usage
    - `$sp` stack pointer imbalances
    - Unsaved `$ra` across `jal` calls
    - Missing syscall setup before `syscall`
  - **Original MARS**: Classic MARS opcode and directive popup suggestions with zero diagnostic squiggles.
- **Native MIPS Editor**:
  - Open a project folder with `⇧⌘O`. The sidebar lists the folder’s source files once and highlights the active file. Click a file to open it or return to its tab. Closing a tab leaves the file in the folder.
  - Use the tabs above the editor to switch between open files, including untitled files. The down arrow lists all tabs when they no longer fit. Right-click a tab to save, use **Save As**, copy its path, reveal it in Finder or close other tabs.
  - Debounced **Auto-Save** toggle (editor status bar, `File → Auto-Save`, or Settings)
  - Live MIPS syntax highlighting, same-symbol occurrence highlighting (`$reg`, labels, opcodes — ignoring comments & strings), pixel-aligned line numbers, hover-revealed breakpoint ghosts, live active-PC gutter arrow, and diagnostic gutter
  - Interactive status bar: click diagnostic counts to open the live Problems popover, click `PC` to jump in Execute view, click run speed in Execute, click tab size or memory map to open Settings when space permits, or click `Ln/Col` (with live selection count) for Go to Line (`⌘L`)
  - 1-click **Format** button (`Edit → Format Code` / `⇧⌘F`, or editor right-click menu) to align `.data` columns, `.eqv` constants, instruction opcodes, inline comments, indentation, and logical blank-line spacing without changing actual code (full `⌘Z` undo)
  - Auto-indent, Find & Replace (`⌘F` / `⌘G` / `⇧⌘G`), Go to Line (`⌘L`), starter templates (`⇧⌘N`), and Print (`⌘P`)

---

## Themes, Typing Effects & Display

### 7 All-Dark Liquid Glass Themes

Switch anytime from the toolbar theme popover, `View → Dark Theme`, or Settings (`⌘,`):

| Theme | Palette |
| --- | --- |
| **Martian Obsidian** | Graphite with warm ember accents |
| **Midnight Glass** | Refined Apple dark graphite with electric sapphire highlights |
| **Cyberpunk Neon** | Deep midnight indigo with synth magenta & neon cyan |
| **Tokyo Night** | Twilight indigo with calm periwinkle & peach tones |
| **Nordic Frost** | Crisp arctic charcoal with glacier cyan & aurora gold |
| **Solar Ember** | Warm espresso dark with ochre gold & terracotta accents |
| **Emerald Terminal** | Modern RISC workstation dark with luminous phosphor jade |

### Appearance and cursor effects

Open **Appearance & FX → Cursor & FX** in the toolbar or **Settings → Display & FX** (`⌘,`). Click in the preview or try **Type**, **Move**, **Jump**, and **Return**.

- **Classic** uses a blinking cursor with effects off. **Smooth** adds a short glide, a fading trail and small sparks. **Vivid** uses an elastic trail and syntax colors.
- Choose a bar, pill, block, frame or underline independently of the preset. The cursor can breathe, blink or stay solid.
- Open **Customize effects** to adjust the glow, movement, trail, keystrokes, active line and syntax colors. A brief marker shows where long jumps land. Returns and long jumps skip the glide across the text.
- macOS Reduce Motion suppresses animated effects. The Crystal, Balanced and Frosted glass styles also respect Reduce Transparency and Increase Contrast.

### Global UI Scale & Fonts

- **UI Scale (85%–150%)**: Adjust from the toolbar **Scale and Font** button or `⌘+` / `⌘-` / `⌘0` to scale the sidebar, editor, execute tables, registers, console, tools, and dialogs cleanly without layout breakage.
- **Monospace Font Picker**: Supports SF Mono plus any installed macOS fixed-pitch font (JetBrains Mono, Fira Code, Cascadia Code, Iosevka, Hack, Menlo, etc.).

---

## Execute Debugger & Registers Inspector

- **Text Segment Disassembly**:
  - Theme-matched syntax-colored Basic disassembly, breakpoints (hover-revealed ghost ring, toggle individual, toggle all `⌘T`, clear all `⌘K`), click-to-jump, and delay-slot highlighting
  - Editable machine code column for self-modifying code
  - Optional Program Arguments (`$a0` / `$a1`)
- **Data Segment**:
  - 16×8 hex / decimal / ASCII memory grid
  - All 8 base address presets: `.data`, `$gp`, `$sp`, `heap`, `.extern`, `.kdata`, `MMIO`, `.text`
  - Previous/next paging, jump-to-address, inline cell editing, and live auto-paging/highlighting on writes
- **Labels (Symbol Table)**: Optional toggleable pane with sorting, filtering, and click-to-jump.
- **Registers Inspector** (native Liquid Glass trailing `.inspector` panel, `⌥⌘I`):
  - **General Purpose**: `$zero`–`$ra`, `pc`, `hi`, `lo` with ABI group dividers and quick **All / Changed / Non-Zero** filter menu next to the search field
  - **Coprocessor 1 (FPU)**: `$f0`–`$f31` float & double pairs + 8 editable Condition Flags
  - **Coprocessor 0**: `vaddr`, `status`, `cause`, `epc`
  - Instant `HEX`/`DEC` toggle, changed-register highlighting, and inline editing with live multi-format Hex/Dec/32-bit Binary preview
- **Execution Controls**: Run speed slider (`0.05 inst/s` to `Unlimited`), Assemble, Go, Step, Backstep, Pause, Stop, and Reset.

---

## Syscalls, Memory Dumps & MARS Settings

- **Complete MARS 4.5 Syscall Support**:
  - Inline Run I/O console stdin + optional native Popup Input sheets (syscalls `5`, `6`, `7`, `8`, `12`)
  - Native Liquid Glass Confirm, Input, and Message dialogs (syscalls `50`–`59`)
  - File I/O and MIDI audio syscalls
- **Memory Dump Formats** (`File → Dump Memory…` / `⌘D`):
  - Supports all 6 active MARS 4.5 formats: `HexText`, `Binary`, `BinaryText`, `AsciiText`, `IntelHex`, `SegmentWindow`
- **All 21 MARS Settings** (`⌘,` Settings window + `MARS` quick-toggle menu):
  - Covers every MARS 4.5 preference (extended instructions, assemble on open, assemble all files in directory, warnings as errors, start at `main`, program arguments, delayed branching, self-modifying code, hex values/addresses, etc.)
  - Custom Exception Handler selection
  - All 3 Memory Configurations: `Default`, `CompactDataAtZero`, `CompactTextAtZero`

---

## Hardware Tools & Built-in Reference

### Native Liquid Glass Tools (`Tools` menu)

1. **Bitmap Display**
2. **Keyboard & Display MMIO**
3. **Digital Lab Sim** (7-segment LEDs + hex keypad)
4. **Floating Point Representation** (interactive IEEE 754 bit inspector)
5. **Instruction Counter & Statistics**
6. **Data Cache Simulator**
7. **Memory Reference Visualization**

### Classic MARS Tools

Dynamically discovers and launches classic Java `MarsTool` extensions (**MIPS X-Ray**, **BHT Simulator**, **Mars Bot**, **ScavengerHunt**, **Screen Magnifier**, **Intro to Tools**, etc.) connected to the same live MARS backend session.

### Built-in Help & Interactive Tour

- **MARS & MIPS Reference** (`⌘?` or `F1`): Searchable tables for Basic Instructions (155), Extended/Pseudo Instructions (388), Directives (20), Operand Key, plus all official MARS HTML guides (Syscalls, Macros, Exceptions, IDE, Debugging, Limits, History, Bug Reporting, Acknowledgements, License).
- **Quick Tour** walks through a short example on first launch. Choose a number, use **Assemble** (`F3` or `⌘B`), then **Run** (`F5` or `⌘R`) and read the result in **Run I/O**. Use Step (`F7`) and Backstep (`F8`) to inspect register changes. Assembly errors appear in **MARS Messages**.
- During the tour the toolbar and shortcuts control a practice preview. **Open Example** puts the program in a new tab for editing and execution. Replay the tour from **Help → Welcome & Quick Tour** (`⌥⌘?`).

---

## Keyboard Shortcuts

### File & Edit

| Action | Shortcut |
| --- | --- |
| New File / New from Template | `⌘N` / `⇧⌘N` |
| Open File / Open Project Folder | `⌘O` / `⇧⌘O` |
| Save / Save As / Save All | `⌘S` / `⇧⌘S` / `⌥⌘S` |
| Close Active Tab | `⌥⌘W` |
| Dump Memory | `⌘D` |
| Print | `⌘P` |
| Toggle Comment / Indent / Outdent | `⌘/` / `⌘]` / `⌘[` |
| Format Code | `⇧⌘F` |
| Find & Replace | `⌘F` |
| Find Next / Previous | `⌘G` / `⇧⌘G` |
| Go to Line | `⌘L` |

### View & Help

| Action | Shortcut |
| --- | --- |
| Switch to Edit / Execute View | `⌘1` / `⌘2` |
| Toggle Registers Inspector | `⌥⌘I` |
| Toggle Console Drawer | `⇧⌘Y` |
| Zoom In / Out / Reset Scale (100%) | `⌘+` / `⌘-` / `⌘0` |
| Settings | `⌘,` |
| MIPS & MARS Reference | `⌘?` or `F1` |
| Welcome & Quick Tour | `⌥⌘?` |

### Assemble, Run & Debug

| Action | macOS Shortcut | Classic MARS Key |
| --- | --- | --- |
| Assemble | `⌘B` | `F3` |
| Go (Run) | `⌘R` | `F5` |
| Step Forward | `⌘'` | `F7` |
| Backstep | `⇧⌘'` | `F8` |
| Pause | — | `F9` |
| Stop | `⌘.` | `F11` |
| Reset Simulator | `⇧⌘R` | `F12` |
| Clear All Breakpoints | `⌘K` | — |
| Toggle All Breakpoints | `⌘T` | — |

---

← [Back to README](../README.md) · [Install & Build Guide](./INSTALL.md) · [Architecture & Performance](./ARCHITECTURE.md)
