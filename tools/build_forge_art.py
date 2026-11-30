"""The Forge's art (SanctuaryUI/Forge.lua): Art/forge.png, one 1024x1024 atlas.

  (0, 0)      D3's window header with two crossed hammers leaded into ember glass (the Run
              Report's swords, made the same way: tools/build_journal_art.py run_header)
  (640, 0)    a 128px vignette (alpha rising to the edges), for the screen pulse
  (784, 0)    a 128px edge fade (alpha 1 at the top to 0), turned for each side of the screen
  (920, 0)    a 96x128 figure, "you" on the preview stage
  (0, 560)    the HUD shrunk to 512x74, the preview stage's floor
and Art/forge-gallery.png (1024x2048): the gallery's pictures, 256x192 each, 4 to a row
(THUMBS, in order; tools/build_alert_fx.py adds its own at 27 and 32-35).

Thumbnails are cut from the renders in mockups/ (globe looks, statues), and the screen effects
are drawn by Chrome from mockups/forge-src (the concept's own pictures of them).
Run: python tools/build_forge_art.py   (needs numpy, scipy, pillow; google-chrome for the screen
effects, else their old pictures are kept)
"""
from __future__ import annotations

import math
import shutil
import subprocess
import sys
import tempfile
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw, ImageFilter

sys.path.insert(0, str(Path(__file__).resolve().parent))
import build_journal_art as J  # noqa: E402

ROOT = Path(__file__).resolve().parent.parent
MOCK = ROOT / "mockups"
OUT = ROOT / "SanctuaryUI" / "Art"
TW, TH = 256, 192 # gallery pictures, in Art/forge-gallery.png: 4 to a row from the top left

# key, source, crop box in the source's pixels. Keys match Forge.lua's gallery. In the heals
# sheet each label sits above its render; rows are in the sheet's 0.216-scale view.
K_SHIELD = 1.82  # globe-shields-final.png was viewed at 1/1.82
K_HEAL = 1 / 0.216
SHIELD_COL = (433, 743)
THUMBS = [
    ("radiate", "globe-auras-showcase.png", (40, 40, 240, 190)),
    ("storm", "globe-storm-final.png", (450, 20, 900, 357)),
    ("swirl", "globe-auras-showcase.png", (290, 30, 500, 188)),
    ("fury", "fury-stills.png", (60, 0, 1020, 603)),
    ("pour", "globe-surge-final.png", (0, 28, 280, 238)),
    ("inhale", "globe-surge-final.png", (840, 28, 1120, 238)),
    ("upwell", "globe-surge-final.png", (280, 356, 560, 566)),
    ("shell", "globe-shields-final.png", "shield", (110, 310)),
    ("aegis", "globe-shields-final.png", "shield", (466, 666)),
    ("rime", "globe-shields-final.png", "shield", (822, 1022)),
    ("hex", "globe-shields-final.png", "shield", (1178, 1378)),
    ("bulwark", "globe-shields-final.png", "shield", (1534, 1734)),
    ("halo", "globe-heals-final.png", "heal", (20, 95)),
    ("bloom", "globe-heals-final.png", "heal", (110, 185)),
    ("vines", "globe-heals-final.png", "heal", (193, 275)),
    ("veil", "globe-heals-final.png", "heal", (283, 364)),
    ("rain", "globe-heals-final.png", "heal", (372, 460)),
    ("pulse", "globe-heals-final.png", "heal", (460, 544)),
    ("embers", "globe-heals-final.png", "heal", (551, 634)),
    ("eyesAngel", "statue-eyes-stills.png", (60, 40, 660, 490)),
    ("eyesGargoyle", "statue-eyes-stills.png", (0, 560, 660, 1010)),
    ("wings", "angel-radiance-frames.png", (0, 0, 740, 555)),
    # the screen effects, drawn by Chrome (screen_pictures); and the bar socket's proc light
    ("socket", None, None),
    ("shout", None, None),
    ("bar", None, None),
    ("edge", None, None),
    ("vignette", None, None),
    ("sigil", None, None),
    ("cursor", None, None),
    ("barglow", "active-skill.png", (355, 20, 480, 141)),
]
SCREEN = ["socket", "shout", "bar", "edge", "vignette", "sigil", "cursor"]


