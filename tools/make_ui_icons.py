"""Neural Rack app icons: thin rounded line icons (UniFi-console style) as white-on-transparent PNGs.

Run: python -I tools/make_ui_icons.py   ->   materials/nrack/ui/<name>.png (128 px) and <name>_<px>.png for each of SIZES
(the app draws the file matching the on-screen size 1:1, so small icons stay sharp; keep SIZES in step with components.lua)
Paths are SVG path data in a 24x24 box (commands M L H V C A Z, absolute and relative; no S/Q/T).
"""
import math, os, re
from PIL import Image, ImageDraw

STROKE = 1.75  # in 24-unit icon space
SS = 8         # supersampling
SIZES = (12, 14, 16, 18, 20, 22, 24, 26, 28, 32, 36, 40, 48, 64)

ICONS = {
    # nav
    "overview": "M4 4h6v6H4zM14 4h6v6h-6zM4 14h6v6H4zM14 14h6v6h-6z",
    "rack": "M5 3h14v18H5zM8 7h8M8 11h8M8 15h8",
    "servers": "M4 4h16v7H4zM4 13h16v7H4zM7.5 7.5h.01M7.5 16.5h.01M11 7.5h6M11 16.5h6",
    "ports": "M4 6h16v13H4zM8 19v-4h8v4M8.5 6v3M11 6v3M13 6v3M15.5 6v3",
    "topology": "M9 3h6v5H9zM3 16h6v5H3zM15 16h6v5h-6zM12 8v4M6 16v-4h12v4",
    "internet": "M3 12a9 9 0 1 0 18 0a9 9 0 1 0 -18 0zM3 12h18M12 3c3 3 3 15 0 18M12 3c-3 3-3 15 0 18",
    "power": "M13 3 5 14h6l-1 7 8-11h-6z",
    "contracts": "M6 3h9l4 4v14H6zM14 3v5h5M9 12h7M9 16h7",
    "security": "M12 3l8 3v6c0 5-3.5 7.5-8 9-4.5-1.5-8-4-8-9V6zM9 12l2 2 4-4",
    "pentest": "M3 5h18v14H3zM7 9l3 3-3 3M13 15h4",
    "settings": "M4 7h9M17 7h3M4 17h3M11 17h9M15 5v4M9 15v4",
    # devices
    "gateway": "M3 9h18v6H3zM6.5 12h.01M9.5 12h.01M14 12h4M12 9V5M9.5 6.5 12 4l2.5 2.5",
    "switch": "M2 9h20v6H2zM5 11v2M8 11v2M11 11v2M14 11v2M17.5 11v2",
    "firewall": "M3 5h18v14H3zM3 10h18M3 14.5h18M9 5v5M15 10v4.5M9 14.5V19",
    "server": "M5 3h14v18H5zM8 7h8M8 11h8M15.5 17h.01",
    "nas": "M6 3h12v18H6zM9 7h6M9 10h6M9 13h6M12 17.5h.01",
    "ups": "M3 8h16v8H3zM19 11h2v2h-2M11 9.5l-2 2.5h4l-2 2.5",
    "pdu": "M3 9h18v6H3zM6.5 12h.01M10 12h.01M13.5 12h.01M17 12h.01",
    "antenna": "M12 11v10M8 21h8M8.5 14a5 5 0 1 1 7 0M5.5 17a9 9 0 1 1 13 0M12 11h.01",
    "wallport": "M6 4h12v16H6zM9 10h6v6H9zM10.5 10V8.5M13.5 10V8.5",
    "cloud": "M7 18h10a4 4 0 0 0 .5-8 6 6 0 0 0-11.5 1.5A3.5 3.5 0 0 0 7 18z",
    "display": "M3 4h18v12H3zM8 20h8M12 16v4",
    # small
    "close": "M6 6l12 12M18 6 6 18",
    "check": "M5 12l5 5 9-10",
    "warning": "M12 4 2.5 20h19zM12 10v5M12 17.5h.01",
    "uplink": "M6 15l6-6 6 6",
    "chevron_right": "M9 6l6 6-6 6",
    "chevron_left": "M15 6l-6 6 6 6",
    "chevron_down": "M6 9l6 6 6-6",
    "plug": "M9 3v5M15 3v5M6 8h12v3a6 6 0 0 1-12 0zM12 17v4",
    "money": "M12 3v18M16.5 7.5c0-1.9-2-3-4.5-3c-2.5 0-4.5 1.1-4.5 3c0 1.9 2 2.7 4.5 3.5c2.5.8 4.5 1.6 4.5 3.5c0 1.9-2 3-4.5 3c-2.5 0-4.5-1.1-4.5-3",
    "info": "M3 12a9 9 0 1 0 18 0a9 9 0 1 0 -18 0zM12 11v5M12 8h.01",
}

TOKEN = re.compile(r"[MmLlHhVvCcAaZz]|-?(?:\d+\.?\d*|\.\d+)(?:e-?\d+)?")


