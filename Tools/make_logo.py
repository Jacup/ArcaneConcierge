"""Arcane Concierge logo and icons: a modern arcane portal (a glowing circle with a swirl) on a rounded dark tile.

Writes, into Media/:
  Logo.png        512 x 512, the project page avatar (not in the release package)
  Icon.tga        64 x 64, the tile: addon list (TOC IconTexture) and the window headers
  IconRound.tga   64 x 64, the portal alone on a round dark disc: the minimap button (it has a round border)

Renders at 2048 x 2048 and downsamples. Needs `pip install pillow numpy`. Usage: python Tools/make_logo.py
"""
import os
import numpy as np
from PIL import Image

S = 2048
MEDIA = os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(__file__))), "Media")

y, x = np.mgrid[0:S, 0:S].astype(np.float32)
u = (x + 0.5) / S * 2 - 1
v = (y + 0.5) / S * 2 - 1


def smooth(e0, e1, t):
    t = np.clip((t - e0) / (e1 - e0), 0, 1)
    return t * t * (3 - 2 * t)


def star(px, py, size, strength):
    """a sparkle: a 4-point star with a bright core"""
    dx, dy = np.abs(u - px), np.abs(v - py)
    thick = size * 0.035
    rays = np.exp(-(dx / size) ** 2 * 3) * np.exp(-(dy / thick) ** 2) + \
        np.exp(-(dy / size) ** 2 * 3) * np.exp(-(dx / thick) ** 2)
    core = np.exp(-(dx ** 2 + dy ** 2) / (size * 0.07) ** 2)
    return (rays * 0.9 + core * 1.2) * strength


def render(portal_radius, sparkles, tile_shape):
    """returns an S x S x 4 float image. tile_shape: 'tile' (rounded square) or 'disc'"""
    rb = np.sqrt(u ** 2 + v ** 2)
    if tile_shape == "tile":
        rr = 0.26
        qx, qy = np.abs(u) - (0.94 - rr), np.abs(v) - (0.94 - rr)
        d = np.sqrt(np.maximum(qx, 0) ** 2 + np.maximum(qy, 0) ** 2) + np.minimum(np.maximum(qx, qy), 0) - rr
    else:
        d = rb - 0.98
    alpha = smooth(0.006, -0.006, d)

    img = np.zeros((S, S, 3), np.float32)
    # background: deep navy, violet light behind the portal
    k = np.exp(-(rb / 0.8) ** 2)[..., None]
    img += np.array([0.025, 0.03, 0.07]) * (1 - k) + np.array([0.16, 0.09, 0.32]) * k

    r = rb / portal_radius
    theta = np.arctan2(v, u)
    mixc = ((np.sin(theta) + 1) / 2)[..., None]  # top violet, bottom cyan
    ring_col = np.array([0.72, 0.45, 1.0]) * (1 - mixc) + np.array([0.35, 0.86, 1.0]) * mixc

    # soft outer glow
    glow = np.exp(-((r - 1.0) / 0.30) ** 2) * (r > 1.0) * 0.65
    img += ring_col * glow[..., None]
    # inner swirl: spiral arms that fade toward the rim, bright core
    inside = smooth(1.02, 0.94, r)
    arms = (0.5 + 0.5 * np.sin(3.0 * (theta - 5.0 * r))) ** 2.2
    ri = np.clip(1 - r, 0, 1)
    swirl = arms * ri ** 0.6 * inside
    swirl_col = np.array([0.42, 0.30, 0.95]) * (1 - ri[..., None]) + np.array([0.55, 0.85, 1.0]) * ri[..., None]
    img += swirl_col * (swirl * 0.85)[..., None]
    img += np.array([0.20, 0.12, 0.45]) * (inside * 0.55)[..., None]
    img += np.array([0.85, 0.95, 1.0]) * (np.exp(-(r / 0.34) ** 2) * 1.25)[..., None]
    # the ring: a crisp bright band with a thin white highlight
    img += ring_col * (np.exp(-((r - 1.0) / 0.075) ** 2) * 1.9)[..., None]
    hl = np.exp(-((r - 0.985) / 0.018) ** 2) * (0.6 + 0.4 * np.cos(theta + 2.2))
    img += np.array([1.0, 1.0, 1.0]) * (hl * 0.55)[..., None]

    if sparkles:
        sp = star(0.64, -0.64, 0.20, 1.3) + star(-0.66, 0.64, 0.12, 1.0) + star(0.70, 0.52, 0.08, 0.9)
        img += np.array([0.85, 0.92, 1.0]) * sp[..., None]
    # a faint violet edge
    edge = np.exp(-((d + 0.012) / 0.008) ** 2)
    img += np.array([0.45, 0.35, 0.8]) * (edge * 0.6)[..., None]

    img = 1 - np.exp(-img * 1.25)  # tone map
    return np.dstack([np.clip(img, 0, 1), alpha]).astype(np.float32)


def save(rgba, size, name):
    im = Image.fromarray((rgba * 255 + 0.5).astype(np.uint8), "RGBA").resize((size, size), Image.LANCZOS)
    path = os.path.join(MEDIA, name)
    im.save(path)  # .tga: uncompressed 32-bit with alpha, which the game reads
    print("saved", path)


os.makedirs(MEDIA, exist_ok=True)
logo = render(0.58, True, "tile")
save(logo, 512, "Logo.png")
save(render(0.62, False, "tile"), 64, "Icon.tga")      # small: no sparkles, a bigger portal
save(render(0.74, False, "disc"), 64, "IconRound.tga")