def cut(src: str, box) -> Image.Image:
    im = Image.open(MOCK / src).convert("RGB")
    if box[0] == "shield":
        y0, y1 = box[1]
        box = (SHIELD_COL[0] * K_SHIELD, y0 * K_SHIELD, SHIELD_COL[1] * K_SHIELD, y1 * K_SHIELD)
    elif box[0] == "heal":
        y0, y1 = box[1]
        box = (118 * K_HEAL, y0 * K_HEAL, 190 * K_HEAL, y1 * K_HEAL)
    box = tuple(int(v) for v in box)
    piece = im.crop(box)
    # Fill the 4:3 cell: cover, centred.
    w, h = piece.size
    k = max(TW / w, TH / h)
    piece = piece.resize((max(TW, round(w * k)), max(TH, round(h * k))), Image.LANCZOS)
    x0, y0 = (piece.width - TW) // 2, (piece.height - TH) // 2
    return piece.crop((x0, y0, x0 + TW, y0 + TH))


def screen_pictures() -> dict[str, Image.Image]:
    """The screen effects' pictures, drawn by Chrome from the concept's own card art."""
    chrome = shutil.which("google-chrome") or shutil.which("chromium")
    tpl = MOCK / "forge-src" / "forge.tpl.html"
    if not chrome or not tpl.exists():
        return {}
    src = tpl.read_text()
    start = src.index("function screenPic(k){")
    end = src.index("return s[k];", start)
    body = src[start:end]
    import base64
    def uri(p, mime):
        return f"data:{mime};base64," + base64.b64encode(Path(p).read_bytes()).decode()
    art = ROOT / "SanctuaryUI" / "Art"
    socket = Image.open(art / "socket.png").crop((0, 0, 76, 80))
    ring = Image.open(art / "aura-ring.png").convert("RGBA").resize((256, 256))
    icon = Image.open(ROOT / "art-src" / "hud" / "2DUIBuffIcons.png").convert("RGBA").crop((3 * 64, 64, 4 * 64, 128))
    tmp = Path(tempfile.mkdtemp())
    socket.save(tmp / "s.png")
    ring.save(tmp / "r.png")
    icon.save(tmp / "i.png")
    imgs = {"socket": uri(tmp / "s.png", "image/png"), "ring": uri(tmp / "r.png", "image/png"),
            "i-overpower": uri(tmp / "i.png", "image/png"), "i-execute": uri(tmp / "i.png", "image/png"),
            "i-sunder": uri(tmp / "i.png", "image/png")}
    keys = ["socket", "shout", "bar", "edge", "pulse", "sigil", "cursor"]
    exocet = uri(art.parent / "Media" / "exocet.ttf", "font/ttf")
    html = f"""<!doctype html><html><head><style>
@font-face{{font-family:Exocet;src:url({exocet})}}
body{{margin:0;background:#000}} .c{{position:absolute;width:144px;height:96px;overflow:hidden;background:#090807;transform:scale(3);transform-origin:0 0}}
</style></head><body><script>
const IMG={__import__('json').dumps(imgs)};function img(k){{return IMG['i-'+k]}}
{body} return s[k];}}
const keys={keys};keys.forEach((k,i)=>{{const d=document.createElement('div');d.className='c';d.style.left='0px';d.style.top=(i*300)+'px';d.innerHTML=screenPic(k);document.body.appendChild(d)}});
</script></body></html>"""
    page = tmp / "p.html"
    page.write_text(html)
    shot = tmp / "shot.png"
    subprocess.run([chrome, "--headless=new", "--disable-gpu", "--hide-scrollbars", "--window-size=440,2120",
                    f"--screenshot={shot}", page.as_uri()], capture_output=True, timeout=60)
    if not shot.exists():
        return {}
    sheet = Image.open(shot).convert("RGB")
    out = {}
    names = ["socket", "shout", "bar", "edge", "vignette", "sigil", "cursor"]
    for i, name in enumerate(names):
        cell = sheet.crop((0, i * 300, 432, i * 300 + 288)).resize((TW + 32, TH), Image.LANCZOS)
        out[name] = cell.crop((16, 0, 16 + TW, TH))
    return out


