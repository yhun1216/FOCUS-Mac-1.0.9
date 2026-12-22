import math
from PIL import Image, ImageDraw, ImageFilter

S = 1024
SC = 4

def rrect_mask(inset=100, radius=0.2237):
    big = S * SC
    m = Image.new("L", (big, big), 0)
    d = ImageDraw.Draw(m)
    side = (S - 2 * inset) * SC
    d.rounded_rectangle((inset * SC, inset * SC, inset * SC + side, inset * SC + side), radius=int(side * radius), fill=255)
    return m.resize((S, S), Image.LANCZOS)

def grad(top, bottom):
    g = Image.new("RGB", (1, 256))
    for y in range(256):
        t = y / 255
        g.putpixel((0, y), tuple(int(top[i] + (bottom[i] - top[i]) * t) for i in range(3)))
    return g.resize((S, S))

def base(top, bottom):
    mask = rrect_mask()
    icon = Image.new("RGBA", (S, S), (0, 0, 0, 0))
    sh = Image.new("RGBA", (S, S), (0, 0, 0, 255))
    sh.putalpha(mask.filter(ImageFilter.GaussianBlur(22)).point(lambda v: int(v * 0.28)))
    icon.alpha_composite(sh, (0, 16))
    body = Image.new("RGBA", (S, S), (0, 0, 0, 0))
    body.paste(grad(top, bottom).convert("RGBA"), (0, 0), mask)
    icon.alpha_composite(body)
    return icon

def layer():
    img = Image.new("RGBA", (S * SC, S * SC), (0, 0, 0, 0))
    return img, ImageDraw.Draw(img)

def put(icon, img):
    icon.alpha_composite(img.resize((S, S), Image.LANCZOS))

def R(*v):
    return [x * SC for x in v]

WHITE = (255, 255, 255, 255)
COBALT = (0x3D, 0x72, 0xF0, 255)
MINT = (0x5F, 0xD4, 0x9E, 255)
INK = (0x16, 0x1A, 0x20, 255)

# 1 · Viewfinder: corner brackets + center dot (dark)
def v1():
    icon = base((0x22, 0x25, 0x2C), (0x0E, 0x10, 0x14))
    img, d = layer()
    c, half, arm, w = 512, 230, 120, 40
    for sx in (-1, 1):
        for sy in (-1, 1):
            x = c + sx * half
            y = c + sy * half
            d.rectangle(R(min(x, x - sx * arm), min(y, y - sy * w) if sy > 0 else y, max(x, x - sx * arm), max(y, y - sy * w) if sy > 0 else y + w), fill=WHITE)
            d.rectangle(R(min(x, x - sx * w) if sx > 0 else x, min(y, y - sy * arm), max(x, x - sx * w) if sx > 0 else x + w, max(y, y - sy * arm)), fill=WHITE)
    d.ellipse(R(c - 78, c - 78, c + 78, c + 78), fill=COBALT)
    put(icon, img)
    return icon

# 2 · Timetable blocks (cobalt)
def v2():
    icon = base((0x41, 0x76, 0xF3), (0x1F, 0x48, 0xC4))
    img, d = layer()
    x0, h, gap = 270, 104, 46
    y = 512 - (3 * h + 2 * gap) / 2
    d.rectangle(R(x0, y, x0 + 300, y + h), fill=WHITE)
    y += h + gap
    d.rectangle(R(x0 + 120, y, x0 + 484, y + h), fill=WHITE)
    y += h + gap
    d.rectangle(R(x0 + 40, y, x0 + 220, y + h), fill=MINT)
    d.rectangle(R(x0 + 236, y, x0 + 400, y + h), fill=(255, 255, 255, 110))
    put(icon, img)
    return icon

# 3 · Week grid with today highlighted (white)
def v3():
    icon = base((0xFF, 0xFF, 0xFF), (0xEC, 0xEF, 0xF3))
    img, d = layer()
    n, cell, gap = 4, 96, 26
    total = n * cell + (n - 1) * gap
    x0 = 512 - total / 2
    y0 = 512 - total / 2
    for r in range(n):
        for c in range(n):
            x = x0 + c * (cell + gap)
            y = y0 + r * (cell + gap)
            color = (0xD5, 0xDA, 0xE2, 255)
            if (r, c) in ((1, 2),):
                color = COBALT
            elif (r, c) in ((0, 0), (0, 1), (0, 2), (0, 3), (1, 0), (1, 1)):
                color = INK
            d.rectangle(R(x, y, x + cell, y + cell), fill=color)
    put(icon, img)
    return icon

