#!/usr/bin/env python3
"""Generates Assets/AppIcon.icns for UltraFinder.

Draws a macOS-style rounded-square icon featuring the app's glossy blue
folder on a dark smoked-glass plate. Everything is rendered procedurally
at 2x and downsampled, so no external artwork is required.

Usage: python3 Tools/generate_icon.py
"""
from __future__ import annotations

import shutil
import subprocess
import sys
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw, ImageFilter

ROOT = Path(__file__).resolve().parent.parent
BUILD = ROOT / "Tools" / ".icon-build"
OUT_ICNS = ROOT / "Assets" / "AppIcon.icns"
OUT_PREVIEW = ROOT / "Assets" / "AppIcon-1024.png"

S = 2  # supersampling factor (design space is 1024, rendered at 2048)
N = 1024 * S


def px(v: float) -> float:
    return v * S


def bezier(p0, p1, p2, p3, n=28):
    pts = []
    for i in range(1, n + 1):
        t = i / n
        mt = 1 - t
        x = mt**3 * p0[0] + 3 * mt**2 * t * p1[0] + 3 * mt * t**2 * p2[0] + t**3 * p3[0]
        y = mt**3 * p0[1] + 3 * mt**2 * t * p1[1] + 3 * mt * t**2 * p2[1] + t**3 * p3[1]
        pts.append((x, y))
    return pts


def vertical_gradient(stops, y_top, y_bottom, width=N, height=N):
    """stops: [(location, (r,g,b)), ...] with locations in 0..1."""
    ys = np.arange(height, dtype=np.float32)
    t = np.clip((ys - y_top) / max(1e-6, (y_bottom - y_top)), 0.0, 1.0)
    locs = np.array([s[0] for s in stops], dtype=np.float32)
    cols = np.array([s[1] for s in stops], dtype=np.float32)
    out = np.zeros((height, 3), dtype=np.float32)
    for c in range(3):
        out[:, c] = np.interp(t, locs, cols[:, c])
    return np.repeat(out[:, None, :], width, axis=1)


def over(dst: np.ndarray, color_rgb: np.ndarray | tuple, alpha: np.ndarray) -> np.ndarray:
    """Composite an RGB colour (HxWx3 or tuple) over dst (HxWx3) using alpha (HxW)."""
    a = alpha[..., None]
    col = np.asarray(color_rgb, dtype=np.float32)
    return dst * (1 - a) + col * a


def mask_from_layer() -> tuple[Image.Image, ImageDraw.ImageDraw]:
    m = Image.new("L", (N, N), 0)
    return m, ImageDraw.Draw(m)


def pil_mask_to_np(mask: Image.Image) -> np.ndarray:
    return np.asarray(mask, dtype=np.float32) / 255.0


def blur_mask(mask: Image.Image, radius: float) -> np.ndarray:
    return pil_mask_to_np(mask.filter(ImageFilter.GaussianBlur(radius=px(radius))))


