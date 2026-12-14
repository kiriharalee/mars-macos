<p align="center">
  <img src="assets/icon/AppIcon-1024.png" width="112" height="112" alt="MARS logo">
</p>

<h1 align="center">MARS</h1>

<p align="center">
  Write, run, and debug MIPS assembly on macOS and Windows.<br>
  MARS 4.5 and Java are built in.
</p>

> **Disclaimer**
>
> I built this unofficial version of MARS for fun as a side project. It comes as is, without warranty. Use it at your own risk, back up your work, and double-check important results. To the extent permitted by law, I’m not responsible for incorrect results, lost work, or other damage caused by using it.

## Download and install

**[Download for macOS](https://github.com/kiriharalee/mars-macos/releases/latest/download/MARS-macOS.dmg)** · Apple Silicon, macOS 26 or later<br>
Open the DMG and drag **MARS** into **Applications**.

**[Download for Windows](https://github.com/kiriharalee/mars-macos/releases/latest/download/MARS-Windows-x64.zip)** · Windows 10 (1809 or later) or 11, x64<br>
Right-click the ZIP, choose **Extract All**, then open **MARS.exe**. Keep the folder together.

<details>
<summary>Seeing a warning when you open MARS?</summary>

The Mac app is ad-hoc signed and the Windows app is unsigned. See the [macOS guide](docs/INSTALL.md) or [Windows guide](docs/WINDOWS.md) for first-launch help.

[Release notes](https://github.com/kiriharalee/mars-macos/releases/latest) · [SHA-256 checksums](https://github.com/kiriharalee/mars-macos/releases/latest/download/SHA256SUMS.txt)

</details>

## Work with a folder

Open a folder with **⇧⌘O** on Mac or **Ctrl+Shift+O** on Windows. Click a file in the sidebar to open it. Use the tabs above the editor to switch between open files. Closing a tab leaves the file in the folder.

[Mac workspace](docs/macos/Project.png) · [Windows workspace](docs/windows/Explorer.png)

## Try Fibonacci

1. Open **File → New from Template** and choose **Fibonacci Sequence** on Mac or **Fibonacci.asm** on Windows.
2. Click **Assemble** to see the instructions. Press **F7** to step forward or **F8** to undo a step.
3. Click **Run** (▶) or press **F5**. The sequence in **Run I/O** starts with **0, 1, 1, 2, 3, 5, 8…**

### macOS · Step through the code

The orange arrow marks the next instruction. Click in the margin to set a breakpoint, then run to pause there.

[![MARS on macOS paused in Fibonacci with a red breakpoint, the next instruction highlighted, and registers on the right](docs/macos/Fibonacci.png)](docs/macos/Fibonacci.png)

### Windows · See the result

The output appears just below your code. For the colors shown here, choose **Tokyo Night** under **Appearance**.

[![MARS on Windows in the Tokyo Night theme with Fibonacci.asm open and the sequence from 0 to 89 in Run I/O](docs/windows/Tokyo.png)](docs/windows/Tokyo.png)

🌅 **Try drawing a Martian sunset.** Open the **Bitmap Display Sunset** template on Mac or **Sunset.asm** on Windows and explore the bitmap display under **Tools**.

## Learn more

[Mac shortcuts and features](docs/FEATURES.md) · [Windows shortcuts and features](docs/WINDOWS.md) · [Windows gallery](docs/WINDOWS-GALLERY.md) · [Architecture](docs/ARCHITECTURE.md)

## License and credits

The original code in this project is available under the [MIT License](LICENSE). The simulator is based on [MARS 4.5](https://github.com/dpetersanderson/MARS) by Pete Sanderson and Kenneth Vollmar. See the [third-party notices](THIRD_PARTY.md) for the engine, Java runtime, and Windows dependencies.
