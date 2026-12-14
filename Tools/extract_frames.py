"""Cuts the v2 sprite sheet (Tools/sheet.png) into 160x128 frames in Resources/frames.

The sheet has an opaque off-white background, so the dog is separated by colour:
fur is warm (R well above B), the outline is dark; the background and ground
shadows are neutral grey/white. Small blobs (Zzz, motion lines) are dropped.

Run from the repo root:  python3 Tools/extract_frames.py
"""
import os, shutil, sys
import numpy as np
from PIL import Image
from scipy import ndimage

SHEET = sys.argv[1] if len(sys.argv) > 1 else 'Tools/sheet.png'
OUT = sys.argv[2] if len(sys.argv) > 2 else 'Resources/frames'
W, H, FOOT = 160, 128, 3          # canvas size and paw padding (see Sprites.swift)
SCALE = 0.85                      # keeps him about the same size on screen as before

src = np.array(Image.open(SHEET).convert('RGB'))
R, G, B = (src[..., i].astype(int) for i in range(3))
lum = (R + G + B) / 3
dog = ((R - B > 22) & (lum < 252)) | (lum < 120)

# (name, panel top, panel bottom, x from, x to); idle and blink share the first row
PANELS = [
    ('idle',    3,  146, 165, 1530),
    ('walk',    148, 281, 165, 1530),
    ('run',     284, 410, 165, 1530),
    ('sit',     413, 540, 160, 715),
    ('spin',    413, 540, 833, 1530),     # one full turn: front, right, back, left, front
    ('sleep',   543, 655, 165, 1530),
    ('jump',    658, 771, 165, 1530),
    ('play',    774, 894, 165, 1530),
    ('stretch', 897, 1020, 165, 1530),
]

shutil.rmtree(OUT, ignore_errors=True)
os.makedirs(OUT)
counts = {}
for name, y0, y1, x0, x1 in PANELS:
    y0, y1 = y0 + 4, y1 - 3                     # stay inside the panel border
    sub = dog[y0:y1, x0:x1]
    lab, n = ndimage.label(sub, structure=np.ones((3, 3)))
    sizes = ndimage.sum(sub, lab, range(1, n + 1))
    objs = ndimage.find_objects(lab)
    blobs = sorted((objs[i][1].start, i + 1) for i in range(n) if sizes[i] > 1500)
    counts[name] = len(blobs)
    for k, (_, idx) in enumerate(blobs):
        sl = objs[idx - 1]
        m = lab[sl] == idx
        rgb = src[y0:y1, x0:x1][sl]
        # fill enclosed holes (eye glints, pale fur highlights), but not pockets of plain background
        holes, nh = ndimage.label(ndimage.binary_fill_holes(m) & ~m)
        if nh:
            warm = rgb[..., 0].astype(int) - rgb[..., 2]
            idx = range(1, nh + 1)
            hs = ndimage.sum(np.ones_like(m), holes, idx)
            hw = ndimage.mean(warm, holes, idx)
            m |= np.isin(holes, [i + 1 for i in range(nh) if hs[i] < 60 or hw[i] > 9])
        rgba = np.dstack([rgb, (m * 255).astype(np.uint8)])
        cx = np.where(m)[1].mean() * SCALE
        im = Image.fromarray(rgba, 'RGBA')
        im = im.resize((round(im.width * SCALE), round(im.height * SCALE)), Image.LANCZOS)
        a = np.array(im); a[a[..., 3] < 8] = 0; im = Image.fromarray(a)
        canvas = Image.new('RGBA', (W, H), (0, 0, 0, 0))
        ox = int(round(W / 2 - cx)); oy = H - FOOT - im.height
        assert ox >= 0 and ox + im.width <= W and oy >= 0, (name, k, ox, oy, im.size)
        canvas.paste(im, (ox, oy))
        canvas.save(f'{OUT}/{name}_{k}.png')
print(counts)
