"""Builds the 1024x1024 app icon (Resources/AppIcon.png) from the sprite sheet.

Takes the front-facing sitting dog straight from Tools/sheet.png (full resolution,
not the downscaled frames) and puts it on the peach rounded square with a soft shadow.
Uses the same colour-based cut-out as extract_frames.py.

Run from the repo root:  python3 Tools/make_icon.py
"""
import sys
import numpy as np
from PIL import Image, ImageDraw, ImageFilter
from scipy import ndimage

SHEET = sys.argv[1] if len(sys.argv) > 1 else 'Tools/sheet.png'
OUT = sys.argv[2] if len(sys.argv) > 2 else 'Resources/AppIcon.png'
PANEL = (417, 537, 160, 715)      # the Sit row, left of the Spin divider (y0, y1, x0, x1)
POSE = 4                          # 5th sitting dog: facing front
SIZE, BOX, RADIUS = 1024, 824, 185
TOP, BOTTOM = (254, 231, 208), (246, 200, 165)
DOG_H = 600                       # dog height on the icon, in px

src = np.array(Image.open(SHEET).convert('RGB'))
y0, y1, x0, x1 = PANEL
rgb_panel = src[y0:y1, x0:x1]
R, G, B = (rgb_panel[..., i].astype(int) for i in range(3))
lum = (R + G + B) / 3
sub = ((R - B > 22) & (lum < 252)) | (lum < 120)

lab, n = ndimage.label(sub, structure=np.ones((3, 3)))
sizes = ndimage.sum(sub, lab, range(1, n + 1))
objs = ndimage.find_objects(lab)
blobs = sorted((objs[i][1].start, i + 1) for i in range(n) if sizes[i] > 1500)
idx = blobs[POSE][1]
sl = objs[idx - 1]
m = lab[sl] == idx
rgb = rgb_panel[sl]
holes, nh = ndimage.label(ndimage.binary_fill_holes(m) & ~m)
if nh:
    warm = rgb[..., 0].astype(int) - rgb[..., 2]
    ids = range(1, nh + 1)
    hs = ndimage.sum(np.ones_like(m), holes, ids)
    hw = ndimage.mean(warm, holes, ids)
    m |= np.isin(holes, [i + 1 for i in range(nh) if hs[i] < 60 or hw[i] > 9])
dog = Image.fromarray(np.dstack([rgb, (m * 255).astype(np.uint8)]), 'RGBA')
scale = DOG_H / dog.height
dog = dog.resize((round(dog.width * scale), DOG_H), Image.LANCZOS)

# Background: vertical peach gradient inside a rounded square.
grad = np.linspace(0, 1, SIZE)[:, None, None]
bg = (np.array(TOP) * (1 - grad) + np.array(BOTTOM) * grad).repeat(SIZE, axis=1)
icon = Image.fromarray(np.dstack([bg.astype(np.uint8), np.full((SIZE, SIZE), 255, np.uint8)]), 'RGBA')
off = (SIZE - BOX) // 2
mask = Image.new('L', (SIZE * 4, SIZE * 4), 0)
ImageDraw.Draw(mask).rounded_rectangle([off * 4, off * 4, (off + BOX) * 4 - 1, (off + BOX) * 4 - 1], RADIUS * 4, fill=255)
icon.putalpha(mask.resize((SIZE, SIZE), Image.LANCZOS))

# Dog centred on its body, paws a bit below the middle of the lower half, with a soft ground shadow.
cols = np.where(np.array(dog)[..., 3] > 128)[1]
dx = SIZE // 2 - round(cols.mean())
feet = off + BOX - 125
dy = feet - DOG_H
shadow = Image.new('L', (SIZE, SIZE), 0)
sw = dog.width * 0.42
ImageDraw.Draw(shadow).ellipse([SIZE / 2 - sw, feet - 22, SIZE / 2 + sw, feet + 22], fill=70)
shadow = shadow.filter(ImageFilter.GaussianBlur(14))
dark = Image.new('RGBA', (SIZE, SIZE), (120, 70, 40, 255))
dark.putalpha(Image.fromarray(np.minimum(np.array(shadow), np.array(icon.getchannel('A')))))
icon.alpha_composite(dark)
icon.alpha_composite(dog, (dx, dy))
icon.save(OUT)
print(f'{OUT}: dog {dog.width}x{dog.height} at ({dx}, {dy})')
