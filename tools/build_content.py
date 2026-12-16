"""Builds the Workshop content pack: models, materials and icons only (the Lua stays on the server, from GitHub).

Run from the addon folder:  python -I tools/build_content.py [path to gmad.exe]
Makes  release/neural-rack-content/  (addon.json + content) and  release/neural-rack-content.gma.
Upload the .gma with gmpublish (see README.md, "Workshop content pack").
"""
import json, os, shutil, subprocess, sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
OUT = os.path.join(ROOT, "release", "neural-rack-content")
GMA = os.path.join(ROOT, "release", "neural-rack-content.gma")
GMAD = sys.argv[1] if len(sys.argv) > 1 else os.path.join(os.environ.get("GMOD_DIR", r"C:\Program Files (x86)\Steam\steamapps\common\GarrysMod"), "bin", "gmad.exe")

# what goes in: (source folder, file filter)
PARTS = [
    ("models/nrack", lambda f: f.endswith((".mdl", ".vvd", ".phy", ".vtx"))),
    ("materials/nrack", lambda f: f.endswith((".vmt", ".vtf", ".png"))),
    ("materials/entities", lambda f: f.startswith("nrack_") and f.endswith(".png")),
]

ADDON = {
    "title": "Neural Rack - Content",
    "type": "servercontent",
    "tags": ["roleplay", "realism"],
    "ignore": ["*.psd", "*.tga", "*.smd", "*.qc", "*.py", "*.md", "*.txt"],
}


def make_tool_icon():
    """Q menu icon for the fiber point tool: the fiber point icon with a small plus badge."""
    src = os.path.join(ROOT, "materials", "entities", "nrack_fiberpoint.png")
    dst = os.path.join(ROOT, "materials", "entities", "nrack_pointtool.png")
    if not os.path.exists(src):
        return
    try:
        from PIL import Image, ImageDraw
    except ImportError:
        shutil.copyfile(src, dst)
        return
    im = Image.open(src).convert("RGBA")
    w, h = im.size
    d = ImageDraw.Draw(im)
    r = w // 6
    cx, cy = w - r - w // 16, h - r - h // 16
    d.ellipse((cx - r, cy - r, cx + r, cy + r), fill=(57, 181, 74, 255), outline=(255, 255, 255, 255), width=max(2, w // 64))
    t = max(3, r // 4)
    d.rectangle((cx - r // 2, cy - t // 2, cx + r // 2, cy + t // 2), fill=(255, 255, 255, 255))
    d.rectangle((cx - t // 2, cy - r // 2, cx + t // 2, cy + r // 2), fill=(255, 255, 255, 255))
    im.save(dst)


def main():
    make_tool_icon()
    if os.path.isdir(OUT):
        shutil.rmtree(OUT)
    n, size = 0, 0
    for rel, keep in PARTS:
        src = os.path.join(ROOT, rel)
        for dirpath, _, files in os.walk(src):
            for f in files:
                if not keep(f):
                    continue
                s = os.path.join(dirpath, f)
                d = os.path.join(OUT, os.path.relpath(s, ROOT))
                os.makedirs(os.path.dirname(d), exist_ok=True)
                shutil.copyfile(s, d)
                n, size = n + 1, size + os.path.getsize(s)
    with open(os.path.join(OUT, "addon.json"), "w", encoding="utf-8") as fh:
        json.dump(ADDON, fh, indent=4)
    print(f"{n} files, {size / 1048576:.1f} MB -> {OUT}")
    if not os.path.exists(GMAD):
        print("gmad.exe not found: pass its path to also build the .gma")
        return
    r = subprocess.run([GMAD, "create", "-folder", OUT, "-out", GMA], capture_output=True, text=True)
    print(r.stdout.strip()[-600:])
    if r.returncode != 0 or not os.path.exists(GMA):
        print(r.stderr.strip()[-600:])
        sys.exit("gmad failed")
    print(f"{GMA} ({os.path.getsize(GMA) / 1048576:.1f} MB)")


if __name__ == "__main__":
    main()
