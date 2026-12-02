"""Rebuild the original 1990s office prop atlas: python3 tools/generate_office_atlas.py

Each tile is a complete face, with a two-pixel gutter to protect mipmaps.
No external art or fonts: lettering uses Pillow's bundled bitmap font.
"""
from pathlib import Path
import math
import random

from PIL import Image, ImageDraw


ROOT = Path(__file__).resolve().parents[1]
SIZE = 96
atlas = Image.new("RGB", (800, 800))
names = []


def tile(name, mode="plastic", base=(225, 221, 207)):
    rng = random.Random(name)
    im = Image.new("RGB", (SIZE, SIZE))
    for y in range(SIZE):
        for x in range(SIZE):
            grain = rng.randrange(-4, 5)
            if mode == "wood":
                ring = y * .68 + 1.8 * math.sin(x * .052 + y * .082)
                ring += 2.1 * math.exp(-((x-62)/24)**2-((y-32)/13)**2)
                grain += int(12 * math.sin(ring) + 5 * math.sin(3.7 * ring))
                grain -= 24 if math.sin(ring*1.8) > .94 else 0
            elif mode == "cloth":
                grain += (9 if (x + y // 2) % 4 < 2 else -10) + (7 if y % 3 == 0 else -3)
            elif mode == "brushed":
                grain += int(5 * math.sin(y * 13))
            elif mode == "screen":
                grain += 6 if y % 3 == 0 else -4
            distance = min(x, y, SIZE-1-x, SIZE-1-y)
            grain += min(distance - 6, 0) * 2
            im.putpixel((x, y), tuple(max(0, min(255, c + grain)) for c in base))
    return im


def store(name, im):
    i = len(names)
    names.append(name)
    x, y = i % 8 * 100 + 2, i // 8 * 100 + 2
    atlas.paste(im, (x, y))
    for a, b in [(0, -2), (95, 96)]:
        atlas.paste(im.crop((a, 0, a+1, 96)).resize((2, 96)), (x+b, y))
        atlas.paste(im.crop((0, a, 96, a+1)).resize((96, 2)), (x, y+b))


for name in ["plastic", "wood", "cloth", "brushed", "glaze", "screen", "rubber"]:
    store(name, tile(name, name, (237, 235, 225)))

# Full-face inlays. Accent colours are baked so a sticker can cross material colours.
ink, cream, gold, teal = "#373935", "#dcd5b4", "#bc8848", "#386968"
for name, title, subtitle in [
    ("service", "FIELD SERVICE", "REV. C / 1996"),
    ("crt", "VECTRA 14", "COLOR TERMINAL"),
    ("inventory", "PROPERTY", "ACCT. 0042"),
    ("records", "RECORDS", "ARCHIVE / B"),
    ("fridge", "COLDSTORE", "STAFF KITCHEN"),
    ("coffee", "DRIP-O-MAT", "MODEL 04"),
    ("soap", "HAND SOAP", "REFILL 250"),
    ("fire", "INSPECTED", "SERVICE 09/97"),
    ("cooler", "AQUA DEPT", "FILTER 02"),
    ("phone", "EXT. 204", "FRONT DESK"),
    ("wash", "VITREOUS", "SERIES II"),
    ("tag", "LOT 083", "UPHOLSTERY"),
]:
    im = tile(name, base=(173, 170, 153))
    d = ImageDraw.Draw(im)
    d.rounded_rectangle((8, 24, 87, 70), radius=2, fill=cream, outline=ink)
    d.rectangle((10, 26, 85, 32), fill=teal)
    d.text((13, 33), title, fill=ink)
    d.text((13, 46), subtitle, fill=ink)
    rng = random.Random(name)
    for x in range(14, 82, 2):
        d.line((x, 62, x, 66), fill=ink, width=rng.randint(0, 2))
    store(name, im)

for name in ["terminal", "lcd", "mesh", "speaker", "louvers", "weave", "leaf",
             "planner", "drawer", "socket", "rings", "dial", "power", "shade"]:
    im = tile(name, "screen" if name in ("terminal", "lcd") else "plastic",
              (41, 58, 51) if name in ("terminal", "lcd") else (217, 211, 190))
    d = ImageDraw.Draw(im)
    if name == "terminal":
        # Unlit, smoked phosphor with a faint fluorescent reflection.
        for y in range(96):
            for x in range(96):
                edge = max(abs(x-47.5), abs(y-47.5))/48
                value = int(21 + 8*(1-edge**3) + 3*math.exp(-((x+y*.55-23)/9)**2))
                im.putpixel((x,y), (value-2, value, value+1))
    elif name == "lcd":
        d.text((26, 39), "12:00", fill="#b3c789", stroke_width=1)
    elif name in ("mesh", "speaker", "louvers"):
        step = 6 if name == "mesh" else 9
        for y in range(7, 89, step):
            for x in range(7, 89, step):
                if name == "speaker" and (x-48)**2 + (y-48)**2 > 38**2:
                    continue
                d.rectangle((x, y, x+(7 if name == "louvers" else 3), y+2), fill="#424543")
    elif name == "weave":
        for i in range(7, 90, 4):
            d.line((5, i, 5, i+2), fill=ink)
            d.line((90, i, 90, i+2), fill=ink)
        d.rectangle((9, 4, 86, 91), outline="#a5a097")
    elif name == "leaf":
        for i in range(10, 90, 9):
            d.line((48, i+8, 12, i-6), fill="#949c70")
            d.line((48, i+8, 84, i-6), fill="#949c70")
        d.line((48, 0, 48, 96), fill="#a6af80", width=2)
    elif name == "planner":
        d.text((7, 7), "Q4 TARGETS", fill=teal)
        for i in range(5):
            d.line((10, 24+i*12, 85, 24+i*12), fill="#b4b6a7")
        d.line([(12, 70), (28, 60), (42, 62), (59, 48), (77, 35)], fill=teal, width=2)
    elif name == "drawer":
        d.rectangle((7, 8, 88, 87), outline="#928973", width=2)
        d.rectangle((26, 17, 69, 32), fill=ink)
        d.rectangle((28, 19, 67, 30), fill=cream)
        d.text((33, 17), "FILES", fill=ink)
    elif name == "socket":
        for x in (16, 80):
            for y in (18, 78):
                d.ellipse((x-3, y-3, x+3, y+3), fill="#888378")
                d.line((x-2, y+1, x+2, y-1), fill=ink)
        d.rectangle((28, 35, 67, 59), outline="#999689")
    elif name in ("rings", "shade"):
        for i in range(4, 96, 16 if name == "rings" else 6):
            d.line((0, i, 96, i) if name == "rings" else (i, 0, i, 96), fill="#aca99b")
    elif name == "dial":
        d.arc((12, 12, 83, 83), 155, 325, fill=teal, width=5)
        d.arc((12, 12, 83, 83), 326, 385, fill="#aa5342", width=5)
        d.text((30, 53), "PSI", fill=ink)
    else:
        d.arc((25, 25, 71, 72), -62, 242, fill=ink, width=6)
        d.line((48, 18, 48, 47), fill=ink, width=5)
    store(name, im)

# Powder coat wears through to primer at the lip. Keep the broad faces quiet.
for name, mode in [("powder", "brushed"), ("twill", "cloth"), ("porcelain", "glaze")]:
    im = tile(name, mode, (234, 231, 219))
    d = ImageDraw.Draw(im)
    rng = random.Random(name)
    if name == "powder":
        for _ in range(34):
            x, y = rng.randrange(2, 94), rng.choice((1, 2, 93, 94))
            d.line((x, y, min(x+rng.randrange(1, 5), 95), y), fill="#a8a697")
    elif name == "twill":
        for y in range(3, 95, 6):
            for x in range(y%5, 95, 6):
                d.line((x,y,x+1,y-1), fill="#c1bdb5")
    else:
        for i in range(4):
            d.arc((4+i, 4+i, 91-i, 91-i), 12, 84, fill="#d2cfc1")
    store(name, im)

# Keys are read up close in first person; keep legends on their crowns only.
im = tile("desk_edge", "wood", (128, 105, 91))
d = ImageDraw.Draw(im)
for x in range(10, 81):
    # Two forearm-length patches of exposed laminate; elsewhere the edge is intact.
    wear = max(0, 1-abs(x-24)/12, 1-abs(x-65)/10)
    if wear:
        d.line((x, 2, x, 2+int(wear*(7+x%4))), fill="#ddc39a")
store("desk_edge", im)
im = tile("chair_plate", "brushed", (172,169,157))
d = ImageDraw.Draw(im)
d.rounded_rectangle((18,18,77,78), 6, outline="#858379", width=3)
for x in (25,70):
    for y in (25,71):
        d.ellipse((x-4,y-4,x+4,y+4), fill="#474844", outline="#bab5a2")
d.text((33,42), "M-42", fill="#76766d")
store("chair_plate", im)
from generate_grounds import swatch
for name in ("cast", "board", "leaves", "enamel"):
    store(name, swatch(name).resize((96,96), Image.Resampling.NEAREST))
im = tile("endgrain", base=(155,133,105))
d = ImageDraw.Draw(im)
for r in range(14, 140, 7):
    d.ellipse((-r,40-r,r,40+r), outline="#827560")
store("endgrain", im)
keys = Image.new("RGB", (16*32, 5*32), "#ccc7b6")
draw = ImageDraw.Draw(keys)
for row, chars in enumerate(["1234567890-=[]", "QWERTYUIOP{};:", "ASDFGHJKL;'<>?",
                             "ZXCVBNM,./!@#$", "123456789*0#"]):
    for col, char in enumerate(chars):
        x, y = col * 32, row * 32
        draw.rectangle((x+2, y+2, x+29, y+29), fill="#e0dccb", outline="#bcb6a3")
        draw.text((x+7, y+4), char, fill=ink)

out = ROOT / "assets" / "office"
out.mkdir(parents=True, exist_ok=True)
atlas.save(out / "surfaces.png")
keys.save(out / "keys.png")

# Seamless room finishes, sampled in metres by the Accounts bay material.
for finish in ("carpet", "paper", "partition", "walnut"):
    im = Image.new("RGB", (128, 128))
    rng = random.Random("accounts:" + finish)
    for y in range(128):
        for x in range(128):
            if finish == "carpet":
                rgb = (117, 105, 105)
                pile = (x if (x//64+y//64)%2 else y) % 3
                k = rng.randint(-19, 17) + pile*2 - (12 if min(x%64,y%64)==0 else 0)
            elif finish == "paper":
                rgb = (112, 66, 72)
                diamond = abs(abs((x+y//64*16)%32-16)+abs(y%64-32)-10)
                k = (4 if (x//8)%2 else -3) + (5 if diamond < 2 else 0) + rng.randint(-3,3)
            elif finish == "partition":
                rgb = (113, 109, 86)
                k = (x%3-y%2)*2 + rng.randint(-13,11)
            else:
                rgb = (106,62,39)
                k = int(11*math.sin(y*.9 + math.sin(x*math.tau/128)*2.4)) + rng.randint(-9,7)
            im.putpixel((x,y),tuple(c+k for c in rgb))
    im.save(out / (finish + ".png"))
