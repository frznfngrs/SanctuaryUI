"""Skill alerts' effects made from Diablo III's own effect textures (AlertFX.lua), which read far
better than drawn ones: the sigil styles at your feet and the lightning on the screen's edges.

Sources (extract them into art-src/fx first, with the casc tool as tools/extract_d3.sh does):
  DemonHunter_MarkedForDeath_GroundRune_fullRing (+ _glow)   sigil "thorn"      thorn ring
  P6_Necro_Leech_BASE_groundRune_Add                         sigil "necro"      leech sigil
  DemonHunter_SpikeTrap_GlowRune_Lightning (+ GlowRing)      sigil "runes"      rune ring
  diablo_shadowport_glowRune                                 sigil "pentagram"  Diablo's port

Writes Art/alert-sigil-<style>.png (512x512 each: AlertFX turns its texture coordinates, so the
circle spins flat on the ground at any speed without frames). (D3's lightning was tried for an
edge effect and taken out on 2026-11-29: the user found it bad.) All white, the light in the
alpha, drawn ADD and tinted by the alert's colour. Gallery pictures go into Art/forge-gallery.png (STYLE_THUMBS).

Run: PYTHONPATH=~/.cache/sanctuary-art-py:tools ~/.venv/bin/python tools/build_alert_d3fx.py
"""
from __future__ import annotations

import math
import sys
from pathlib import Path

import numpy as np
from PIL import Image

sys.path.insert(0, str(Path(__file__).resolve().parent))
import prepare_art  # noqa: E402

ROOT = Path(__file__).resolve().parent.parent
SRC = ROOT / "art-src" / "fx"
ART = ROOT / "SanctuaryUI" / "Art"

SIGILS = {
    "thorn": ["DemonHunter_MarkedForDeath_GroundRune_fullRing", "DemonHunter_MarkedForDeath_GroundRune_fullRing_glow"],
    "necro": ["P6_Necro_Leech_BASE_groundRune_Add"],
    "runes": ["DemonHunter_SpikeTrap_GlowRune_Lightning", "DemonHunter_SpikeTrap_GlowRing_Lightning"],
    "pentagram": ["diablo_shadowport_glowRune"],
}
# Gallery places (Art/forge-gallery.png, 4 to a row of 256x192): the first takes the sigil's old
# place; lightning keeps 35.
STYLE_THUMBS = {"thorn": 27, "necro": 36, "runes": 37, "pentagram": 38}
LIGHTNING_THUMB = 35


def light(name: str) -> np.ndarray:
    """A D3 effect texture as light (0..1): additive ones carry it in their colour, blended ones
    in their alpha."""
    im = prepare_art.parse_tex((SRC / f"{name}.tex").read_bytes())["image"].convert("RGBA")
    a = np.asarray(im, np.float32) / 255
    rgb, alpha = a[..., :3], a[..., 3]
    if alpha.min() > 0.98:  # opaque: an additive texture, the light is its brightness
        lum = rgb.max(-1)
    elif rgb.max() < 0.02:  # alpha only
        lum = alpha
    else:
        lum = rgb.max(-1) * alpha
    return lum


def to_white(lum: np.ndarray, size: int, gain: float = 1.0) -> Image.Image:
    lum = lum / max(lum.max(), 1e-6)
    lum = np.clip(lum * gain, 0, 1)
    im = Image.fromarray((lum * 255).astype(np.uint8), "L").resize((size, size), Image.LANCZOS)
    out = Image.new("RGBA", im.size, (255, 255, 255, 0))
    out.putalpha(im)
    return out


def sigil(style: str) -> Image.Image:
    layers = [light(n) for n in SIGILS[style]]
    size = max(l.shape[0] for l in layers)
    total = np.zeros((size, size), np.float32)
    for l in layers:
        if l.shape[0] != size:
            l = np.asarray(Image.fromarray((l * 255).astype(np.uint8)).resize((size, size), Image.LANCZOS), np.float32) / 255
        total = np.maximum(total, l)
    # Fade the square's corners: the texture spins inside its frame, so nothing may show there.
    n = total.shape[0]
    yy, xx = (np.mgrid[0:n, 0:n] + 0.5) / n - 0.5
    r = np.hypot(xx, yy)
    total *= np.clip((0.5 - r) / 0.03, 0, 1)
    return to_white(total, 512, 1.15)


def lightning() -> Image.Image:
    sheet = Image.new("RGBA", (1024, 512), (255, 255, 255, 0))
    single = to_white(light("lightning_singleArcs_blue"), 1024, 1.2).resize((1024, 256), Image.LANCZOS)
    conduct = to_white(light("lightning_conductArcs_white"), 512, 1.0).resize((512, 256), Image.LANCZOS)
    sheet.paste(single, (0, 0))
    sheet.paste(conduct, (0, 256))
    return sheet


# ---------------------------------------------------------------------------
# Gallery pictures (256x192) over the preview stage's floor and figure.

TW, TH = 256, 192


