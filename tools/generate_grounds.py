"""Rebuild the seamless exterior swatches and their matching prop-atlas tiles."""
import math
from pathlib import Path
import random

from PIL import Image, ImageDraw

OUT = Path(__file__).resolve().parents[1] / "assets/office/grounds"
COLORS = {"lawn": (104, 105, 77), "cast": (154, 146, 131), "felt": (81, 77, 72),
          "leaves": (87, 92, 66), "board": (106, 99, 83), "enamel": (133, 78, 78),
          "zinc": (135, 133, 121), "mark": (199, 188, 156)}


def swatch(name):
    rng = random.Random(name)
    im = Image.new("RGB", (128, 128))
    base = COLORS[name]
    for y in range(128):
        for x in range(128):
            u, v = x * math.tau / 128, y * math.tau / 128
            grain = rng.randrange(-7, 8)
            if name in ("lawn", "leaves"):
                grain += int(7*math.sin(u+2*v) + 5*math.cos(2*u-v))
            elif name == "felt":
                grain += rng.randrange(-11, 12) - (15 if y < 2 else 0)
            elif name == "board":
                grain += int(10*math.sin(23*u+1.4*math.sin(v)))
            elif name == "mark" and rng.random() < 0.14:
                grain -= rng.randint(24, 70)
            elif name == "zinc":
                grain += int(5*math.sin(v*19))
            im.putpixel((x, y), tuple(c+grain for c in base))
    d = ImageDraw.Draw(im)
    for _ in range({"lawn": 680, "leaves": 940, "cast": 450, "board": 80}.get(name, 0)):
        x, y = rng.randrange(128), rng.randrange(128)
        val = rng.randrange(-22, 20)
        color = tuple(c+val for c in base)
        if name == "leaves":
            d.polygon([(x,y), (x+3,y-2), (x+5,y-2), (x+3,y+1)], fill=color)
        elif name == "cast":
            d.rectangle((x,y,x+1,y+1), fill=color)
        else:
            d.line((x,y,x+int(name=="lawn"), y-rng.randrange(2,6)), fill=color)
    return im


if __name__ == "__main__":
    OUT.mkdir(exist_ok=True)
    for name in COLORS:
        swatch(name).save(OUT / (name+".png"))
