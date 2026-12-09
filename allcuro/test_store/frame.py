#!/usr/bin/env python3
"""Play Store screenshot framer (1080x1920).

usage: frame.py <raw_screen.png> <out.png> "<caption>" ["<sub caption>"]

raw_screen.png: the app screen rendered at 1080x2160 (360x720 logical @3x).
Any size works; it is scaled to 780 px wide.
"""
import sys
from PIL import Image, ImageDraw, ImageFont, ImageFilter

FONTS = __import__('os').path.join(__import__('os').path.dirname(__import__('os').path.abspath(__file__)), '..', 'test', 'fonts')
W, H = 1080, 1920
GREEN = (38, 89, 59)        # #26593B brand
GREEN_DARK = (27, 66, 43)
MINT = (214, 236, 222)
WHITE = (255, 255, 255)
SCREEN_W = 780
SCREEN_TOP = 360
RADIUS = 54
BEZEL = 14


def font(weight, size):
    return ImageFont.truetype(f'{FONTS}/PlusJakartaSans-{weight}.ttf', size)


def wrap(draw, text, f, max_w):
    words, lines, cur = text.split(), [], ''
    for w in words:
        t = (cur + ' ' + w).strip()
        if draw.textlength(t, font=f) <= max_w:
            cur = t
        else:
            lines.append(cur)
            cur = w
    if cur:
        lines.append(cur)
    return lines


def rounded(img, r):
    mask = Image.new('L', img.size, 0)
    ImageDraw.Draw(mask).rounded_rectangle([0, 0, img.size[0] - 1, img.size[1] - 1], r, fill=255)
    out = Image.new('RGBA', img.size)
    out.paste(img, (0, 0), mask)
    return out


def main():
    raw, out, caption = sys.argv[1], sys.argv[2], sys.argv[3]
    sub = sys.argv[4] if len(sys.argv) > 4 else ''

    canvas = Image.new('RGB', (W, H), GREEN)
    d = ImageDraw.Draw(canvas)
    # soft diagonal glow
    glow = Image.new('L', (W, H), 0)
    ImageDraw.Draw(glow).ellipse([-300, 900, 900, 2300], fill=70)
    glow = glow.filter(ImageFilter.GaussianBlur(160))
    canvas = Image.composite(Image.new('RGB', (W, H), (64, 128, 90)), canvas, glow)
    d = ImageDraw.Draw(canvas)

    # caption
    f_cap = font(800, 66)
    lines = wrap(d, caption, f_cap, 940)
    y = 96 if sub else 120
    for ln in lines[:2]:
        d.text((W / 2, y), ln, font=f_cap, fill=WHITE, anchor='ma')
        y += 82
    if sub:
        f_sub = font(500, 36)
        d.text((W / 2, y + 14), sub, font=f_sub, fill=MINT, anchor='ma')

    # phone
    screen = Image.open(raw).convert('RGB')
    sh = round(screen.height * SCREEN_W / screen.width)
    screen = screen.resize((SCREEN_W, sh), Image.LANCZOS)
    max_h = H - SCREEN_TOP - 40
    if sh > max_h:  # keep the top of the screen
        screen = screen.crop((0, 0, SCREEN_W, max_h))
        sh = max_h
    x0 = (W - SCREEN_W) // 2

    shadow = Image.new('L', (W, H), 0)
    ImageDraw.Draw(shadow).rounded_rectangle(
        [x0 - BEZEL + 10, SCREEN_TOP - BEZEL + 26, x0 + SCREEN_W + BEZEL + 10, SCREEN_TOP + sh + BEZEL + 26],
        RADIUS + BEZEL, fill=120)
    shadow = shadow.filter(ImageFilter.GaussianBlur(28))
    canvas = Image.composite(Image.new('RGB', (W, H), GREEN_DARK), canvas, shadow)
    d = ImageDraw.Draw(canvas)
    d.rounded_rectangle([x0 - BEZEL, SCREEN_TOP - BEZEL, x0 + SCREEN_W + BEZEL, SCREEN_TOP + sh + BEZEL],
                        RADIUS + BEZEL, fill=(17, 24, 20))
    canvas.paste(rounded(screen, RADIUS), (x0, SCREEN_TOP), rounded(screen, RADIUS))
    canvas.save(out, 'PNG', optimize=True)


if __name__ == '__main__':
    main()
