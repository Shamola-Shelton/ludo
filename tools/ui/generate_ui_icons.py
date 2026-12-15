"""Draws the flat HUD glyphs. The app icon comes from client/tools/make_icon.gd.

Needs Pillow and the Blender-rendered icons in client/assets/ui/icons/.
Run:  python tools/ui/generate_ui_icons.py
"""
import math
import os

from PIL import Image, ImageDraw

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", ".."))
ICONS = os.path.join(ROOT, "client", "assets", "ui", "icons")
S = 512                       # drawn at 4x, saved at 128
WHITE = (255, 255, 255, 255)
CLEAR = (0, 0, 0, 0)


def canvas():
    im = Image.new("RGBA", (S, S), CLEAR)
    return im, ImageDraw.Draw(im)


def save(im, name):
    im.resize((128, 128), Image.LANCZOS).save(os.path.join(ICONS, name + ".png"))
    print("wrote", name)


def line(d, pts, w):
    d.line(pts, fill=WHITE, width=w, joint="curve")
    for x, y in (pts[0], pts[-1]):
        d.ellipse([x - w / 2, y - w / 2, x + w / 2, y + w / 2], fill=WHITE)


def gear():
    im, d = canvas()
    c = S / 2
    for i in range(8):
        a = i * math.pi / 4
        ux, uy = math.cos(a), math.sin(a)
        px, py = -uy, ux
        d.polygon([(c + ux * r + px * w, c + uy * r + py * w)
                   for r, w in ((130, 52), (218, 38), (218, -38), (130, -52))], fill=WHITE)
    d.ellipse([c - 160, c - 160, c + 160, c + 160], fill=WHITE)
    d.ellipse([c - 68, c - 68, c + 68, c + 68], fill=CLEAR)
    save(im, "ui_gear")


def speaker(on):
    im, d = canvas()
    d.polygon([(60, 190), (140, 190), (260, 84), (260, 428), (140, 322), (60, 322)], fill=WHITE)
    if on:
        for r in (90, 165):
            d.arc([250 - r, 256 - r, 250 + r, 256 + r], -48, 48, fill=WHITE, width=38)
    else:
        line(d, [(322, 196), (442, 316)], 40)
        line(d, [(442, 196), (322, 316)], 40)
    save(im, "ui_sound_on" if on else "ui_sound_off")


def back():
    im, d = canvas()
    line(d, [(290, 110), (145, 256), (290, 402)], 62)
    line(d, [(160, 256), (400, 256)], 62)
    save(im, "ui_back")


def play():
    im, d = canvas()
    d.polygon([(150, 90), (430, 256), (150, 422)], fill=WHITE)
    save(im, "ui_play")


def lanes():
    """Crossroads: four two-way lanes meeting in a golden middle."""
    im, d = canvas()
    for flip in (False, True):
        bar = [(256, 120), (256, 392)]
        heads = [[(256, 40), (186, 134), (326, 134)], [(256, 472), (186, 378), (326, 378)]]
        turn = (lambda p: (p[1], p[0])) if flip else (lambda p: p)
        d.line([turn(p) for p in bar], fill=WHITE, width=64)
        for h in heads:
            d.polygon([turn(p) for p in h], fill=WHITE)
    d.rounded_rectangle([176, 176, 336, 336], 36, fill=(255, 196, 46, 255), outline=(27, 37, 71, 255), width=16)
    save(im, "ui_lanes")


def emote():
    im, d = canvas()
    d.rounded_rectangle([60, 80, 452, 350], 110, fill=WHITE)
    d.polygon([(140, 320), (250, 340), (130, 450)], fill=WHITE)
    for x in (170, 256, 342):
        d.ellipse([x - 26, 190, x + 26, 242], fill=(44, 58, 102, 255))
    save(im, "ui_emote")


def help_mark():
    im, d = canvas()
    d.arc([156, 70, 356, 270], 160, 450, fill=WHITE, width=62)
    d.line([(256, 250), (256, 326)], fill=WHITE, width=62)
    d.ellipse([216, 372, 296, 452], fill=WHITE)
    save(im, "ui_help")


def crew_symbol(name, shape):
    """White shape with a dark edge: tells crews apart without colour."""
    im, d = canvas()
    c = S / 2
    for grow, col in ((0, (16, 19, 31, 255)), (46, WHITE)):
        r = 226 - grow
        if shape == "circle":
            d.ellipse([c - r, c - r, c + r, c + r], fill=col)
        elif shape == "triangle":
            k = 226 - grow * 1.35
            d.polygon([(c, c + 22 - k * 1.1), (c + k, c + 22 + k * 0.8), (c - k, c + 22 + k * 0.8)], fill=col)
        elif shape == "square":
            q = r * 0.86
            d.rectangle([c - q, c - q, c + q, c + q], fill=col)
        else:
            w = 92 - grow * 0.72
            d.polygon([(c + x, c + y) for x, y in (
                (-w, -r), (w, -r), (w, -w), (r, -w), (r, w), (w, w), (w, r), (-w, r), (-w, w), (-r, w), (-r, -w), (-w, -w))], fill=col)
    save(im, "sym_" + name)


if __name__ == "__main__":
    gear()
    speaker(True)
    speaker(False)
    back()
    play()
    emote()
    lanes()
    help_mark()
    for crew, shape in (("blue", "circle"), ("green", "triangle"), ("yellow", "square"), ("red", "cross")):
        crew_symbol(crew, shape)
