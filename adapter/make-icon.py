"""Draws adapter/icon.png, the plugin icon: a coordinator node linked to a ring of
five role nodes. Original geometric artwork for this port; deterministic output.

    python3 adapter/make-icon.py
"""
import math
import pathlib

from PIL import Image, ImageDraw

SIZE = 1024
SCALE = 2  # draw large, then downsample for smooth edges
S = SIZE * SCALE

BG = (24, 32, 46)
LINK = (94, 117, 148)
CENTER = (245, 179, 66)
ROLE = (72, 199, 182)


def main() -> None:
    img = Image.new("RGBA", (S, S), (0, 0, 0, 0))
    d = ImageDraw.Draw(img)
    d.rounded_rectangle([0, 0, S - 1, S - 1], radius=int(S * 0.2), fill=BG)

    cx = cy = S / 2
    ring = S * 0.30
    nodes = [
        (cx + ring * math.cos(math.radians(-90 + i * 72)), cy + ring * math.sin(math.radians(-90 + i * 72)))
        for i in range(5)
    ]
    width = int(S * 0.022)
    for i, (x, y) in enumerate(nodes):
        d.line([(cx, cy), (x, y)], fill=LINK, width=width)
        nx, ny = nodes[(i + 1) % 5]
        d.line([(x, y), (nx, ny)], fill=LINK, width=width)

    def dot(x: float, y: float, r: float, color: tuple) -> None:
        d.ellipse([x - r, y - r, x + r, y + r], fill=color, outline=BG, width=int(S * 0.016))

    for x, y in nodes:
        dot(x, y, S * 0.085, ROLE)
    dot(cx, cy, S * 0.13, CENTER)

    out = pathlib.Path(__file__).with_name("icon.png")
    img.resize((SIZE, SIZE), Image.LANCZOS).save(out, optimize=True)
    print(f"wrote {out}")


if __name__ == "__main__":
    main()
