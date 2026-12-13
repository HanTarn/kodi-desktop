"""Build a proper walk cycle from a single frame of the original art ("cut-out" animation).

The sprite sheet's walk frames weren't drawn as a real gait, so instead the four legs are cut
out of one clean frame (walk_rig_source.png, the original walk frame 1) and swung from the
shoulders/hips in the order a dog actually walks: near hind -> near front -> far hind -> far front.
The body stays put (with a tiny bob), so there is no jitter between frames.

  python3 rig_walk.py <Tools/walk_rig_source.png> <Resources/frames>     -> walk_0 … walk_11.png
"""
import sys, math
import numpy as np
from PIL import Image

SRC, OUT = sys.argv[1], sys.argv[2]
N = 12                       # frames per stride (played at 24 fps -> 0.5 s per stride)
STANCE = 0.62                # share of the stride a paw is on the ground

base = np.array(Image.open(SRC).convert('RGBA'))
H, W = base.shape[:2]
A = base.astype(int)
mx, mn = A[..., :3].max(-1), A[..., :3].min(-1)
yy0 = np.arange(H)[:, None]
# grey ground shadow under the paws (desaturated pixels near the ground, or soft low-alpha ones)
shadow = ((A[..., 3] < 235) & ((mx - mn) < 34)) | ((yy0 >= 112) & ((mx - mn) < 42) & (mx < 215))
base[shadow] = 0

# name: (outline polygon of the leg, pivot (shoulder/hip), current angle in deg (+ = paw forward),
#        swing amplitude)  -- canvas px of the source frame; the dog faces left
LEGS = {
    'far_front':  ([(66, 95), (85, 95), (85, 123), (64, 123)],                       (75.0, 95.0),    0.0, 24),
    'far_hind':   ([(88, 95), (114, 95), (114, 123), (88, 123)],                     (100.0, 95.0),   0.0, 22),
    'near_front': ([(44, 91), (67, 91), (66, 104), (59, 123), (33, 123), (35, 109)], (55.0, 91.0),   19.0, 26),
    'near_hind':  ([(111, 92), (131, 92), (141, 108), (141, 123), (115, 123), (111, 106)], (122.0, 93.0), -15.0, 24),
}
# when each paw touches down, as a fraction of the stride (lateral-sequence walk)
PHASE = {'near_hind': 0.0, 'near_front': 0.25, 'far_hind': 0.5, 'far_front': 0.75}

from PIL import ImageDraw
yy, xx = np.mgrid[0:H, 0:W]
pieces = {}
body = base.copy()
for name, (poly, pivot, _, _) in LEGS.items():
    mask_im = Image.new('L', (W, H), 0)
    ImageDraw.Draw(mask_im).polygon(poly, fill=255)
    m = (np.array(mask_im) > 0) & (base[..., 3] > 0)
    piece = np.zeros_like(base); piece[m] = base[m]
    pieces[name] = Image.fromarray(piece)
body[(yy >= 99) & (xx >= 30) & (xx < 146)] = 0             # nothing below the belly stays on the body
# ...except a short static stub at the top of each leg (the hip/shoulder), so no gap opens up
# under the belly when the rest of the leg swings
for name, (poly, pivot, _, _) in LEGS.items():
    mask_im = Image.new('L', (W, H), 0)
    ImageDraw.Draw(mask_im).polygon(poly, fill=255)
    stub = (np.array(mask_im) > 0) & (yy < pivot[1] + 9) & (base[..., 3] > 0)
    body[stub] = base[stub]
body_im = Image.fromarray(body)

def leg_pose(u, amp):
    """angle (deg, + = forward) and paw lift (px) at stride position u (0 = touch-down)."""
    u %= 1.0
    if u < STANCE:                                   # planted: sweeps from front to back
        return amp - 2 * amp * (u / STANCE), 0.0
    s = (u - STANCE) / (1 - STANCE)                  # swinging forward, lifted
    e = s * s * (3 - 2 * s)
    return -amp + 2 * amp * e, 4.0 * math.sin(math.pi * s)

for f in range(N):
    t = f / N
    frame = Image.new('RGBA', (W, H), (0, 0, 0, 0))
    bob = -1 if (f % (N // 2)) in (N // 8, N // 8 + 1) else 0       # body rises a touch mid-step
    posed = {}
    for name, (poly, pivot, cur, amp) in LEGS.items():
        ang, lift = leg_pose(t - PHASE[name], amp)
        rot = -(ang - cur)                           # PIL: + = counter-clockwise; forward = paw to the left
        L = 26.0
        drop = L * (math.cos(math.radians(cur)) - math.cos(math.radians(ang)))  # keep paws on the ground
        im = pieces[name].rotate(rot, resample=Image.BICUBIC, center=pivot,
                                 translate=(0, round(drop - lift + bob)))
        posed[name] = im
    for name in ('far_front', 'far_hind'):           # far legs behind the body
        frame.alpha_composite(posed[name])
    frame.alpha_composite(body_im, (0, bob))
    for name in ('near_front', 'near_hind'):         # near legs in front
        frame.alpha_composite(posed[name])
    frame.save(f'{OUT}/walk_{f}.png')
print('wrote', N, 'walk frames')