def build_master() -> Image.Image:
    # ---------------------------------------------------------------- plate
    plate_img = Image.new("L", (N, N), 0)
    pd = ImageDraw.Draw(plate_img)
    pd.rounded_rectangle((px(100), px(100), px(924), px(924)), radius=px(186), fill=255)
    plate = pil_mask_to_np(plate_img)

    # vertical slate gradient
    plate_rgb = vertical_gradient(
        [
            (0.0, (64, 67, 77)),
            (0.35, (44, 46, 54)),
            (0.72, (29, 31, 37)),
            (1.0, (19, 20, 24)),
        ],
        px(100), px(924),
    ).copy()

    # soft diagonal sheen from the top-left corner
    yy, xx = np.mgrid[0:N, 0:N].astype(np.float32)
    cx, cy = px(330), px(230)
    dist = np.sqrt((xx - cx) ** 2 + (yy - cy) ** 2) / px(560)
    glow = np.clip(1 - dist, 0, 1) ** 2 * 0.16
    plate_rgb = over(plate_rgb, (176, 186, 208), glow)

    # cool rim light along the top edge, warm-dark grounding at the bottom
    rim = np.clip((yy - px(100)) / px(60), 0, 1)
    rim = (1 - rim) * 0.10
    plate_rgb = over(plate_rgb, (230, 234, 244), rim)
    bottom_shade = np.clip((yy - px(700)) / px(224), 0, 1) ** 1.5 * 0.22
    plate_rgb = over(plate_rgb, (0, 0, 0), bottom_shade)

    # faint inner border
    border_img = Image.new("L", (N, N), 0)
    bd = ImageDraw.Draw(border_img)
    bd.rounded_rectangle((px(104.5), px(104.5), px(919.5), px(919.5)), radius=px(182), outline=255, width=int(px(2.5)))
    plate_rgb = over(plate_rgb, (255, 255, 255), pil_mask_to_np(border_img) * 0.17)

    canvas = np.zeros((N, N, 3), dtype=np.float32)
    canvas[:] = (14, 15, 18)
    canvas = over(canvas, plate_rgb, plate)

    # --------------------------------------------------------------- folder
    s = 5.0
    fw, fh = 124 * s, 102 * s
    x0 = (1024 - fw) / 2
    y0 = 292.0

    def X(u):
        return px(x0 + u * s)

    def Y(v):
        return px(y0 + v * s)

    # drop shadow below the folder
    sh_img = Image.new("L", (N, N), 0)
    sd = ImageDraw.Draw(sh_img)
    sd.ellipse((px(226), px(y0 + fh - 38), px(798), px(y0 + fh + 46)), fill=255)
    shadow = blur_mask(sh_img, 26)
    canvas = over(canvas, (0, 0, 0), shadow * 0.58)

    # --- back plate (with tab) ---
    pts = [(0, 22)]
    pts += bezier((0, 22), (0, 9), (9, 0), (27, 0))
    pts += [(38.5, 0)]
    pts += bezier((38.5, 0), (49, 0), (57, 4), (61, 8.5))
    pts += bezier((61, 8.5), (66.5, 10.5), (74, 9.8), (84, 9.8))
    pts += [(104.5, 9.8)]
    pts += bezier((104.5, 9.8), (115.8, 9.8), (124, 17.5), (124, 29.3))
    pts += [(124, 80), (0, 80)]
    back_img = Image.new("L", (N, N), 0)
    ImageDraw.Draw(back_img).polygon([(X(u), Y(v)) for u, v in pts], fill=255)
    back = pil_mask_to_np(back_img)

    back_rgb = vertical_gradient(
        [
            (0.0, (96, 130, 229)),
            (0.10, (86, 119, 221)),
            (0.20, (76, 110, 217)),
            (0.42, (67, 102, 214)),
            (1.0, (55, 92, 208)),
        ],
        Y(0), Y(99),
    ).copy()
    # right half catches a little more sky light
    right_light = np.clip((xx - X(58)) / (X(124) - X(58)), 0, 1) * 0.55
    back_rgb = over(back_rgb, (95, 127, 227), right_light)
    canvas = over(canvas, back_rgb, back)

    # soft sheen on the tab
    tab_sheen = np.clip(1 - np.sqrt((xx - X(54)) ** 2 + (yy - Y(-4)) ** 2) / px(96), 0, 1) ** 2
    canvas = over(canvas, (255, 255, 255), tab_sheen * back * 0.16)

    # --- front flap ---
    fx0, fy0, fx1, fy1 = X(0.4), Y(18.5), X(123.6), Y(102.4)
    base_img = Image.new("L", (N, N), 0)
    ImageDraw.Draw(base_img).rounded_rectangle((fx0, fy0, fx1, fy1), radius=px(16 * s), fill=255)
    # larger radius for the two top corners
    r = px(29 * s)
    tl_img = Image.new("L", (N, N), 0)
    ImageDraw.Draw(tl_img).rounded_rectangle((fx0, fy0, fx0 + 2 * r, fy0 + 2 * r), radius=r, corners=(True, False, False, False), fill=255)
    tr_img = Image.new("L", (N, N), 0)
    ImageDraw.Draw(tr_img).rounded_rectangle((fx1 - 2 * r, fy0, fx1, fy0 + 2 * r), radius=r, corners=(False, True, False, False), fill=255)
    flap = np.maximum.reduce([pil_mask_to_np(base_img), pil_mask_to_np(tl_img), pil_mask_to_np(tr_img)])

    # flap shadow cast onto the back plate (shifted slightly up)
    shift = Image.new("L", (N, N), 0)
    shift.paste(base_img, (0, int(-px(2.2))))
    if True:
        a = pil_mask_to_np(tl_img)
        b = pil_mask_to_np(tr_img)
        sh_src = np.maximum(pil_mask_to_np(shift), np.maximum(a, b))
    flap_shadow = np.asarray(
        Image.fromarray((sh_src * 255).astype(np.uint8)).filter(ImageFilter.GaussianBlur(px(2.6))),
        dtype=np.float32,
    ) / 255.0
    canvas = over(canvas, (26, 44, 120), flap_shadow * (1 - flap) * 0.55)

    # flap body gradient
    flap_rgb = vertical_gradient(
        [
            (0.0, (123, 157, 251)),
            (0.14, (121, 155, 251)),
            (0.30, (120, 154, 251)),
            (0.52, (119, 153, 250)),
            (0.70, (118, 152, 250)),
            (0.80, (113, 149, 250)),
            (0.88, (108, 146, 250)),
            (0.96, (105, 142, 250)),
            (1.0, (102, 139, 249)),
        ],
        fy0, fy1,
    ).copy()
    # rounded inner shading on both sides
    left_f = np.clip(1 - (xx - fx0) / px(18 * s), 0, 1) ** 1.6 * 0.13
    right_f = np.clip((xx - X(102)) / px(20.5 * s), 0, 1) ** 1.6 * 0.17
    flap_rgb = over(flap_rgb, (58, 112, 248), left_f * flap)
    flap_rgb = over(flap_rgb, (58, 112, 248), right_f * flap)

    # glossy top band: flap minus flap shifted down 13.4 folder units
    band_img = Image.new("L", (N, N), 0)
    ImageDraw.Draw(band_img).rounded_rectangle((fx0, fy0, fx1, fy1), radius=px(16 * s), fill=255)
    a_img = Image.new("L", (N, N), 0)
    ImageDraw.Draw(a_img).rounded_rectangle((fx0, fy0, fx0 + 2 * r, fy0 + 2 * r), radius=r, corners=(True, False, False, False), fill=255)
    b_img = Image.new("L", (N, N), 0)
    ImageDraw.Draw(b_img).rounded_rectangle((fx1 - 2 * r, fy0, fx1, fy0 + 2 * r), radius=r, corners=(False, True, False, False), fill=255)
    flap_full = np.maximum.reduce([pil_mask_to_np(band_img), pil_mask_to_np(a_img), pil_mask_to_np(b_img)])
    outer = Image.fromarray((flap_full * 255).astype(np.uint8))
    inner = Image.new("L", (N, N), 0)
    inner.paste(outer, (0, int(px(13.4 * s))))
    band = np.clip(flap_full - pil_mask_to_np(inner), 0, 1)
    band = np.asarray(
        Image.fromarray((band * 255).astype(np.uint8)).filter(ImageFilter.GaussianBlur(px(0.45))),
        dtype=np.float32,
    ) / 255.0

    band_rgb = vertical_gradient(
        [
            (0.000, (146, 163, 212)),
            (0.066, (178, 190, 224)),
            (0.220, (205, 206, 210)),
            (0.294, (200, 204, 216)),
            (0.375, (182, 196, 237)),
            (0.456, (160, 181, 247)),
            (0.515, (143, 170, 250)),
            (0.580, (138, 168, 252)),
            (0.680, (129, 164, 248)),
            (0.800, (124, 158, 248)),
            (0.950, (120, 154, 250)),
            (1.000, (120, 154, 250)),
        ],
        Y(18.4), Y(32.0),
    ).copy()
    flap_rgb = flap_rgb * (1 - band[..., None]) + band_rgb * band[..., None]

    # thin luminous rim along the very top of the flap
    rim_img = Image.new("L", (N, N), 0)
    ImageDraw.Draw(rim_img).rounded_rectangle((fx0 + px(1.5), fy0 + px(1.5), fx1 - px(1.5), fy1 - px(1.5)), radius=px(16 * s), outline=255, width=int(px(1.6)))
    rim_edge = pil_mask_to_np(rim_img)
    top_only = np.clip(1 - (yy - fy0) / px(26 * s), 0, 1)
    flap_rgb = over(flap_rgb, (255, 255, 255), rim_edge * top_only * 0.20 * flap)

    canvas = over(canvas, flap_rgb, flap)

    # ------------------------------------------------------------ assemble
    out = np.zeros((N, N, 4), dtype=np.float32)
    out[..., :3] = np.clip(canvas, 0, 255)
    out[..., 3] = np.clip(plate + 1.0 - 1.0, 0, 1) * 255  # alpha = plate only (shadow stays inside)
    # keep shadow inside plate: alpha is the plate mask
    img = Image.fromarray(out.astype(np.uint8), "RGBA")
    master = img.resize((1024, 1024), Image.LANCZOS)
    return master


def main() -> None:
    if BUILD.exists():
        shutil.rmtree(BUILD)
    iconset = BUILD / "AppIcon.iconset"
    iconset.mkdir(parents=True)

    master = build_master()
    OUT_PREVIEW.parent.mkdir(parents=True, exist_ok=True)
    master.save(OUT_PREVIEW)

    specs = [
        ("icon_16x16.png", 16),
        ("icon_16x16@2x.png", 32),
        ("icon_32x32.png", 32),
        ("icon_32x32@2x.png", 64),
        ("icon_128x128.png", 128),
        ("icon_128x128@2x.png", 256),
        ("icon_256x256.png", 256),
        ("icon_256x256@2x.png", 512),
        ("icon_512x512.png", 512),
        ("icon_512x512@2x.png", 1024),
    ]
    for name, size in specs:
        master.resize((size, size), Image.LANCZOS).save(iconset / name)

    subprocess.run(["iconutil", "-c", "icns", str(iconset), "-o", str(OUT_ICNS)], check=True)
    shutil.copy(OUT_PREVIEW, BUILD / "AppIcon-1024.png")
    print(f"wrote {OUT_ICNS} ({OUT_ICNS.stat().st_size} bytes)")


if __name__ == "__main__":
    main()
