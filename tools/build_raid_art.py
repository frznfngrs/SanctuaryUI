"""Draws the raid frames' art (Raid.lua) into one atlas.

    python3 tools/build_raid_art.py [--out SanctuaryUI/Art] [--preview PNG]

Our own pieces in D3's materials (D3 has no raid frames): forged iron rims, dark glass wells,
liquid fills, role medallions. Drawn at 4x and scaled down. Needs numpy and pillow.

raid.png is 512 x 256. Rects are x, y, w, h at 1x; ns.Art.RAID in Art.lua mirrors them.

  forged      0,0     96x32   Forged bars: bevelled iron rim, centre clear (9-slice, margin 6)
  forgedGold  96,0    96x32   the same in gold (your target)
  cell        192,0   64x64   Liquid cells: iron socket rim with two rivets (9-slice, margin 10)
  cellGold    256,0   64x64   the same in gold
  well        320,0   32x32   dark glass behind the fill (9-slice, margin 6)
  glow        352,0   64x64   soft white edge glow, tinted in game (9-slice, margin 16)
  corner      416,0   32x32   white corner flag, top right (aggro), tinted
  gem         448,0   32x32   white gem, tinted (buff watch)
  fillH       0,64    128x32  liquid, light to deep top to bottom, white (tinted by class)
  fillV       128,64  32x128  liquid for cells, lit left of centre, white
  gloss       160,64  128x32  glass gloss: white, fading down to clear at 45%
  tank        288,64  64x64   role medallions: shield, cross, sword in a bronze ring
  healer      352,64  64x64
  damager     416,64  64x64
"""
import argparse
import os

import numpy as np
from PIL import Image, ImageDraw, ImageFilter

S = 4
W, H = 512, 256

RECTS = {
    "forged": (0, 0, 96, 32), "forgedGold": (96, 0, 96, 32),
    "cell": (192, 0, 64, 64), "cellGold": (256, 0, 64, 64),
    "well": (320, 0, 32, 32), "glow": (352, 0, 64, 64),
    "corner": (416, 0, 32, 32), "gem": (448, 0, 32, 32),
    "fillH": (0, 64, 128, 32), "fillV": (128, 64, 32, 128), "gloss": (160, 64, 128, 32),
    "tank": (288, 64, 64, 64), "healer": (352, 64, 64, 64), "damager": (416, 64, 64, 64),
}

IRON = np.array([96, 88, 80], np.float32)
GOLD = np.array([186, 140, 62], np.float32)


def rr_mask(w, h, r, inset=0):
    m = Image.new("L", (w, h), 0)
    ImageDraw.Draw(m).rounded_rectangle((inset, inset, w - 1 - inset, h - 1 - inset), radius=max(0, r - inset), fill=255)
    return np.asarray(m, np.float32) / 255


def noise(w, h, blur, seed):
    rng = np.random.default_rng(seed)
    n = Image.fromarray((rng.random((h, w)) * 255).astype(np.uint8))
    n = n.filter(ImageFilter.GaussianBlur(blur))
    a = np.asarray(n, np.float32) / 255
    return (a - a.mean()) / (a.std() + 1e-6)


def rim(w, h, r, thick, metal, seed, rivets=False):
    """A forged ring: a ridge across its thickness, lit from above, hammered."""
    W4, H4, R4, T4 = w * S, h * S, r * S, thick * S
    outer, inner = rr_mask(W4, H4, R4), rr_mask(W4, H4, R4, T4)
    ring = np.clip(outer - inner, 0, 1)
    # distance across the ring, 0 outer edge .. 1 inner edge, from stacked insets
    across = np.zeros((H4, W4), np.float32)
    for k in range(1, T4):
        across += rr_mask(W4, H4, R4, k) * ring
    across /= max(1, T4 - 1)
    ridge = 1.25 - np.abs(across - 0.35) * 1.4  # bright ridge a third of the way in
    ys = np.linspace(1, 0, H4)[:, None]
    light = 0.75 + 0.45 * ys  # lit from above
    ham = noise(W4, H4, S * 0.8, seed) * 0.09 + noise(W4, H4, S * 3, seed + 1) * 0.06
    shade = np.clip(ridge * light + ham, 0.15, 1.6)
    rgb = metal[None, None, :] * shade[..., None]
    # dark lines at both edges of the ring
    edge = (across < 0.12) | (across > 0.9)
    rgb[edge] *= 0.45
    img = np.dstack([np.clip(rgb, 0, 255), ring * 255]).astype(np.uint8)
    im = Image.fromarray(img, "RGBA")
    if rivets:
        d = ImageDraw.Draw(im)
        rs = 2.2 * S
        for cx in (thick * S + 1.5 * S, W4 - thick * S - 1.5 * S):
            cy = thick * S + 1.5 * S
            base = tuple(int(c) for c in metal * 1.3)
            d.ellipse((cx - rs, cy - rs, cx + rs, cy + rs), fill=tuple(int(c * 0.35) for c in metal) + (255,))
            d.ellipse((cx - rs * 0.75, cy - rs * 0.85, cx + rs * 0.55, cy + rs * 0.45), fill=base + (255,))
            d.ellipse((cx - rs * 0.45, cy - rs * 0.6, cx - rs * 0.05, cy - rs * 0.2), fill=(240, 230, 210, 200))
    return im.resize((w, h), Image.LANCZOS)