def hammer_shapes(s: float, angle: float):
    """One war hammer, head up, about the glass centre, turned by angle: head, face, band,
    haft, pommel."""
    def P(x, y):
        y = (y + 6) * 0.9
        x = x * 0.9
        c, n = math.cos(angle), math.sin(angle)
        return ((x * c - y * n) * s, (x * n + y * c) * s)

    head = [P(-13, -38), P(13, -38), P(15, -34), P(15, -22), P(13, -18), P(-13, -18), P(-15, -22), P(-15, -34)]
    face = [P(-11, -35), P(11, -35), P(11, -21), P(-11, -21)]
    band = [P(-4.2, -18), P(4.2, -18), P(4.2, -13), P(-4.2, -13)]
    haft = [P(-2.6, -13), P(2.6, -13), P(2.6, 30), P(-2.6, 30)]
    pommel = [P(3.8 * math.cos(a), 33.5 + 3.8 * math.sin(a)) for a in np.linspace(0, 2 * math.pi, 18)]
    return head, face, band, haft, pommel


def forge_header() -> Image.Image:
    """D3's inventory header with two crossed hammers leaded into ember glass."""
    head = Image.open(OUT / "bag-frame.png").convert("RGBA").crop((0, 0, 600, 155))
    ss = 6
    R = int(J.GLASS_R + 2)
    size = 2 * R
    S = size * ss
    yy, xx = np.mgrid[0:S, 0:S].astype(np.float32) / ss - R
    r = np.hypot(xx, yy)
    mott = J.noise((S, S), 2.5 * ss, 41) * 0.5 + J.noise((S, S), 0.8 * ss, 42) * 0.25
    heat = np.clip(1 - r / (R * 0.95), 0, 1)[..., None] ** 1.6
    base = np.array([74, 16, 6]) * (1 - heat) + np.array([214, 96, 22]) * heat
    glass = base * (1 + mott[..., None] * 0.35)
    canvas = Image.fromarray(glass.clip(0, 255).astype(np.uint8), "RGB").convert("RGBA")
    d = ImageDraw.Draw(canvas)
    lead = (22, 16, 12, 255)
    for a in np.linspace(0, 2 * math.pi, 9)[:-1] + 0.39:
        d.line([((R + 20 * math.cos(a)) * ss, (R + 20 * math.sin(a)) * ss),
                ((R + 44 * math.cos(a)) * ss, (R + 44 * math.sin(a)) * ss)], fill=lead, width=int(1.4 * ss))
    layer = Image.new("RGBA", (S, S), (0, 0, 0, 0))
    fy, fx = np.mgrid[0:S, 0:S].astype(np.float32)
    fn = J.noise((S, S), 1.6 * ss, 43)
    shine = np.clip(1 - np.hypot((fx - S * 0.40) / (S * 0.55), (fy - S * 0.35) / (S * 0.55)), 0, 1)[..., None]

    def fill(polys, color):
        m = Image.new("L", (S, S), 0)
        md = ImageDraw.Draw(m)
        for poly in polys:
            md.polygon([(x + R * ss, y + R * ss) for x, y in poly], fill=255)
        mask = np.asarray(m, np.float32) / 255
        layer.alpha_composite(J.rgba(color * (1 + fn[..., None] * 0.10), mask))

    steel = np.concatenate([140 + 90 * shine, 150 + 84 * shine, 166 + 72 * shine], -1)
    gold = np.concatenate([196 + 50 * shine, 140 + 60 * shine, 40 + 40 * shine], -1)
    wood = np.concatenate([92 + 40 * shine, 56 + 26 * shine, 30 + 14 * shine], -1)
    for headp, face, band, haft, pommel in [hammer_shapes(ss * 0.98, a) for a in (-0.72, 0.72)]:
        fill([haft], wood)
        fill([headp], steel * 0.8)
        fill([face], steel)
        fill([band, pommel], gold)
        ld = ImageDraw.Draw(layer)
        for poly in (headp, band, haft, pommel):
            pts = [(x + R * ss, y + R * ss) for x, y in poly]
            ld.line(pts + [pts[0]], fill=lead, width=int(1.4 * ss), joint="curve")
    canvas.alpha_composite(layer)
    small = canvas.resize((size, size), Image.LANCZOS)
    hx, hy = J.MEDAL
    hp = np.asarray(head).astype(np.float32)
    sp = np.asarray(small).astype(np.float32)
    x0, y0 = int(round(hx - R)), int(round(hy - R))
    for y in range(size):
        for x in range(size):
            X, Y = x0 + x, y0 + y
            dr = math.hypot(X + 0.5 - hx, Y + 0.5 - hy)
            if dr > J.GLASS_R + 0.6:
                continue
            if ((X + 0.5 - J.CHIN[0]) / J.CHIN[2]) ** 2 + ((Y + 0.5 - J.CHIN[1]) / J.CHIN[3]) ** 2 < 1:
                continue
            k = min(1.0, J.GLASS_R + 0.6 - dr)
            hp[Y, X, :3] = hp[Y, X, :3] * (1 - k) + sp[y, x, :3] * k
    return Image.fromarray(hp.clip(0, 255).astype(np.uint8), "RGBA")


