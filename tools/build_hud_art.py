#!/usr/bin/env python3
"""Build SanctuaryUI/Art from the modern Diablo III PC HUD textures.

Sources are decoded PNGs in art-src/hud (extract with tools/extract_d3.sh).
Every output is padded to power-of-two sizes; the Lua side uses the texcoords
noted next to each file.

  frame.png      2048x256  BottomBar_GameRes widened to 1595 (two extra sockets, a sixth menu plate), glass cut out, key plaques (1595x201 used)
  glass.png      2048x256  the cut-out glass, drawn ADD over the liquid (same coords as frame)
  liquid.png     256x256   healthBall_liquid as shaded luminance in a circle, tinted by vertex color
  hotline.png    256x32    surface band at the liquid level, white, tinted by vertex color
  xp-*.png       1024x8    rail fills (orange, gold, blue, neutral white), stretched from 744
  menu.png       512x256   menu buttons + town portal + bag + flyout tome, 8 columns of 40x66, rows normal/hover/pressed
  button-glow.png 256x256  bottomBar_buttonFX_frameGlow, the hover glow
  socket.png     128x128   one empty skill socket with border (76x80 used)
  socket-hover/press.png 128x128  gold rim + glow; the button maps to the inner 96x96
  bag-frame.png  1024x1024 D3 inventory window: header (600x155), body band (600x300), footer (600x207)
  bank-frame.png 1024x1024 the same, with D3's stash header (treasure-chest medallion)
  bag-cells.png  512x64    item cells: empty, uncommon, rare, epic, legendary, heirloom, new
  d3-button.png  128x64    framed D3 plate for text buttons (120x52 used)
  pips.png       512x64    socket, amethyst, emerald, ruby, topaz, diamond, round glow, socket ring alone (64 px cells)
  liquid-shimmer.png 128x128  seamless surface texture, scrolled inside the surface band
  pip-horn.png   128x128   D3 horned skull ring frame, hole (42 px) centred, rotated per small globe
  unit-fill*.png 512x16   D3's red health strip (and a white copy to tint), lighting levelled along its length
  unit-well.png  512x16    D3's dark empty strip, under the health bar so missing health is shaded
  unit-gloss.png 8x32      inner shadow and glass band, over the whole health bar
  unit-glow.png  64x32     ember at the health bar's leading edge, ADD: bloom (0-18) and hot core (32-50), white, tinted in Lua
  target-rings.png 512x128 D3 hero portrait frames for the target portrait (normal, elite, boss), hole centred
  console-base.png 2048x256 frame.png without the rail band (rail, ornaments, centre skull), for a lifted console
  console-tiers.png 2048x1024 the band lifted over 1, 2 or 3 extra socket rows, walled in, globe panels and wings beside them (sheet x 200..1400, at y 0/208/512, 108 + 93k tall)
  level-medallion.png 128x128 iron prestige ring around a dark-red disc, your level on the console
  level-plates.png 128x128 D3's level plaques (bronze, silver, gold, dark), 98x25 each at y 0/32/64/96
  pip-sockets.png 512x64   Kanai's Cube socket rims, centres open: black, orange, green, red, blue
  blade.png      64x256    Demon Hunter split-globe blade, widened sheet x 1329..1393 (64x201 used)
  liquid-left/right.png 128x256  halves of liquid.png for the split resource globe (no-mask fallback)
  liquid-tile.png 256x256  seamless HD luminance tile of the liquid, scrolled/rotated with REPEAT texcoords
  liquid-wisps.png 256x256 seamless curling filaments (alpha), crossfaded in two phases
  liquid-streaks.png 256x256  seamless white streaks (alpha), scrolled faster over the liquid
  globe-shade.png 512x512  black sphere shading lit from the top left (alpha), fixed over the liquid
  globe-rim.png  512x512   inner rim light (alpha), brightest at the bottom, tinted per globe
  globe-mask.png 512x512   anti-aliased circle mask for the scrolling layers
  surface-glow.png / surface-shimmer.png 256x32  the liquid surface, sliced into a moving wave
  mote.png       32x32     soft glow for motes rising through the liquid
  aura-corona.png 256x256  globe aura: bright band on the rim over a wide halo (alpha), drawn 2x the globe, ADD, tinted
  aura-rays-a/b.png 512x512  globe aura god rays, two seeds turned against each other
  aura-wisps-a/b.png 256x256 globe aura flame licks off the rim, two phases crossfaded
  aura-ring.png  512x512   globe aura shockwave ring on the rim, hollow, swelled for the flashes
  (animated_liquid and globe_aura need numpy and scipy; `build_hud_art.py globe_aura` runs one step)
  menu-flyout.png 1024x256 the menu flyout's buttons: menu plates with gold icons, 6 columns of 40x66, rows normal/hover/pressed
  unit-fill(-white).png 512x16  the red health fill and its neutral copy (StatusBar textures)
  cast-fill.png  512x16    D3's orange progress fill (2DUIControls), the target cast bar
  cast-fill-white.png 512x16  the same fill in grey with a white core, tinted per swing timer bar
  unit-frames.png 1024x256 D3 enemy health frames (boss banner, elite gold, normal silver), red and neutral fills, party frames
  skill-timer.png 128x32   skill timer tab (steel, gold) and its amber and green fills, from 2DUIBottomBar
  cast-bars.png  1024x256  the stand-alone cast bar (CastRail.lua): D3's Paragon bar (2DUIParagon, its
                 spiked ring for the spell icon) at 0,0 792x98, its boss bar with the ram skull
                 (2DUIBossBar) at 0,104 278x75, and the boss bar's lava fill at 300,104 312x48.
                 The bar slots are opened up so the fill drawn under them shows
  cast-lava.png  512x64    the lava fill on its own, the stand-alone cast bar's StatusBar texture
  party-*.png    party frames (`build_hud_art.py party`, needs Blender): globes 512x512 (bezel, medallion,
                 pet in iron and gold, halos), crescent (the resource groove's fill), slab 512x1024 (stone,
                 iron and gold layers, halos), aura 128x64 (neutral debuff and gold buff frames). Places
                 come from SanctuaryUI/PartyArt.lua; the metal is modelled in tools/blender/party_*.py
"""

from __future__ import annotations

import sys
from pathlib import Path

from PIL import Image, ImageChops, ImageDraw, ImageEnhance

ROOT = Path(__file__).resolve().parents[1]
SRC = ROOT / "art-src" / "hud"
OUT = ROOT / "SanctuaryUI" / "Art"
sys.path.insert(0, str(Path(__file__).resolve().parent))
import prepare_art  # noqa: E402  (tex decoder)

GLOBE_R = 80
GLOBE_CY = 99
# Positions in the widened 1595 px console (see widen()).
GLOBE_CX = (243.5, 1354.5)
RAIL = (336, 96, 1259, 104)

# The stone bar repeats every 74 px: gap, socket, rail post. Copying one period from just
# after a post (413) to the end of the next (487) adds a socket that was never there.
COLUMN = (413, 487)
# Left: after socket 2, where nothing sits above the rail. Right: after the old potion
# socket, just past the tail of the bat wing. One on each side keeps the skull centred.
INSERT_AT = (487, 859)
# The menu panel is widened by one plate (31 px) for the bag button. The slice comes from a
# stretch of panel with no rail post above it and no ornament (old x 952-983), and goes in
# right after it, so the rail, panel border and base continue unbroken.
PANEL_SLICE = (1100, 1131)
WIDE_W = 1416 + 2 * (COLUMN[1] - COLUMN[0]) + (PANEL_SLICE[1] - PANEL_SLICE[0])

# Socket centres in the widened sheet, left to right: nine action sockets.
# The gold pair (6, 7) keeps D3's plaques; every other socket gets a steel copy.
SOCKET_CX = (373.5, 447.5, 521.5, 595.5, 669.5, 746.0, 819.0, 893.5, 967.5)
GOLD_CX = (746.0, 819.0)


def widen(image: Image.Image) -> Image.Image:
    col = image.crop((COLUMN[0], 0, COLUMN[1], image.height))
    out = image
    shift = 0
    for at in INSERT_AT:
        x = at + shift
        wider = Image.new("RGBA", (out.width + col.width, out.height), (0, 0, 0, 0))
        wider.paste(out.crop((0, 0, x, out.height)), (0, 0))
        wider.paste(col, (x, 0))
        wider.paste(out.crop((x, 0, out.width, out.height)), (x + col.width, 0))
        out = wider
        shift += col.width
    piece = out.crop((PANEL_SLICE[0], 0, PANEL_SLICE[1], out.height))
    x = PANEL_SLICE[1]
    wider = Image.new("RGBA", (out.width + piece.width, out.height), (0, 0, 0, 0))
    wider.paste(out.crop((0, 0, x, out.height)), (0, 0))
    wider.paste(piece, (x, 0))
    wider.paste(out.crop((x, 0, out.width, out.height)), (x + piece.width, 0))
    return wider


def load_frame(name: str) -> Image.Image:
    return widen(load(name))

# Menu cells in 2DUIBottomBar, by state: sheet x centre of each cell, rows 58..124.
# D3's resting buttons are the muted maroon plates; the bright orange-bordered plates are
# hover, and the slightly smaller plates are pressed. The portal's third state is disabled.
MENU_CELLS = [
    # name,       normal, hover, pressed/disabled
    ("character", 1385, 89, 687),
    ("spellbook", 135, 181, 227),
    ("talents", 273, 319, 365),
    ("social", 411, 457, 503),
    ("quests", 549, 595, 1339),
    ("hearth", 1581, 1635, 1526),
]
CELL_W, CELL_H = 40, 66


def load(name: str) -> Image.Image:
    png = SRC / f"{name}.png"
    if not png.is_file():
        tex = SRC / f"{name}.tex"
        if not tex.is_file():
            tex = ROOT / "art-src" / "spike2" / f"{name}.tex"
        if not tex.is_file():
            tex = ROOT / "art-src" / "spike3" / f"{name}.tex"
        prepare_art.parse_tex(tex.read_bytes())["image"].convert("RGBA").save(png)
    return Image.open(png).convert("RGBA")


def pad(image: Image.Image, size: tuple[int, int]) -> Image.Image:
    out = Image.new("RGBA", size, (0, 0, 0, 0))
    out.alpha_composite(image)
    return out


# The console's rail band (the XP rail, its ornaments and the centre skull) can lift to sit over
# extra rows of sockets between the globes. CREST_CUT is the first row under the rail's bottom
# border; everything above it between the globes is the band. A row is the stone socket row
# under it (CREST_CUT..201, 93 px): twelve sockets on the console's own 74 px period, so they
# line up with the sockets below, and a blank stone plaque (the hearth's lock plate without its
# lock) filling the end over the menu's slot. The stack is walled in: an upright length of the
# rail, channel closed, runs down each side from the band's end cap to the main row, the globe's
# rim in front of it. The band's corners carry its end hook turned outward, so each top corner
# stands with a horn. Over each globe's upper side, between rim and wall, the bracket from under
# the main row is mirrored top to bottom, and the band's end hook and wing sit on it, the wing
# running out over the globe's crown. Everything is built on the left and mirrored to the right
# about the globes' midline, so both sides match.
CREST_CUT = 108
TIER_H = 201 - CREST_CUT
TIER_X = (200, 1400)  # sheet span of the tier art
TIER_Y = (0, 208, 512)  # atlas rows of lifts 1, 2, 3 (each CREST_CUT + k * TIER_H tall)
GROUND_Y = 184  # the console's base strip starts here; the mirrored bracket is cut above it
STACK_MIRROR = 1598  # a pixel at x mirrors to STACK_MIRROR - 1 - x (globe centres 243.5, 1354.5)
WALL_X = (322, 338)  # left wall, the rim's outer edge to the first socket; right one mirrored
RING_R = 88  # the rim ring's outer edge; its soft shadow runs to 94


def console_tiers() -> None:
    import math
    frame = Image.open(OUT / "frame.png").crop((0, 0, 1595, 201)).convert("RGBA")
    fpx = frame.load()
    w0, w1 = WALL_X

    def ring(x, y):
        return min(math.hypot(x - cx, y - GLOBE_CY) for cx in GLOBE_CX)

    def both(canvas, img, x, y):
        canvas.alpha_composite(img, (x, y))
        canvas.alpha_composite(img.transpose(Image.FLIP_LEFT_RIGHT), (STACK_MIRROR - x - img.width, y))

    # The console without its band: everything above the main row between the rims goes, the
    # band's end caps and rim curls too (the lifted art brings its own); rims and their shadow
    # stay, and over the walls only the ring itself.
    base = frame.copy()
    bpx = base.load()
    for y in range(CREST_CUT):
        for x in range(290, 1308):
            r = ring(x, y)
            in_wall = w0 <= x < STACK_MIRROR - w0 and y >= 84
            if r > 94 or (in_wall and r > RING_R + 0.5) or w1 <= x < STACK_MIRROR - w1:
                bpx[x, y] = (0, 0, 0, 0)
    pad(base, (2048, 256)).save(OUT / "console-base.png")

    # The band between the walls; the wall caps are the rail's own end caps with their rivets.
    crest = Image.new("RGBA", (1595, CREST_CUT), (0, 0, 0, 0))
    cpx = crest.load()
    for y in range(CREST_CUT):
        for x in range(w1, STACK_MIRROR - w1):
            cpx[x, y] = fpx[x, y]
    cap = frame.crop((w0, 88, w1, CREST_CUT))

    # Wall: the rail turned upright, its glass channel closed with iron, cut to the wall's width
    # (bevel, iron, bevel).
    rail = frame.crop((360, 84, 400, CREST_CUT)).copy()
    rp = rail.load()
    for y in range(95 - 84, 104 - 84):
        for x in range(rail.width):
            rp[x, y] = (22, 24, 27, 255)
    seg = rail.rotate(90, expand=True).crop((4, 0, 4 + w1 - w0, rail.width))

    def wall(h):
        img = Image.new("RGBA", (w1 - w0, h), (0, 0, 0, 0))
        for y in range(0, h, seg.height):
            img.alpha_composite(seg, (0, y))
        return img

    # The panel: the bracket under the main row (rim to wall, above the base strip), flipped
    # about the globes' centre line. On it, the band's end hook and the start of its wing.
    bracket = frame.crop((240, CREST_CUT, w1, GROUND_Y)).copy()
    kp = bracket.load()
    for y in range(bracket.height):
        for x in range(bracket.width):
            if ring(x + 240, y + CREST_CUT) <= RING_R + 1 or x + 240 >= w0 + 2:
                kp[x, y] = (0, 0, 0, 0)
    panel = bracket.transpose(Image.FLIP_TOP_BOTTOM)
    panel_y = 2 * GLOBE_CY - GROUND_Y
    shoulder = frame.crop((334, 40, 420, 95)).transpose(Image.FLIP_LEFT_RIGHT)
    horn = frame.crop((334, 52, 362, 92)).transpose(Image.FLIP_LEFT_RIGHT)

    # A blank stone plaque, 34 wide: the lock plate's left half, the lock painted out with its
    # own plain stone (rows shifted per column so it doesn't streak), and its mirror.
    half = frame.crop((1006, CREST_CUT, 1023, 201)).copy()
    hp = half.load()
    src = half.copy().load()
    lo, hi = 118 - CREST_CUT, 170 - CREST_CUT
    for y in range(lo, hi):
        for x in range(10, half.width):
            hp[x, y] = src[6, lo + (y - lo + 17 * (x - 10)) % (hi - lo)]
    plaque = Image.new("RGBA", (34, GROUND_Y - CREST_CUT), (0, 0, 0, 0))
    plaque.alpha_composite(half, (0, 0))
    plaque.alpha_composite(half.transpose(Image.FLIP_LEFT_RIGHT), (17, 0))

    # One row of twelve sockets, wall to wall.
    row = Image.new("RGBA", (1595, TIER_H), (0, 0, 0, 0))

    def strip(x0, x1):
        return frame.crop((x0, CREST_CUT, x1, 201))
    row.alpha_composite(strip(w1, 410), (w1, 0))
    for i in range(11):
        row.alpha_composite(strip(410, 484), (410 + 74 * i, 0))
    end = 410 + 74 * 11
    row.alpha_composite(strip(end - 2, STACK_MIRROR - w1), (end - 2, 0))
    row.alpha_composite(plaque, (end, 0))

    atlas = Image.new("RGBA", (2048, 1024), (0, 0, 0, 0))
    for k, ay in zip((1, 2, 3), TIER_Y):
        h, off = CREST_CUT + TIER_H * k, TIER_H * k  # canvas y = sheet y + off
        c = Image.new("RGBA", (1595, h), (0, 0, 0, 0))
        both(c, panel, 240, off + panel_y)
        both(c, wall(off + CREST_CUT - 88), w0, 88)
        both(c, cap, w0, 88)
        both(c, shoulder, w0 - shoulder.width + 4, off + panel_y - shoulder.height + 4)
        for j in range(1, k + 1):
            c.alpha_composite(row, (0, off + CREST_CUT - TIER_H * j))
        c.alpha_composite(crest, (0, 0))
        both(c, horn, w0 - 10, 88 - horn.height + 4)
        # The globes stay clear: their rims are in the base, in front of the walls.
        px = c.load()
        for y in range(h):
            for x in list(range(150, 345)) + list(range(1250, 1450)):
                if ring(x, y - off) <= RING_R:
                    px[x, y] = (0, 0, 0, 0)
        atlas.alpha_composite(c.crop((TIER_X[0], 0, TIER_X[1], h)), (0, ay))
    atlas.save(OUT / "console-tiers.png")