def well(w, h, r):
    W4, H4 = w * S, h * S
    m = rr_mask(W4, H4, r * S)
    ys = np.linspace(0, 1, H4)[:, None] * np.ones((1, W4))
    top, bot = np.array([30, 25, 22], np.float32), np.array([8, 7, 7], np.float32)
    rgb = top[None, None] * (1 - ys[..., None]) + bot[None, None] * ys[..., None]
    rgb += noise(W4, H4, S * 2, 7)[..., None] * 2.5
    img = np.dstack([np.clip(rgb, 0, 255), m * 240]).astype(np.uint8)
    return Image.fromarray(img, "RGBA").resize((w, h), Image.LANCZOS)


def fill(w, h, vertical, seed):
    W4, H4 = w * S, h * S
    if not vertical:
        t = np.linspace(0, 1, H4)[:, None] * np.ones((1, W4))
        lum = np.where(t < 0.3, 0.95 + 0.05 * (t / 0.3), 1.0 - (t - 0.3) / 0.7 * 0.62)
        lum = np.where(t < 0.08, 1.0 + (0.08 - t) * 3, lum)
    else:
        t = np.ones((H4, 1)) * np.linspace(0, 1, W4)[None, :]
        lum = 1.0 - np.abs(t - 0.38) * 1.15
        lum = np.clip(lum, 0.35, 1.0)
    caust = noise(W4, H4, S * 3, seed) * 0.015 + noise(W4, H4, S * 8, seed + 3) * 0.025
    lum = np.clip(lum + caust, 0, 1.2) / 1.2
    v = (lum * 255).astype(np.uint8)
    img = np.dstack([v, v, v, np.full_like(v, 255)])
    return Image.fromarray(img, "RGBA").resize((w, h), Image.LANCZOS)


def gloss(w, h):
    W4, H4 = w * S, h * S
    t = np.linspace(0, 1, H4)[:, None] * np.ones((1, W4))
    a = np.clip(1 - t / 0.45, 0, 1) ** 1.6 * 0.5
    img = np.dstack([np.full((H4, W4), 255), np.full((H4, W4), 255), np.full((H4, W4), 255), a * 255]).astype(np.uint8)
    return Image.fromarray(img, "RGBA").resize((w, h), Image.LANCZOS)


def glow(w, h):
    W4, H4 = w * S, h * S
    im = Image.new("L", (W4, H4), 0)
    pad = 12 * S
    ImageDraw.Draw(im).rounded_rectangle((pad, pad, W4 - 1 - pad, H4 - 1 - pad), radius=5 * S, outline=255, width=3 * S)
    im = im.filter(ImageFilter.GaussianBlur(4 * S))
    a = np.asarray(im, np.float32)
    a = np.clip(a / max(1, a.max()) * 1.4, 0, 1) * 255
    img = np.dstack([np.full_like(a, 255)] * 3 + [a]).astype(np.uint8)
    return Image.fromarray(img, "RGBA").resize((w, h), Image.LANCZOS)


def corner(w, h):
    im = Image.new("RGBA", (w * S, h * S), (0, 0, 0, 0))
    d = ImageDraw.Draw(im)
    d.polygon([(w * S * 0.45, 0), (w * S, 0), (w * S, h * S * 0.55)], fill=(255, 255, 255, 255))
    d.line([(w * S * 0.45, 0), (w * S, h * S * 0.55)], fill=(120, 120, 120, 255), width=S)
    return im.resize((w, h), Image.LANCZOS)


def gem(w, h):
    W4 = w * S
    yy, xx = np.mgrid[0:W4, 0:W4].astype(np.float32)
    c = W4 / 2
    r = np.hypot(xx - c, yy - c) / (W4 * 0.42)
    inside = np.clip((1 - r) * 8, 0, 1)
    lum = 0.55 + 0.45 * (1 - r) + np.clip(1 - np.hypot(xx - c * 0.75, yy - c * 0.7) / (W4 * 0.12), 0, 1) * 0.6
    ring = np.clip(1 - np.abs(r - 0.95) * 12, 0, 1)
    lum = lum * (1 - ring) + 0.25 * ring
    v = np.clip(lum, 0, 1) * 255
    img = np.dstack([v, v, v, inside * 255]).astype(np.uint8)
    return Image.fromarray(img, "RGBA").resize((w, h), Image.LANCZOS)