def vignette() -> Image.Image:
    n = 128
    yy, xx = (np.mgrid[0:n, 0:n].astype(np.float32) + 0.5) / n * 2 - 1
    r = np.clip(np.hypot(xx, yy) / 1.2, 0, 1)
    a = np.clip((r - 0.35) / 0.65, 0, 1) ** 1.6
    return J.rgba(np.full((n, n, 3), 255.0), a)


def edge() -> Image.Image:
    n = 128
    a = np.repeat((1 - np.linspace(0, 1, n, dtype=np.float32)) ** 1.8, n).reshape(n, n)
    return J.rgba(np.full((n, n, 3), 255.0), a)


def figure() -> Image.Image:
    """A hooded figure seen from behind, dark, for the preview stage."""
    w, h, ss = 96, 128, 4
    m = Image.new("L", (w * ss, h * ss), 0)
    d = ImageDraw.Draw(m)
    S = lambda pts: [(x * ss, y * ss) for x, y in pts]
    d.ellipse(S([(36, 8), (60, 36)]), fill=255)
    d.polygon(S([(30, 30), (66, 30), (80, 70), (74, 124), (22, 124), (16, 70)]), fill=255)
    d.polygon(S([(16, 52), (4, 96), (12, 98), (24, 64)]), fill=255)
    d.polygon(S([(80, 52), (92, 96), (84, 98), (72, 64)]), fill=255)
    m = m.resize((w, h), Image.LANCZOS)
    a = np.asarray(m, np.float32) / 255
    yy = np.linspace(0, 1, h, dtype=np.float32)[:, None].repeat(w, 1)
    col = np.stack([16 + 14 * (1 - yy), 13 + 11 * (1 - yy), 10 + 8 * (1 - yy)], -1)
    img = J.rgba(col, a)
    rim = Image.fromarray((np.asarray(m) > 20).astype(np.uint8) * 255).filter(ImageFilter.FIND_EDGES)
    rim_a = np.asarray(rim, np.float32) / 255 * 0.35
    img.alpha_composite(J.rgba(np.full((h, w, 3), [120.0, 100, 70]), rim_a))
    return img


