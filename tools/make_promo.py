"""Workshop icon (512x512 JPG) and GitHub banner (1280x640 PNG) from an in-game hero shot.

Run from the addon folder:  python -I tools/make_promo.py [hero.png]
Default hero shot: modelsrc/preview/hero_raw.png (a 1920x1080 screenshot of a loaded rack).
Writes release/workshop_icon.jpg and docs/banner.png.
"""
import os, sys
from PIL import Image, ImageDraw, ImageFilter, ImageFont

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
HERO = sys.argv[1] if len(sys.argv) > 1 else os.path.join(ROOT, "modelsrc", "preview", "hero_raw.png")
FONT = os.path.join(ROOT, "design", "fonts")
ACCENT = (124, 77, 255)


def font(name, size): return ImageFont.truetype(os.path.join(FONT, name), size)


def shade(im, top=0.0, bottom=0.85):
    """Darkens towards the bottom so the title reads on any background."""
    w, h = im.size
    grad = Image.new("L", (1, h))
    for y in range(h):
        t = y / (h - 1)
        grad.putpixel((0, y), int(255 * (top + (bottom - top) * max(0.0, (t - 0.45) / 0.55) ** 1.4)))
    black = Image.new("RGB", (w, h), (10, 11, 14))
    return Image.composite(black, im, grad.resize((w, h)))


def vignette(im, strength=0.55):
    w, h = im.size
    mask = Image.new("L", (w, h), 0)
    ImageDraw.Draw(mask).ellipse((-w * 0.25, -h * 0.25, w * 1.25, h * 1.25), fill=255)
    mask = mask.filter(ImageFilter.GaussianBlur(w // 6))
    dark = Image.new("RGB", (w, h), (8, 9, 12))
    return Image.composite(im, Image.blend(im, dark, strength), mask)


def title(im, x, y, size, sub=None, subsize=None):
    d = ImageDraw.Draw(im)
    f = font("Roboto-Bold.ttf", size)
    d.rectangle((x, y + size * 0.12, x + max(4, size // 10), y + size * 1.05), fill=ACCENT)
    tx = x + size // 10 + size // 4
    d.text((tx, y), "NEURAL RACK", font=f, fill=(245, 246, 248))
    if sub:
        d.text((tx + 2, y + size * 1.15), sub, font=font("Roboto-Medium.ttf", subsize), fill=(190, 194, 202))


def main():
    hero = Image.open(HERO).convert("RGB")
    W, H = hero.size
    os.makedirs(os.path.join(ROOT, "release"), exist_ok=True)
    os.makedirs(os.path.join(ROOT, "docs"), exist_ok=True)

    # Workshop icon: a square around the rack, title at the bottom
    s = int(H * 0.72)
    cx, cy = int(W * 0.47), int(H * 0.47)
    sq = hero.crop((cx - s // 2, cy - s // 2, cx + s // 2, cy + s // 2)).resize((512, 512), Image.LANCZOS)
    sq = shade(vignette(sq), bottom=0.9)
    title(sq, 30, 404, 52, "Server racks · hosting · networking", 20)
    sq.save(os.path.join(ROOT, "release", "workshop_icon.jpg"), quality=92)

    # GitHub banner: 2:1, dark title panel on the left, the rack on the right fading into it
    bw, bh = 1280, 640
    ban = Image.new("RGB", (bw, bh), (10, 11, 14))
    s = int(H * 0.8)
    rack = hero.crop((cx - s // 2, cy - s // 2, cx + s // 2, cy + s // 2)).resize((bh, bh), Image.LANCZOS)
    rack = vignette(rack, 0.45)
    fade = Image.new("L", (bh, 1))
    for x in range(bh):
        fade.putpixel((x, 0), int(255 * min(1.0, x / (bh * 0.45)) ** 1.5))
    ban.paste(rack, (bw - bh, 0), fade.resize((bh, bh)))
    title(ban, 70, 220, 84, "Build server racks, cable them up, host for money", 28)
    ImageDraw.Draw(ban).text((70 + 84 // 10 + 21, 372), "Garry's Mod · DarkRP · Sandbox", font=font("Roboto-Regular.ttf", 24), fill=(140, 146, 156))
    ban.save(os.path.join(ROOT, "docs", "banner.png"))
    print("release/workshop_icon.jpg, docs/banner.png")


if __name__ == "__main__":
    main()
