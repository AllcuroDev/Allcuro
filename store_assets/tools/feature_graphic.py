#!/usr/bin/env python3
"""Play Store feature graphic (1024x500, 24-bit PNG, no alpha).

usage: feature.py <raw_screen.png> <out.png> customer|partner
"""
import sys
from PIL import Image, ImageDraw, ImageFont, ImageFilter

FONTS = __import__('os').path.join(__import__('os').path.dirname(__file__), '..', '..', 'allcuro_partner', 'test_store', 'fonts')
W, H = 1024, 500
GREEN = (38, 89, 59)
GREEN_LIGHT = (70, 136, 96)
GREEN_DARK = (24, 58, 38)
MINT = (205, 232, 214)
WHITE = (255, 255, 255)


def font(weight, size):
    return ImageFont.truetype(f'{FONTS}/PlusJakartaSans-{weight}.ttf', size)


def rounded(img, r):
    mask = Image.new('L', img.size, 0)
    ImageDraw.Draw(mask).rounded_rectangle([0, 0, img.size[0] - 1, img.size[1] - 1], r, fill=255)
    return mask


def main():
    raw, out, kind = sys.argv[1], sys.argv[2], sys.argv[3]
    partner = kind == 'partner'

    img = Image.new('RGB', (W, H), GREEN)
    glow = Image.new('L', (W, H), 0)
    ImageDraw.Draw(glow).ellipse([520, -220, 1260, 620], fill=110)
    glow = glow.filter(ImageFilter.GaussianBlur(120))
    img = Image.composite(Image.new('RGB', (W, H), GREEN_LIGHT), img, glow)
    d = ImageDraw.Draw(img)

    # Brand mark: white rounded square with the green wordmark, then label.
    x = 64
    f_mark = font(800, 30)
    mark_w = d.textlength('Allcuro', font=f_mark) + 36
    d.rounded_rectangle([x, 62, x + mark_w, 112], 14, fill=WHITE)
    d.text((x + 18, 87), 'Allcuro', font=f_mark, fill=GREEN, anchor='lm')
    if partner:
        f_pill = font(700, 18)
        px = x + mark_w + 14
        pw = d.textlength('PARTNER', font=f_pill) + 28
        d.rounded_rectangle([px, 71, px + pw, 103], 16, outline=MINT, width=2)
        d.text((px + pw / 2, 87), 'PARTNER', font=f_pill, fill=MINT, anchor='mm')

    # Headline
    f_h = font(800, 64)
    d.text((x - 3, 150), 'Healthcare,', font=f_h, fill=WHITE)
    d.text((x - 3, 226), 'Made Simple.', font=f_h, fill=WHITE)

    f_sub = font(500, 25)
    subs = (['Home-visit bookings for nurses,', 'doctors, physios & care centres'] if partner
            else ['Verified nurses, doctors & physios', 'at home. Care centres & equipment too.'])
    y = 326
    for s in subs:
        d.text((x, y), s, font=f_sub, fill=MINT)
        y += 36

    # Phone on the right, bleeding off the bottom edge.
    screen = Image.open(raw).convert('RGB')
    sw = 300
    sh = round(screen.height * sw / screen.width)
    screen = screen.resize((sw, sh), Image.LANCZOS)
    top = 58
    visible = H - top + 40
    screen = screen.crop((0, 0, sw, min(sh, visible)))
    px0 = W - sw - 92
    bezel = 10
    shadow = Image.new('L', (W, H), 0)
    ImageDraw.Draw(shadow).rounded_rectangle(
        [px0 - bezel + 12, top - bezel + 22, px0 + sw + bezel + 12, H + 80], 44, fill=140)
    shadow = shadow.filter(ImageFilter.GaussianBlur(22))
    img = Image.composite(Image.new('RGB', (W, H), GREEN_DARK), img, shadow)
    d = ImageDraw.Draw(img)
    d.rounded_rectangle([px0 - bezel, top - bezel, px0 + sw + bezel, H + 80], 44, fill=(17, 24, 20))
    img.paste(screen, (px0, top), rounded(screen, 34))

    img.save(out, 'PNG', optimize=True)


if __name__ == '__main__':
    main()
