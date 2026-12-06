#!/usr/bin/env python3
"""Generate the tileable grain texture used by the glass surfaces (island, dock, cards, console, desk).

The grain should be felt, not seen: a faint roughness on the glass, never visible dots. So it is
fine one-pixel noise with its tails clipped (the lone very bright or very dark pixels are what
the eye picks out as "pixels"), a hair of softening to take the edge off each grain, and a low
contrast. The softening grows with the screen (screen.grain_scale), so a 1440p or a 4K-at-100%
screen gets the same faint texture instead of sharper dots.
"""
import random
from pathlib import Path

from PIL import Image, ImageFilter, ImageStat

import screen

OUT = Path(__file__).resolve().parents[2] / "components/shared/AetherShared/assets/grain.png"
SIZE = 256       # tile side
CLIP = 1.5       # noise is clipped at +-CLIP sigma: no outlier pixels
SOFTEN = 0.35    # gaussian radius in px at 1080p: takes the edge off, keeps the grain fine
STD = 26.0       # contrast (was 40): the surfaces draw it at grainOpacity, so this sets the strength


def tile3(img: Image.Image) -> Image.Image:
    """The image tiled 3x3: a blur on the middle copy then wraps around without a seam."""
    w, h = img.size
    big = Image.new(img.mode, (w * 3, h * 3))
    for i in range(3):
        for j in range(3):
            big.paste(img, (i * w, j * h))
    return big


def grain(k: float) -> Image.Image:
    rnd = random.Random(11)
    noise = Image.new("L", (SIZE, SIZE))
    px = noise.load()
    for y in range(SIZE):
        for x in range(SIZE):
            v = max(-CLIP, min(CLIP, rnd.gauss(0, 1)))
            px[x, y] = round(128 + v * 60)
    soft = tile3(noise).filter(ImageFilter.GaussianBlur(SOFTEN * k)).crop((SIZE, SIZE, SIZE * 2, SIZE * 2))
    st = ImageStat.Stat(soft)
    mean, std = st.mean[0], st.stddev[0] or 1.0
    return soft.point(lambda v: max(0, min(255, round(128 + (v - mean) * STD / std))))


def main() -> None:
    k = screen.grain_scale()
    img = grain(k)
    OUT.parent.mkdir(parents=True, exist_ok=True)
    img.save(OUT, optimize=True)
    print(f"wrote {OUT} ({img.width}px fine grain, soften x{k:.2f})")


if __name__ == "__main__":
    main()