def console_pods() -> None:
    """console-pods.png: frame.png for globes scaled apart from the bars, console-brackets.png,
    and the mask that cuts
    the art wrapping each globe to its ring (ActionBar.lua LayoutCradles).

    On each globe's bar side, everything beyond its rim ring goes (the band's hook, the rail stub,
    the bracket under the main row, the base strip): at another scale than the bar they would
    hang loose. A soft shadow is drawn back round the rim. The addon rebuilds that corner from the
    bar's own art, cut by console-ring-hole.png: white, opaque outside a hole of radius 48 in 512
    (so 256 / 48 rim radii reach from its centre to its edge)."""
    import math
    frame = Image.open(OUT / "frame.png").convert("RGBA")
    px = frame.load()
    for cx, (x0, x1) in zip(GLOBE_CX, ((0, 330), (1265, 1595))):
        for y in range(201):
            for x in range(x0, x1):
                if (x > cx) != (cx < 800):
                    continue
                r = math.hypot(x + 0.5 - cx, y + 0.5 - GLOBE_CY)
                if r <= RING_R + 1:
                    continue
                t = (r - RING_R) / (94 - RING_R)
                a = int(round(120 * max(0.0, 1 - t) ** 2)) if t < 1 else 0
                px[x, y] = (0, 0, 0, a)
    frame.save(OUT / "console-pods.png")

    # The brackets under the main row, beside each globe, without the rim ring: the addon
    # stretches them from the globe's centre to the bar's wall, where a ring left in them would
    # show beside the real one. Left: sheet x 243..331 at (0, 0); right: 1264..1356 at (128, 0);
    # rows 104..201 (BRACKET_* in ActionBar.lua).
    src = Image.open(OUT / "frame.png").convert("RGBA")
    brackets = Image.new("RGBA", (256, 128), (0, 0, 0, 0))
    for cx, (x0, x1), at in zip(GLOBE_CX, ((243, 331), (1264, 1356)), (0, 128)):
        piece = src.crop((x0, 104, x1, 201))
        pp = piece.load()
        for y in range(piece.height):
            for x in range(piece.width):
                if math.hypot(x0 + x + 0.5 - cx, 104 + y + 0.5 - GLOBE_CY) <= RING_R + 1:
                    pp[x, y] = (0, 0, 0, 0)
        brackets.alpha_composite(piece, (at, 0))
    brackets.save(OUT / "console-brackets.png")

    np = _np()
    n, hole = 512, 48
    ss = 4
    c = (np.arange(n * ss) + 0.5) / ss - n / 2
    x, y = np.meshgrid(c, c)
    outside = (np.hypot(x, y) > hole).astype(float)
    alpha = outside.reshape(n, ss, n, ss).mean(axis=(1, 3))
    save_rgba(OUT / "console-ring-hole.png", np.ones_like(alpha), alpha)


# The teal brackets that wrap the globes, re-toned to the brown-gold of the console's gold
# sockets (stops sampled from their trim by brightness), so they match the gold menu styling.
GOLD_STOPS = ((0, (16, 10, 5)), (32, (50, 33, 18)), (80, (110, 83, 49)), (112, (138, 116, 72)),
              (150, (172, 150, 96)), (220, (236, 212, 152)))


def gold_of(lum: float) -> tuple:
    for (l0, c0), (l1, c1) in zip(GOLD_STOPS, GOLD_STOPS[1:]):
        if lum <= l1:
            t = max(0.0, (lum - l0) / (l1 - l0))
            return tuple(int(a + (b - a) * t) for a, b in zip(c0, c1))
    return GOLD_STOPS[-1][1]


def gild_teal(frame: Image.Image) -> None:
    px = frame.load()
    for y in range(frame.height):
        for x in range(frame.width):
            r, g, b, a = px[x, y]
            if a and g > r + 40 and b > r + 30:
                lum = (0.3 * r + 0.59 * g + 0.11 * b) * 0.9
                px[x, y] = gold_of(lum) + (a,)


def frame_and_glass() -> None:
    frame = load_frame("BottomBar_GameRes")
    glass = Image.new("RGBA", frame.size, (0, 0, 0, 0))
    fpx, gpx = frame.load(), glass.load()
    for cx in GLOBE_CX:
        for y in range(GLOBE_CY - GLOBE_R, frame.height):
            for x in range(int(cx - GLOBE_R), int(cx + GLOBE_R) + 1):
                if (x - cx) ** 2 + (y - GLOBE_CY) ** 2 > GLOBE_R ** 2:
                    continue
                r, g, b, a = fpx[x, y]
                if a < 200:
                    gpx[x, y] = (r, g, b, a)
                    fpx[x, y] = (r, g, b, 0)
    blank_mouse_plaques(frame)
    add_key_plaques(frame)
    gild_teal(frame)
    pad(frame, (2048, 256)).save(OUT / "frame.png")
    pad(glass, (2048, 256)).save(OUT / "glass.png")


# The gold sockets carry D3's mouse-button icons. WoW binds them to keys, so the mouse is
# filled with dark stone and the gold oval stays as a plaque for the key label.
MOUSE_PLAQUES = ((746, 186.5), (819, 186.5))


def blank_mouse_plaques(frame: Image.Image) -> None:
    px = frame.load()
    rx, ry = 7.0, 10.5
    for cx, cy in MOUSE_PLAQUES:
        for y in range(int(cy - ry), int(cy + ry) + 1):
            for x in range(int(cx - rx), int(cx + rx) + 1):
                if abs((x - cx) / rx) ** 4 + abs((y - cy) / ry) ** 4 > 1:
                    continue
                r, g, b, a = px[x, y]
                if r > b + 40 and r > 110:
                    continue  # gold rim
                shade = int(34 - 14 * (y - (cy - ry)) / (2 * ry))
                px[x, y] = (shade, shade - 2, shade - 4, 255)


def add_key_plaques(frame: Image.Image) -> None:
    """Every socket gets a key plaque. The gold one is lifted from under gold socket 6 by
    diffing against the strip under plain socket 5, re-toned to steel, and stamped under
    each plain socket."""
    half = 36
    gold, plain = GOLD_CX[0], SOCKET_CX[4]
    a = frame.crop((int(gold) - half, 172, int(gold) + half, frame.height))
    b = frame.crop((int(plain) - half, 172, int(plain) + half, frame.height))
    apx, bpx = a.load(), b.load()
    plaque = Image.new("RGBA", a.size, (0, 0, 0, 0))
    ppx = plaque.load()
    for y in range(a.height):
        for x in range(a.width):
            # Rows above 179 are the socket's own bottom border (gold vs steel); keep only
            # the oval there, which overlaps that border.
            if y + 172 < 179 and abs(x - half) > 9:
                continue
            p, q = apx[x, y], bpx[x, y]
            if sum(abs(i - j) for i, j in zip(p[:3], q[:3])) > 45:
                r, g, bl, al = p
                lum = 0.3 * r + 0.59 * g + 0.11 * bl
                gold_ish = r > bl + 12
                # Gold to steel: keep the light, drop the warmth.
                if gold_ish:
                    lum = min(255, lum * 1.15)
                    ppx[x, y] = (int(lum * 0.93), int(lum * 0.97), int(min(255, lum * 1.04)), al)
                else:
                    ppx[x, y] = p
    for cx in SOCKET_CX:
        if cx in GOLD_CX:
            continue
        frame.alpha_composite(plaque, (int(cx) - half, 172))


def liquid() -> None:
    d = 256
    r = d // 2
    lum = load("healthBall_liquid").convert("L").resize((d, d), Image.LANCZOS)
    lum = ImageEnhance.Contrast(lum).enhance(1.6)
    # Normalise so the brightest swirl reaches full white; vertex color then sets the hue.
    lo, hi = lum.getextrema()
    lum = lum.point(lambda v: int(255 * (v - lo) / max(1, hi - lo) * 0.55 + 255 * 0.45))
    shade = Image.new("L", (d, d), 0)
    draw = ImageDraw.Draw(shade)
    for i in range(r, 0, -1):
        draw.ellipse((r - i, r - i, r + i, r + i), fill=int(255 * (0.45 + 0.55 * (1 - (i / r) ** 3) ** 0.5)))
    lum = ImageChops.multiply(lum, shade)
    circle = Image.new("L", (d, d), 0)
    ImageDraw.Draw(circle).ellipse((0, 0, d - 1, d - 1), fill=255)
    out = Image.merge("RGBA", (lum, lum, lum, circle))
    out.save(OUT / "liquid.png")


def wrap_blend(image: Image.Image, band: int = 6) -> Image.Image:
    """Cross-fade each edge with the opposite one so REPEAT scrolling has no seam."""
    out = image.copy()
    w, h = image.size
    src, px = image.load(), out.load()

    def mix(a, b, t):
        if isinstance(a, int):
            return int(a * (1 - t) + b * t)
        return tuple(int(a[k] * (1 - t) + b[k] * t) for k in range(len(a)))

    for i in range(band):
        t = 0.5 * (1 - i / band)
        for y in range(h):
            a, b = src[i, y], src[w - 1 - i, y]
            px[i, y] = mix(a, b, t)
            px[w - 1 - i, y] = mix(b, a, t)
    src = out.copy().load()
    for i in range(band):
        t = 0.5 * (1 - i / band)
        for x in range(w):
            a, b = src[x, i], src[x, h - 1 - i]
            px[x, i] = mix(a, b, t)
            px[x, h - 1 - i] = mix(b, a, t)
    return out


# --- HD globe layers -------------------------------------------------------------------
# D3's liquid tile is 128 px DXT1 with only ~26 grey levels, so stretching its contrast
# posterises it into blotches. These helpers rebuild it as a clean, truly periodic tile:
# periodic+smooth decomposition removes the seam, FFT filtering is periodic by construction,
# and band-limited FFT noise adds detail that tiles perfectly. Needs numpy and scipy.


def _np():
    import numpy as np  # noqa: PLC0415  (only the globe steps need numpy)

    return np


def periodic(u):
    """Moisan's periodic component: the image minus the smooth field its seams imply."""
    np = _np()
    u = u.astype(np.float64)
    h, w = u.shape
    v = np.zeros_like(u)
    v[0, :] += u[-1, :] - u[0, :]
    v[-1, :] += u[0, :] - u[-1, :]
    v[:, 0] += u[:, -1] - u[:, 0]
    v[:, -1] += u[:, 0] - u[:, -1]
    fy = np.cos(2 * np.pi * np.fft.fftfreq(h))[:, None]
    fx = np.cos(2 * np.pi * np.fft.fftfreq(w))[None, :]
    denom = 2 * fx + 2 * fy - 4
    denom[0, 0] = 1
    s = np.fft.fft2(v) / denom
    s[0, 0] = 0
    return u - np.real(np.fft.ifft2(s))


def periodic_blur(u, sigma):
    np = _np()
    h, w = u.shape
    fy = np.fft.fftfreq(h)[:, None]
    fx = np.fft.fftfreq(w)[None, :]
    g = np.exp(-2 * (np.pi * sigma) ** 2 * (fx * fx + fy * fy))
    return np.real(np.fft.ifft2(np.fft.fft2(u) * g))


def periodic_resize(u, n):
    """Upsample a periodic tile by zero-padding its spectrum: exact, seamless, no ringing at the wrap."""
    np = _np()
    h, w = u.shape
    f = np.fft.fftshift(np.fft.fft2(u))
    out = np.zeros((n, n), dtype=complex)
    oy, ox = (n - h) // 2, (n - w) // 2
    out[oy:oy + h, ox:ox + w] = f
    return np.real(np.fft.ifft2(np.fft.ifftshift(out))) * (n * n) / (h * w)


def periodic_noise(n, lo, hi, beta, seed):
    """Seamless noise from cycles lo..hi per tile with a 1/f^beta spectrum, normalised 0..1."""
    np = _np()
    rng = np.random.default_rng(seed)
    f = np.fft.fft2(rng.standard_normal((n, n)))
    fy = np.fft.fftfreq(n, 1 / n)[:, None]
    fx = np.fft.fftfreq(n, 1 / n)[None, :]
    r = np.sqrt(fx * fx + fy * fy)
    band = np.clip((r - lo) / max(1, lo), 0, 1) * np.exp(-((r / hi) ** 2))
    amp = np.where(r > 0, band / np.maximum(r, 1) ** (beta / 2), 0)
    return normalise(np.real(np.fft.ifft2(f * amp)))


def normalise(u, lo_pct=0.5, hi_pct=99.5):
    np = _np()
    lo, hi = np.percentile(u, [lo_pct, hi_pct])
    return np.clip((u - lo) / max(1e-9, hi - lo), 0, 1)


def to_l(u):
    np = _np()
    return Image.fromarray(np.clip(u * 255 + 0.5, 0, 255).astype(np.uint8), "L")


def save_rgba(path, rgb, alpha):
    """rgb, alpha: float arrays 0..1 (rgb may be a single plane, used for all three)."""
    lum = to_l(rgb)
    Image.merge("RGBA", (lum, lum, lum, to_l(alpha))).save(path)


def disc(n, ss=4):
    """Sphere geometry on an n x n grid, supersampled: (coverage, x, y, z) with x right, y up."""
    np = _np()
    c = (np.arange(n * ss) + 0.5) / (n * ss) * 2 - 1
    x, y = np.meshgrid(c, -c)
    rr = x * x + y * y
    inside = rr < 1
    z = np.sqrt(np.clip(1 - rr, 0, 1))

    def down(a):
        return a.reshape(n, ss, n, ss).mean(axis=(1, 3))

    return down(inside.astype(float)), down(x), down(y), down(z * inside), down


def animated_liquid() -> None:
    """Layers for the moving globe. Tiles scroll and rotate; shade, rim and mask stay put.

    liquid-tile.png    256  D3's liquid, de-banded and seamless, plus periodic detail (luminance)
    liquid-wisps.png   256  domain-warped filaments (alpha), crossfaded in two phases for churn
    liquid-streaks.png 256  D3's streaks, seamless and de-blocked (alpha)
    globe-shade.png    512  sphere shading lit from the top left (black, alpha)
    globe-rim.png      512  inner rim light, strongest at the bottom where light refracts (alpha)
    globe-mask.png     512  anti-aliased circle
    surface-glow.png   256x32  D3's hotline fade, seamless along u, for the wavy surface
    surface-shimmer.png 256x32 D3's surface texture cut to a smooth fade, seamless along u
    mote.png           32   soft glow with a hot core, for rising motes
    """
    np = _np()
    from scipy.ndimage import map_coordinates  # noqa: PLC0415

    n = 256
    src = np.asarray(load("healthBall_liquid").convert("L"), dtype=np.float64)
    base = periodic_resize(periodic(src), n)
    # The source steps every ~1/26 of the range and has 4x4 DXT blocks (8 px here); a 2.6 px
    # blur melts both and keeps the D3 swirl shapes.
    base = normalise(periodic_blur(base, 2.6))
    detail = periodic_noise(n, 5, 40, 2.2, seed=7)
    fine = periodic_noise(n, 24, 90, 1.4, seed=11)
    v = normalise(0.7 * base + 0.22 * detail + 0.08 * fine)
    v = v * v * (3 - 2 * v)  # gentle S-curve: richer darks under the bright swirls
    save_rgba(OUT / "liquid-tile.png", 0.4 + 0.6 * v, np.ones_like(v))

    # Wisps: ridged noise pushed along a smooth flow field, so filaments curl like smoke in liquid.
    w1 = periodic_noise(n, 1, 5, 3.0, seed=21) - 0.5
    w2 = periodic_noise(n, 1, 5, 3.0, seed=22) - 0.5
    body = periodic_noise(n, 3, 22, 2.4, seed=23)
    yy, xx = np.mgrid[0:n, 0:n].astype(np.float64)
    warped = map_coordinates(body, [yy + w1 * 70, xx + w2 * 70], order=3, mode="grid-wrap")
    ridge = (1 - np.abs(2 * normalise(warped) - 1)) ** 6
    density = periodic_noise(n, 1, 4, 3.0, seed=24)
    wisps = normalise(periodic_blur(ridge * (0.35 + 0.65 * density), 0.7), 1, 99.8)
    save_rgba(OUT / "liquid-wisps.png", np.ones_like(wisps), wisps)

    streak = np.asarray(load("healthBall_streaks_alpha").convert("L"), dtype=np.float64)
    streak = np.clip(periodic_blur(periodic(streak), 0.8), 0, 255) / 255
    streak = np.clip(streak / max(1e-6, np.percentile(streak, 99.7)), 0, 1)
    save_rgba(OUT / "liquid-streaks.png", np.ones_like(streak), streak)

    d = 512
    cover, x, y, z, down = disc(d)
    # Shade: lit from top left and in front. Centre stays clear, edges and bottom right fall
    # into shadow, so the liquid reads as a ball rather than a disc.
    lx, ly, lz = -0.42, 0.5, 0.76
    norm = (lx * lx + ly * ly + lz * lz) ** 0.5
    lambert = np.clip((x * lx + y * ly + z * lz) / norm, 0, 1)
    lit = (0.18 + 0.82 * z ** 0.6) * (0.72 + 0.28 * lambert)
    save_rgba(OUT / "globe-shade.png", np.zeros_like(lit), np.clip(1 - lit, 0, 1) * (cover > 0))

    # Rim: a thin band of light just inside the edge, bright at the bottom (light through the
    # liquid) and faint at the top.
    r = np.sqrt(x * x + y * y)
    band = np.clip((r - 0.74) / 0.22, 0, 1) ** 2.2 * np.clip((1.0 - r) / 0.05, 0, 1)
    bottom = np.clip(0.5 - 0.5 * y / np.maximum(r, 1e-6), 0, 1) ** 1.6
    rim = band * (0.18 + 0.82 * bottom)
    save_rgba(OUT / "globe-rim.png", np.ones_like(rim), normalise(rim, 0, 100))

    save_rgba(OUT / "globe-mask.png", np.ones_like(cover), cover)

    # Surface strips, seamless along u. The glow keeps D3's ragged lower fringe; the shimmer is
    # cut to a smooth fade so it can scroll without dragging the fringe with it.
    alpha = np.asarray(load("health_hotline_alpha"), dtype=np.float64)[..., 3][:40]
    # Mirrored first, so only the u seam is removed and the fade keeps its shape down the strip.
    alpha = periodic(np.vstack([alpha, alpha[::-1]]))[:40]
    glow = np.asarray(Image.fromarray(alpha.astype(np.float32), "F").resize((256, 32), Image.LANCZOS))
    glow = np.clip(glow / 255, 0, 1)
    save_rgba(OUT / "surface-glow.png", np.ones_like(glow), glow)
    fade = glow.mean(axis=1, keepdims=True) / max(1e-6, glow.mean(axis=1).max())
    sh = np.asarray(load("health_hotline_liquid").convert("L"), dtype=np.float64)
    sh = normalise(periodic_resize(periodic(sh), 256))[:64]
    sh = np.asarray(Image.fromarray(sh.astype(np.float32), "F").resize((256, 32), Image.LANCZOS))
    save_rgba(OUT / "surface-shimmer.png", np.clip(sh, 0, 1), np.repeat(fade, 256, axis=1))

    m = 32
    c = (np.arange(m) + 0.5) / m * 2 - 1
    mx, my = np.meshgrid(c, c)
    rr = mx * mx + my * my
    mote = np.exp(-rr * 9) * 0.75 + np.exp(-rr * 40) * 0.5
    save_rgba(OUT / "mote.png", np.ones_like(mote), np.clip(mote, 0, 1))


