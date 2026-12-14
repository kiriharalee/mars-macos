# MARS for Windows

[Download MARS for Windows x64](https://github.com/kiriharalee/mars-macos/releases/latest/download/MARS-Windows-x64.zip) · [Windows screenshots](WINDOWS-GALLERY.md) · [Release checksums](https://github.com/kiriharalee/mars-macos/releases/latest/download/SHA256SUMS.txt)

## Install and run

1. Download the ZIP for a 64-bit Intel or AMD Windows PC. The target is Windows 10 version 1809 or newer, including Windows 11.
2. In File Explorer, choose **Extract All**. Pick a writable folder such as Documents.
3. Open the extracted **MARS** folder and launch **MARS.exe**. Keep the included runtime, backend and help files in that folder. You can pin the executable to Start.

No separate Java, Rust, WebView, package manager or administrator installation is required. The portable executable is unsigned. Windows may show a publisher warning. To check the downloaded ZIP, run this in PowerShell in the download folder and compare the result with the Windows entry in the release checksums.

```powershell
Get-FileHash .\MARS-Windows-x64.zip -Algorithm SHA256
```

To update, close MARS, extract the newer release into a new folder and start it. Save your own source files outside the app directory so you can delete old versions safely.

## What changed in v4.5.6

**Explorer** shows the project folder beside the editor and console. Open a folder with **Ctrl+Shift+O**, or use the left pane button in Edit to browse the current file’s folder. Type in **Filter files** to narrow the list. Enter opens the first match, and Escape clears the filter while typing. Click the refresh arrow to pick up changes from disk.

Open files live in the top tabs. Click a project file again to return to its existing tab. Closing a tab leaves the file in the folder. Hover over a tab to check the path, or use the down arrow when the tabs overflow.

In Execute, the arrow marks the next instruction even at a breakpoint. Click the circle or address to toggle the breakpoint. **Labels** can show all symbols, data labels or text labels. The register list groups related registers and highlights the program counter.

## What changed in v4.5.5

**Help → About MARS** now includes a side-project disclaimer. The ZIP includes expanded [third-party notices](../THIRD_PARTY.md) and an index of Rust dependencies under `licenses`.

## What changed in v4.5.4

The Windows editor now uses DirectWrite for text, with smaller line numbers and a narrower breakpoint gutter. The updated Martian Obsidian theme applies automatically if the original palette is unchanged. Edited and imported themes keep their saved colors.

The center toolbar groups the run controls. In narrow windows, Step and Backstep collapse to icons. Hover to see each command and shortcut. The three buttons beside run speed control Explorer, the console and Registers. Explorer is available in Edit. In Execute, widen the window if there is too little room for Registers.

## Try the debugger

Open **File → New from template → Fibonacci.asm** and press **F3**. In Execute, click a circle next to an instruction to set a breakpoint. Press **F5**, inspect the highlighted register values, then press **F7** and **F8** to step and backstep. Clear breakpoints with **Ctrl+K** and press **F5** to continue. The output ends in `34  55  89`.

For keyboard input, choose **Double.asm** and press **F5**. Enter `21` in Run I/O. You should see `Twice that is 42`. **Settings → Popup syscall input** switches to the Windows dialog for input.

| Task | Windows shortcut |
| --- | --- |
| New file or template | Ctrl+N or Ctrl+Shift+N |
| Open a file or folder | Ctrl+O or Ctrl+Shift+O |
| Next or previous tab | Ctrl+Tab or Ctrl+Shift+Tab |
| Save, Save As, close tab | Ctrl+S, Ctrl+Shift+S, Ctrl+W |
| Print or dump memory | Ctrl+P or Ctrl+D |
| Find, next, previous, replace all | Ctrl+F, Ctrl+G, Ctrl+Shift+G, Ctrl+H |
| Go to line or show problems and fixes | Ctrl+L or Ctrl+. |
| Toggle comment, indent, outdent | Ctrl+/, Ctrl+], Ctrl+[ |
| Format code | Ctrl+Shift+F |
| Edit or Execute | Ctrl+1 or Ctrl+2 |
| Registers or console | Ctrl+I or Ctrl+J |
| Appearance, zoom in, zoom out, reset zoom | Ctrl+comma, Ctrl+plus, Ctrl+minus, Ctrl+0 |
| Instruction reference | F1 |
| Assemble or run | F3 or F5 |
| Set or clear a source breakpoint | F6 |
| Step or backstep | F7 or F8 |
| Pause, stop, reset | F9, F11, F12 |

## Workspace

- Open UTF-8 files from the File menu, the project sidebar, File Explorer or the command line. Each editor tab keeps its own selection, scroll position and undo history. Auto-save is optional and applies to named files. Assembly saves changes to named files. Untitled programs assemble from scratch files.
- Click an editable register or memory word to change its value. Use the wheel over a table to scroll it. Click the region menu (for example **.data**) to switch memory regions, or click the address beside it to enter a word address. Use **Hex**, **Decimal** or **ASCII** to change how the data segment displays each word. Click **Labels** to show symbols when the text pane has enough room. Hiding the inspector makes more space.
- Use **Tools** for the live statistics, cache configuration, bitmap, memory map, digital lab, MMIO and IEEE 754 inspector. For the gradient example, choose **File → Bitmap gradient**, open **Tools → Hardware lab — Bitmap**, then press **F5**. Classic Java tools run in their own windows against the same engine.
- **Appearance → Theme Studio** edits palette colors. Create a copy, rename it or transfer a theme with MARS theme JSON. **Settings → Editor settings** contains the installed fixed-pitch font picker, indentation and completion options. **Settings → Cursor and typing effects** offers three presets and individual controls.
- On normal exit, the Windows interface stores saved tab paths, active file, project folder, recent files, panel visibility, speed and appearance in `%LOCALAPPDATA%\MARS-Windows\settings.json`. The MARS engine maintains its own options in Java user preferences. Save untitled tabs before exiting. The session restores files from disk, without resuming an executing program.

## Coming from macOS

| On macOS | On Windows |
| --- | --- |
| Quick Tour practice preview | Choose a number and press F3 or F5 to open the example in a new tab and use the real debugger. |
| Command shortcuts and inspector drawer | Use Ctrl shortcuts and the Registers button at the top right. |
| Run speed slider | Choose a speed in the top right, from 0.05 instructions per second to Unlimited. |
| Liquid Glass and typing effects | The Windows workspace uses opaque, themed panels. Use the cursor menu to change the shape, glow and trail. |
| Theme Studio | Import and export theme JSON to move palettes between machines. Other preferences stay on each machine. |
| MARS help viewer | F1 opens the searchable reference. The Help menu opens the bundled HTML guides in the default browser. |

## How the Windows port works

[Native Shell](https://nsh.dev/docs/rust/) hosts the Rust workspace, tour, inspector, debugger, tool panels and appearance views. The Windows backend draws with Direct2D and DirectWrite. The Win32 host coordinates DPI changes, menus, common dialogs, printing and embedded Scintilla controls. The package links Scintilla and the Rust runtime into the executable. Native Shell's optional JavaScript and WebView features are off.

The Windows shell uses the repository's MARS 4.5 assembler, simulator and syscall bridge. The bundled Temurin 21 runtime runs it as a local child process over private standard I/O. Programs run with the current user's file permissions. Only run source you trust.

Windows uses its own window chrome, shortcuts, dialogs, cursor effects and layout. The editor's Rust diagnostics and formatter are independent implementations. Assembly results come from MARS. Smart suggestions are heuristic, especially with macros and includes. The built-in bitmap view offers square grids of 8, 16, 32 or 64 pixels per side. The classic tools provide additional configurations.

## Build and verification

Use an x64 Visual Studio 2022 Developer PowerShell with the Desktop development with C++ workload, current stable Rust MSVC, Python 3, Git for Windows, and a Temurin 21 JDK in `JAVA_HOME`. From the repository root, run the following in PowerShell 7.

```powershell
rustup component add rust-docs
./windows/build.ps1
```

The build verifies downloaded Scintilla and ECJ archives, compiles the editor and the engine, builds the Rust application using Cargo.lock, and creates a stripped runtime with jlink. The ZIP is written to `dist/MARS-Windows-x64.zip`.

The [Windows workflow](../.github/workflows/windows.yml) tests the backend, source analysis, toolbar layout and palette upgrades, then runs the packaged app on a Windows Server 2022 desktop. The [UI harness](../windows/smoke.ps1) changes the test desktop resolution, drives mouse and keyboard input and saves captures. Run it on an isolated test desktop. The automated checks do not cover every printer, display scale, audio device, Windows version or third-party tool.
