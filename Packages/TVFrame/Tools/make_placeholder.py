#!/usr/bin/env python3
"""Draws the placeholder "80s TV" background used until a real rendering is added.

Writes <out>.png (with a transparent screen hole) and <out>.json (the screen rectangle).
Usage: python3 make_placeholder.py <output path without extension>
Requires Pillow.
"""
import json
import random
import sys

from PIL import Image, ImageDraw, ImageFilter

W, H = 2560, 1440          # 16:9, matches Apple Studio Display / Pro Display XDR shape
SS = 2                     # supersampling factor for smooth edges

# Screen hole in final pixels (top-left origin). 4:3 inside, rounded like a CRT.
SCREEN = dict(x=600, y=250, width=1040, height=780)
SCREEN_RADIUS = 70


def s(v):
    return int(round(v * SS))


def box(x0, y0, x1, y1):
    return [s(x0), s(y0), s(x1), s(y1)]


def main(out):
    random.seed(1984)
    img = Image.new("RGBA", (s(W), s(H)), (0, 0, 0, 255))
    d = ImageDraw.Draw(img)

    # Wall: warm brown wallpaper with faint vertical stripes.
    for y in range(s(H)):
        t = y / s(H)
        c = (int(70 - 25 * t), int(52 - 20 * t), int(40 - 16 * t), 255)
        d.line([(0, y), (s(W), y)], fill=c)
    stripes = Image.new("RGBA", img.size, (0, 0, 0, 0))
    sd = ImageDraw.Draw(stripes)
    for x in range(0, s(W), s(48)):
        sd.rectangle([x, 0, x + s(18), s(1180)], fill=(255, 220, 170, 12))
    img.alpha_composite(stripes)
    d = ImageDraw.Draw(img)

    # Sideboard the TV stands on.
    d.rectangle(box(0, 1180, W, H), fill=(58, 36, 22, 255))
    d.rectangle(box(0, 1180, W, 1200), fill=(92, 60, 36, 255))
    for i in range(40):
        y = random.uniform(1210, H)
        d.line(box(0, y, W, y + random.uniform(-6, 6)), fill=(44, 27, 16, 255), width=s(2))

    # Shadow under the TV.
    shadow = Image.new("RGBA", img.size, (0, 0, 0, 0))
    ImageDraw.Draw(shadow).ellipse(box(380, 1150, 2180, 1230), fill=(0, 0, 0, 170))
    img.alpha_composite(shadow.filter(ImageFilter.GaussianBlur(s(18))))
    d = ImageDraw.Draw(img)

    # Feet.
    for fx in (520, 1980):
        d.rounded_rectangle(box(fx, 1130, fx + 80, 1185), radius=s(8), fill=(25, 22, 20, 255))

    # Wood-grain cabinet.
    cab = (430, 140, 2130, 1140)
    d.rounded_rectangle(box(*cab), radius=s(36), fill=(110, 66, 34, 255))
    grain = Image.new("RGBA", img.size, (0, 0, 0, 0))
    gd = ImageDraw.Draw(grain)
    for i in range(160):
        y = random.uniform(cab[1], cab[3])
        wob = random.uniform(-4, 4)
        col = random.choice([(70, 40, 18, 90), (150, 96, 52, 70), (90, 52, 26, 110)])
        gd.line(box(cab[0], y, cab[2], y + wob), fill=col, width=s(random.uniform(1, 4)))
    mask = Image.new("L", img.size, 0)
    ImageDraw.Draw(mask).rounded_rectangle(box(*cab), radius=s(36), fill=255)
    img.paste(grain, (0, 0), Image.composite(grain, Image.new("RGBA", img.size), mask).getchannel("A"))
    d = ImageDraw.Draw(img)
    d.rounded_rectangle(box(*cab), radius=s(36), outline=(60, 34, 16, 255), width=s(6))
    d.line(box(cab[0] + 30, cab[1] + 10, cab[2] - 30, cab[1] + 10), fill=(170, 112, 64, 160), width=s(4))

    # Dark plastic front around the screen, with a silver trim ring.
    d.rounded_rectangle(box(490, 190, 1750, 1090), radius=s(40), fill=(30, 28, 27, 255))
    d.rounded_rectangle(box(560, 215, 1680, 1065), radius=s(90), fill=(48, 46, 44, 255))
    d.rounded_rectangle(box(578, 230, 1662, 1050), radius=s(84), outline=(150, 150, 146, 255), width=s(5))

    # Control panel on the right.
    d.rounded_rectangle(box(1790, 190, 2080, 1090), radius=s(24), fill=(36, 34, 32, 255))
    d.rectangle(box(1815, 220, 2055, 280), fill=(170, 168, 160, 255))           # label plate
    d.rectangle(box(1835, 240, 2035, 260), fill=(60, 58, 54, 255))
    for cy in (400, 600):                                                      # tuning knobs
        d.ellipse(box(1870, cy - 75, 2020, cy + 75), fill=(20, 19, 18, 255))
        d.ellipse(box(1885, cy - 60, 2005, cy + 60), fill=(170, 168, 162, 255))
        d.ellipse(box(1900, cy - 45, 1990, cy + 45), fill=(130, 128, 122, 255))
        d.line(box(1945, cy - 55, 1945, cy - 20), fill=(30, 30, 30, 255), width=s(8))
    for i in range(6):                                                         # channel buttons
        bx = 1830 + (i % 3) * 75
        by = 740 + (i // 3) * 60
        d.rounded_rectangle(box(bx, by, bx + 55, by + 40), radius=s(6), fill=(150, 148, 140, 255))
    for i in range(9):                                                         # speaker grille
        y = 880 + i * 20
        d.rounded_rectangle(box(1830, y, 2040, y + 8), radius=s(4), fill=(14, 13, 12, 255))
    d.ellipse(box(1845, 1055, 1861, 1071), fill=(220, 40, 30, 255))            # power LED

    # Cut the screen hole (fully transparent) and add an inner shadow at its edge.
    sx, sy, sw, sh = SCREEN["x"], SCREEN["y"], SCREEN["width"], SCREEN["height"]
    hole = box(sx, sy, sx + sw, sy + sh)
    alpha = img.getchannel("A")
    hole_mask = Image.new("L", img.size, 0)
    ImageDraw.Draw(hole_mask).rounded_rectangle(hole, radius=s(SCREEN_RADIUS), fill=255)

    # Inner shadow: a dark band just inside the hole, fading toward the centre.
    band = Image.new("L", img.size, 0)
    ImageDraw.Draw(band).rounded_rectangle(hole, radius=s(SCREEN_RADIUS), fill=255)
    inner = Image.new("L", img.size, 0)
    ImageDraw.Draw(inner).rounded_rectangle(
        box(sx + 14, sy + 14, sx + sw - 14, sy + sh - 14), radius=s(SCREEN_RADIUS - 10), fill=255)
    band = Image.composite(Image.new("L", img.size, 0), band, inner).filter(ImageFilter.GaussianBlur(s(6)))
    band = Image.composite(band, Image.new("L", img.size, 0), hole_mask)

    alpha = Image.composite(Image.new("L", img.size, 0), alpha, hole_mask)
    img.putalpha(alpha)
    shade = Image.new("RGBA", img.size, (0, 0, 0, 0))
    shade.putalpha(band.point(lambda v: int(v * 0.85)))
    img.alpha_composite(shade)

    img = img.resize((W, H), Image.LANCZOS)
    img.save(out + ".png", optimize=True)
    with open(out + ".json", "w") as f:
        json.dump({
            "name": "Placeholder 80s TV",
            "screen": SCREEN,
            "screenCornerRadius": SCREEN_RADIUS,
            "pictureLayer": "behindImage",
        }, f, indent=2, sort_keys=True)
        f.write("\n")


if __name__ == "__main__":
    main(sys.argv[1])
