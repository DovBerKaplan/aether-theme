#!/usr/bin/env python3
"""Generate the tileable fine-grain texture used by the island's matte surface."""
import random
from pathlib import Path

from PIL import Image

import screen

OUT = Path(__file__).resolve().parents[2] / "components/shared/AetherShared/assets/grain.png"
SIZE = 192


def main() -> None:
    rnd = random.Random(11)
    img = Image.new("L", (SIZE, SIZE))
    # Mid-grey noise with slight clumping: one-pixel grains read as "soft-touch" material.
    px = img.load()
    for y in range(SIZE):
        for x in range(SIZE):
            px[x, y] = min(255, max(0, int(rnd.gauss(128, 40))))
    k = screen.grain_scale()
    if k > 1:
        # A one-pixel grain turns into visible pixel dots on a dense screen. Enlarge the cell with
        # the resolution so it keeps the same size to the eye; the texture is tiled 3x3 before the
        # resize and cropped from the middle, so the result still tiles without a seam.
        side = round(SIZE * k)
        wide = Image.new("L", (SIZE * 3, SIZE * 3))
        for i in range(3):
            for j in range(3):
                wide.paste(img, (i * SIZE, j * SIZE))
        wide = wide.resize((side * 3, side * 3), Image.BICUBIC)
        img = wide.crop((side, side, side * 2, side * 2))
    OUT.parent.mkdir(parents=True, exist_ok=True)
    img.save(OUT, optimize=True)
    print(f"wrote {OUT} ({img.width}px, grain x{k:.2f})")


if __name__ == "__main__":
    main()
