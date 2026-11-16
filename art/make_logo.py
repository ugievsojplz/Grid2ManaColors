"""Draws the project logo (logo.png, 512x512) with Pillow.

Four Grid2-style unit frames, each with a mana bar at a different level,
coloured the way the add-on's default stops colour them.
Run: python make_logo.py
"""
from pathlib import Path

from PIL import Image, ImageDraw, ImageFilter

OUT = 512
S = 4                      # supersampling factor
N = OUT * S

# Default stops from Core.lua: (percent, rgb)
STOPS = [(15, (255, 26, 26)), (30, (255, 140, 0)), (60, (51, 204, 77)), (90, (0, 128, 255))]


def mana_color(pct):
    """Blend mode: linear between stops, clamped at the ends."""
    if pct <= STOPS[0][0]:
        return STOPS[0][1]
    if pct >= STOPS[-1][0]:
        return STOPS[-1][1]
    for (p0, c0), (p1, c1) in zip(STOPS, STOPS[1:]):
        if p0 <= pct <= p1:
            t = (pct - p0) / (p1 - p0)
            return tuple(round(a + (b - a) * t) for a, b in zip(c0, c1))


def s(v):
    return round(v * S)


def vertical_gradient(w, h, top, bottom):
    g = Image.new("RGB", (1, h))
    for y in range(h):
        t = y / max(h - 1, 1)
        g.putpixel((0, y), tuple(round(a + (b - a) * t) for a, b in zip(top, bottom)))
    return g.resize((w, h))


def rounded_mask(size, box, radius):
    m = Image.new("L", size, 0)
    ImageDraw.Draw(m).rounded_rectangle(box, radius=radius, fill=255)
    return m


img = Image.new("RGBA", (N, N), (0, 0, 0, 0))

# Background tile
bg = vertical_gradient(N, N, (24, 30, 58), (10, 12, 26))
img.paste(bg, (0, 0), rounded_mask((N, N), (0, 0, N - 1, N - 1), s(96)))

# Unit frames, 2x2
levels = [96, 62, 28, 11]
margin, gap = 56, 28
fw = (OUT - 2 * margin - gap) / 2
fh = fw
bar_h = fh * 0.30
inset = 10

glow = Image.new("RGBA", (N, N), (0, 0, 0, 0))
gd = ImageDraw.Draw(glow)
d = ImageDraw.Draw(img)
fills = []

for i, pct in enumerate(levels):
    col, row = i % 2, i // 2
    x0 = margin + col * (fw + gap)
    y0 = margin + row * (gap + fh)
    x1, y1 = x0 + fw, y0 + fh
    color = mana_color(pct)

    # Frame: black border, dark body
    d.rounded_rectangle((s(x0), s(y0), s(x1), s(y1)), radius=s(14), fill=(0, 0, 0))
    bx0, by0, bx1, by1 = x0 + 5, y0 + 5, x1 - 5, y1 - 5
    body = vertical_gradient(s(bx1 - bx0), s(by1 - by0), (58, 64, 80), (34, 38, 50))
    img.paste(body, (s(bx0), s(by0)), rounded_mask(body.size, (0, 0, body.size[0] - 1, body.size[1] - 1), s(10)))

    # Mana bar track
    tx0, ty0, tx1, ty1 = bx0 + inset, by1 - inset - bar_h, bx1 - inset, by1 - inset
    d.rounded_rectangle((s(tx0), s(ty0), s(tx1), s(ty1)), radius=s(8), fill=(12, 14, 22))

    # Mana fill + soft glow
    fx1 = tx0 + (tx1 - tx0) * pct / 100
    gd.rounded_rectangle((s(tx0), s(ty0), s(fx1), s(ty1)), radius=s(8), fill=color + (150,))
    fill = vertical_gradient(s(fx1 - tx0), s(ty1 - ty0),
                             tuple(min(255, c + 45) for c in color), color)
    fills.append((fill, (s(tx0), s(ty0)), rounded_mask(fill.size, (0, 0, fill.size[0] - 1, fill.size[1] - 1), s(8))))

    # Health-ish highlight line at the top of the body
    d.rounded_rectangle((s(bx0 + inset), s(by0 + inset), s(bx1 - inset), s(by0 + inset + 6)),
                        radius=s(3), fill=(90, 98, 120))

glow = glow.filter(ImageFilter.GaussianBlur(s(9)))
glow.putalpha(glow.getchannel("A").point(lambda a: a * 0.55))
img = Image.alpha_composite(img, glow)
for fill, pos, mask in fills:
    img.paste(fill, pos, mask)
# Keep the glow inside the rounded tile
img.putalpha(rounded_mask((N, N), (0, 0, N - 1, N - 1), s(96)))
out = img.resize((OUT, OUT), Image.LANCZOS)
out.save(Path(__file__).with_name("logo.png"))
print("wrote", Path(__file__).with_name("logo.png"))
