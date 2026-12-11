"""Wrap the existing PNG in an ICO container using Windows' built-in PNG support."""
import struct
import subprocess
from pathlib import Path

subprocess.run(["powershell", "-NoProfile", "-Command", """
Add-Type -AssemblyName System.Drawing
$img = [Drawing.Image]::FromFile((Resolve-Path ../assets/icon/AppIcon-1024.png))
foreach ($n in 16,24,32,48,64,128,256) {
    $scaled = [Drawing.Bitmap]::new($img, $n, $n)
    $scaled.Save("target/icon$n.png", [Drawing.Imaging.ImageFormat]::Png)
    $scaled.Dispose()
}
$img.Dispose()
"""], check=True, cwd=Path(__file__).parent)
sizes = [16, 24, 32, 48, 64, 128, 256]
entries = bytearray(struct.pack('<HHH', 0, 1, len(sizes)))
images = bytearray()
for n in sizes:
    data = Path(f'target/icon{n}.png').read_bytes()
    entries.extend(struct.pack('<BBBBHHII', n % 256, n % 256, 0, 0, 1, 32,
                               len(data), 6 + 16 * len(sizes) + len(images)))
    images.extend(data)
Path('target/mars.ico').write_bytes(entries + images)
