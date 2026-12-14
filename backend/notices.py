"""Keep upstream file-specific notices alongside the packaged MARS license."""
from pathlib import Path
import re
import sys

root = Path(__file__).resolve().parents[1] / "MARS"
headers = {}
for path in sorted((root / "mars").rglob("*.java")):
    source = path.read_text(encoding="utf-8", errors="replace")
    for block in re.findall(r"/\*.*?\*/", source, re.S):
        if "copyright" in block.lower():
            headers.setdefault(block.strip(), []).append(path.relative_to(root).as_posix())
            break
with (Path(sys.argv[1]) / "MARS-credits.txt").open("w", encoding="utf-8") as file:
    print("MARS 4.5 by Pete Sanderson and Kenneth Vollmar", file=file)
    print("https://github.com/dpetersanderson/MARS/tree/ac3d34ea65c3b8349c4f6c00306bade9e3fec5c9", file=file)
    print("This distribution adds a custom interface, simulator and I/O hooks.", file=file)
    for header, names in headers.items():
        print("\n" + ", ".join(names), header, sep="\n", file=file)
