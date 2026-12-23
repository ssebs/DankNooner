"""Render a trailer shot's autoplay clip to tmp/<shot>.gif. Usage: render_gif.py shot_stunt_city"""

import re
import subprocess
import sys
from pathlib import Path

FPS = 20
WIDTH = 640

root = Path(__file__).resolve().parents[2]
shot = sys.argv[1]
avi = root / "tmp" / f"{shot}.avi"
gif = avi.with_suffix(".gif")
settings = (root / ".vscode" / "settings.json").read_text(encoding="utf-8")
godot = re.search(r'"godotTools\.editorPath\.godot4":\s*"([^"]+)"', settings)[1].replace("\\\\", "\\")

avi.parent.mkdir(exist_ok=True)
# Drop the last render, or a failed one would quietly convert it again
avi.unlink(missing_ok=True)
subprocess.run(
    [godot, "--path", root, "--resolution", "1280x720", "--write-movie", avi,
     f"res://scripts/trailer/{shot}.tscn"],
    check=True,
)
# One palette for the whole clip, so colors don't flicker
filters = (
    f"fps={FPS},scale={WIDTH}:-1:flags=lanczos,split[a][b];"
    "[a]palettegen=stats_mode=diff[p];[b][p]paletteuse=dither=bayer:bayer_scale=4"
)
subprocess.run(
    ["ffmpeg", "-y", "-loglevel", "error", "-i", avi, "-filter_complex", filters, gif], check=True
)
print(f"{gif} ({gif.stat().st_size / 1e6:.1f} MB)")
