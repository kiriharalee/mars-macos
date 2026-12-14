"""Collect Rust notices for the Windows build, including workspace licenses."""
import json
from pathlib import Path
import shutil
import subprocess
import sys

out = Path(sys.argv[1])
metadata = subprocess.check_output([
    "cargo", "metadata", "--manifest-path", "windows/Cargo.toml", "--locked",
    "--filter-platform", "x86_64-pc-windows-msvc", "--format-version", "1",
])
index = []
required = set()
for package in json.loads(metadata)["packages"]:
    name, version = package["name"], package["version"]
    if name == "mars-windows":
        continue
    directory = Path(package["manifest_path"]).parent
    key = f"{name}-{version}"
    files = []
    for path in sorted(directory.iterdir()):
        if path.is_file() and path.name.lower().startswith(("license", "notice", "copying", "copyright")):
            filename = f"{key}-{path.name}.txt"
            shutil.copyfile(path, out / filename)
            files.append(filename)

    # These crates omit the workspace's license from the registry archive.
    if not files:
        fallback = Path("windows/licenses") / f"{key}.txt"
        if fallback.is_file():
            shutil.copyfile(fallback, out / fallback.name)
            files.append(fallback.name)
        elif name.startswith("nsh-") and version == "0.9.0":
            files.append("NativeShell-LICENSE.txt")
        elif name in ("rust-i18n-macro", "rust-i18n-support"):
            files.append(f"rust-i18n-{version}-LICENSE.txt")
        elif key == "mac-0.1.1":
            # Jonathan Reem's mac crate offers MIT or Apache-2.0.
            files.append("Apache-2.0.txt")
        else:
            raise RuntimeError(f"Missing license for {key}")

    required.update(files)
    index.append(f"{key} ({package['license']})\n{package['repository'] or ''}\n" + ", ".join(files))
    if key == "mac-0.1.1":
        index[-1] += "\nAuthor: Jonathan Reem. Distributed under Apache-2.0."

for filename in required:
    if not (out / filename).stat().st_size:
        raise RuntimeError(f"Empty license file: {filename}")
(out / "Rust-dependencies.txt").write_text("\n\n".join(sorted(index)) + "\n", encoding="utf-8")
print(f"Collected notices for {len(index)} Rust dependencies.")