def medallion(role, s):
    S4 = s * S
    im = Image.new("RGBA", (S4, S4), (0, 0, 0, 0))
    d = ImageDraw.Draw(im)
    bronze = (150, 118, 72)
    d.ellipse((0, 0, S4 - 1, S4 - 1), fill=(40, 34, 28, 255))
    d.ellipse((S4 * 0.06, S4 * 0.06, S4 * 0.94, S4 * 0.94), fill=bronze + (255,))
    d.ellipse((S4 * 0.13, S4 * 0.13, S4 * 0.87, S4 * 0.87), fill=(16, 13, 11, 255))
    # light on the bronze ring's upper left
    hl = Image.new("L", (S4, S4), 0)
    ImageDraw.Draw(hl).arc((S4 * 0.07, S4 * 0.07, S4 * 0.93, S4 * 0.93), 160, 290, fill=200, width=int(S4 * 0.04))
    im.paste((245, 220, 170, 255), mask=hl.filter(ImageFilter.GaussianBlur(S)))
    c, u = S4 / 2, S4 / 9
    col = {"tank": (110, 165, 255), "healer": (110, 230, 120), "damager": (240, 90, 70)}[role]
    dark = tuple(int(v * 0.45) for v in col)
    if role == "tank":
        pts = [(c - 2.3 * u, c - 2.5 * u), (c + 2.3 * u, c - 2.5 * u), (c + 2.3 * u, c + 0.2 * u), (c, c + 2.8 * u), (c - 2.3 * u, c + 0.2 * u)]
        d.polygon(pts, fill=dark)
        inner = [(x + (c - x) * 0.18, y + (c - y) * 0.18) for x, y in pts]
        d.polygon(inner, fill=col)
        d.line((c, c - 2.1 * u, c, c + 2.2 * u), fill=(230, 240, 255), width=int(0.5 * u))
    elif role == "healer":
        for grow, colour in ((0.35 * u, dark), (0, col)):
            d.rectangle((c - 0.8 * u - grow, c - 2.6 * u - grow, c + 0.8 * u + grow, c + 2.6 * u + grow), fill=colour)
            d.rectangle((c - 2.6 * u - grow, c - 0.8 * u - grow, c + 2.6 * u + grow, c + 0.8 * u + grow), fill=colour)
    else:
        blade = [(c + 2.6 * u, c - 2.6 * u), (c + 1.6 * u, c - 0.2 * u), (c - 1.2 * u, c + 1.8 * u), (c - 1.8 * u, c + 1.2 * u), (c + 0.2 * u, c - 1.6 * u)]
        d.polygon(blade, fill=col, outline=dark)
        d.line((c - 2.5 * u, c + 0.9 * u, c - 0.9 * u, c + 2.5 * u), fill=(190, 150, 90), width=int(0.6 * u))
        d.line((c - 1.6 * u, c + 1.6 * u, c - 2.5 * u, c + 2.5 * u), fill=(150, 110, 60), width=int(0.6 * u))
    return im.resize((s, s), Image.LANCZOS)


def build():
    atlas = Image.new("RGBA", (W, H), (0, 0, 0, 0))

    def put(key, im):
        x, y, w, h = RECTS[key]
        assert im.size == (w, h), (key, im.size)
        atlas.alpha_composite(im, (x, y))

    put("forged", rim(96, 32, 4, 3, IRON, 11))
    put("forgedGold", rim(96, 32, 4, 3, GOLD, 12))
    put("cell", rim(64, 64, 6, 4, IRON, 13, rivets=True))
    put("cellGold", rim(64, 64, 6, 4, GOLD, 14, rivets=True))
    put("well", well(32, 32, 4))
    put("glow", glow(64, 64))
    put("corner", corner(32, 32))
    put("gem", gem(32, 32))
    put("fillH", fill(128, 32, False, 21))
    put("fillV", fill(32, 128, True, 22))
    put("gloss", gloss(128, 32))
    for role in ("tank", "healer", "damager"):
        put(role, medallion(role, 64))
    return atlas


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--out", default=os.path.join(os.path.dirname(__file__), "..", "SanctuaryUI", "Art"))
    ap.add_argument("--preview")
    args = ap.parse_args()
    atlas = build()
    path = os.path.join(args.out, "raid.png")
    atlas.save(path)
    print("wrote", path)
    if args.preview:
        bg = Image.new("RGBA", atlas.size, (120, 112, 100, 255))
        bg.alpha_composite(atlas)
        bg.resize((W * 2, H * 2), Image.NEAREST).save(args.preview)


if __name__ == "__main__":
    main()