# 4 · Focus beam: sharp ring segment + dot (dark navy)
def v4():
    icon = base((0x1B, 0x2A, 0x5E), (0x0C, 0x13, 0x2E))
    img, d = layer()
    c, r, w = 512, 250, 54
    d.arc(R(c - r, c - r, c + r, c + r), start=-90, end=180, fill=WHITE, width=w * SC)
    d.ellipse(R(c - 70, c - 70, c + 70, c + 70), fill=MINT)
    put(icon, img)
    return icon

imgs = [v1(), v2(), v3(), v4()]
for i, im in enumerate(imgs, 1):
    im.save(f"v3_{i}.png")
sheet = Image.new("RGBA", (S * 4 + 100, S + 40), (232, 233, 236, 255))
for i, im in enumerate(imgs):
    sheet.alpha_composite(im, (20 + i * (S + 20), 20))
sheet.convert("RGB").resize(((S * 4 + 100) // 2, (S + 40) // 2), Image.LANCZOS).save("v3_sheet.png")
print("ok")
import sys
from PIL import Image, ImageDraw, ImageFilter
exec(open("v3.py").read().split("# 1 · Viewfinder")[0])

NAVY = (0x10, 0x23, 0x52, 255)
BLUE = (0x00, 0x4A, 0xEA, 255)

def shape_mask(rects, corners, fillets):
    big = S * SC
    m = Image.new("L", (big, big), 0)
    d = ImageDraw.Draw(m)
    for (x1, y1, x2, y2) in rects:
        d.rectangle(R(x1, y1, x2, y2), fill=255)
    # convex corners: (x, y, r, sx, sy) where (x,y) is the corner point and sx/sy point inward
    for (x, y, r, sx, sy) in corners:
        xa, xb = sorted((x, x + sx * r))
        ya, yb = sorted((y, y + sy * r))
        d.rectangle(R(xa, ya, xb, yb), fill=0)
        cx, cy = x + sx * r, y + sy * r
        start = {(1, 1): 180, (-1, 1): 270, (-1, -1): 0, (1, -1): 90}[(sx, sy)]
        d.pieslice(R(cx - r, cy - r, cx + r, cy + r), start, start + 90, fill=255)
    # concave fillets: (x, y, r, sx, sy) corner of the notch, sx/sy point into the empty side
    for (x, y, r, sx, sy) in fillets:
        xa, xb = sorted((x, x + sx * r))
        ya, yb = sorted((y, y + sy * r))
        d.rectangle(R(xa, ya, xb, yb), fill=255)
        cx, cy = x + sx * r, y + sy * r
        d.ellipse(R(cx - r, cy - r, cx + r, cy + r), fill=0)
    return m.resize((S, S), Image.LANCZOS)

def make(dx=0):
    icon = base((0xF8, 0xF3, 0xEA), (0xF0, 0xE8, 0xDB))
    # hairline edge so the ivory tile reads on white backgrounds
    edge = Image.new("RGBA", (S, S), (0x10, 0x23, 0x52, 0))
    outer = rrect_mask()
    inner = rrect_mask(inset=102)
    ring = Image.composite(outer, Image.new("L", (S, S), 0), Image.eval(inner, lambda v: 255 - v))
    edge.putalpha(ring.point(lambda v: int(v * 0.10)))
    icon.alpha_composite(edge)

    sx0, sx1 = 329 + dx, 426 + dx      # stem
    top, stem_bottom = 303, 718
    bar_right, bar_bottom = 687 + dx, 403
    f = shape_mask(
        rects=[(sx0, top, sx1, stem_bottom), (sx0, top, bar_right, bar_bottom)],
        corners=[(sx0, top, 66, 1, 1), (bar_right, top, 19, -1, 1), (bar_right, bar_bottom, 19, -1, -1),
                 (sx1, stem_bottom, 10, -1, -1), (sx0, stem_bottom, 10, 1, -1)],
        fillets=[],
    )
    navy = Image.new("RGBA", (S, S), NAVY)
    navy.putalpha(f)
    icon.alpha_composite(navy)

    img, d = layer()
    d.rounded_rectangle(R(448 + dx, 470, 637 + dx, 553), radius=16 * SC, fill=BLUE)
    put(icon, img)
    return icon

im = make(dx=0)
im.save("v5.png")
# small-size check strip
strip = Image.new("RGBA", (16 + 32 + 64 + 128 + 60, 140), (255, 255, 255, 255))
x = 10
for s in (16, 32, 64, 128):
    strip.alpha_composite(im.resize((s, s), Image.LANCZOS), (x, 6))
    x += s + 12
strip.save("v5_small.png")
print("ok")
