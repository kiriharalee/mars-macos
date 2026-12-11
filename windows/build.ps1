# Run in a VS 2022 x64 Developer PowerShell with Temurin 21, Rust MSVC, Python and Git Bash.
$ErrorActionPreference = 'Stop'
Set-Location "$PSScriptRoot/.."
function Check-Exit { if ($LASTEXITCODE -ne 0) { throw "Command failed ($LASTEXITCODE)" } }
function Fetch-Verified($url, $file, $hash) {
    if (!(Test-Path $file)) { Invoke-WebRequest $url -OutFile $file }
    if ((Get-FileHash $file).Hash -ne $hash) { throw "Unexpected hash for $file" }
}
New-Item -Force -ItemType Directory .build-tools | Out-Null
Fetch-Verified https://www.scintilla.org/scintilla554.zip .build-tools/scintilla.zip cce59d2b0406f09679472890dc7aa86682feb2ecb2843933a6525b3c834726b9
Fetch-Verified https://repo.maven.apache.org/maven2/org/eclipse/jdt/ecj/3.26.0/ecj-3.26.0.jar .build-tools/ecj.jar ac0ba5876eaf7ebb47749a0d1be179c51f194b9dd0b875d1c09e1b530f5a2db5
if (!(Test-Path MARS)) {
    git clone https://github.com/dpetersanderson/MARS.git MARS
    Check-Exit
    git -C MARS checkout ac3d34ea65c3b8349c4f6c00306bade9e3fec5c9
    Check-Exit
}
& "$env:ProgramFiles/Git/bin/bash.exe" backend/build_backend.sh
Check-Exit

if (!(Test-Path .build-tools/scintilla/bin/libscintilla.lib)) {
    Expand-Archive .build-tools/scintilla.zip .build-tools -Force
    Push-Location .build-tools/scintilla/win32
    try {
        nmake -f scintilla.mak 'CXXNDEBUG=-O2 -MT -DNDEBUG' '..\bin\libscintilla.lib'
        Check-Exit
    } finally { Pop-Location }
}
Push-Location windows
try {
    New-Item -Force -ItemType Directory target | Out-Null
    python icon.py
    Check-Exit
    rc /nologo mars.rc
    Check-Exit
    $env:RUSTFLAGS = '-C target-feature=+crt-static'
    rustc --edition=2021 --test src/source.rs -o target/source-tests.exe
    Check-Exit
    ./target/source-tests.exe
    Check-Exit
    cargo build --locked --release
    Check-Exit
} finally { Pop-Location }

$out = "dist/windows/MARS"
if (Test-Path $out) { Remove-Item -Recurse -Force $out }
New-Item -ItemType Directory "$out/licenses" -Force | Out-Null
Copy-Item windows/target/release/MARS.exe, MarsApp/Resources/mars-backend.jar, LICENSE, windows/ReadMe.txt $out
Copy-Item -Recurse windows/examples, MARS/help $out
Copy-Item windows/NativeShell-LICENSE.txt, MARS/MARSlicense.txt "$out/licenses/"
python windows/notices.py "$out/licenses"
Check-Exit
Copy-Item .build-tools/scintilla/License.txt "$out/licenses/Scintilla.txt"
$deps = (cargo metadata --manifest-path windows/Cargo.toml --filter-platform x86_64-pc-windows-msvc --locked --format-version 1 | ConvertFrom-Json).packages
Check-Exit
foreach ($dep in $deps) {
    if ($dep.name -eq 'mars-windows') { continue }
    $dir = Split-Path $dep.manifest_path
    $licenses = Get-ChildItem $dir -Filter 'LICENSE*' -File
    foreach ($file in $licenses) { Copy-Item $file.FullName "$out/licenses/$($dep.name)-$($file.Name).txt" }
}
& "$env:JAVA_HOME/bin/jlink.exe" --add-modules java.desktop,java.logging,java.prefs --strip-debug --no-header-files --no-man-pages --compress=zip-6 --output "$out/runtime"
Check-Exit
$env:PYTHONUTF8 = '1'
python scripts/verify_backend.py --java "$out/runtime/bin/java.exe" "$out/mars-backend.jar"
Check-Exit
Get-ChildItem "$out/licenses" -File | ForEach-Object { $_.LastWriteTime = [DateTime]::Now }
Compress-Archive -Path $out -DestinationPath dist/MARS-Windows-x64.zip -Force
Get-FileHash dist/MARS-Windows-x64.zip
