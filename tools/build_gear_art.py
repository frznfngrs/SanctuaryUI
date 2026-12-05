"""Gear Upgrades' Ledger art (GearSheet.lua): gear-ledger.png, 2048 x 2048, from D3's character
Details panel (2DUICharacterStats) and chapter tabs (2DUITabs), extracted to art-src/hud.

  panel   0,0     500 x 1210  the Details window: header (0-118), angel body (118-1000), stone foot (1000-1210)
  row     512,0   484 x 116   one stat row, its red glow taken out of the groove
  glow    512,130 160 x 30    the glow, white, for the addon to tint and size by the gain
  tabs    1024,0  64 x 96     red side tabs, three per filter (resting, hover, selected), 16 a row

Run: PYTHONPATH=<numpy, pillow> python tools/build_gear_art.py
"""
from pathlib import Path

import numpy as np
from PIL import Image, ImageFilter

ROOT = Path(__file__).resolve().parent.parent
HUD = ROOT / "art-src" / "hud"
OUT = ROOT / "SanctuaryUI" / "Art" / "gear-ledger.png"

ROW = (6, 1376, 490, 1492)  # the row box on 2DUICharacterStats
GROOVE = (100, 1424, 260, 1454)  # the glow's channel inside the bar
# Filters by 2DUITabs icon (cells of 103 x 151, three per icon): all (rising hero), quests
# (potion and scroll), dungeons (chest), vendors (sack), crafts (goblet), shopping (satchel).
TABS = [24, 14, 19, 30, 10, 20]
TAB_CELL, TAB_OUT = (103, 151), (64, 96)


def main():
    stats = Image.open(HUD / "2DUICharacterStats.png").convert("RGBA")
    tabs = Image.open(HUD / "2DUITabs.png").convert("RGBA")
    atlas = Image.new("RGBA", (2048, 2048), (0, 0, 0, 0))

    atlas.alpha_composite(stats.crop((0, 0, 500, 1210)), (0, 0))

    row = stats.crop(ROW)
    a = np.asarray(row).astype(np.float32)
    gx0, gy0, gx1, gy1 = GROOVE[0] - ROW[0], GROOVE[1] - ROW[1], GROOVE[2] - ROW[0], GROOVE[3] - ROW[1]
    channel = a[gy0:gy1, gx0:gx1, :3]
    # the glow: how much brighter each pixel is than the channel's own dark, as white
    lum = channel.mean(axis=2)
    base = np.percentile(lum, 8)
    glow = np.clip((lum - base) / max(1.0, lum.max() - base), 0, 1)
    # the channel without it: dark iron with a faint top-lit sheen
    h = gy1 - gy0
    shade = (18 + 10 * (1 - np.linspace(0, 1, h)))[:, None]
    dark = np.stack([shade * 1.05, shade * 0.95, shade * 0.85], axis=2) * np.ones((1, gx1 - gx0, 1))
    soft = np.clip(glow[..., None] * 1.0, 0, 1)
    a[gy0:gy1, gx0:gx1, :3] = channel * (1 - soft) * 0.35 + dark * (1 - 0.35 * (1 - soft))
    a[gy0:gy1, gx0:gx1, :3] = np.minimum(a[gy0:gy1, gx0:gx1, :3], dark + 6)
    clean = Image.fromarray(a.clip(0, 255).astype(np.uint8), "RGBA").filter(ImageFilter.SMOOTH)
    atlas.alpha_composite(clean, (512, 0))

    # the glow strip, drawn clean (the channel's own grain would show as haze): a bright core
    # line, soft above and below, fading in at the left end and out at the right like D3's
    W, H = 160, 30
    yy, xx = np.mgrid[0:H, 0:W].astype(np.float32)
    core = np.exp(-((yy - H / 2 + 0.5) / 4.2) ** 2) * 0.85 + np.exp(-((yy - H / 2 + 0.5) / 1.6) ** 2) * 0.35
    ends = np.clip(xx / 10, 0, 1) * np.clip((W - 1 - xx) / 22, 0, 1)
    alpha = np.clip(core * ends, 0, 1)
    strip = np.dstack([np.full((H, W), 255, np.float32)] * 3 + [alpha * 255]).astype(np.uint8)
    atlas.alpha_composite(Image.fromarray(strip, "RGBA"), (512, 130))

    cw, ch = TAB_CELL
    per = 16
    for k, icon in enumerate(TABS):
        for s, cell in enumerate((icon * 3 + 2, icon * 3, icon * 3 + 1)):
            r, c = divmod(cell, 19)
            t = tabs.crop((c * cw, r * ch, c * cw + cw, r * ch + ch)).resize(TAB_OUT, Image.LANCZOS)
            i = k * 3 + s
            atlas.alpha_composite(t, (1024 + (i % per) * TAB_OUT[0], (i // per) * TAB_OUT[1]))

    atlas.save(OUT)
    print("wrote", OUT)


if __name__ == "__main__":
    main()