def arc_points(x1, y1, rx, ry, phi, large, sweep, x2, y2, steps=48):
    """SVG endpoint arc -> points (SVG spec F.6.5)."""
    if rx == 0 or ry == 0:
        return [(x2, y2)]
    cp, sp = math.cos(math.radians(phi)), math.sin(math.radians(phi))
    dx, dy = (x1 - x2) / 2, (y1 - y2) / 2
    x1p, y1p = cp * dx + sp * dy, -sp * dx + cp * dy
    rx, ry = abs(rx), abs(ry)
    lam = x1p ** 2 / rx ** 2 + y1p ** 2 / ry ** 2
    if lam > 1:
        rx, ry = rx * math.sqrt(lam), ry * math.sqrt(lam)
    num = rx * rx * ry * ry - rx * rx * y1p * y1p - ry * ry * x1p * x1p
    den = rx * rx * y1p * y1p + ry * ry * x1p * x1p
    co = math.sqrt(max(0, num / den)) * (-1 if large == sweep else 1)
    cxp, cyp = co * rx * y1p / ry, -co * ry * x1p / rx
    cx, cy = cp * cxp - sp * cyp + (x1 + x2) / 2, sp * cxp + cp * cyp + (y1 + y2) / 2

    def ang(ux, uy, vx, vy):
        a = math.atan2(ux * vy - uy * vx, ux * vx + uy * vy)
        return a

    t1 = ang(1, 0, (x1p - cxp) / rx, (y1p - cyp) / ry)
    dt = ang((x1p - cxp) / rx, (y1p - cyp) / ry, (-x1p - cxp) / rx, (-y1p - cyp) / ry)
    if not sweep and dt > 0:
        dt -= 2 * math.pi
    elif sweep and dt < 0:
        dt += 2 * math.pi
    out = []
    for i in range(1, steps + 1):
        t = t1 + dt * i / steps
        x, y = rx * math.cos(t), ry * math.sin(t)
        out.append((cp * x - sp * y + cx, sp * x + cp * y + cy))
    return out


def parse(d):
    """Path data -> list of polylines (each a list of points)."""
    toks, i = TOKEN.findall(d), 0
    lines, cur, x, y, sx, sy, cmd = [], None, 0.0, 0.0, 0.0, 0.0, None

    def num():
        nonlocal i
        v = float(toks[i]); i += 1
        return v

    while i < len(toks):
        if re.match(r"[A-Za-z]", toks[i]):
            cmd = toks[i]; i += 1
        rel = cmd.islower()
        c = cmd.upper()
        if c == "Z":
            if cur:
                cur.append((sx, sy)); lines.append(cur); cur = None
            x, y = sx, sy
            continue
        if c == "M":
            nx, ny = num(), num()
            x, y = (x + nx, y + ny) if rel else (nx, ny)
            if cur: lines.append(cur)
            cur, sx, sy = [(x, y)], x, y
            cmd = "l" if rel else "L"  # extra pairs after M are lines
            continue
        if cur is None:
            cur = [(x, y)]
        if c == "L":
            nx, ny = num(), num()
            x, y = (x + nx, y + ny) if rel else (nx, ny); cur.append((x, y))
        elif c == "H":
            nx = num(); x = x + nx if rel else nx; cur.append((x, y))
        elif c == "V":
            ny = num(); y = y + ny if rel else ny; cur.append((x, y))
        elif c == "C":
            p = [num() for _ in range(6)]
            if rel: p = [p[0] + x, p[1] + y, p[2] + x, p[3] + y, p[4] + x, p[5] + y]
            for s in range(1, 25):
                t = s / 24; u = 1 - t
                cur.append((u**3 * x + 3*u*u*t * p[0] + 3*u*t*t * p[2] + t**3 * p[4],
                            u**3 * y + 3*u*u*t * p[1] + 3*u*t*t * p[3] + t**3 * p[5]))
            x, y = p[4], p[5]
        elif c == "A":
            rx, ry, phi, large, sweep, nx, ny = num(), num(), num(), num(), num(), num(), num()
            if rel: nx, ny = x + nx, y + ny
            cur.extend(arc_points(x, y, rx, ry, phi, int(large), int(sweep), nx, ny))
            x, y = nx, ny
    if cur: lines.append(cur)
    return lines


def render(d, size):
    big = size * SS
    k = big / 24
    w = STROKE * k
    img = Image.new("L", (big, big), 0)
    dr = ImageDraw.Draw(img)
    for line in parse(d):
        pts = [(px * k, py * k) for px, py in line]
        if len(pts) > 1:
            dr.line(pts, fill=255, width=max(1, round(w)))
        for px, py in pts:  # round joins and caps
            dr.ellipse((px - w / 2, py - w / 2, px + w / 2, py + w / 2), fill=255)
    alpha = img.resize((size, size), Image.LANCZOS)
    out = Image.new("RGBA", (size, size), (255, 255, 255, 0))
    out.putalpha(alpha)
    return out


def main():
    root = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
    dst = os.path.join(root, "materials", "nrack", "ui")
    os.makedirs(dst, exist_ok=True)
    for name, d in ICONS.items():
        render(d, 128).save(os.path.join(dst, name + ".png"))
        for px in SIZES:
            # GMod resizes non-power-of-two textures (blurring them), so the icon sits top-left in a 16/32/64 canvas
            pot = 16
            while pot < px: pot *= 2
            canvas = Image.new("RGBA", (pot, pot), (255, 255, 255, 0))
            canvas.paste(render(d, px), (0, 0))
            canvas.save(os.path.join(dst, "%s_%d.png" % (name, px)))
    # self-check: every icon has ink and nothing touches the border (would mean a broken path)
    for name in ICONS:
        a = Image.open(os.path.join(dst, name + ".png")).getchannel("A")
        assert a.getbbox(), name + " is empty"
        l, t, r, b = a.getbbox()
        assert l > 0 and t > 0 and r < 128 and b < 128, name + " is clipped"
    print(len(ICONS), "icons ->", dst)


if __name__ == "__main__":
    main()