def surface_mask() -> None:
    """surface-mask.png 512: the globe circle, faded out over the bottom of the globe.

    The surface glow is masked by this rather than the plain circle, so a nearly empty globe
    (or one whose level is secret in combat) can't park a bright line on the bottom edge."""
    np = _np()
    cover, _, y, _, _ = disc(512)
    height = (y + 1) / 2  # 0 at the bottom of the globe, 1 at the top
    t = np.clip((height - 0.03) / (0.15 - 0.03), 0, 1)
    save_rgba(OUT / "surface-mask.png", np.ones_like(cover), cover * t * t * (3 - 2 * t))


def hotline() -> None:
    # The source is a bright edge fading down over ~32 rows (the rest is DXT wrap noise).
    # Keep that fade only: the band's top edge sits on the liquid surface and glows downward.
    alpha = load("health_hotline_alpha").split()[3].crop((0, 0, 128, 40)).resize((256, 32), Image.LANCZOS)
    white = Image.new("L", (256, 32), 255)
    Image.merge("RGBA", (white, white, white, alpha)).save(OUT / "hotline.png")


def xp_fills() -> None:
    sheet = load("2DUIBottomBar")
    strips = {"xp-orange": (9, 9, 753, 17), "xp-blue": (771, 9, 1515, 17), "xp-gold": (9, 35, 753, 43)}
    # Stretched to 1024 wide so a StatusBar can use the whole texture; the rail draws it back at 744.
    for name, box in strips.items():
        sheet.crop(box).resize((1024, 8), Image.LANCZOS).save(OUT / f"{name}.png")
    # Neutral copy of the orange strip for fills tinted by vertex color (reputation).
    orange = sheet.crop(strips["xp-orange"]).resize((1024, 8), Image.LANCZOS)
    lum = ImageEnhance.Contrast(orange.convert("L")).enhance(1.3)
    lo, hi = lum.getextrema()
    lum = lum.point(lambda v: int(255 * (v - lo) / max(1, hi - lo)))
    Image.merge("RGBA", (lum, lum, lum, orange.split()[3])).save(OUT / "xp-white.png")


