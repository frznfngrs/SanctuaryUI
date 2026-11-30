"""Art for the skill alerts' ground and screen effects (AlertFX.lua), drawn procedurally like the
globe storm (tools/blender/globe_storm.py): light with nothing to reflect needs no path tracer,
and explicit strokes stay noise-free.

  (the sigil and the lightning: D3's own art, tools/build_alert_d3fx.py)
  Art/alert-shock.png      1024x2048  the shockwave: 16 frames, 2 x 8 cells of 512x256
  Art/alert-pillar.png     1024x2048  the pillar of light: a 16-frame loop, 4 x 4 cells of 256x512
Everything is white with the light in its alpha, drawn ADD and tinted by the alert's colour; every
cell fades to nothing before its edges. It also puts the five effects' gallery pictures into
Art/forge-gallery.png (after build_forge_art.py).

Run: PYTHONPATH=~/.cache/sanctuary-art-py ~/.venv/bin/python tools/build_alert_fx.py
"""
from __future__ import annotations

import math
from pathlib import Path

import cv2
import numpy as np
from PIL import Image
from scipy import ndimage

ROOT = Path(__file__).resolve().parent.parent
ART = ROOT / "SanctuaryUI" / "Art"
RNG = np.random.default_rng(1729)

# The ground as the camera sees it: a square on the floor maps to this trapezoid in a cell
# (fractions of the cell: near edge full width at the bottom, far edge narrower at the top).
FAR_INSET, TOP, BOTTOM = 0.11, 0.06, 0.94
SYMMETRY = 12  # the sigil repeats every 360/12 degrees
SIGIL_FRAMES = 16


def glow(mask: np.ndarray, px: float) -> np.ndarray:
    """A line mask (0..1) to light: the crisp core plus two soft halos."""
    soft = cv2.GaussianBlur(mask, (0, 0), px * 1.6)
    wide = cv2.GaussianBlur(mask, (0, 0), px * 5.0)
    return np.clip(mask * 1.0 + soft * 1.4 + wide * 1.1, 0, None)


def window(h: int, w: int, margin: float = 0.06) -> np.ndarray:
    """1 inside, falling smoothly to 0 at a cell's edges, so nothing ends in a hard line."""
    def ramp(n):
        t = (np.arange(n, dtype=np.float32) + 0.5) / n
        e = np.minimum(t, 1 - t) / margin
        return np.clip(e, 0, 1) ** 2 * (3 - 2 * np.clip(e, 0, 1))
    return ramp(h)[:, None] * ramp(w)[None, :]


def rgba(light: np.ndarray) -> Image.Image:
    a = np.clip(light, 0, 1)
    out = np.zeros(light.shape + (4,), np.uint8)
    out[..., :3] = 255
    out[..., 3] = (a * 255).round().astype(np.uint8)
    return Image.fromarray(out, "RGBA")


# ---------------------------------------------------------------------------
# The sigil, flat.

def rune(ctx, cx, cy, size, angle, seed, width):
    """One glyph of a made-up rune script, upright in the band's own frame (x along the ring, y
    outward), from a small stroke alphabet."""
    r = np.random.default_rng(seed)
    c, s = math.cos(angle), math.sin(angle)

    def P(x, y):
        gx, gy = x * size, y * size
        return (int(round(cx + gx * -s + gy * c)), int(round(cy + gx * c + gy * s)))

    strokes = [[(0, -0.5), (0, 0.5)]]
    for _ in range(r.integers(2, 4)):
        kind = r.integers(0, 5)
        if kind == 0:
            y = r.uniform(-0.4, 0.4)
            strokes.append([(-0.3, y), (0.3, y)])
        elif kind == 1:
            y = r.uniform(-0.35, 0.2)
            side = r.choice([-1, 1])
            strokes.append([(0, y), (0.32 * side, y + 0.28)])
        elif kind == 2:
            y = r.uniform(-0.3, 0.3)
            strokes.append([(-0.28, y - 0.18), (0, y + 0.1), (0.28, y - 0.18)])
        elif kind == 3:
            strokes.append([("o", r.uniform(-0.25, 0.25))])
        else:
            side = r.choice([-1, 1])
            strokes.append([(0.3 * side, -0.5), (0.3 * side, 0.1), (0, 0.3)])
    for st in strokes:
        if st[0][0] == "o":
            x0, y0 = P(0, st[0][1])
            cv2.circle(ctx, (x0, y0), max(2, int(size * 0.13)), 1.0, width, cv2.LINE_AA)
        else:
            pts = np.array([P(x, y) for x, y in st], np.int32)
            cv2.polylines(ctx, [pts], False, 1.0, width, cv2.LINE_AA)