def stage_bg():
    yy, xx = np.mgrid[0:TH, 0:TW].astype(np.float32)
    d = np.hypot((xx - TW / 2) / (TW * 0.6), (yy - TH * 0.45) / (TH * 0.7))
    v = np.clip(1 - d, 0, 1) ** 1.3
    bg = np.stack([14 + 40 * v, 11 + 33 * v, 8 + 25 * v, np.full_like(v, 255)], -1)
    bg[yy > TH * 0.62, :3] *= 0.75
    return Image.fromarray(bg.astype(np.uint8), "RGBA")


def add(base: Image.Image, layer: Image.Image, pos, color, gain=1.0) -> Image.Image:
    b = np.asarray(base, np.float32).copy()
    a = np.asarray(layer, np.float32)[..., 3:4] / 255 * gain
    x, y = pos
    h, w = a.shape[:2]
    x0, y0, x1, y1 = max(0, x), max(0, y), min(b.shape[1], x + w), min(b.shape[0], y + h)
    if x1 <= x0 or y1 <= y0:
        return base
    ls = a[y0 - y:y1 - y, x0 - x:x1 - x]
    b[y0:y1, x0:x1, :3] = np.clip(b[y0:y1, x0:x1, :3] + ls * np.array(color, np.float32) * 255, 0, 255)
    return Image.fromarray(b.astype(np.uint8), "RGBA")


def figure() -> Image.Image:
    return Image.open(ART / "forge.png").convert("RGBA").crop((920, 0, 1016, 128)).resize((60, 80), Image.LANCZOS)


COLORS = {"thorn": (1.0, 0.55, 0.25), "necro": (0.75, 0.3, 1.0), "runes": (0.5, 0.78, 1.0), "pentagram": (1.0, 0.25, 0.18)}


def sigil_thumb(style: str, tex: Image.Image) -> Image.Image:
    im = stage_bg()
    flat = tex.rotate(20, resample=Image.BICUBIC).resize((210, 92), Image.LANCZOS)
    im = add(im, flat, (23, 100), COLORS[style], 1.4)
    im.alpha_composite(figure(), (TW // 2 - 30, 68))
    return im


def lightning_thumb(sheet: Image.Image) -> Image.Image:
    im = stage_bg()
    im.alpha_composite(figure(), (TW // 2 - 30, 68))
    rng = np.random.default_rng(5)
    for side in ("top", "bottom", "left", "right"):
        for k in range(4 if side in ("top", "bottom") else 3):
            i = int(rng.integers(0, 12))
            x0, y0 = (i % 8) * 128 if i < 8 else (i - 8) * 128, 0 if i < 8 else 256
            bolt = sheet.crop((x0, y0, x0 + 128, y0 + 256))
            if side in ("top", "bottom"):
                bolt = bolt.rotate(90, expand=True).resize((80, 40), Image.LANCZOS)
                pos = (int(k * 64 + rng.integers(-6, 6)), 0 if side == "top" else TH - 40)
            else:
                bolt = bolt.resize((40, 80), Image.LANCZOS)
                pos = (0 if side == "left" else TW - 40, int(k * 64 + rng.integers(-6, 6)))
            im = add(im, bolt, pos, (0.55, 0.78, 1.0), 1.3)
    return im


def ground_mask() -> Image.Image:
    """Where a ground effect (sigil, shockwave) may show, in its squashed frame (alpha). Addon art
    always draws over the world, so the far half of a ring would cross your legs: here it is cut
    away where you stand (the frame's middle, from your feet up), with a soft edge, and dimmed a
    little round your feet. The near half stays: it is in front of you anyway.
    2026-11-29: the first mask (band 0.085 wide, 95%) still showed the ring across the legs in game;
    a character is about a quarter of a fitted ring across, so the cut is wider and complete;
    then "widen it a bit more": 0.155 -> 0.19."""
    w, h = 256, 128
    yy = (np.arange(h, dtype=np.float32)[:, None] + 0.5) / h  # 0 far edge, 1 near edge
    xx = (np.arange(w, dtype=np.float32)[None, :] + 0.5) / w - 0.5
    band = np.exp(-((np.abs(xx) / 0.19) ** 6))  # your width (widened twice at the user's word), flat across the body, soft at the sides
    behind = np.clip((0.6 - yy) / 0.14, 0, 1) ** 0.8  # the far half, fading in just behind your feet
    feet = np.exp(-((xx / 0.12) ** 2 + ((yy - 0.55) / 0.12) ** 2))
    keep = 1 - np.clip(band * behind + feet * 0.6, 0, 1)
    out = Image.new("RGBA", (w, h), (255, 255, 255, 0))
    out.putalpha(Image.fromarray((keep * 255).astype(np.uint8), "L"))
    return out


def main() -> None:
    ground_mask().save(ART / "alert-ground-mask.png")
    gallery = Image.open(ART / "forge-gallery.png").convert("RGBA")
    for style in SIGILS:
        tex = sigil(style)
        tex.save(ART / f"alert-sigil-{style}.png", optimize=True)
        i = STYLE_THUMBS[style]
        gallery.paste(sigil_thumb(style, tex), ((i % 4) * TW, (i // 4) * TH))
    gallery.save(ART / "forge-gallery.png")
    old = ART / "alert-sigil.png"
    if old.exists():
        old.unlink()
    print("wrote", ", ".join(f"alert-sigil-{s}.png" for s in SIGILS))


if __name__ == "__main__":
    main()
