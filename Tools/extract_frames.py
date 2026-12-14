"""Cuts the v2 sprite sheet (Tools/sheet.png) into 200x160 frames in Resources/frames.

The sheet has an opaque off-white background, so the dog is separated by colour:
fur is warm (R well above B), the outline is dark; the background and ground
shadows are neutral grey/white. Small blobs (Zzz, motion lines) are dropped.

The sheet draws each row at a slightly different size (the Jump row's dog is about
a quarter smaller than the Idle row's), so every row gets its own scale factor and the
dog stays the same size whatever he's doing. The frames are the app's master art:
the app resamples them once to the exact on-screen pixel size and draws them 1:1.

It also adds two closed-eye sitting frames (sit_5 from sit_3, sit_6 from sit_4) so he
can blink while sitting; the sheet has none.

Needs Pillow, numpy and scipy. Run from the repo root:  python3 Tools/extract_frames.py
"""
import os, shutil, sys
import numpy as np
from PIL import Image, ImageDraw
from scipy import ndimage

SHEET = sys.argv[1] if len(sys.argv) > 1 else 'Tools/sheet.png'
OUT = sys.argv[2] if len(sys.argv) > 2 else 'Resources/frames'
W, H, FOOT = 200, 160, 4          # canvas and paw padding, in px (Sprites.swift: kArtDensity = 1.25)
BASE = 0.85 * 1.25                # sheet px -> frame px for the Idle row

# How big each row draws the dog, relative to the Idle row. Measured from the height of
# the standing poses (idle 117 px, walk ~105, sit_0 106, spin 100-103, play_0 105,
# stretch_0 109, landing 85-86); run has no standing pose and matches walk's eyes and
# head; sleep comes from the size of the eyes in the head-up frames.
ROW_SIZE = {
    'idle': 1.00, 'walk': 0.90, 'run': 0.90, 'sit': 0.906, 'spin': 0.87,
    'sleep': 0.91, 'jump': 0.735, 'play': 0.90, 'stretch': 0.93,
}
# Single frames drawn off-size within their own row.
FRAME_SIZE = {('sit', 3): 101 / 105}     # sit_3 alternates with sit_4 and was 4% smaller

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


def close_eyes(im):
    """A copy of a front-facing frame with the eyes painted shut."""
    a = np.array(im).astype(int)
    alpha = a[..., 3]
    l = a[..., :3].mean(axis=2)
    ys, _ = np.where(alpha > 0)
    top, bottom = ys.min(), ys.max()
    dark = (l < 50) & (alpha > 200)
    dark[int(top + (bottom - top) * 0.45):] = False         # eyes sit in the upper part
    lab, n = ndimage.label(dark)
    blobs = []
    for i in range(1, n + 1):
        m = lab == i
        size = m.sum()
        if 12 <= size <= 250:
            cy, cx = ndimage.center_of_mass(m)
            blobs.append((cy, cx, i))
    blobs.sort()
    eyes = None
    for j in range(len(blobs) - 1):                          # the highest level pair
        if abs(blobs[j][0] - blobs[j + 1][0]) < 5 and abs(blobs[j][1] - blobs[j + 1][1]) > 10:
            eyes = (blobs[j], blobs[j + 1])
            break
    assert eyes, 'could not find the eyes'
    out = a.astype(float)
    rng = np.random.default_rng(7)
    lines = []
    for cy, cx, i in eyes:
        m = ndimage.binary_fill_holes(lab == i)
        eye = ndimage.binary_dilation(m, iterations=2)
        # Let the surrounding fur flow in (repeated neighbour averaging), then add back
        # a little of the fur's speckle so the patch doesn't look flat.
        rgb = out[..., :3]
        rgb[eye] = np.median(rgb[ndimage.binary_dilation(eye, iterations=2) & ~eye], axis=0)
        for _ in range(60):
            blur = np.stack([ndimage.uniform_filter(rgb[..., c], 3) for c in range(3)], axis=-1)
            rgb[eye] = blur[eye]
        ring = ndimage.binary_dilation(eye, iterations=4) & ~eye & (alpha > 200)
        spread = a[ring][:, :3].std(axis=0) * 0.6
        rgb[eye] += rng.normal(0, 1, (eye.sum(), 1)) * spread
        ey, ex = np.where(m)
        lines.append((ex.min(), ex.max(), cy))
    out = np.clip(out.round(), 0, 255)
    res = Image.fromarray(out.astype(np.uint8), 'RGBA')
    d = ImageDraw.Draw(res)
    for x0, x1, cy in lines:                                 # a soft, sleepy downward curve
        y = cy + 1
        d.line([(x0 - 1, y - 1), (x0 + 1, y), (x1 - 1, y), (x1 + 1, y - 1)],
               fill=(62, 36, 30, 255), width=2, joint='curve')
    return res


shutil.rmtree(OUT, ignore_errors=True)
os.makedirs(OUT)
counts = {}
made = {}
for name, y0, y1, x0, x1 in PANELS:
    y0, y1 = y0 + 4, y1 - 3                     # stay inside the panel border
    sub = dog[y0:y1, x0:x1]
    lab, n = ndimage.label(sub, structure=np.ones((3, 3)))
    sizes = ndimage.sum(sub, lab, range(1, n + 1))
    objs = ndimage.find_objects(lab)
    blobs = sorted((objs[i][1].start, i + 1) for i in range(n) if sizes[i] > 1500)
    counts[name] = len(blobs)
    for k, (_, idx) in enumerate(blobs):
        scale = BASE / ROW_SIZE[name] / FRAME_SIZE.get((name, k), 1.0)
        sl = objs[idx - 1]
        m = lab[sl] == idx
        rgb = src[y0:y1, x0:x1][sl]
        # fill enclosed holes (eye glints, pale fur highlights), but not pockets of plain background
        holes, nh = ndimage.label(ndimage.binary_fill_holes(m) & ~m)
        if nh:
            warm = rgb[..., 0].astype(int) - rgb[..., 2]
            hidx = range(1, nh + 1)
            hs = ndimage.sum(np.ones_like(m), holes, hidx)
            hw = ndimage.mean(warm, holes, hidx)
            m |= np.isin(holes, [i + 1 for i in range(nh) if hs[i] < 60 or hw[i] > 9])
        rgba = np.dstack([rgb, (m * 255).astype(np.uint8)])
        cx = np.where(m)[1].mean() * scale
        im = Image.fromarray(rgba, 'RGBA')
        im = im.resize((round(im.width * scale), round(im.height * scale)), Image.LANCZOS)
        a = np.array(im); a[a[..., 3] < 8] = 0; im = Image.fromarray(a)
        canvas = Image.new('RGBA', (W, H), (0, 0, 0, 0))
        ox = int(round(W / 2 - cx)); oy = H - FOOT - im.height
        assert ox >= 0 and ox + im.width <= W and oy >= 0, (name, k, ox, oy, im.size)
        canvas.paste(im, (ox, oy))
        canvas.save(f'{OUT}/{name}_{k}.png')
        made[(name, k)] = canvas

# Blinking while sitting: sit_5 is sit_3 with the eyes shut, sit_6 is sit_4.
for k, base in ((5, 3), (6, 4)):
    close_eyes(made[('sit', base)]).save(f'{OUT}/sit_{k}.png')
    counts['sit'] += 1
print(counts)
