import math
from PIL import Image, ImageDraw

SC = 4
RAIL = (0x10, 0x12, 0x16, 255)
IVORY = (0xF6, 0xF0, 0xE6, 255)
NAVY = (0x10, 0x23, 0x52, 255)
BLUE = (0x00, 0x4A, 0xEA, 255)

def outline(pts):
    """pts: [(x, y, r)] orthogonal polygon; returns a smooth point list (exact arcs, no seams)."""
    out = []
    n = len(pts)
    for i in range(n):
        px, py, _ = pts[i - 1]
        vx, vy, r = pts[i]
        nx, ny, _ = pts[(i + 1) % n]
        if r <= 0:
            out.append((vx, vy))
            continue
        lin = math.hypot(vx - px, vy - py)
        lout = math.hypot(nx - vx, ny - vy)
        din = ((vx - px) / lin, (vy - py) / lin)
        dout = ((nx - vx) / lout, (ny - vy) / lout)
        p1 = (vx - din[0] * r, vy - din[1] * r)
        c = (p1[0] + dout[0] * r, p1[1] + dout[1] * r)
        a1 = math.atan2(p1[1] - c[1], p1[0] - c[0])
        p2 = (vx + dout[0] * r, vy + dout[1] * r)
        a2 = math.atan2(p2[1] - c[1], p2[0] - c[0])
        da = a2 - a1
        while da > math.pi: da -= 2 * math.pi
        while da < -math.pi: da += 2 * math.pi
        for k in range(17):
            a = a1 + da * k / 16
            out.append((c[0] + r * math.cos(a), c[1] + r * math.sin(a)))
    return out

def glyphs(H, T, RB, RS, end=10):
    a = 1.3 * T
    mid = (H - T) / 2
    wF, wO, wC, wU, wS = 0.825 * H, 0.85 * H, 0.78 * H, 0.825 * H, 0.80 * H
    return {
        "F": (wF, [[(0, 0, RB), (wF, 0, RS), (wF, a, RS), (T, a, 0), (T, H, end), (0, H, end)]], []),
        "O": (wO, [[(0, 0, RB), (wO, 0, RS), (wO, H, RB), (0, H, RS)]],
              [[(T, T, RS * 0.5), (wO - T, T, RS * 0.5), (wO - T, H - T, RS * 0.5), (T, H - T, RS * 0.5)]]),
        "C": (wC, [[(0, 0, RB), (wC, 0, RS), (wC, T, RS), (T, T, 0), (T, H - T, 0), (wC, H - T, RS), (wC, H, RS), (0, H, RB)]], []),
        "U": (wU, [[(0, 0, RS), (T, 0, RS), (T, H - T, 0), (wU - T, H - T, 0), (wU - T, 0, RS), (wU, 0, RS), (wU, H, RB), (0, H, RB)]], []),
        "S": (wS, [[(0, 0, RB), (wS, 0, RS), (wS, T, RS), (T, T, 0), (T, mid, 0), (wS, mid, RS), (wS, H, RB), (0, H, RS),
                    (0, H - T, RS), (wS - T, H - T, 0), (wS - T, mid + T, 0), (0, mid + T, RS)]], []),
    }

def draw_glyph(img, x, y, polys, holes, color):
    layer = Image.new("L", img.size, 0)
    d = ImageDraw.Draw(layer)
    for p in polys:
        d.polygon([((x + px) * SC, (y + py) * SC) for px, py in outline(p)], fill=255)
    for p in holes:
        d.polygon([((x + px) * SC, (y + py) * SC) for px, py in outline(p)], fill=0)
    c = Image.new("RGBA", img.size, color)
    c.putalpha(layer)
    img.alpha_composite(c)

def badge(scale=0.80, gap=58, pad_x=110, pad_y=90, badge_round=0.36):
    H, T = 400, 94
    big = glyphs(H, T, 64, 18)
    h2, t2 = H * scale, T * scale
    rest = glyphs(h2, t2, min(t2 * 0.95, 64 * scale * 2.2), t2 * 0.47, end=t2 * 0.47)
    order = [("F", big)] + [(k, rest) for k in "OCUS"]
    total = sum(g[k][0] for k, g in order) + gap * scale * 4 + gap * 0.35
    W = int(total + 2 * pad_x)
    Hh = int(H + 2 * pad_y)
    img = Image.new("RGBA", (W * SC, Hh * SC), (0, 0, 0, 0))
    ImageDraw.Draw(img).rounded_rectangle([0, 0, W * SC, Hh * SC], radius=int(Hh * badge_round * SC), fill=IVORY)
    x = pad_x
    base = pad_y + H
    for i, (k, g) in enumerate(order):
        w, polys, holes = g[k]
        gh = H if i == 0 else h2
        draw_glyph(img, x, base - gh, polys, holes, NAVY)
        if i == 0:
            bar = Image.new("L", img.size, 0)
            ImageDraw.Draw(bar).rounded_rectangle([v * SC for v in (x + T + 20, pad_y + H * 0.40, x + T + 200, pad_y + H * 0.40 + T * 0.86)], radius=16 * SC, fill=255)
            bl = Image.new("RGBA", img.size, BLUE); bl.putalpha(bar)
            img.alpha_composite(bl)
        x += w + (gap * 0.35 + gap * scale if i == 0 else gap * scale)
    return img.resize((W, Hh), Image.LANCZOS)

b = badge()
tw = 640
b2 = b.resize((tw, int(b.height * tw / b.width)), Image.LANCZOS)
canvas = Image.new("RGBA", (tw + 120, b2.height + 120), RAIL)
canvas.alpha_composite(b2, (60, 60))
canvas.convert("RGB").save("/mnt/user-data/outputs/FOCUS-wordmark-badge.png")
# small sidebar-size check (about 200px wide like the rail)
small = b.resize((180, int(b.height * 180 / b.width)), Image.LANCZOS)
sc = Image.new("RGBA", (220, small.height + 40), RAIL); sc.alpha_composite(small, (20, 20))
sc.convert("RGB").save("/tmp/claude-0/s/960739766561/scratchpad/icon/badge_small.png")
print("ok")