def rail_fills() -> None:
    # The fills carry D3's ten segment lines, but our console's rail has its own dividers on the
    # socket pitch, so both showed once the bar filled. The rails take copies with the lines
    # painted over by the texture beside them (the cast bar, plates and auras keep the lines).
    for name in ("xp-orange", "xp-blue", "xp-white"):
        img = Image.open(OUT / f"{name}.png").convert("RGBA")
        w, h = img.size
        lum = [sum(sum(img.getpixel((x, y))[:3]) for y in range(h)) / h for x in range(w)]
        dark = set()
        for x in range(w):
            near = sorted(lum[max(0, x - 24):x + 25])
            if lum[x] < near[len(near) // 2] * 0.7:
                dark.update((x - 1, x, x + 1))
        out = img.copy()
        x = 0
        while x < w:
            if x not in dark:
                x += 1
                continue
            end = x
            while end + 1 in dark:
                end += 1
            span = end - x + 1
            # The same stretch of texture from just left of the line (right of it at the start).
            src = x - span - 4 if x - span - 4 >= 0 else end + 5
            out.paste(img.crop((src, 0, src + span, h)), (x, 0))
            x = end + 1
        out.save(OUT / f"{name}-plain.png")


def menu() -> None:
    sheet = load("2DUIBottomBar")
    atlas = Image.new("RGBA", (512, 256), (0, 0, 0, 0))
    for i, (_, *states) in enumerate(MENU_CELLS):
        for row, cx in enumerate(states):
            cell = sheet.crop((cx - CELL_W // 2, 58, cx + CELL_W // 2, 58 + CELL_H))
            atlas.alpha_composite(cell, (i * CELL_W, row * CELL_H))
    # Seventh column: the bag button, D3's coin sack on the sword's plates.
    sack = coin_sack()
    for row, cx in enumerate(MENU_CELLS[0][1:]):
        cell = blank_plate(sheet.crop((cx - CELL_W // 2, 58, cx + CELL_W // 2, 58 + CELL_H)))
        # Pressed plates are drawn smaller in D3, so the icon shrinks with them.
        icon = sack if row < 2 else sack.resize((int(sack.width * 0.9), int(sack.height * 0.9)), Image.LANCZOS)
        cell.alpha_composite(icon, ((CELL_W - icon.width) // 2, (CELL_H - icon.height) // 2 + 1))
        atlas.alpha_composite(cell, (len(MENU_CELLS) * CELL_W, row * CELL_H))
    # Eighth column: the flyout button, D3's tome on the sword's plates.
    book = tome()
    for row, cx in enumerate(MENU_CELLS[0][1:]):
        cell = blank_plate(sheet.crop((cx - CELL_W // 2, 58, cx + CELL_W // 2, 58 + CELL_H)))
        icon = book if row < 2 else book.resize((int(book.width * 0.9), int(book.height * 0.9)), Image.LANCZOS)
        cell.alpha_composite(icon, ((CELL_W - icon.width) // 2, (CELL_H - icon.height) // 2 + 1))
        atlas.alpha_composite(cell, ((len(MENU_CELLS) + 1) * CELL_W, row * CELL_H))
    atlas.save(OUT / "menu.png")


def blank_plate(cell: Image.Image) -> Image.Image:
    """Paint the icon out of a menu plate: each row of the plate's middle is re-drawn as a
    blend between two icon-free columns, which keeps the plate's vertical shading."""
    out = cell.copy()
    px = out.load()
    left, right = 10, 29
    for y in range(6, CELL_H - 6):
        a, b = px[left, y], px[right, y]
        for x in range(left + 1, right):
            t = (x - left) / (right - left)
            px[x, y] = tuple(int(a[k] * (1 - t) + b[k] * t) for k in range(4))
    return out


def tome() -> Image.Image:
    """The pentagram tome from the spellbook tab plate (2DUITabs, selected cell), cut off its red
    plate and re-toned to the embossed gold of the other menu icons, about 36 px tall. Used
    on the flyout button (Spellbook & Panels)."""
    import numpy as np
    from scipy import ndimage

    sheet = np.array(load("2DUITabs")).astype(float)
    row, col = divmod(TAB_ICONS[0] * 3 + 1, 19)
    cell = sheet[row * 151:row * 151 + 151, col * 103:col * 103 + 100]
    r, g, b, a = (cell[..., i] for i in range(4))
    lum = 0.3 * r + 0.59 * g + 0.11 * b
    # The book's four corners in the cell (it sits a little tilted on the plate).
    from PIL import ImageDraw
    outline = Image.new("L", (cell.shape[1], cell.shape[0]), 0)
    ImageDraw.Draw(outline).polygon([(28, 46), (68, 44.5), (70, 103), (29.5, 104)], fill=255)
    book = np.array(outline) > 127
    return gold_icon(cell, book, fit=(21, 31))


def gold_icon(cell: "np.ndarray", mask: "np.ndarray", fit=(22, 30)) -> Image.Image:
    """Re-tone the masked pixels of a 2DUITabs cell to the menu icons' embossed gold and fit
    them to the plate's open middle."""
    import numpy as np

    from scipy import ndimage

    r, g, b = cell[..., 0], cell[..., 1], cell[..., 2]
    lum = 0.3 * r + 0.59 * g + 0.11 * b
    lo, hi = np.percentile(lum[mask], 2), np.percentile(lum[mask], 98)
    # Clipped to 255: an overflow wraps the red channel and leaves green specks.
    v = np.clip(np.clip((lum - lo) / max(1, hi - lo), 0, 1) ** 1.2 * 215 + 62, 0, 255)
    out = np.zeros(cell.shape, dtype=np.uint8)
    out[..., 0] = v
    out[..., 1] = np.clip(v * 0.76, 0, 255)
    out[..., 2] = np.clip(v * 0.32, 0, 255)
    out[..., 3] = np.where(mask, 255, 0)
    # A dark rim under the icon, as the embossed menu icons have.
    rim = ndimage.binary_dilation(mask, iterations=2) & ~mask
    out[rim] = (34, 20, 8, 200)
    img = Image.fromarray(out, "RGBA")
    img = img.crop(img.getbbox())
    scale = min(fit[1] / img.height, fit[0] / img.width)
    return img.resize((max(1, round(img.width * scale)), max(1, round(img.height * scale))), Image.LANCZOS)


def tab_icon(icon: int, hull: bool = False) -> Image.Image:
    """An icon lifted off its red 2DUITabs plate (selected cell): everything that isn't the red
    background, cleaned up; hull fills the outline solid (the chest's dark wood reads as red)."""
    import numpy as np
    from scipy import ndimage

    sheet = np.array(load("2DUITabs")).astype(float)
    row, col = divmod(icon * 3 + 1, 19)
    cell = sheet[row * 151:row * 151 + 151, col * 103:col * 103 + 100]
    r, g, b, a = (cell[..., i] for i in range(4))
    lum = 0.3 * r + 0.59 * g + 0.11 * b
    red = (r > 1.6 * g) & (r > 1.6 * b) & (lum < 120)
    mask = (~red) & (a > 200) & (lum > 22)
    inner = np.zeros_like(mask)
    inner[24:-24, 18:-24] = True
    mask = ndimage.binary_opening(mask & inner, iterations=1)
    lab, n = ndimage.label(mask)
    sizes = ndimage.sum(mask, lab, range(1, n + 1))
    mask = np.isin(lab, [i + 1 for i, size in enumerate(sizes) if size >= max(25, 0.1 * sizes.max())])
    mask = ndimage.binary_fill_holes(ndimage.binary_closing(mask, iterations=1))
    if hull:
        from scipy.spatial import ConvexHull
        from PIL import ImageDraw
        ys, xs = np.nonzero(mask)
        pts = np.column_stack([xs, ys])
        poly = [tuple(pts[i]) for i in ConvexHull(pts).vertices]
        outline = Image.new("L", (mask.shape[1], mask.shape[0]), 0)
        ImageDraw.Draw(outline).polygon(poly, fill=255)
        mask = np.array(outline) > 127
    return gold_icon(cell, mask)


# The flyout's buttons (Lua: ns.Art.FLYOUT_CELLS): the same menu plates with gold icons.
# Panels a client lacks are left out in Lua; their cells stay in the atlas.
FLYOUT_ICONS = ["spellbook", "professions", "collections", "achievements", "groupfinder", "pvp",
                "legacy", "currency", "reputation", "fishing", "cooking", "mining", "forge"]


def journal_fish() -> Image.Image:
    """The fish from the journal's medallion, in the menu icons' embossed gold."""
    import build_journal_art
    return build_journal_art.fish_icon(26)


def cookbook_pot() -> Image.Image:
    """The cauldron from the Cookbook's medallion, in the menu icons' embossed gold."""
    import build_journal_art
    return build_journal_art.pot_icon(26)


def rockbottom_pick() -> Image.Image:
    """The pick over its rock from Rock Bottom's medallion, in the menu icons' embossed gold."""
    import build_journal_art
    return build_journal_art.pick_icon(26)


def forge_hammers() -> Image.Image:
    """The Forge's crossed hammers, in the menu icons' embossed gold."""
    import build_forge_art
    return build_forge_art.hammers_icon(26)


def menu_flyout() -> None:
    sheet = load("2DUIBottomBar")
    icons = {
        "spellbook": tome(),
        "professions": tab_icon(11),
        "collections": tab_icon(19, hull=True),
        "achievements": tab_icon(25),
        "groupfinder": tab_icon(8),
        "pvp": None,  # D3's own sword plates (the menu's old character button)
        "legacy": tab_icon(24),  # the rising arrow off the "ascend" plate
        "currency": tab_icon(6),  # gem
        "reputation": tab_icon(15),  # signet ring
        "fishing": journal_fish(),  # the angler's journal (FishingJournal.lua)
        "cooking": cookbook_pot(),  # the Cookbook (Cookbook.lua)
        "mining": rockbottom_pick(),  # Rock Bottom (Mining.lua)
        "forge": forge_hammers(),  # the Forge (Forge.lua)
    }
    # 1024 wide since the Forge's plate made 13 (ns.Art.FLYOUT_W).
    atlas = Image.new("RGBA", (1024, 256), (0, 0, 0, 0))
    for i, key in enumerate(FLYOUT_ICONS):
        for row, cx in enumerate(MENU_CELLS[0][1:]):
            plate = sheet.crop((cx - CELL_W // 2, 58, cx + CELL_W // 2, 58 + CELL_H))
            if icons[key] is None:
                atlas.alpha_composite(plate, (i * CELL_W, row * CELL_H))
                continue
            cell = blank_plate(plate)
            icon = icons[key]
            if row == 2:  # pressed plates are drawn smaller
                icon = icon.resize((max(1, int(icon.width * 0.9)), max(1, int(icon.height * 0.9))), Image.LANCZOS)
            cell.alpha_composite(icon, ((CELL_W - icon.width) // 2, (CELL_H - icon.height) // 2 + 1))
            atlas.alpha_composite(cell, (i * CELL_W, row * CELL_H))
    atlas.save(OUT / "menu-flyout.png")


def coin_sack() -> Image.Image:
    """The gold coin sack from the inventory window's medallion (x 279-323, y 52-108), lifted
    off its blue glass inside an ellipse that leaves the medallion's gold ring out, and
    re-toned to the embossed gold of the other menu icons, about 38 px tall."""
    sheet = load("2DUIInventoryGrid")
    x0, y0, x1, y1 = 279, 52, 324, 109
    cx, cy, rx, ry = 301.5, 81, 22.5, 28.5
    src = sheet.crop((x0, y0, x1, y1)).load()
    out = Image.new("RGBA", (x1 - x0, y1 - y0), (0, 0, 0, 0))
    opx = out.load()
    for y in range(y1 - y0):
        for x in range(x1 - x0):
            if ((x + x0 - cx) / rx) ** 2 + ((y + y0 - cy) / ry) ** 2 > 1:
                continue
            r, g, b, a = src[x, y]
            tie = r > 170 and g > 170 and b > 140
            if r - b > 45 or tie:
                lum = 0.3 * r + 0.59 * g + 0.11 * b
                lum = min(255, lum * 1.18)
                alpha = 255 if tie else min(255, int((r - b - 45) * 5))
                opx[x, y] = (int(lum), int(lum * 0.76), int(lum * 0.32), min(a, alpha))
    out = out.crop(out.getbbox())
    scale = 38 / out.height
    return out.resize((max(1, int(out.width * scale)), 38), Image.LANCZOS)


def glow() -> None:
    load("bottomBar_buttonFX_frameGlow").resize((256, 256), Image.LANCZOS).save(OUT / "button-glow.png")


# The Demon Hunter console is the standard one plus a blade splitting the right globe.
# Only the pixels that differ are kept, drawn over the glass when the globe is split.
BLADE_X0, BLADE_W = 1329, 64


def blade() -> None:
    plain = load_frame("BottomBar_GameRes")
    dh = load_frame("BottomBar_GameRes_DH")
    box = (BLADE_X0, 0, BLADE_X0 + BLADE_W, plain.height)
    a, b = plain.crop(box), dh.crop(box)
    out = Image.new("RGBA", b.size, (0, 0, 0, 0))
    apx, bpx, opx = a.load(), b.load(), out.load()
    for y in range(b.height):
        for x in range(b.width):
            if sum(abs(i - j) for i, j in zip(apx[x, y], bpx[x, y])) > 20:
                opx[x, y] = bpx[x, y]
    # Drop stray glass-highlight specks: keep pixels within 2px of solid blade.
    solid = [[opx[x, y][3] > 200 for y in range(out.height)] for x in range(out.width)]
    for y in range(out.height):
        for x in range(out.width):
            if opx[x, y][3] and not any(
                solid[i][j]
                for i in range(max(0, x - 2), min(out.width, x + 3))
                for j in range(max(0, y - 2), min(out.height, y + 3))
            ):
                opx[x, y] = (0, 0, 0, 0)
    pad(out, (64, 256)).save(OUT / "blade.png")


def liquid_halves() -> None:
    whole = Image.open(OUT / "liquid.png")
    whole.crop((0, 0, 128, 256)).save(OUT / "liquid-left.png")
    whole.crop((128, 0, 256, 256)).save(OUT / "liquid-right.png")


# Socket hover / press glow. The button maps to the inner 96x96 of a 128x128 texture, so the
# 16 px margin carries the outer glow and the rim sits exactly on the socket edge.
GLOW_SIZE, GLOW_MARGIN = 128, 16


def socket_glow() -> None:
    import math
    n, m = GLOW_SIZE, GLOW_MARGIN
    inner = n - 2 * m

    def dist(x, y):
        # Signed distance to the rim of the inner box (negative inside), rounded corners.
        cx = min(max(x + 0.5, m + 3), n - m - 3)
        cy = min(max(y + 0.5, m + 3), n - m - 3)
        d = math.hypot(x + 0.5 - cx, y + 0.5 - cy) - 3
        if d < 0:
            d = -min(x + 0.5 - m, n - m - x - 0.5, y + 0.5 - m, n - m - y - 0.5)
        return d

    def build(rim, inner_glow, outer_glow, fill, colour):
        out = Image.new("RGBA", (n, n), (0, 0, 0, 0))
        px = out.load()
        for y in range(n):
            for x in range(n):
                d = dist(x, y)
                a = 0.0
                if -1.6 <= d <= 1.6:
                    a = rim
                elif d < 0:
                    a = inner_glow * max(0.0, 1 + d / 9) ** 2 + fill
                else:
                    a = outer_glow * max(0.0, 1 - d / m) ** 2
                a = min(1.0, a)
                if a > 0:
                    px[x, y] = (*colour, int(255 * a))
        return out

    build(1.0, 0.45, 0.6, 0.0, (255, 214, 120)).save(OUT / "socket-hover.png")
    build(1.0, 0.75, 0.85, 0.18, (255, 190, 90)).save(OUT / "socket-press.png")


# Bag window, from D3's inventory window (2DUIInventoryGrid, left panel, 600 px wide):
#   header 0-155 (stained glass, coin-sack medallion, close X), body band 640-940 (plain dark
#   stone between the side borders, stretched vertically), footer 1000-1207 (stone plate).
# bag-frame.png stacks them in a 1024x1024 atlas at y 0, 155 and 455.
BAG_PIECES = (("header", 0, 155), ("body", 640, 940), ("footer", 1000, 1207))


def bag_frame() -> None:
    sheet = load("2DUIInventoryGrid")
    atlas = Image.new("RGBA", (1024, 1024), (0, 0, 0, 0))
    y = 0
    for _, top, bottom in BAG_PIECES:
        atlas.alpha_composite(sheet.crop((0, top, 600, bottom)), (0, y))
        y += bottom - top
    atlas.save(OUT / "bag-frame.png")


def bank_frame() -> None:
    # The bank is D3's stash: its header (treasure-chest medallion) has the same 600x155
    # layout as the inventory's, so it takes the inventory body and footer below it.
    inv = load("2DUIInventoryGrid")
    atlas = Image.new("RGBA", (1024, 1024), (0, 0, 0, 0))
    atlas.alpha_composite(load("2DUIStash").crop((0, 0, 600, 155)), (0, 0))
    y = 155
    for _, top, bottom in BAG_PIECES[1:]:
        atlas.alpha_composite(inv.crop((0, top, 600, bottom)), (0, y))
        y += bottom - top
    atlas.save(OUT / "bank-frame.png")


# Item cells (64x64 each, 512x64 atlas), from the same sheet. Order matches Bags.lua:
# empty, uncommon (D3 set green), rare (magic blue), epic (purple), legendary (orange),
# heirloom/artifact (rare yellow), new-item frame (white).
BAG_CELLS = (
    (1483, 150, 1544, 210),  # empty: dark stone
    (1623, 627, 1678, 687),  # uncommon: green (stops short of the cream frame at 1683)
    (1343, 627, 1403, 687),  # rare: blue
    (1693, 150, 1752, 210),  # epic: purple
    (1413, 627, 1473, 687),  # legendary: orange
    (1623, 150, 1682, 210),  # heirloom / artifact: yellow
    (1411, 148, 1478, 213),  # new item: white frame, whole
)


def bag_cells() -> None:
    sheet = load("2DUIInventoryGrid")
    atlas = Image.new("RGBA", (512, 64), (0, 0, 0, 0))
    for i, box in enumerate(BAG_CELLS):
        atlas.alpha_composite(sheet.crop(box).resize((64, 64), Image.LANCZOS), (i * 64, 0))
    atlas.save(OUT / "bag-cells.png")


def d3_button() -> None:
    # A plain framed plate from 2DUIButtons, for the bag window's text buttons.
    pad(load("2DUIButtons").crop((588, 210, 708, 262)), (128, 64)).save(OUT / "d3-button.png")


# Secondary-resource pips (combo points etc.): D3 item sockets with octagon-cut gems.
# pips.png, 64 px cells: socket (gold ring over a dark well), amethyst, emerald, ruby, topaz,
# diamond, then a soft round glow for the sparkle when a gem is set.
PIP_GEMS = ((0, 14), (1, 2), (1, 21), (2, 8), (2, 27))  # (row, col) in 2DInventoryGemsIcons


def pips() -> None:
    atlas = Image.new("RGBA", (512, 64), (0, 0, 0, 0))
    # Socket: dark well with a soft inner shadow, D3's gold socket ring on top.
    well = Image.new("RGBA", (64, 64), (0, 0, 0, 0))
    draw = ImageDraw.Draw(well)
    for i in range(26, 0, -1):
        shade = int(8 + 22 * (i / 26) ** 2)
        draw.ellipse((32 - i, 32 - i, 32 + i, 32 + i), fill=(shade, shade - 3, shade - 6, 255))
    # The socket image has wide transparent margins; crop to the ring so it frames the cell.
    raw = load("2DInventorySockets")
    ring = raw.crop(raw.split()[3].point(lambda v: 255 if v > 24 else 0).getbbox()).resize((64, 64), Image.LANCZOS)
    well.alpha_composite(ring)
    atlas.alpha_composite(well, (0, 0))
    sheet = load("2DInventoryGemsIcons")
    for i, (row, col) in enumerate(PIP_GEMS):
        gem = sheet.crop((col * 64, row * 64, col * 64 + 64, row * 64 + 64))
        atlas.alpha_composite(gem, ((i + 1) * 64, 0))
    glow = Image.new("RGBA", (64, 64), (0, 0, 0, 0))
    gpx = glow.load()
    for y in range(64):
        for x in range(64):
            d = ((x - 31.5) ** 2 + (y - 31.5) ** 2) ** 0.5 / 32
            if d < 1:
                gpx[x, y] = (255, 240, 210, int(255 * (1 - d) ** 2))
    atlas.alpha_composite(glow, (6 * 64, 0))
    # Ring alone, drawn over the small liquid globes.
    atlas.alpha_composite(ring, (7 * 64, 0))
    atlas.save(OUT / "pips.png")


# Secondary-resource frames, from D3's own painted art:
#   pip-horn.png    the horned skull ring from the paragon/prestige portrait frames
#                   (2DUIPrestige x 1465-1550, y 102-187), pasted so its 42 px hole is centred
#                   on a 128 px canvas; the Lua rotates it so the skull meets the globe rim.
#   pip-sockets.png Kanai's Cube bronze sockets (2DUIMedallion01), centres cut out so the
#                   liquid shows: black, orange, green, red, blue rims, 64 px cells.
HORN_BOX, HORN_HOLE = (1465, 102, 1550, 187), (42, 38)
SOCKET_XS = ((312, 5), (362, 5), (412, 5), (462, 5), (312, 55))


def pip_frames() -> None:
    import math
    ring = load("2DUIPrestige").crop(HORN_BOX)
    horn = Image.new("RGBA", (128, 128), (0, 0, 0, 0))
    horn.alpha_composite(ring, (64 - HORN_HOLE[0], 64 - HORN_HOLE[1]))
    horn.save(OUT / "pip-horn.png")

    sheet = load("2DUIMedallion01")
    atlas = Image.new("RGBA", (512, 64), (0, 0, 0, 0))
    for i, (x, y) in enumerate(SOCKET_XS):
        sock = sheet.crop((x, y, x + 40, y + 40))
        px = sock.load()
        for yy in range(40):
            for xx in range(40):
                d = math.hypot(xx - 19.5, yy - 19.5)
                r, g, b, a = px[xx, yy]
                # Open the dark centre; keep the bronze collar and the coloured rim.
                if d < 12.5 or (d < 15 and r + g + b < 70):
                    px[xx, yy] = (0, 0, 0, 0)
        atlas.alpha_composite(sock.resize((64, 64), Image.LANCZOS), (i * 64, 0))
    atlas.save(OUT / "pip-sockets.png")


# Target portrait frames: D3's own hero portrait frames (2DUIPrestige, the paragon tiers), one
# per target rank like the plate's frames: silver laurel and ram skull (normal), gold laurel and
# red banner (elite, rare), the winged demon (boss). Each is pasted so its round hole (39 px,
# D3's own size at 1080p) is centred in a 128 px cell; the Lua masks the WoW portrait into it.
#   target-rings.png 512x128: cells 0 normal, 1 elite, 2 boss
TARGET_RINGS = (
    (1254, 101, 1344, 190),  # normal: silver laurel, ram skull
    (940, 99, 1034, 188),    # elite / rare: gold laurel, red banner, horned skull
    (836, 99, 930, 199),     # boss: winged demon
)


def ring_hole(frame: Image.Image) -> tuple:
    # Flood the transparent hole from the frame's middle; returns its centre.
    alpha = frame.getchannel("A")
    w, h = frame.size
    sx, sy = w // 2, h // 2
    while alpha.getpixel((sx, sy)) >= 40:
        sy += 1
    seen, stack, xs, ys = {(sx, sy)}, [(sx, sy)], [], []
    while stack:
        x, y = stack.pop()
        xs.append(x)
        ys.append(y)
        for n in ((x + 1, y), (x - 1, y), (x, y + 1), (x, y - 1)):
            if 0 <= n[0] < w and 0 <= n[1] < h and n not in seen and alpha.getpixel(n) < 40:
                seen.add(n)
                stack.append(n)
    return (min(xs) + max(xs) + 1) / 2, (min(ys) + max(ys) + 1) / 2


def target_rings() -> None:
    sheet = load("2DUIPrestige")
    atlas = Image.new("RGBA", (512, 128), (0, 0, 0, 0))
    for i, box in enumerate(TARGET_RINGS):
        frame = sheet.crop(box)
        cx, cy = ring_hole(frame)
        x, y = i * 128 + 64 - round(cx), 64 - round(cy)
        atlas.alpha_composite(frame, (x, y))
        bb = frame.getbbox()
        print(f"  ring {i}: hole centre {cx},{cy}; art spans x {bb[0] - cx:+.1f}..{bb[2] - cx:+.1f}, y {bb[1] - cy:+.1f}..{bb[3] - cy:+.1f}")
    atlas.save(OUT / "target-rings.png")


# D3's plaques that carry a hero's level under the portrait (2DUIPrestige, top row).
LEVEL_PLATES = (313, 417, 521, 625)  # bronze, silver, gold, dark bronze; each 98x25 at y 0


def level_medallion() -> None:
    # level-medallion.png 128x128: D3's iron prestige ring around its dark-red stone disc
    # (2DUIPrestige), for your level over the console's centre skull.
    sheet = load("2DUIPrestige")
    ring = sheet.crop((11, 275, 90, 357))
    disc = sheet.crop((1062, 244, 1124, 306))
    out = Image.new("RGBA", (128, 128), (0, 0, 0, 0))
    rw = 120
    ring = ring.resize((rw, round(rw * ring.height / ring.width)), Image.LANCZOS)
    d = round(rw * 0.83)
    disc = disc.resize((d, d), Image.LANCZOS)
    out.alpha_composite(disc, (64 - d // 2, 64 - d // 2 + 2))
    out.alpha_composite(ring, (64 - ring.width // 2, 64 - ring.height // 2))
    out.save(OUT / "level-medallion.png")


def level_plates() -> None:
    sheet = load("2DUIPrestige")
    atlas = Image.new("RGBA", (128, 128), (0, 0, 0, 0))
    for i, x in enumerate(LEVEL_PLATES):
        atlas.alpha_composite(sheet.crop((x, 0, x + 98, 25)), (0, i * 32))
    atlas.save(OUT / "level-plates.png")


def shimmer() -> None:
    # D3's surface texture as a seamless luminance tile; scrolled inside the surface band.
    lum = load("health_hotline_liquid").convert("L")
    lo, hi = lum.getextrema()
    lum = wrap_blend(lum.point(lambda v: int(255 * (v - lo) / max(1, hi - lo))))
    Image.merge("RGBA", (lum, lum, lum, Image.new("L", lum.size, 255))).save(OUT / "liquid-shimmer.png")


# The stand-alone cast bar's art (CastRail.lua mirrors these boxes in ns.Art.CAST_BARS).
CAST_BAR_PIECES = {
    # name: (sheet, source box, atlas position, slot in the piece, share of the slot's alpha kept)
    "paragon": ("2DUIParagon", (1196, 2, 1988, 100), (0, 0), (124, 19, 648, 58), 0.3),
    "demon": ("2DUIBossBar", (12, 72, 290, 147), (0, 104), (14, 12, 230, 18), 0.0),
    "lava": ("2DUIBossBar", (372, 4, 684, 52), (300, 104), None, None),
}


def cast_bars() -> None:
    atlas = Image.new("RGBA", (1024, 256), (0, 0, 0, 0))
    for name, (sheet, box, at, slot, keep) in CAST_BAR_PIECES.items():
        piece = load(sheet).crop(box)
        if slot:
            # Open the bar's slot: the Paragon bar keeps a little of its glass (its inner shadow),
            # the boss bar's opaque slot goes.
            x, y, w, h = slot
            alpha = piece.getchannel("A")
            px = alpha.load()
            for yy in range(y, y + h):
                for xx in range(x, x + w):
                    px[xx, yy] = int(px[xx, yy] * keep)
            piece.putalpha(alpha)
        atlas.alpha_composite(piece, at)
    atlas.save(OUT / "cast-bars.png")
    # The lava again on its own, for the StatusBar (a fill crops its texture's coordinates).
    load("2DUIBossBar").crop(CAST_BAR_PIECES["lava"][1]).resize((512, 64), Image.LANCZOS).save(OUT / "cast-lava.png")
    print("cast-bars.png, cast-lava.png")


# D3's skill timer: a tab on a socket while the skill's effect is up, with a bar inside that
# drains as it runs out. 2DUIBottomBar names these BuffDurationFrame (steel tab),
# BuffDurationFrameOnMouse (gold tab, the mouse pair), BuffDurationBarFill (green) and
# BuffDurationBarFill_Yellow; GameHUDPC.ui gives every skill slot both fills. Each tab is 59x19; its top 8 rows tuck behind the socket,
# so only rows 8-18 are kept. The fill sits 2 px in and 1 px down from the kept part.
#   skill-timer.png 128x32: steel tab (0,0 59x11), gold tab (64,0 59x11),
#   amber fill (0,16 55x9), green fill (64,16 55x9)
def skill_timer() -> None:
    sheet = load("2DUIBottomBar")
    atlas = Image.new("RGBA", (128, 32), (0, 0, 0, 0))
    atlas.paste(sheet.crop((1828, 60, 1887, 71)), (0, 0))
    atlas.paste(sheet.crop((1905, 60, 1964, 71)), (64, 0))
    atlas.paste(sheet.crop((1753, 62, 1808, 71)), (0, 16))
    atlas.paste(sheet.crop((1830, 91, 1885, 100)), (64, 16))
    atlas.save(OUT / "skill-timer.png")


def socket() -> None:
    frame = load("BottomBar_GameRes")
    pad(frame.crop((336, 104, 412, 184)), (128, 128)).save(OUT / "socket.png")


# Addon icon (TOC IconTexture + minimap button): D3's red portrait orb inside a prestige
# portrait frame from 2DUIPrestige, both native art. The frame is centred on its hole, the
# orb sized to fill the hole, and the result padded so LibDBIcon's 5% texcoord inset only
# trims transparency. TGA, since the TOC icon loader is not known to take PNG on this client.
ICON_FRAMES = {
    "gold": (940, 99, 1034, 187),     # gold laurel, red banner, horned skull
    "iron": (1465, 102, 1550, 187),   # iron laurel, ram skull (same ring as pip-horn)
    "bronze": (1673, 102, 1758, 188), # bronze spiked ring, small skull
}
ICON_FRAME = "gold"
ICON_ORB = (1062, 244, 1123, 305)


def icon() -> None:
    sheet = load("2DUIPrestige")
    frame = sheet.crop(ICON_FRAMES[ICON_FRAME])
    alpha = frame.getchannel("A")
    w, h = frame.size
    # Flood the transparent hole from the frame's centre to find its centre and size.
    seen, stack, xs, ys = {(w // 2, h // 2)}, [(w // 2, h // 2)], [], []
    while stack:
        x, y = stack.pop()
        xs.append(x)
        ys.append(y)
        for nx, ny in ((x + 1, y), (x - 1, y), (x, y + 1), (x, y - 1)):
            if 0 <= nx < w and 0 <= ny < h and (nx, ny) not in seen and alpha.getpixel((nx, ny)) < 40:
                seen.add((nx, ny))
                stack.append((nx, ny))
    hx, hy = (min(xs) + max(xs)) / 2, (min(ys) + max(ys)) / 2
    d = max(max(xs) - min(xs), max(ys) - min(ys)) + 7
    orb = sheet.crop(ICON_ORB).resize((d, d), Image.LANCZOS)
    c = max(w, h) + 4
    canvas = Image.new("RGBA", (c * 2, c * 2), (0, 0, 0, 0))
    canvas.alpha_composite(orb, (c - d // 2, c - d // 2))
    canvas.alpha_composite(frame, (c - round(hx), c - round(hy)))
    box = canvas.getbbox()
    r = max(abs(box[0] - c), abs(box[2] - c), abs(box[1] - c), abs(box[3] - c))
    r = int(r * 1.08)  # padding for the texcoord inset
    canvas = canvas.crop((c - r, c - r, c + r, c + r)).resize((64, 64), Image.LANCZOS)
    canvas.save(OUT / "icon.tga")


# 2DUITabs: 19 columns at a 103 px pitch, rows every 151 px; each icon is three cells in a row
# (normal, selected, dim). The flyout's icons are lifted off the selected cells (tab_icon).
TAB_ICONS = [27, 11, 19, 25, 8, 17]  # tome, hammer, chest, star, eye, crossed swords


# unit-frames.png pieces: name -> (source sheet, source box, atlas position). Lua mirrors the
# atlas boxes in ns.Art.UNIT (with each frame's bar interior).
UNIT_PIECES = {
    "boss": ("2DUIEnemyHPbar", (515, 0, 1006, 87), (0, 0)),
    "elite": ("2DUIEnemyHPbar", (1023, 0, 1448, 47), (500, 0)),
    "normal": ("2DUIEnemyHPbar", (6, 102, 300, 143), (0, 92)),
    "fill": ("2DUIEnemyHPbar", (311, 101, 561, 118), (300, 92)),
    "party": ("2DUIPartyUI", (0, 48, 106, 100), (0, 140)),
    "partyGold": ("2DUIPartyUI", (106, 48, 212, 100), (110, 140)),
    # D3's thin progress bar (2DUIControls), empty, for the target's cast bar.
    "cast": ("2DUIControls", (1022, 57, 1318, 71), (0, 200)),
}


# Each frame's dark bar slot (relative to the piece), cut out so the health bar drawn under the
# frame shows through. Same rects as ns.Art.UNIT[...].bar.
UNIT_SLOTS = {
    "boss": (76, 25, 339, 19),
    "elite": (43, 17, 339, 17),
    "normal": (21, 11, 252, 18),
    "party": (18, 29, 70, 10),
    "partyGold": (18, 29, 70, 10),
    "cast": (3, 2, 290, 10),
}


def levelled(strip: Image.Image, ends: float = 0.88, smooth: int = 31) -> Image.Image:
    # Even out a strip's lighting along its length: divide each column by the strip's smoothed
    # brightness there, then light it flat with a gentle fall to `ends` at the very ends. The
    # grain and the highlight line (both vertical detail) survive untouched.
    import math
    w, h = strip.size
    px = strip.load()
    col = [sum(sum(px[x, y][:3]) for y in range(h)) / (3 * h) for x in range(w)]
    half = smooth // 2
    sm = []
    for x in range(w):
        lo, hi = max(0, x - half), min(w, x + half + 1)
        sm.append(max(1.0, sum(col[lo:hi]) / (hi - lo)))
    # The level to light everything at: the strip's own lit middle.
    mid = sorted(sm)[int(len(sm) * 0.8)]
    out = strip.copy()
    po = out.load()
    for x in range(w):
        t = min(x, w - 1 - x) / (w * 0.12)  # 0 at the ends, 1 from 12% in
        shape = ends + (1 - ends) * (0.5 - 0.5 * math.cos(math.pi * min(1.0, t)))
        gain = mid * shape / sm[x]
        for y in range(h):
            r, g, b, a = po[x, y]
            po[x, y] = (min(255, int(r * gain)), min(255, int(g * gain)), min(255, int(b * gain)), a)
    return out


def unit_gloss() -> None:
    # unit-gloss.png 8x32: drawn over the whole bar (well and fill) to make it read as a glass
    # tube, as the globes do: an inner shadow under the frame's top and bottom lip, and a soft
    # white band across the upper third. Alpha only; stretched to the bar's slot.
    img = Image.new("RGBA", (8, 32), (0, 0, 0, 0))
    px = img.load()
    for y in range(32):
        t = (y + 0.5) / 32
        # Shadow: strongest at the top lip, a lighter one at the bottom.
        top = max(0.0, 1 - t / 0.2) ** 1.6 * 0.62
        bottom = max(0.0, 1 - (1 - t) / 0.16) ** 1.6 * 0.5
        shade = max(top, bottom)
        # Glass: a band peaking a quarter of the way down.
        import math
        gloss = math.exp(-((t - 0.27) / 0.09) ** 2) * 0.16
        if gloss > shade:
            v = (255, 255, 255, int(255 * gloss))
        else:
            v = (0, 0, 0, int(255 * shade))
        for x in range(8):
            px[x, y] = v
    img.save(OUT / "unit-gloss.png")


def unit_glow() -> None:
    # unit-glow.png 64x32, drawn ADD at the fill's right end. Two white sprites, each 18 wide
    # with the edge at x=14 (14 px back into the fill, 4 ahead): the red bloom at x 0-18 and
    # the thin hot core at x 32-50, tinted separately so the bloom can follow the fill colour.
    import math
    img = Image.new("RGBA", (64, 32), (0, 0, 0, 255))
    px = img.load()
    back = 14
    for x in range(18):
        d = x - back + 0.5
        bloom = math.exp(-(d / 6.0) ** 2) if d <= 0 else math.exp(-(d / 1.6) ** 2)
        core = math.exp(-(d / 0.9) ** 2)
        for y in range(32):
            v = 1 - abs((y + 0.5) / 32 * 2 - 1)
            v = 0.35 + 0.65 * v ** 0.6  # strongest mid-bar, still reaching the lips
            b = int(255 * min(1.0, bloom * v))
            c = int(255 * min(1.0, core * v))
            px[x, y] = (b, b, b, 255)
            px[32 + x, y] = (c, c, c, 255)
    img.save(OUT / "unit-glow.png")


def unit_frames() -> None:
    atlas = Image.new("RGBA", (1024, 256), (0, 0, 0, 0))
    for name, (src, box, pos) in UNIT_PIECES.items():
        piece = load(src).crop(box)
        slot = UNIT_SLOTS.get(name)
        if slot:
            x, y, w, h = slot
            px = piece.load()
            for j in range(y, y + h):
                for i in range(x, x + w):
                    r, g, b, a = px[i, j]
                    # The dark slot goes clear; its glass sheen stays as a faint highlight over
                    # the fill, and the gold or silver rim pixels stay solid.
                    m = max(r, g, b)
                    if m < 110:
                        px[i, j] = (r, g, b, min(a, max(0, (m - 30) * 2)))
        atlas.alpha_composite(piece, pos)
    # Neutral copy of the red fill, tinted by vertex color (friendly green, pet health).
    red = load("2DUIEnemyHPbar").crop(UNIT_PIECES["fill"][1])
    lum = red.split()[0].point(lambda v: min(255, int(v * 1.05)))
    white = Image.merge("RGBA", (lum, lum, lum, red.split()[3]))
    atlas.alpha_composite(white, (560, 92))
    atlas.save(OUT / "unit-frames.png")
    # StatusBars rewrite their fill's texcoords, so the fills also go out as whole files. These
    # use D3's wider red strip (340 px, x 1462-1802) so a stretched bar stays sharp. D3 lights
    # that strip in the middle and lets both ends fall to near black; a StatusBar crops rather
    # than stretches, so a low bar would show only the dark end. levelled() evens it out.
    wide = levelled(load("2DUIEnemyHPbar").crop((1462, 32, 1802, 49)))
    wide.resize((512, 16), Image.LANCZOS).save(OUT / "unit-fill.png")
    wl = wide.split()[0].point(lambda v: min(255, int(v * 1.05)))
    Image.merge("RGBA", (wl, wl, wl, wide.split()[3])).resize((512, 16), Image.LANCZOS).save(OUT / "unit-fill-white.png")
    # The empty well under the bar: D3's matching dark strip (same 17 rows, right above the
    # red one), so missing health is shaded, never see-through.
    well = levelled(load("2DUIEnemyHPbar").crop((1462, 5, 1802, 22)))
    well.resize((512, 16), Image.LANCZOS).save(OUT / "unit-well.png")
    unit_gloss()
    unit_glow()
    level_plates()
    level_medallion()
    # The cast bar's glowing orange fill, from the same control filled (x 717-1006).
    cast = load("2DUIControls").crop((717, 59, 1006, 69)).resize((512, 16), Image.LANCZOS)
    cast.save(OUT / "cast-fill.png")
    cast_fill_white(cast).save(OUT / "cast-fill-white.png")


def cast_fill_white(cast: Image.Image) -> Image.Image:
    """The cast fill's glowing band in grey, its hot core lifted to white, for StatusBars tinted
    in Lua (the swing timer's off-hand and ranged bars). Desaturating the orange in the client
    tops out at 60% grey, which any tint turns to mud."""
    lum = cast.convert("RGB").convert("L")
    top = max(lum.getextrema()[1], 1)
    lum = lum.point(lambda v: min(255, int(v * 255 / top)))
    return Image.merge("RGBA", (lum, lum, lum, cast.split()[3]))


# Globe auras (GlobeAura.lua): light radiating from behind a globe while a buff is up. Each
# sprite is square and drawn AURA_SCALE times the globe's diameter, centred on the globe, so the
# globe's rim falls at radius AURA_RIM of the sprite (1 = the sprite's edge). Everything inside
# the rim is hidden behind the globe; everything is white in an alpha ramp, drawn ADD and tinted
# in Lua (a saturated tint on the wide layers, a pale hot one near the rim, like D3's fire FX).
AURA_SCALE = 2.0
AURA_RIM = 1 / AURA_SCALE


def polar_noise(n_theta, n_rho, k_theta, k_rho, beta, seed, min_theta=0, fold=0):
    """Noise on a (rho, theta) grid, seamless around theta. k_theta / k_rho: the highest cycles
    across the grid on each axis; long and thin in rho when k_rho is small (streaks, rays).
    min_theta drops variations slower than that many cycles round the circle: without it the
    1/f weighting lets one or two lobes take over and the sprite looks off centre.
    fold keeps only variations that repeat `fold` times round the circle: the pattern is then
    exactly fold-way symmetric, so it can't lean any way however it turns."""
    np = _np()
    rng = np.random.default_rng(seed)
    f = np.fft.fft2(rng.standard_normal((n_rho, n_theta)))
    fr = np.fft.fftfreq(n_rho, 1 / n_rho)[:, None] / k_rho
    ft = np.fft.fftfreq(n_theta, 1 / n_theta)[None, :] / k_theta
    r = np.sqrt(fr * fr + ft * ft)
    amp = np.exp(-r * r) / np.maximum(r, 1 / max(k_theta, k_rho)) ** (beta / 2)
    amp[0, 0] = 0
    cycles = np.abs(np.fft.fftfreq(n_theta, 1 / n_theta)).round().astype(int)
    if min_theta:
        amp[:, cycles < min_theta] = 0
    if fold:
        amp[:, cycles % fold != 0] = 0
    return normalise(np.real(np.fft.ifft2(f * amp)))


def smoothstep(e0, e1, x):
    np = _np()
    t = np.clip((x - e0) / (e1 - e0), 0, 1)
    return t * t * (3 - 2 * t)


def polar_to_square(field, n, ss=2):
    """Resample a (rho 0..1, theta 0..2pi) field onto an n x n sprite, supersampled ss x ss.
    Theta 0 points right, counter-clockwise with y up; rho beyond 1 is empty."""
    np = _np()
    from scipy.ndimage import map_coordinates  # noqa: PLC0415

    n_rho, n_theta = field.shape
    c = (np.arange(n * ss) + 0.5) / (n * ss) * 2 - 1
    x, y = np.meshgrid(c, -c)
    rho = np.sqrt(x * x + y * y)
    theta = np.arctan2(y, x) % (2 * np.pi)
    # Wrap theta by padding one column so the seam interpolates across.
    wrapped = np.concatenate([field, field[:, :1]], axis=1)
    coords = np.array([np.clip(rho, 0, 1) * (n_rho - 1), theta / (2 * np.pi) * n_theta])
    out = map_coordinates(wrapped, coords, order=3, mode="nearest")
    out = np.where(rho <= 1, out, 0)
    return np.clip(out, 0, None).reshape(n, ss, n, ss).mean(axis=(1, 3))


def save_glow(path, alpha, seed):
    """White sprite with the glow in alpha, dithered so the faint ADD tails don't band."""
    np = _np()
    rng = np.random.default_rng(seed)
    a = np.clip(alpha, 0, 1)
    a = np.clip(a + (rng.random(a.shape) - 0.5) / 255, 0, 1)
    save_rgba(path, np.ones_like(a), a)


def globe_aura() -> None:
    """aura-corona.png 256x256, aura-rays-a/b.png 512x512, aura-wisps-a/b.png 256x256, aura-ring.png 512x512.

    corona: a bright band hugging the rim, its thickness wavering round the circle, over a wide
            soft halo. The halo makes the console art read as lit from behind.
    rays:   god rays, as D3 draws them for the Crusader (X1_Crusader_GodRays): long thin streaks of
            uneven reach and strength, broken along their length. Two cells with their own
            seeds turn against each other in Lua, so the rays shimmer rather than spin.
    wisps:  short licks of flame off the rim, leaning as they rise, like D3's passive skill glow
            (bottomBar_buttonFX_passiveGlow_continuous). Two cells crossfade and drift outward.
    """
    np = _np()
    rim = AURA_RIM
    n_theta, n_rho = 2048, 512
    rho = np.linspace(0, 1, n_rho)[:, None]
    theta = np.linspace(0, 2 * np.pi, n_theta, endpoint=False)[None, :]
    inside = 1 - smoothstep(rim - 0.04, rim + 0.005, rho)  # hidden behind the globe; filled so no seam shows
    edge_fade = 1 - smoothstep(0.86, 0.99, rho)

    # Corona: tight band whose thickness breathes round the rim, plus a broad halo.
    lobes = polar_noise(n_theta, 8, 14, 1, 1.6, 11)[0][None, :]
    width = 0.045 * (0.7 + 0.8 * lobes)
    d = np.clip(rho - rim, 0, None)
    band = np.exp(-d / width)
    halo = np.exp(-((d / 0.22) ** 2)) * 0.42
    corona = np.maximum(inside, np.clip(band * 0.85 + halo, 0, 1)) * edge_fade
    save_glow(OUT / "aura-corona.png", polar_to_square(corona, 256), 1)

    # Rays: streak noise (fine across, long along) sharpened into beams; each angle's reach set by
    # slow noise so the outline is ragged, and gaps along the beams from coarser noise.
    cells = []
    for seed in (21, 22):
        streak = polar_noise(n_theta, n_rho, 150, 3, 1.2, seed)
        beams = smoothstep(0.42, 1.0, streak) ** 1.6
        reach_n = polar_noise(n_theta, 8, 22, 1, 1.4, seed + 100)[0][None, :]
        reach = rim + 0.16 + 0.32 * reach_n ** 1.3
        t = np.clip((rho - rim) / (reach - rim), 0, 1)
        along = smoothstep(0.0, 0.06, t) * (1 - t) ** 1.7
        breaks = 0.55 + 0.45 * polar_noise(n_theta, n_rho, 60, 10, 1.0, seed + 200)
        soft = 0.22 * (1 - smoothstep(rim, rim + 0.3, rho)) * smoothstep(rim - 0.01, rim + 0.02, rho)
        # A few long beams cut through the fringe, thinning as they go, so the light reaches out
        # unevenly instead of stopping in a ring.
        rng = np.random.default_rng(seed + 300)
        hero = np.zeros_like(rho * theta)
        for _ in range(14):
            phi = rng.uniform(0, 2 * np.pi)
            sigma = rng.uniform(0.005, 0.014)
            far = rng.uniform(0.72, 0.96)
            gain = rng.uniform(0.45, 0.9)
            dphi = (theta - phi + np.pi) % (2 * np.pi) - np.pi
            tt = np.clip((rho - rim) / (far - rim), 0, 1)
            spread = sigma * (1 + 1.5 * tt)
            hero += gain * np.exp(-((dphi / spread) ** 2)) * smoothstep(0, 0.05, tt) * (1 - tt) ** 1.4
        rays = np.clip(beams * along * breaks * 1.25 + hero * breaks + soft, 0, 1) * edge_fade
        rays = np.maximum(rays, inside * 0.5)
        cells.append(polar_to_square(rays, 512))
    # Separate files, not an atlas: Lua spins them by texcoords, which would pull a neighbouring
    # cell into the corners. Clamped to transparent, the corners stay empty.
    for cell, suffix in zip(cells, "ab"):
        save_glow(OUT / f"aura-rays-{suffix}.png", cell, 2)

    # Wisps: ridged turbulence, warped so each tongue leans, cut off a short way past the rim.
    cells = []
    for seed in (31, 32):
        base = polar_noise(n_theta, n_rho, 36, 9, 1.8, seed, min_theta=8, fold=4)
        warp = (polar_noise(n_theta, n_rho, 6, 3, 2.0, seed + 50) - 0.5) * 0.35
        shifted = np.empty_like(base)
        cols = np.arange(n_theta)
        for i in range(n_rho):
            lean = warp[i] * (i / n_rho) * n_theta * 0.05 + (i / n_rho) * n_theta * 0.012
            shifted[i] = np.interp((cols - lean) % n_theta, cols, base[i], period=n_theta)
        ridge = 1 - np.abs(shifted * 2 - 1)
        tongues = smoothstep(0.55, 1.0, ridge) ** 1.3
        reach_n = polar_noise(n_theta, 8, 40, 1, 1.2, seed + 100, min_theta=6, fold=4)[0][None, :]
        reach = rim + 0.06 + 0.16 * reach_n
        t = np.clip((rho - rim + 0.01) / (reach - rim + 0.01), 0, 1)
        along = smoothstep(0.0, 0.12, t) * (1 - t) ** 1.25
        wisps = np.clip(tongues * along * 1.4, 0, 1) * edge_fade
        cells.append(polar_to_square(wisps, 256))
    for cell, suffix in zip(cells, "ab"):
        save_glow(OUT / f"aura-wisps-{suffix}.png", cell, 3)

    # Shockwave ring for the flashes (lit, rekindled, judged away): a hard leading edge on the
    # rim with a soft trail inside it, torn in places, hollow so it can swell past the globe
    # without painting a disc.
    tear = polar_noise(n_theta, 8, 24, 1, 1.3, 41, min_theta=6, fold=3)[0][None, :]
    grain = polar_noise(n_theta, n_rho, 90, 6, 1.1, 42, min_theta=12, fold=3)
    d = rho - rim
    lead = np.exp(-((np.clip(d, 0, None) / 0.009) ** 2))
    trail = np.exp(np.clip(d, None, 0) / 0.035) * 0.8
    ring = np.where(d >= 0, lead, trail) * (0.2 + 0.8 * smoothstep(0.25, 0.75, tear)) * (0.45 + 0.55 * grain ** 1.5)
    ring = np.clip(ring, 0, 1) * edge_fade
    ring *= smoothstep(rim - 0.36, rim - 0.2, rho)  # hollow centre
    save_glow(OUT / "aura-ring.png", polar_to_square(ring, 512), 4)


def globe_shell() -> None:
    """Shields over a globe's glass, D3's Diamond Skin read as a crystal shell. Drawn the size
    of the globe, sphere filling the square's disc, white in alpha, tinted in Lua.

      shell-rim.png    512x512  fresnel: clear in the middle, bright toward the edge, a hard lip
      shell-facets.png 512x512  crystal facets on the sphere: bright seams, each face its own
                                strength, strongest toward the rim
      shell-sheen.png  256x256  a soft diagonal glint band, slid across under the globe mask
      shell-shard-a/b.png 64x64 two shard shapes with lit edges, thrown out when a shell breaks
    """
    np = _np()
    n, ss = 512, 2
    c = (np.arange(n * ss) + 0.5) / (n * ss) * 2 - 1
    x, y = np.meshgrid(c, -c)
    rr = x * x + y * y
    inside = rr < 1
    z = np.sqrt(np.clip(1 - rr, 0, 1))

    def down(a):
        return a.reshape(n, ss, n, ss).mean(axis=(1, 3))

    r = np.sqrt(rr)
    fres = (1 - z) ** 2.2
    lip = np.exp(-(((r - 0.975) / 0.012) ** 2))
    rim = np.clip((fres * 0.85 + lip * 0.9) * inside, 0, 1)
    save_glow(OUT / "shell-rim.png", down(rim), 5)

    # Facets: Voronoi cells of points on the front of the sphere, measured on the sphere.
    rng = np.random.default_rng(51)
    k = 46
    u = rng.uniform(-1, 1, k)
    phi = rng.uniform(0, 2 * np.pi, k)
    sx, sy = np.sqrt(1 - u * u) * np.cos(phi), np.sqrt(1 - u * u) * np.sin(phi)
    sz = np.abs(u)
    seeds = np.stack([sx, sy, sz], 1)
    seeds = seeds[seeds[:, 2] > -0.1]
    P = np.stack([x, y, z], -1)[..., None, :]
    d = np.linalg.norm(P - seeds[None, None], axis=-1)
    order = np.sort(d, axis=-1)
    d1, d2 = order[..., 0], order[..., 1]
    nearest = np.argmin(d, axis=-1)
    seam = np.exp(-((d2 - d1) / 0.018) ** 2)
    face = rng.uniform(0.15, 0.55, len(seeds))[nearest]
    facets = (seam * 0.95 + face * 0.35) * (0.35 + 0.65 * (1 - z) ** 0.8) * inside
    save_glow(OUT / "shell-facets.png", down(np.clip(facets, 0, 1)), 6)

    m = 256
    cc = (np.arange(m) + 0.5) / m * 2 - 1
    gx, gy = np.meshgrid(cc, -cc)
    band = np.exp(-(((gx + gy) / np.sqrt(2) / 0.16) ** 2)) * 0.9 + np.exp(-(((gx + gy) / np.sqrt(2) / 0.04) ** 2)) * 0.5
    save_glow(OUT / "shell-sheen.png", np.clip(band, 0, 1), 7)

    # Shards: irregular slivers, filled faintly with bright edges.
    from PIL import ImageDraw, ImageFilter  # noqa: PLC0415
    shapes = {"a": [(30, 2), (44, 22), (36, 61), (20, 40)], "b": [(8, 12), (56, 4), (40, 30), (22, 58)]}
    for name, pts in shapes.items():
        big = Image.new("L", (256, 256), 0)
        draw = ImageDraw.Draw(big)
        p4 = [(px * 4, py * 4) for px, py in pts]
        draw.polygon(p4, fill=70)
        draw.line(p4 + [p4[0]], fill=255, width=7)
        a = big.filter(ImageFilter.GaussianBlur(2)).resize((64, 64), Image.LANCZOS)
        white = Image.new("L", (64, 64), 255)
        Image.merge("RGBA", (white, white, white, a)).save(OUT / f"shell-shard-{name}.png")


def globe_surge() -> None:
    """aura-spiral.png 512x512: arms of light curling in to the rim, turned and shrunk in Lua so
    they pour into the globe (Evocation, Innervate, drinking). Same frame as the auras.
    aura-topweight.png 256x256: the mask that keeps a swirl's light over the top of the globe."""
    np = _np()
    rim = AURA_RIM
    n_theta, n_rho = 2048, 512
    rho = np.linspace(0, 1, n_rho)[:, None]
    theta = np.linspace(0, 2 * np.pi, n_theta, endpoint=False)[None, :]
    # Many thin arms all the way round, so it reads as a vortex rather than a few swooshes.
    # Five-way symmetric: varied within each fifth of the circle, centred however it turns.
    streak = polar_noise(n_theta, n_rho, 90, 4, 1.1, 61, min_theta=12, fold=5)
    # Curl: shift each ring of the noise by an angle that grows with the log of the radius.
    curl = np.log(np.clip(rho, rim, 1) / rim) * 3.2
    cols = np.arange(n_theta)
    shifted = np.empty_like(streak)
    for i in range(n_rho):
        shifted[i] = np.interp((cols + curl[i, 0] / (2 * np.pi) * n_theta) % n_theta, cols, streak[i], period=n_theta)
    arms = smoothstep(0.45, 1.0, shifted) ** 1.3
    # Close to the rim: the globe sits against the console, which hides everything to one side,
    # so a wide swirl only ever shows as a wedge off to the other.
    t = np.clip((rho - rim) / (0.72 - rim), 0, 1)
    along = smoothstep(0, 0.08, t) * (1 - t) ** 1.2
    spiral = np.clip(arms * along * 1.5, 0, 1) * (1 - smoothstep(0.86, 0.99, rho))
    save_glow(OUT / "aura-spiral.png", polar_to_square(spiral, 512), 8)

    # aura-topweight.png 256x256: a mask, full over the top and fading down the sides to the
    # bottom. It stays put while the swirl turns, so the swirl's light sits over the globe,
    # where both sides are in view, instead of wherever the console and gargoyle leave a gap.
    m = 256
    c = (np.arange(m) + 0.5) / m * 2 - 1
    x, y = np.meshgrid(c, -c)
    up = y / np.maximum(np.hypot(x, y), 1e-6)  # sine of the angle: 1 straight up, -1 down
    weight = 0.2 + 0.8 * smoothstep(-0.25, 0.95, up)
    save_glow(OUT / "aura-topweight.png", weight, 9)


def _bolt_path(rng, a, b, rough, depth, decay=0.55):
    """Jagged path from a to b by midpoint displacement; rough: sideways kick, of the length.
    decay: how fast the kicks shrink per level (higher keeps more fine zigzag)."""
    np = _np()
    pts = [np.array(a, float), np.array(b, float)]
    for _ in range(depth):
        out = [pts[0]]
        for p, q in zip(pts, pts[1:]):
            d = q - p
            n = np.array([-d[1], d[0]])
            mid = (p + q) / 2 + n * rng.normal(0, rough)
            out += [mid, q]
        pts = out
        rough *= decay
    return pts


def _fork(rng, pts, depth, width, out, spread=0.9, reach=(0.35, 0.6)):
    """Forks off a path: each leaves at a random point, heads off at an angle to the path for
    part of the remaining length, and may fork again. Appends (points, width0, width1)."""
    np = _np()
    if depth <= 0 or len(pts) < 8:
        return
    for _ in range(rng.integers(1, 3)):
        i = int(rng.integers(len(pts) // 5, len(pts) * 4 // 5))
        p, q = np.array(pts[i]), np.array(pts[min(len(pts) - 1, i + 4)])
        d = q - p
        d = d / (np.linalg.norm(d) + 1e-9)
        ang = rng.choice([-1, 1]) * rng.uniform(0.35, spread)
        dirv = np.array([d[0] * np.cos(ang) - d[1] * np.sin(ang), d[0] * np.sin(ang) + d[1] * np.cos(ang)])
        rest = np.linalg.norm(np.array(pts[-1]) - p)
        end = p + dirv * rest * rng.uniform(*reach)
        branch = _bolt_path(rng, p, end, 0.3, 5)
        out.append((branch, width, width * 0.2))
        _fork(rng, branch, depth - 1, width * 0.6, out, spread, reach)


def _glow_lines(size, paths, ss=4):
    """Lightning look: a thin white-hot core, a tight glow and a wide soft one. paths: lists of
    (points, width) or (points, width at the start, width at the end) in sprite pixels; a
    tapered line thins from its root to its tip."""
    from PIL import ImageDraw, ImageFilter  # noqa: PLC0415
    np = _np()
    big = Image.new("L", (size * ss, size * ss), 0)
    draw = ImageDraw.Draw(big)
    for path in paths:
        pts, w0 = path[0], path[1]
        w1 = path[2] if len(path) > 2 else w0
        n = len(pts) - 1
        for k in range(n):
            w = w0 + (w1 - w0) * (k / max(1, n))
            (x0, y0), (x1, y1) = pts[k], pts[k + 1]
            draw.line([(float(x0) * ss, float(y0) * ss), (float(x1) * ss, float(y1) * ss)], fill=255, width=max(1, int(round(w * ss))))
            r = w * ss / 2
            draw.ellipse([float(x1) * ss - r, float(y1) * ss - r, float(x1) * ss + r, float(y1) * ss + r], fill=255)
    core = np.asarray(big.filter(ImageFilter.GaussianBlur(ss * 0.5)).resize((size, size), Image.LANCZOS)).astype(float) / 255
    tight = np.asarray(big.filter(ImageFilter.GaussianBlur(ss * 2.2)).resize((size, size), Image.LANCZOS)).astype(float) / 255
    wide = np.asarray(big.filter(ImageFilter.GaussianBlur(ss * 7)).resize((size, size), Image.LANCZOS)).astype(float) / 255
    return np.clip(core * 1.4 + tight * 1.7 + wide * 1.5, 0, 1)


def _jagged_arc(rng, c, radius, start, span, steps=96):
    """A path hugging a circle: a slow wander in and out plus fine jitter."""
    np = _np()
    th = start + np.linspace(0, span, steps)
    wander = np.cumsum(rng.normal(0, 2.0, steps))
    wander -= np.linspace(wander[0], wander[-1], steps)
    fine = rng.normal(0, 1.6, steps) * (rng.random(steps) < 0.6)
    rr = radius + wander + fine
    return [(c + r * np.cos(t), c - r * np.sin(t)) for r, t in zip(rr, th)]


def globe_storm() -> None:
    """Lightning Shield (GlobeAura.lua's storm radiance).

      storm-bolt-a..d.png 256x256   forked bolts from the bottom middle to near the top, thick at
                                    the root and thinning to the tips, turned in Lua to strike
                                    outward off the rim
      storm-arcs-a..f.png 512x512   arcs crawling along the rim, in the aura frame (rim a quarter
                                    of the width out from the middle), forking outward; turned
                                    and crawled in Lua
      storm-static.png    512x512   fine crackle all round the rim, flickered by turning it
    """
    np = _np()
    for k, seed in enumerate((71, 72, 73, 74)):
        rng = np.random.default_rng(seed)
        main = _bolt_path(rng, (128, 252), (128 + rng.uniform(-34, 34), 10), 0.34, 7, decay=0.68)
        # Drawn 256 px tall but shown about a globe's radius long: a thick trunk survives the shrink.
        paths = [(main, 5.0, 1.6)]
        _fork(rng, main, 2, 2.8, paths)
        save_glow(OUT / f"storm-bolt-{'abcd'[k]}.png", _glow_lines(256, paths), 80 + k)

    n, c, rim = 512, 256, 128
    for k, seed in enumerate((81, 82, 83, 84, 85, 86)):
        rng = np.random.default_rng(seed)
        paths = []
        for _ in range(rng.integers(2, 4)):
            pts = _jagged_arc(rng, c, rim + 5, rng.uniform(0, 2 * np.pi), np.radians(rng.uniform(28, 70)))
            if rng.random() < 0.5:
                pts = pts[::-1]
            paths.append((pts, 2.2, 0.8))
            # Forks leap outward off the arc.
            for _ in range(rng.integers(1, 4)):
                i = int(rng.integers(8, len(pts) - 8))
                p = np.array(pts[i])
                out = (p - c) / np.linalg.norm(p - c)
                side = np.array([-out[1], out[0]]) * rng.uniform(-0.6, 0.6)
                end = p + (out + side) * rng.uniform(22, 60)
                branch = _bolt_path(rng, p, end, 0.3, 5)
                paths.append((branch, 1.5, 0.3))
                _fork(rng, branch, 1, 0.9, paths)
        save_glow(OUT / f"storm-arcs-{'abcdef'[k]}.png", _glow_lines(n, paths), 90 + k)

    rng = np.random.default_rng(99)
    paths = []
    start = 0.0
    while start < 2 * np.pi:
        span = rng.uniform(0.25, 0.6)
        if rng.random() < 0.7:
            paths.append((_jagged_arc(rng, c, rim + 2 + rng.uniform(-2, 4), start, span, 32), 1.0, 0.5))
        start += span + rng.uniform(0.05, 0.3)
    save_glow(OUT / "storm-static.png", _glow_lines(n, paths) * 0.8, 98)


# ---------------------------------------------------------------------------
# Party frames (Party.lua). The geometry lives in SanctuaryUI/PartyArt.lua, the contract with
# the Lua side; this reads it, renders the metal and stone in Blender (tools/blender/party_*.py)
# and lays the renders into the atlases at the contract's rects. Needs Blender (env BLENDER,
# default ~/opt/blender-4.5.15-linux-x64/blender).

PARTY_CONTRACT = ROOT / "SanctuaryUI" / "PartyArt.lua"


def lua_table(text: str):
    """Parse the Lua table literal subset the contract uses: nested tables, `key = value`,
    numbers and simple arithmetic (4 / 64). Keyed tables become dicts, plain ones lists."""
    import re

    text = re.sub(r"--[^\n]*", "", text)
    tokens = re.findall(r"[A-Za-z_]\w*|\d+\.?\d*|[{}=,/*+\-]", text)
    pos = 0

    def expr():
        nonlocal pos
        value = float(tokens[pos]) if tokens[pos] != "-" else -float(tokens[pos + 1])
        pos += 1 if tokens[pos] != "-" else 2
        while pos < len(tokens) and tokens[pos] in "/*+":
            op, rhs = tokens[pos], float(tokens[pos + 1])
            pos += 2
            value = value / rhs if op == "/" else value * rhs if op == "*" else value + rhs
        return value

    def table():
        nonlocal pos
        assert tokens[pos] == "{"
        pos += 1
        keyed, items = {}, []
        while tokens[pos] != "}":
            if tokens[pos + 1] == "=" and re.match(r"[A-Za-z_]", tokens[pos]):
                key = tokens[pos]
                pos += 2
                keyed[key] = table() if tokens[pos] == "{" else expr()
            else:
                items.append(table() if tokens[pos] == "{" else expr())
            if tokens[pos] == ",":
                pos += 1
        pos += 1
        return keyed if keyed else items

    return table()


def party_contract() -> dict:
    text = PARTY_CONTRACT.read_text()
    start = text.index("ns.Art.PARTY = {") + len("ns.Art.PARTY = ")
    depth = 0
    for i in range(start, len(text)):
        depth += {"{": 1, "}": -1}.get(text[i], 0)
        if depth == 0:
            return lua_table(text[start:i + 1])
    raise ValueError("ns.Art.PARTY not closed")


def _soft_halo(alpha: Image.Image, size: tuple, sigma: float, gain: float, hole=None) -> Image.Image:
    """A white halo hugging a piece's outline from outside: the piece's alpha, centred in a
    bigger canvas, blurred, brightened, and cut away where the piece itself is (and inside
    `hole` = (cx, cy, r) px, the liquid under a bezel). For ADD and a vertex tint."""
    from PIL import ImageFilter

    canvas = Image.new("L", size, 0)
    canvas.paste(alpha, ((size[0] - alpha.width) // 2, (size[1] - alpha.height) // 2))
    # Grow the shape a little first so the halo starts at the edge, not half inside it.
    grown = canvas.filter(ImageFilter.MaxFilter(3))
    blur = grown.filter(ImageFilter.GaussianBlur(sigma))
    halo = blur.point(lambda v: min(255, int(v * gain)))
    halo = ImageChops.multiply(halo, ImageChops.invert(canvas.point(lambda v: 255 if v > 200 else v)))
    if hole:
        mask = Image.new("L", size, 255)
        cx, cy, r = hole
        ImageDraw.Draw(mask).ellipse([cx - r, cy - r, cx + r, cy + r], fill=0)
        halo = ImageChops.multiply(halo, mask.filter(ImageFilter.GaussianBlur(2)))
    out = Image.new("RGBA", size, (255, 255, 255, 0))
    out.putalpha(halo)
    return out


# Painted metal, sRGB 0..1: shadow, base, light, worn edge. Iron from the console's own slate
# (dark body, cool bright edges); gold from its brass socket rims.
PARTY_METALS = {
    "iron": ((0.03, 0.033, 0.04), (0.12, 0.125, 0.14), (0.25, 0.26, 0.29), (0.6, 0.64, 0.71)),
    "gold": ((0.12, 0.065, 0.015), (0.37, 0.24, 0.075), (0.64, 0.46, 0.18), (0.96, 0.82, 0.5)),
    # The target Slab's other ranks, after the rendered styles' metals: cold steel for rares,
    # blackened iron worn through to ember red for bosses.
    "steel": ((0.04, 0.05, 0.065), (0.17, 0.2, 0.25), (0.36, 0.41, 0.5), (0.78, 0.86, 1.0)),
    "ember": ((0.02, 0.015, 0.015), (0.075, 0.052, 0.048), (0.17, 0.1, 0.085), (0.88, 0.3, 0.07)),
}
PARTY_FLOOR = (0.035, 0.032, 0.032)


def _party_paint(lit: Image.Image, norm: Image.Image, data: Image.Image, kind: str, grunge: Image.Image) -> Image.Image:
    """Paint a piece from its Blender passes (party_lib.render_passes). The clay shading picks a
    colour off the metal's ramp; D3's stone grunge breaks it up; curvature from the normals
    lights the convex edges (where the grunge is light, so the wear is chipped, not a clean
    line) and darkens the concave creases; occlusion darkens the crevices; groove floors go near
    black. Then the dark contour D3 paints round its metal (2 px at 2x)."""
    from PIL import ImageFilter

    np = _np()
    lit = lit.convert("RGBA")
    h, w = lit.height, lit.width
    alpha = np.asarray(lit.getchannel("A"), dtype=np.float32) / 255
    s = np.asarray(lit.convert("L"), dtype=np.float32) / 255
    d = np.asarray(data.convert("RGB"), dtype=np.float32) / 255
    occl, is_metal = d[..., 0], d[..., 1]
    n = np.asarray(norm.convert("RGB"), dtype=np.float32) / 255 * 2 - 1
    # Curvature: the divergence of the normal's screen-plane part (image y runs down).
    curv = np.gradient(n[..., 0], axis=1) + np.gradient(-n[..., 1], axis=0)
    curv = curv * (alpha > 0.5)
    convex = np.clip(curv * 2.6, 0, 1)
    concave = np.clip(-curv * 2.2, 0, 1)
    # Grunge tiled at 128 px per tile (64 units), stretched to 0..1.
    tile = np.asarray(grunge.resize((128, 128), Image.LANCZOS), dtype=np.float32)
    g = np.tile(tile, (h // 128 + 1, w // 128 + 1))[:h, :w]
    lo, hi = np.percentile(tile, 4), np.percentile(tile, 96)
    g = np.clip((g - lo) / max(1.0, hi - lo), 0, 1)

    shadow, base, light, worn = (np.array(c, dtype=np.float32) for c in PARTY_METALS[kind])
    lit_lo, lit_hi = np.percentile(s[alpha > 0.5], 3), np.percentile(s[alpha > 0.5], 99)
    t = np.clip((s - lit_lo) / max(1e-3, lit_hi - lit_lo), 0, 1)[..., None]
    col = np.where(t < 0.5, shadow + (base - shadow) * (t / 0.5), base + (light - base) * ((t - 0.5) / 0.5))
    col = col * (0.62 + 0.76 * g[..., None])
    wear = convex * np.clip((g + 0.5 * t[..., 0] - 0.25) / 0.5, 0, 1)
    col = col + (worn * (0.5 + 0.6 * t) - col) * (0.9 * wear)[..., None]
    col = col * (1 - 0.75 * concave)[..., None] * (0.3 + 0.7 * occl)[..., None]
    floor = np.array(PARTY_FLOOR, dtype=np.float32) * (0.6 + 0.8 * g[..., None]) * (0.55 + 0.45 * t)
    col = np.where(is_metal[..., None] > 0.5, col, floor)
    rgb = Image.fromarray((np.clip(col, 0, 1) * 255).astype(np.uint8), "RGB")
    piece = rgb.convert("RGBA")
    piece.putalpha(Image.fromarray((alpha * 255).astype(np.uint8), "L"))
    contour = piece.getchannel("A").filter(ImageFilter.MaxFilter(5)).point(lambda v: v * 9 // 10)
    under = Image.new("RGBA", piece.size, (6, 5, 5, 0))
    under.putalpha(contour)
    under.alpha_composite(piece)
    return under


def _crescent(geo: dict) -> Image.Image:
    """party-crescent.png: the resource groove's inside, exactly its bounding box at 2x. White,
    a little brighter down the middle of the groove and darker at its walls, so a tinted fill
    reads as liquid lying in a cut channel."""
    import math

    cx, cy = geo["size"][0] / 2, geo["size"][1] / 2
    rx, ry, rw, rh = geo["resource"]
    ro = rx + rw - cx
    half = math.asin((rh / 2) / ro)
    ri = (rx - cx) / math.cos(half)
    w, h = int(round(rw * 2)), int(round(rh * 2))
    ss = 4
    out = Image.new("RGBA", (w, h), (255, 255, 255, 0))
    px = out.load()
    for j in range(h):
        for i in range(w):
            cover, lum = 0, 0.0
            for sj in range(ss):
                for si in range(ss):
                    x = rx + (i + (si + 0.5) / ss) / 2 - cx
                    y = cy - (ry + (j + (sj + 0.5) / ss) / 2)
                    r, a = math.hypot(x, y), abs(math.atan2(y, x))
                    if ri <= r <= ro and a <= half:
                        cover += 1
                        t = (r - ri) / (ro - ri)
                        lum += 0.62 + 0.38 * math.sin(math.pi * min(1, max(0, t * 1.1 - 0.05)))
            if cover:
                v = int(255 * lum / cover)
                px[i, j] = (v, v, v, int(255 * cover / (ss * ss)))
    return out


def _aura_frames(cell: int = 64) -> tuple:
    """D3's debuff frame made neutral grey (the client tints it by dispel type) and its gold buff
    frame, each 58 px with a 6 px border in 2DUIBuffIcons, scaled to a cell."""
    sheet = Image.open(SRC / "2DUIBuffIcons.png").convert("RGBA")
    red = sheet.crop((1344, 128, 1402, 186)).resize((cell, cell), Image.LANCZOS)
    gold = sheet.crop((1402, 128, 1460, 186)).resize((cell, cell), Image.LANCZOS)
    lum = red.convert("L")
    lo, hi = lum.getextrema()
    # Stretch the frame's luminance to a light grey ramp, keeping its bevel shading.
    grey = lum.point(lambda v: int(60 + 195 * ((v - lo) / max(1, hi - lo)) ** 0.8))
    neutral = Image.merge("RGBA", (grey, grey, grey, red.getchannel("A")))
    return neutral, gold


def party() -> None:
    import json
    import os
    import subprocess
    import tempfile

    geo = party_contract()
    blender = os.environ.get("BLENDER", str(Path.home() / "opt/blender-4.5.15-linux-x64/blender"))
    work = Path(os.environ.get("PARTY_WORK") or tempfile.mkdtemp(prefix="party-art-"))
    tex = work / "tex"
    tex.mkdir(parents=True, exist_ok=True)
    # Grunge: D3's skill socket stone; stone: the cracked panel of D3's inventory footer.
    socket_png = Image.open(OUT / "socket.png").convert("RGB").crop((8, 11, 68, 71))
    socket_png.resize((256, 256), Image.LANCZOS).save(tex / "grunge.png")
    Image.open(OUT / "bag-frame.png").convert("RGB").crop((40, 476, 560, 616)).save(tex / "stone.png")
    job = work / "job.json"
    job.write_text(json.dumps({"out": str(work), "tex": str(tex), "geo": geo, "samples": int(os.environ.get("PARTY_SAMPLES", 160))}))
    here = Path(__file__).resolve().parent / "blender"
    for script in ("party_globes.py", "party_slab.py"):
        subprocess.run([blender, "-b", "--factory-startup", "-P", str(here / script), "--", str(job)],
                       check=True, stdout=subprocess.DEVNULL)

    grunge = Image.open(tex / "grunge.png").convert("L")

    def render(name):
        if name.endswith("-iron.png") or name.endswith("-gold.png"):
            prefix, kind = name[:-9], name[-8:-4]
            return _party_paint(Image.open(work / f"{prefix}-lit.png"), Image.open(work / f"{prefix}-norm.png"),
                                Image.open(work / f"{prefix}-data.png"), kind, grunge)
        return Image.open(work / name).convert("RGBA")

    def put(atlas, image, rect):
        assert image.size == (int(rect[2]), int(rect[3])), (image.size, rect)
        atlas.alpha_composite(image, (int(rect[0]), int(rect[1])))

    # Globes.
    g = geo["globes"]
    atlas = Image.new("RGBA", tuple(int(v) for v in g["atlas"]), (0, 0, 0, 0))
    for piece in ("bezel", "medallion", "pet"):
        for kind in ("iron", "gold"):
            put(atlas, render(f"globes-{piece}-{kind}.png"), g[piece][kind])
    bezel = render("globes-bezel-iron.png").getchannel("A")
    rect = g["glow"]["rect"]
    put(atlas, _soft_halo(bezel, (int(rect[2]), int(rect[3])), 9, 1.7, (rect[2] / 2, rect[3] / 2, g["bezel"]["globe"][2])), rect)
    pet = render("globes-pet-iron.png").getchannel("A")
    rect = g["petGlow"]["rect"]
    put(atlas, _soft_halo(pet, (int(rect[2]), int(rect[3])), 6, 1.7, (rect[2] / 2, rect[3] / 2, g["pet"]["globe"][2])), rect)
    atlas.save(OUT / "party-globes.png")
    _crescent(g["bezel"]).save(OUT / "party-crescent.png")

    # Slab.
    s = geo["slab"]
    atlas = Image.new("RGBA", tuple(int(v) for v in s["atlas"]), (0, 0, 0, 0))
    for piece in ("member", "pet"):
        for layer in ("stone", "iron", "gold"):
            put(atlas, render(f"slab-{piece}-{layer}.png"), s[piece][layer])
    for piece, glow, sigma in (("member", "glow", 7), ("pet", "petGlow", 5)):
        shape = ImageChops.lighter(render(f"slab-{piece}-stone.png").getchannel("A"), render(f"slab-{piece}-iron.png").getchannel("A"))
        rect = s[glow]["rect"]
        put(atlas, _soft_halo(shape, (int(rect[2]), int(rect[3])), sigma, 1.7), rect)
    atlas.save(OUT / "party-slab.png")

    # Aura frames.
    a = geo["aura"]
    atlas = Image.new("RGBA", tuple(int(v) for v in a["atlas"]), (0, 0, 0, 0))
    neutral, gold = _aura_frames(int(a["debuff"][2]))
    put(atlas, neutral, a["debuff"])
    put(atlas, gold, a["buff"])
    atlas.save(OUT / "party-aura.png")
    print("party art: renders in", work)


# Rendered liquid (Liquid.lua FLIP): a seamless volumetric loop from tools/blender/globe_liquid.py,
# graded to two tintable luminance sheets: body (normal blend) and light (ADD). Grading is cheap
# and the Blender renders are not, so LIQUID_WORK keeps them between runs.
LIQUID_CELL = 256
LIQUID_COLS = 8
LIQUID_LOOPS = {
    # variant: frames, seconds, sheet rows (power-of-two sheets), grade
    "calm": (48, 5.0, 8, dict(gamma=0.48, floor=0.36, lit=0.78, thin=0.6, em=0.34, even=0.8, gain=1.34, light=2.1)),
    "agitated": (32, 2.8, 4, dict(gamma=0.5, floor=0.4, lit=0.75, thin=0.6, em=0.32, even=0.6, gain=1.45, light=2.4)),
}
LIQUID_EVEN_R = 0.14  # the broad light divided out, of the render's width
# Frames of circular smoothing per loop, (body, light). Each Cycles frame has its own noise, which
# the grade's sharpening lifts; unsmoothed, the sheets sparkle in game, worst on the zoomed party
# globes. A 3-frame median first takes out single-frame sparks in the light.
LIQUID_SETTLE = {"calm": (1.0, 1.4), "agitated": (1.1, 1.5)}


def _liquid_grade(frames: list, p: dict):
    """Render channels (R emission, G scattered, B transmission) to display-referred body and
    light cells. A floor keeps the deep liquid coloured; dividing away part of the broad light
    keeps the fill even at the size the globe is drawn, while the fine strands stay."""
    import cv2  # noqa: PLC0415
    import numpy as np  # noqa: PLC0415

    def sharpen(x, r, k):
        return np.clip(x + k * (x - cv2.GaussianBlur(x, (0, 0), r)), 0, 1)

    em = np.stack([f[..., 0] for f in frames])
    sc = np.stack([f[..., 1] for f in frames])
    th = np.stack([f[..., 2] for f in frames])
    g_top = np.percentile(sc, 99.7)
    r_top = np.percentile(em, 99.8)
    size = (LIQUID_CELL, LIQUID_CELL)
    body, light = [], []
    for i in range(len(frames)):
        g = np.clip(sc[i] / g_top, 0, 1)
        r = np.clip(em[i] / r_top, 0, 1)
        thick = 1 - np.clip(th[i], 0, 1)
        b = p["floor"] + g ** p["gamma"] * (p["thin"] + (1 - p["thin"]) * thick) * p["lit"] + r ** 1.5 * p["em"]
        wide = cv2.GaussianBlur(b, (0, 0), b.shape[0] * LIQUID_EVEN_R)
        b = b / np.maximum(wide, 0.05) ** p["even"] * np.mean(wide) ** p["even"]
        b = np.clip(sharpen(np.clip(b, 0, 1), 3.0, 0.5) * p["gain"], 0, 1)
        lit = sharpen(np.clip(r, 0, 1) ** p["light"], 2.0, 0.6)
        body.append(cv2.resize(b, size, interpolation=cv2.INTER_AREA))
        light.append(cv2.resize(lit, size, interpolation=cv2.INTER_AREA))
    return body, light


def _liquid_settle(cells: list, sigma: float, despark: bool) -> list:
    """Smooth a looping set of cells through time, wrapping so the loop stays seamless."""
    import numpy as np  # noqa: PLC0415
    from scipy.ndimage import gaussian_filter1d, median_filter  # noqa: PLC0415

    stack = np.stack(cells)
    if despark:
        stack = median_filter(stack, size=(3, 1, 1), mode="wrap")
    return list(gaussian_filter1d(stack, sigma, axis=0, mode="wrap"))


def rendered_liquid() -> None:
    import os  # noqa: PLC0415
    import subprocess  # noqa: PLC0415
    import tempfile  # noqa: PLC0415

    import cv2  # noqa: PLC0415
    import numpy as np  # noqa: PLC0415

    blender = os.environ.get("BLENDER", str(Path.home() / "opt/blender-4.5.15-linux-x64/blender"))
    work = Path(os.environ.get("LIQUID_WORK") or tempfile.mkdtemp(prefix="liquid-art-"))
    script = Path(__file__).resolve().parent / "blender" / "globe_liquid.py"
    for variant, (count, seconds, rows, grade) in LIQUID_LOOPS.items():
        src = work / variant
        if not (src / f"f{count - 1:03d}.png").exists():
            src.mkdir(parents=True, exist_ok=True)
            subprocess.run([blender, "-b", "--factory-startup", "-P", str(script), "--", "--out", str(src),
                            "--variant", variant, "--frames", str(count), "--seconds", str(seconds),
                            "--size", "512", "--samples", os.environ.get("LIQUID_SAMPLES", "64")],
                           check=True, stdout=subprocess.DEVNULL)
        frames = []
        for i in range(count):
            im = cv2.imread(str(src / f"f{i:03d}.png"), cv2.IMREAD_UNCHANGED)
            if im is None:
                raise SystemExit(f"missing render {src / f'f{i:03d}.png'}")
            frames.append(im[..., ::-1].astype(np.float32) / 65535)
        body, light = _liquid_grade(frames, grade)
        settle = LIQUID_SETTLE[variant]
        body, light = _liquid_settle(body, settle[0], False), _liquid_settle(light, settle[1], True)
        for name, cells in (("body", body), ("light", light)):
            sheet = np.zeros((rows * LIQUID_CELL, LIQUID_COLS * LIQUID_CELL), np.float32)
            for i, cell in enumerate(cells):
                y, x = divmod(i, LIQUID_COLS)
                sheet[y * LIQUID_CELL:(y + 1) * LIQUID_CELL, x * LIQUID_CELL:(x + 1) * LIQUID_CELL] = cell
            path = OUT / f"liquid-{variant}-{name}.png"
            Image.fromarray((sheet * 255 + 0.5).astype(np.uint8), "L").convert("RGBA").save(path, optimize=True)
    print("rendered liquid: renders in", work)


def pollution_art() -> None:
    """Debuff pollution sheets (Pollution.lua), from tools/blender/globe_pollution_compare.py's
    output in mockups/. Stretched from 1020 to the sheet's full 1024 so the client's flipbook,
    which divides the texture evenly into rows and columns, lands exactly on the cells."""
    src = Path(__file__).resolve().parent.parent / "mockups"
    for kind, parts in (("poison", ("mix", "glow")), ("disease", ("mix",)), ("curse", ("mix", "glow")), ("magic", ("mix", "glow"))):
        for part in parts:
            sheet = Image.open(src / f"globe-pollution-{kind}-{part}.png").convert("RGBA").crop((0, 0, 1020, 1020))
            sheet.resize((1024, 1024), Image.LANCZOS).save(OUT / f"pollution-{kind}-{part}.png", optimize=True)


# The rendered shield break (GlobeAura.lua BREAK): from tools/blender/globe_fx.py, white with the
# luminance in alpha so TINTS colours it through ADD. BREAK_WORK keeps the renders between runs:
# the shatter's motion blur (75 sub-frames) is by far the slow part.
BREAK_SHEETS = {
    # name: frames, columns, cell, render size, samples, sheet size
    "shatter": (25, 5, 409, 820, 40, (2048, 2048)),
    "hit": (16, 4, 256, 512, 64, (1024, 1024)),
}
BREAK_WASH_FRAMES = 9  # the shatter's first frames hold a flash of lit faces, removed over these
BREAK_WASH_KEEP = 0.14  # of that flash: enough to read as a flash, not enough to hide the health
BREAK_SEAM_WIDTH = 11  # cell px: wider than a seam, narrower than a face
BREAK_LOW_ALPHA = 0.4  # what is left of a shard low beside the globe, over the gargoyle and console


def _break_grade(name: str, frames: list):
    """Display luminance per cell. The shatter keeps its seams and shards but loses the flat
    white of its first frames, and its pieces dim where they fly low over the console art."""
    import cv2  # noqa: PLC0415
    import numpy as np  # noqa: PLC0415

    count, _cols, cell, *_rest = BREAK_SHEETS[name]
    a = np.stack(frames)
    if name == "hit":
        return list(np.clip(a / np.percentile(a[1:6], 99.7), 0, 1) ** 1.15)
    a = np.clip(a / np.percentile(a[:18], 99.4), 0, 1) ** 1.45
    c = (np.arange(cell, dtype=np.float32) + 0.5) / cell * 2 - 1
    x, y = np.meshgrid(c, c)
    r = np.hypot(x, y)
    edge = np.clip((0.98 - r) / (0.98 - 0.74), 0, 1)

    def smooth(v):
        t = np.clip(v, 0, 1)
        return t * t * (3 - 2 * t)

    low = 1 - (1 - BREAK_LOW_ALPHA) * smooth(y / 0.6) * smooth((r - 0.42) / 0.14)  # y grows downward
    kernel = cv2.getStructuringElement(cv2.MORPH_ELLIPSE, (BREAK_SEAM_WIDTH, BREAK_SEAM_WIDTH))
    out = []
    for i in range(count):
        f = a[i]
        wash = 1 - i / BREAK_WASH_FRAMES
        if wash > 0:
            fill = cv2.morphologyEx(f, cv2.MORPH_OPEN, kernel)
            f = f - fill * (1 - BREAK_WASH_KEEP) * min(1.0, wash * 1.6)
        fade = 1 - max(0.0, i / (count - 1) - 0.5) / 0.5
        out.append(np.clip(f, 0, 1) ** 1.12 * max(0.0, fade) ** 0.9 * edge * low)
    return out


def rendered_break() -> None:
    import os  # noqa: PLC0415
    import subprocess  # noqa: PLC0415
    import tempfile  # noqa: PLC0415

    import cv2  # noqa: PLC0415
    import numpy as np  # noqa: PLC0415

    blender = os.environ.get("BLENDER", str(Path.home() / "opt/blender-4.5.15-linux-x64/blender"))
    work = Path(os.environ.get("BREAK_WORK") or tempfile.mkdtemp(prefix="break-art-"))
    script = Path(__file__).resolve().parent / "blender" / "globe_fx.py"
    for name, (count, cols, cell, size, samples, sheet_size) in BREAK_SHEETS.items():
        src = work / name
        subs = 3 if name == "shatter" else 1
        last = src / (f"f{count - 1:03d}_{subs - 1}.png" if subs > 1 else f"f{count - 1:03d}.png")
        if not last.exists():
            src.mkdir(parents=True, exist_ok=True)
            subprocess.run([blender, "-b", "--factory-startup", "-P", str(script), "--", "--mode", name, "--out", str(src),
                            "--size", str(size), "--samples", str(samples)], check=True, stdout=subprocess.DEVNULL)

        def read(path: Path):
            im = cv2.imread(str(path), cv2.IMREAD_UNCHANGED)
            if im is None:
                raise SystemExit(f"missing render {path}")
            return im[..., :3].mean(axis=2).astype(np.float32) / 65535

        frames = []
        for i in range(count):
            names = [src / f"f{i:03d}_{k}.png" for k in range(subs)] if subs > 1 else [src / f"f{i:03d}.png"]
            frames.append(cv2.resize(sum(read(n) for n in names) / subs, (cell, cell), interpolation=cv2.INTER_AREA))
        w, h = sheet_size
        alpha = np.zeros((h, w), np.uint8)
        for i, f in enumerate(_break_grade(name, frames)):
            y, x = divmod(i, cols)
            alpha[y * cell:(y + 1) * cell, x * cell:(x + 1) * cell] = np.clip(f * 255 + 0.5, 0, 255).astype(np.uint8)
        white = np.full((h, w), 255, np.uint8)
        Image.merge("RGBA", [Image.fromarray(c) for c in (white, white, white, alpha)]).save(OUT / f"shell-{name}.png", optimize=True)
    print("rendered break: renders in", work)


# Surge styles (GlobeAura.lua SURGE_ART). Sheet name: (loop parts top to bottom, cell w, cell h, cols, sheet w, sheet h).
SURGE_SHEETS = {
    "inhale-rays": (("inhale", "rays"), (256, 256, 8, 2048, 1024)),
    "pour-column": (("pour", "col", "glow"), (128, 256, 16, 2048, 1024)),
    "pour-under": (("pour", "under"), (256, 128, 8, 2048, 512)),
    "upwell-body": (("upwell", "body"), (256, 256, 8, 2048, 1024)),
    "upwell-core": (("upwell", "core"), (256, 256, 8, 2048, 1024)),
}


def surge_art() -> None:
    import numpy as np  # noqa: PLC0415

    sys.path.insert(0, str(Path(__file__).resolve().parent / "blender"))
    import globe_surge_art as art  # noqa: PLC0415

    loops = {"inhale": art.gen_inhale(), "pour": art.gen_pour(), "upwell": art.gen_upwell()}

    def save(alpha, name):
        white = np.full(alpha.shape, 255, np.uint8)
        Image.merge("RGBA", [Image.fromarray(c) for c in (white, white, white, alpha)]).save(OUT / name, optimize=True)

    for name, ((loop, *parts), (cw, ch, cols, w, h)) in SURGE_SHEETS.items():
        alpha = np.zeros((h, w), np.uint8)
        rows_per_part = art.FRAMES // cols + (art.FRAMES % cols > 0)
        for p, part in enumerate(parts):
            for i, cell in enumerate(loops[loop][part]):
                y, x = divmod(i, cols)
                y += p * rows_per_part
                alpha[y * ch:(y + 1) * ch, x * cw:(x + 1) * cw] = np.clip(cell * 255 + 0.5, 0, 255).astype(np.uint8)
        save(alpha, f"surge-{name}.png")
    save(np.clip(art.streak() * 255 + 0.5, 0, 255).astype(np.uint8), "surge-streak.png")


def heal_art() -> None:
    """The heal looks' sheets (GlobeAura.lua HEAL_ART and its sprites), drawn by tools/blender/globe_heal_art.py."""
    sys.path.insert(0, str(Path(__file__).resolve().parent / "blender"))
    import globe_heal_art  # noqa: PLC0415

    globe_heal_art.build(str(OUT))


def rendered_shields() -> None:
    """The shield looks and breaks beyond the Crystal shell and Shatter (GlobeAura.lua SHIELD_LOOKS,
    SHIELD_BREAKS). Renders are made if missing under SHIELD_WORK, Blender for the metal looks and
    numpy for the rest, then graded and packed by tools/blender/globe_shields_compare.py."""
    import os  # noqa: PLC0415
    import subprocess  # noqa: PLC0415
    import tempfile  # noqa: PLC0415

    here = Path(__file__).resolve().parent / "blender"
    sys.path.insert(0, str(here))
    import globe_shields_compare as gsc  # noqa: PLC0415

    blender = os.environ.get("BLENDER", str(Path.home() / "opt/blender-4.5.15-linux-x64/blender"))
    work = Path(os.environ.get("SHIELD_WORK") or tempfile.mkdtemp(prefix="shield-art-"))
    for name, (count, *_rest) in gsc.SPECS.items():
        if name in gsc.FROM_BLENDER:
            out = work / "bl" / name
            subs = gsc.SUBS.get(name, 1)
            last = out / (f"f{count - 1:03d}_{subs - 1}.png" if subs > 1 else f"f{count - 1:03d}.png")
            if not last.exists():
                subprocess.run([blender, "-b", "--factory-startup", "-P", str(here / "globe_shields.py"), "--", "--mode", name,
                                "--out", str(out), "--size", "512"], check=True, stdout=subprocess.DEVNULL)
        elif not (work / "np" / f"{name}.npy").exists():
            subprocess.run([sys.executable, str(here / "globe_shields_fx.py"), name, str(work / "np")], check=True, stdout=subprocess.DEVNULL)
        frames = gsc.grade(name, gsc.load_frames(str(work), name))
        gsc.pack(name, frames).save(OUT / f"shield-{name.replace('_', '-')}.png", optimize=True)
    print("rendered shields: renders in", work)


def rendered_storm() -> None:
    """Lightning Shield's flipbooks (GlobeAura.lua STORM), drawn by tools/blender/globe_storm.py."""
    import re  # noqa: PLC0415

    sys.path.insert(0, str(Path(__file__).resolve().parent / "blender"))
    import globe_storm  # noqa: PLC0415

    globe_storm.build(str(OUT / "storm-flip"))
    births, strikes = globe_storm.timing()
    lua = (Path(__file__).resolve().parent.parent / "SanctuaryUI" / "GlobeAura.lua").read_text()
    for name, want in (("STORM_BIRTHS", births), ("STORM_STRIKES", strikes)):
        found = re.search(name + r" = \{([^}]*)\}", lua)
        have = [int(v) for v in re.findall(r"\d+", found.group(1))] if found else None
        if have != want:
            raise SystemExit(f"GlobeAura.lua {name} should be {want}, is {have}")


# Target frame, Slab style: the party Slab (party_lib.slab_build) at the target's size, so the two
# match. Rects here are x, y, w, h in units; ns.Art.TARGET_STYLES.slab (SanctuaryUI/Art.lua) has the
# same as x0, y0, x1, y1, and art = { -margin, -margin, w + 2 margin, h + 2 margin }.
TARGET_SLAB = {"size": [330, 64], "socket": [7, 6, 52, 52], "health": [72, 8, 250, 30],
               "power": [72, 45, 250, 8], "cap": 11.0, "margin": 6}
TARGET_SLAB_RANKS = (("normal", "iron"), ("rare", "steel"), ("elite", "gold"), ("boss", "ember"))


def target_slab() -> None:
    """target-style-slab.png 1024x1024: a row per rank (normal, rare, elite, boss), each the
    stone with that rank's metal over it, as the other target style atlases."""
    import json
    import os
    import subprocess
    import tempfile

    blender = os.environ.get("BLENDER", str(Path.home() / "opt/blender-4.5.15-linux-x64/blender"))
    work = Path(os.environ.get("TSLAB_WORK") or tempfile.mkdtemp(prefix="tslab-art-"))
    tex = work / "tex"
    tex.mkdir(parents=True, exist_ok=True)
    # The party's own textures: D3's skill socket stone for grunge, the inventory footer's stone.
    socket_png = Image.open(OUT / "socket.png").convert("RGB").crop((8, 11, 68, 71))
    socket_png.resize((256, 256), Image.LANCZOS).save(tex / "grunge.png")
    Image.open(OUT / "bag-frame.png").convert("RGB").crop((40, 476, 560, 616)).save(tex / "stone.png")
    job = work / "job.json"
    job.write_text(json.dumps({"out": str(work), "tex": str(tex), "geo": TARGET_SLAB,
                               "samples": int(os.environ.get("PARTY_SAMPLES", 160))}))
    here = Path(__file__).resolve().parent / "blender"
    subprocess.run([blender, "-b", "--factory-startup", "-P", str(here / "target_slab.py"), "--", str(job)],
                   check=True, stdout=subprocess.DEVNULL)
    grunge = Image.open(tex / "grunge.png").convert("L")
    stone = Image.open(work / "tslab-stone.png").convert("RGBA")
    lit, norm, data = (Image.open(work / f"tslab-{p}.png") for p in ("lit", "norm", "data"))
    atlas = Image.new("RGBA", (1024, 1024), (0, 0, 0, 0))
    for i, (_, kind) in enumerate(TARGET_SLAB_RANKS):
        row = stone.copy()
        row.alpha_composite(_party_paint(lit, norm, data, kind, grunge))
        atlas.alpha_composite(row, (0, i * row.height))
    atlas.save(OUT / "target-style-slab.png")


def party_styled() -> None:
    """party-styled.png: the halos for the target styles on party frames (PartyArt.lua
    ns.Art.PARTY.styled): each art's outline at party size, blurred, 1 px per unit."""
    import re

    c = party_contract()["styled"]
    art_lua = (ROOT / "SanctuaryUI" / "Art.lua").read_text()
    atlas = Image.new("RGBA", tuple(int(v) for v in c["atlas"]), (0, 0, 0, 0))
    halos = c["halos"]

    def place(name, alpha):
        rect = [int(v) for v in halos[name]]
        assert alpha.size == (rect[2], rect[3]), (name, alpha.size, rect)
        atlas.alpha_composite(_soft_halo(alpha, alpha.size, 3.5, 1.7), (rect[0], rect[1]))

    # The rendered styles: their normal row's alpha over the whole art rect, at party size.
    for name in ("lintel", "slim", "bracket", "tablet"):
        m = re.search(r"\n\t%s = \{.*?art = \{ *(-?\d+), *(-?\d+), *(\d+), *(\d+) *\}" % name, art_lua, re.S)
        w, h = int(m.group(3)), int(m.group(4))
        alpha = Image.open(OUT / f"target-style-{name}.png").getchannel("A").crop((0, 0, w * 2, h * 2))
        place(name, alpha.resize((round(w * c["scale"]), round(h * c["scale"])), Image.LANCZOS))
    # D3's monster bar: the normal ring and the normal bar where Party lays them out.
    d3 = c["d3"]
    bx, by, bw, bh = (int(v) for v in d3["box"])
    shape = Image.new("L", (bw, bh), 0)
    ring = Image.open(OUT / "target-rings.png").getchannel("A").crop((0, 0, 128, 128))
    shape.paste(ring, (int(d3["ring"][0]) - 64 - bx, int(d3["ring"][1]) - 64 - by), ring)
    bar = Image.open(OUT / "unit-frames.png").getchannel("A").crop((0, 92, 294, 133))
    shape.paste(bar, (int(d3["frame"][0]) - bx, int(d3["frame"][1]) - by), bar)
    # The bar's well and the ring's hole are see-through in the art (the health and the face
    # show there); fill them so the halo stays outside.
    fill = ImageDraw.Draw(shape)
    rx, ry = d3["ring"][0] - bx, d3["ring"][1] - by
    fill.ellipse([rx - 30, ry - 30, rx + 30, ry + 30], fill=255)
    fx, fy = d3["frame"][0] - bx, d3["frame"][1] - by
    fill.rectangle([fx + 18, fy + 8, fx + 276, fy + 32], fill=255)  # ns.Art.UNIT.normal.bar, grown 3
    place("d3", shape.resize((round(bw * c["d3scale"]), round(bh * c["d3scale"])), Image.LANCZOS))
    # The pets: the target of target's frame (target-style-parts.png at 560, 560).
    tot = Image.open(OUT / "target-style-parts.png").getchannel("A").crop((560, 560, 800, 636))
    place("tot", tot.resize((round(120 * c["pet"]["scale"]), round(38 * c["pet"]["scale"])), Image.LANCZOS))
    atlas.save(OUT / "party-styled.png")


def main() -> None:
    OUT.mkdir(parents=True, exist_ok=True)
    only = set(sys.argv[1:])
    for step in (cast_bars, frame_and_glass, console_tiers, console_pods, liquid, liquid_halves, animated_liquid, surface_mask, hotline, xp_fills, rail_fills, menu, glow, blade, socket_glow, bag_frame, bank_frame, bag_cells, d3_button, pips, pip_frames, shimmer, socket, skill_timer, icon, unit_frames, menu_flyout, target_rings, globe_aura, globe_shell, globe_surge, globe_storm, party, rendered_liquid, pollution_art, rendered_break, surge_art, rendered_storm, heal_art, rendered_shields, target_slab, party_styled):
        if only and step.__name__ not in only:
            continue
        step()
        print("built", step.__name__)


if __name__ == "__main__":
    main()