def sigil_flat(n: int = 2048) -> np.ndarray:
    """Everything repeats every 30 degrees (two runes per step), so a 30-degree turn loops."""
    img = np.zeros((n, n), np.float32)
    c = n / 2
    R = n * 0.47
    w = max(2, int(n / 420))

    def ring(rf, width):
        cv2.circle(img, (int(c), int(c)), int(R * rf), 1.0, width, cv2.LINE_AA)

    def spoke(a, r0, r1, width=w):
        cv2.line(img, (int(c + r0 * math.cos(a)), int(c + r0 * math.sin(a))),
                 (int(c + r1 * math.cos(a)), int(c + r1 * math.sin(a))), 1.0, width, cv2.LINE_AA)

    ring(1.0, w + 1)
    ring(0.965, w)
    ring(0.84, w + 1)
    ring(0.815, w)
    glyphs = SYMMETRY * 2
    for i in range(glyphs):
        a = 2 * math.pi * (i + 0.5) / glyphs
        rr = R * 0.9
        rune(img, c + rr * math.cos(a), c + rr * math.sin(a), R * 0.1, a, 900 + i % 2, w)
    for i in range(72):
        a = 2 * math.pi * i / 72
        spoke(a, R * (0.74 if i % 6 == 0 else 0.765), R * 0.795)
    ring(0.6, w + 1)
    for tri in range(2):
        pts = []
        for k in range(3):
            a = 2 * math.pi * k / 3 + tri * math.pi / 3 - math.pi / 2
            pts.append((int(c + R * 0.6 * math.cos(a)), int(c + R * 0.6 * math.sin(a))))
        cv2.polylines(img, [np.array(pts, np.int32)], True, 1.0, w, cv2.LINE_AA)
    for k in range(SYMMETRY):
        a = 2 * math.pi * k / SYMMETRY - math.pi / 2
        rr = R * (0.6 if k % 2 == 0 else 0.69)
        cv2.circle(img, (int(c + rr * math.cos(a)), int(c + rr * math.sin(a))), int(R * (0.045 if k % 2 == 0 else 0.022)), 1.0, w, cv2.LINE_AA)
    ring(0.3, w)
    ring(0.27, max(1, w - 1))
    for k in range(SYMMETRY):
        spoke(2 * math.pi * k / SYMMETRY, R * 0.3, R * 0.42)
    for k in range(SYMMETRY):
        a = 2 * math.pi * (k + 0.5) / SYMMETRY
        spoke(a, R * 0.12, R * 0.22, max(1, w - 1))
    cv2.circle(img, (int(c), int(c)), int(R * 0.1), 1.0, w, cv2.LINE_AA)
    cv2.circle(img, (int(c), int(c)), int(R * 0.035), 1.0, -1, cv2.LINE_AA)
    return img


def on_ground(flat: np.ndarray, cw: int, ch: int, angle_deg: float = 0.0) -> np.ndarray:
    n = flat.shape[0]
    rot = cv2.getRotationMatrix2D((n / 2, n / 2), angle_deg, 1.0)
    turned = cv2.warpAffine(flat, rot, (n, n), flags=cv2.INTER_LINEAR)
    src = np.float32([[0, 0], [n, 0], [n, n], [0, n]])
    dst = np.float32([[cw * FAR_INSET, ch * TOP], [cw * (1 - FAR_INSET), ch * TOP], [cw, ch * BOTTOM], [0, ch * BOTTOM]])
    return cv2.warpPerspective(turned, cv2.getPerspectiveTransform(src, dst), (cw, ch), flags=cv2.INTER_AREA)


