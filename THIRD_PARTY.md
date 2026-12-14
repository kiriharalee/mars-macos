# Third-party notices

This independent project uses the following components under their own terms.
On macOS, choose **About MARS → Show Licenses** to open
`MARS.app/Contents/Resources/licenses`. On Windows, open the `licenses`
folder beside `MARS.exe`. Both packages also include `runtime/legal`.

## MARS 4.5

Copyright (c) 2003-2013, Pete Sanderson and Kenneth Vollmar.
See the [upstream MIT notice](https://github.com/dpetersanderson/MARS/blob/ac3d34ea65c3b8349c4f6c00306bade9e3fec5c9/MARSlicense.txt)
and the copy in `licenses/MARSlicense.txt`. Individual files have additional
copyright dates and contributors.

This adaptation changes simulation, file and console I/O, and system calls,
and adds a bridge to the native interfaces. The packages include
`MARS-credits.txt` with file-specific notices, including those for the jEdit
syntax package. The JAR also contains these credits under `META-INF`.

## Eclipse Temurin 21

The app launches a separate, reduced OpenJDK runtime built with `jlink`.
See `runtime/legal/java.base/LICENSE` for GPL version 2 and the Classpath
Exception where specified, `ASSEMBLY_EXCEPTION` for the assembly exception,
and the module directories for additional terms and notices.

The [release downloads](https://github.com/kiriharalee/mars-macos/releases)
for version 4.5.6 include the matching Eclipse Adoptium source archive for
[Temurin 21.0.13.1+2](https://github.com/adoptium/temurin21-binaries/releases/tag/jdk-21.0.13.1%2B2).
The runtime packaging commands are in `scripts/build_runtime.sh` and
`windows/build.ps1`.

## Windows components

- Native Shell 0.9.0 by Longbridge uses Apache-2.0. See `NativeShell-LICENSE.txt`.
- Scintilla 5.5.4 by Neil Hodgson uses the [Scintilla license](https://www.scintilla.org/License.txt).
  The ZIP includes the full notice in `Scintilla.txt`.
- See `COPYRIGHT-library.html` for the Rust standard library and
  `Rust-dependencies.txt` for the crate versions, upstream repositories,
  license choices and accompanying license files. The build reads the locked
  dependency graph and includes workspace notices for crates that omit them
  from their published packages.