def hammers_icon(height: int = 26) -> Image.Image:
    """The medallion's crossed hammers in the embossed gold of the console's menu icons, for
    the menu flyout's Forge plate (tools/build_hud_art.py menu_flyout)."""
    from scipy import ndimage
    w = h = 52
    ss = 4
    W = w * ss
    m = Image.new("L", (W, W), 0)
    d = ImageDraw.Draw(m)
    parts = [hammer_shapes(ss * 0.62, a) for a in (-0.72, 0.72)]
    off = W / 2
    for headp, face, band, haft, pommel in parts:
        for poly in (haft, headp, band, pommel):
            d.polygon([(x + off, y + off) for x, y in poly], fill=255)
    mask = np.asarray(m, np.float32) / 255
    inside = mask > 0.5
    dist = ndimage.distance_transform_edt(inside)
    bevel = np.clip(dist / (3.0 * ss), 0, 1)
    gy, gx = np.gradient(ndimage.gaussian_filter(bevel, ss))
    light = np.clip(0.62 + (-gx - gy) * 9 * ss, 0, 1)
    lum = light * (0.55 + 0.45 * bevel)
    lines = Image.new("L", m.size, 0)
    ld = ImageDraw.Draw(lines)
    for headp, face, band, haft, pommel in parts:
        # Grooves: the striking faces off the heads, the bands off the hafts.
        ld.line([(x + off, y + off) for x, y in face] + [(face[0][0] + off, face[0][1] + off)], fill=200, width=int(0.8 * ss))
        ld.line([(x + off, y + off) for x, y in band] + [(band[0][0] + off, band[0][1] + off)], fill=200, width=int(0.8 * ss))
    groove = np.asarray(lines, np.float32) / 255
    lum = lum * (1 - 0.6 * groove)
    lum = ndimage.zoom(lum, 1 / ss, order=1)
    alpha = ndimage.zoom(mask, 1 / ss, order=1)
    v = np.clip(lum ** 1.1 * 215 + 52, 0, 255)
    out = np.zeros((h, w, 4), np.uint8)
    out[..., 0] = v
    out[..., 1] = v * 0.76
    out[..., 2] = v * 0.32
    out[..., 3] = (alpha * 255).astype(np.uint8)
    rim_px = ndimage.binary_dilation(alpha > 0.5, iterations=2) & ~(alpha > 0.5)
    out[rim_px] = (34, 20, 8, 200)
    img = Image.fromarray(out, "RGBA")
    img = img.crop(img.getbbox())
    width = min(28, round(img.width * height / img.height))
    return img.resize((width, round(img.height * width / img.width)), Image.LANCZOS)


def main() -> None:
    atlas = Image.new("RGBA", (1024, 1024), (0, 0, 0, 0))
    atlas.alpha_composite(forge_header(), (0, 0))
    atlas.alpha_composite(vignette(), (640, 0))
    atlas.alpha_composite(edge(), (784, 0))
    atlas.alpha_composite(figure(), (920, 0))
    screens = screen_pictures()
    old = Image.open(OUT / "forge-gallery.png").convert("RGBA") if (OUT / "forge-gallery.png").exists() else None
    gallery = old.copy() if old is not None else Image.new("RGBA", (1024, 2048), (0, 0, 0, 0))
    for i, entry in enumerate(THUMBS):
        key = entry[0]
        x, y = (i % 4) * TW, (i // 4) * TH
        if entry[1]:
            pic = cut(entry[1], entry[2] if len(entry) == 3 else (entry[2], entry[3]))
        elif key in screens:
            pic = screens[key]
        elif old is not None:
            pic = old.crop((x, y, x + TW, y + TH))
        else:
            pic = Image.new("RGB", (TW, TH), (9, 8, 7))
        gallery.paste(pic.convert("RGBA"), (x, y))
    gallery.save(OUT / "forge-gallery.png")
    hud = Image.open(MOCK / "hud-v5-eight-slots.png").convert("RGBA").resize((512, 74), Image.LANCZOS)
    atlas.alpha_composite(hud, (0, 560))
    atlas.save(OUT / "forge.png")
    print("wrote", OUT / "forge.png", "thumbs:", ", ".join(f"{i}={e[0]}" for i, e in enumerate(THUMBS)))


if __name__ == "__main__":
    main()