def sigil_sheet() -> Image.Image:
    flat = sigil_flat()
    cw, ch, ss = 512, 256, 3
    sheet = np.zeros((2048, 1024), np.float32)
    step = 360 / SYMMETRY / SIGIL_FRAMES
    win = window(ch, cw, 0.04)
    for k in range(SIGIL_FRAMES):
        cell = on_ground(flat, cw * ss, ch * ss, -k * step)
        cell = cv2.resize(cell, (cw, ch), interpolation=cv2.INTER_AREA)
        x, y = (k % 2) * cw, (k // 2) * ch
        sheet[y:y + ch, x:x + cw] = glow(cell, 1.6) * 0.9 * win
    return rgba(sheet)


# ---------------------------------------------------------------------------
# The shockwave: a ring of light and dust thrown out across the floor, once.

def shockwave_frames() -> list[np.ndarray]:
    n, frames = 2048, 16
    c = n / 2
    dust = RNG.uniform(0, 2 * math.pi, 320), RNG.uniform(0.85, 1.12, 320), RNG.uniform(0.5, 1.0, 320)
    out = []
    for f in range(frames):
        t = f / (frames - 1)
        e = 1 - (1 - t) ** 3
        img = np.zeros((n, n), np.float32)
        r = n * 0.46 * (0.12 + 0.88 * e)
        fade = (1 - t) ** 1.4
        cv2.circle(img, (int(c), int(c)), int(r), 1.0 * fade, max(3, int(34 * (1 - t) + 5)), cv2.LINE_AA)
        cv2.circle(img, (int(c), int(c)), int(r * 0.9), 0.5 * fade, max(2, int(12 * (1 - t) + 2)), cv2.LINE_AA)
        if t < 0.4:
            flash = np.zeros_like(img)
            cv2.circle(flash, (int(c), int(c)), int(n * 0.06 * (1 + t * 3)), 1.0, -1, cv2.LINE_AA)
            img += cv2.GaussianBlur(flash, (0, 0), n * 0.03) * 0.55 * (1 - t / 0.4)
        a, rr, b = dust
        for ang, k, br in zip(a, rr, b):
            rad = r * k
            cv2.circle(img, (int(c + rad * math.cos(ang)), int(c + rad * math.sin(ang))), 5, float(br * fade), -1, cv2.LINE_AA)
        out.append(img)
    return out


def shock_sheet() -> Image.Image:
    sheet = np.zeros((2048, 1024), np.float32)
    cw, ch = 512, 256
    win = window(ch, cw, 0.04)
    for k, flat in enumerate(shockwave_frames()):
        cell = cv2.resize(on_ground(flat, cw * 2, ch * 2), (cw, ch), interpolation=cv2.INTER_AREA)
        x, y = (k % 2) * cw, (k // 2) * ch
        sheet[y:y + ch, x:x + cw] = glow(cell, 1.4) * 0.9 * win
    return rgba(sheet)


# ---------------------------------------------------------------------------
# The pillar: a column of light on you, its streaks running down, looping.

def pillar_sheet() -> Image.Image:
    cw, ch, frames, ss = 256, 512, 16, 2
    W, H = cw * ss, ch * ss
    x = (np.arange(W, dtype=np.float32) + 0.5) / W - 0.5
    y = (np.arange(H, dtype=np.float32) + 0.5) / H  # 0 top, 1 bottom
    core = np.exp(-(x / 0.1) ** 2)
    halo = np.exp(-(x / 0.24) ** 2)
    up = np.clip((y - 0.02) / 0.45, 0, 1) ** 1.5
    base = RNG.normal(0, 1, (H, W // 4)).astype(np.float32)
    base = ndimage.gaussian_filter(base, sigma=(36, 1.5), mode="wrap")
    base = cv2.resize(base, (W, H))
    base = (base - base.min()) / (base.max() - base.min())
    win = window(ch, cw, 0.12)
    sheet = np.zeros((2048, 1024), np.float32)
    for f in range(frames):
        streaks = np.roll(base, int(round(f * H / frames)), axis=0)
        light = (core[None, :] * (0.15 + 0.75 * streaks ** 1.6) + halo[None, :] * 0.22) * up[:, None]
        gy = (y - 0.91) / 0.04
        pool = np.exp(-(gy[:, None] ** 2) - (x[None, :] / 0.3) ** 2) * 0.8
        img = cv2.resize(np.clip(light + pool, 0, 1.0) * 0.85, (cw, ch), interpolation=cv2.INTER_AREA) * win
        sx, sy = (f % 4) * cw, (f // 4) * ch
        sheet[sy:sy + ch, sx:sx + cw] = img
    return rgba(sheet)


# ---------------------------------------------------------------------------
# Lightning strips for the screen's edges: jagged bolts along a strip, with forks.

def displace(rng, a, b, rough, depth):
    pts = [np.array(a, np.float32), np.array(b, np.float32)]
    amp = rough * float(np.linalg.norm(np.array(b) - np.array(a)))
    for _ in range(depth):
        nxt = [pts[0]]
        for p, q in zip(pts, pts[1:]):
            d = q - p
            side = np.array((-d[1], d[0]), np.float32)
            side /= max(float(np.linalg.norm(side)), 1e-6)
            nxt.append((p + q) * 0.5 + side * rng.normal(0, amp))
            nxt.append(q)
        pts = nxt
        amp *= 0.56
    return np.stack(pts)


def lightning_sheet() -> Image.Image:
    cw, ch, ss = 1024, 64, 3
    W, H = cw * ss, ch * ss
    sheet = np.zeros((1024, 1024), np.float32)
    win = window(ch, cw, 0.03)
    for i in range(16):
        rng = np.random.default_rng(4100 + i)
        img = np.zeros((H, W), np.float32)
        y0 = H * 0.28
        main = displace(rng, (0, y0 + rng.normal(0, H * 0.04)), (W, y0 + rng.normal(0, H * 0.04)), 0.02, 9)
        lo, hi = H * 0.06, H * 0.9
        yv = main[:, 1]
        yv = np.where(yv < lo, 2 * lo - yv, yv)
        main[:, 1] = np.where(yv > hi, 2 * hi - yv, yv)
        cv2.polylines(img, [main.astype(np.int32)], False, 1.0, 2 * ss // 2 + 1, cv2.LINE_AA)
        for _ in range(rng.integers(5, 10)):
            j = rng.integers(5, len(main) - 5)
            p = main[j]
            q = p + np.array((rng.uniform(-0.06, 0.06) * W, rng.uniform(0.2, 0.55) * H), np.float32)
            fork = displace(rng, p, q, 0.12, 5)
            fork[:, 1] = np.abs(fork[:, 1])
            fork[:, 1] = np.where(fork[:, 1] > H - 2, 2 * (H - 2) - fork[:, 1], fork[:, 1])
            cv2.polylines(img, [fork.astype(np.int32)], False, 0.7, ss, cv2.LINE_AA)
        img = cv2.resize(img, (cw, ch), interpolation=cv2.INTER_AREA)
        sheet[i * ch:(i + 1) * ch, :] = np.clip(glow(img, 1.0) * 0.85, 0, 1) * win
    return rgba(sheet)


# ---------------------------------------------------------------------------
# Gallery pictures (256x192), over the preview stage's floor and figure.

TW, TH = 256, 192


def stage_bg(w=TW, h=TH):
    yy, xx = np.mgrid[0:h, 0:w].astype(np.float32)
    d = np.hypot((xx - w / 2) / (w * 0.6), (yy - h * 0.45) / (h * 0.7))
    v = np.clip(1 - d, 0, 1) ** 1.3
    bg = np.stack([14 + 40 * v, 11 + 33 * v, 8 + 25 * v, np.full_like(v, 255)], -1)
    bg[yy > h * 0.62, :3] *= 0.75
    return Image.fromarray(bg.astype(np.uint8), "RGBA")


def tint(light_img: Image.Image, color, gain=1.0) -> Image.Image:
    a = np.asarray(light_img, np.float32)[..., 3] / 255 * gain
    out = np.zeros(a.shape + (4,), np.uint8)
    for i in range(3):
        out[..., i] = np.clip(color[i] * 255, 0, 255)
    out[..., 3] = np.clip(a * 255, 0, 255).astype(np.uint8)
    return Image.fromarray(out, "RGBA")


def add(base: Image.Image, layer: Image.Image, pos):
    b = np.asarray(base, np.float32).copy()
    l = np.asarray(layer, np.float32)
    x, y = pos
    h, w = l.shape[:2]
    x0, y0, x1, y1 = max(0, x), max(0, y), min(b.shape[1], x + w), min(b.shape[0], y + h)
    if x1 <= x0 or y1 <= y0:
        return base
    ls = l[y0 - y:y1 - y, x0 - x:x1 - x]
    b[y0:y1, x0:x1, :3] = np.clip(b[y0:y1, x0:x1, :3] + ls[..., :3] * (ls[..., 3:4] / 255), 0, 255)
    return Image.fromarray(b.astype(np.uint8), "RGBA")


def thumbs(sigil, shock, pillar, lightning) -> dict[str, Image.Image]:
    forge = Image.open(ART / "forge.png").convert("RGBA")
    figure = forge.crop((920, 0, 1016, 128)).resize((60, 80), Image.LANCZOS)
    fx, fy = TW // 2 - 30, 68
    ice, ember, holy, storm = (0.56, 0.82, 1.0), (1.0, 0.6, 0.25), (1.0, 0.86, 0.5), (0.45, 0.7, 1.0)

    def scene():
        im = stage_bg()
        im.alpha_composite(figure, (fx, fy))
        return im

    out = {}
    im = stage_bg()
    s = tint(sigil.crop((0, 0, 512, 256)).resize((224, 112), Image.LANCZOS), ice, 1.3)
    im = add(im, s, (16, 100))
    im.alpha_composite(figure, (fx, fy))
    out["sigil"] = im
    sw = tint(shock.crop((512, 768, 1024, 1024)).resize((256, 128), Image.LANCZOS), ember, 1.3)  # frame 7
    out["shockwave"] = add(scene(), sw, (0, 88))
    p = tint(pillar.crop((0, 0, 256, 512)).resize((96, 192), Image.LANCZOS), holy, 1.2)
    out["pillar"] = add(scene(), p, (TW // 2 - 48, -30))
    im = scene()
    mote = Image.open(ART / "mote.png").convert("RGBA")
    for k in range(7):
        a = 2 * math.pi * k / 7 + 0.4
        x, y = TW / 2 + 60 * math.cos(a), 112 + 18 * math.sin(a)
        size = int(20 + 12 * math.sin(a))
        m = tint(mote.resize((size, size), Image.LANCZOS), ember, 1.6 if math.sin(a) > 0 else 0.8)
        im = add(im, m, (int(x - size / 2), int(y - size / 2)))
    out["orbit"] = im
    im = scene()
    for side, i in (("top", 0), ("bottom", 3)):
        st = tint(lightning.crop((0, i * 64, 1024, i * 64 + 64)).resize((256, 32), Image.LANCZOS), storm, 1.5)
        if side == "bottom":
            st = st.transpose(Image.FLIP_TOP_BOTTOM)
        im = add(im, st, (0, 0 if side == "top" else TH - 32))
    out["lightning"] = im
    return out


THUMB_AT = {"shockwave": 32, "pillar": 33, "orbit": 34}


def main() -> None:
    # The sigil and the lightning come from D3's own textures now (tools/build_alert_d3fx.py);
    # their drawn versions here are only for the gallery pictures' layout.
    shock, pillar = shock_sheet(), pillar_sheet()
    shock.save(ART / "alert-shock.png", optimize=True)
    pillar.save(ART / "alert-pillar.png", optimize=True)
    gallery = Image.open(ART / "forge-gallery.png").convert("RGBA")
    pics = thumbs(sigil_sheet(), shock, pillar, lightning_sheet())
    for key, i in THUMB_AT.items():
        gallery.paste(pics[key].convert("RGBA"), ((i % 4) * TW, (i // 4) * TH))
    gallery.save(ART / "forge-gallery.png")
    print("wrote alert-shock, alert-pillar, and their gallery pictures (and the embers')")


if __name__ == "__main__":
    main()
