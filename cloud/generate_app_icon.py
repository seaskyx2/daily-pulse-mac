#!/usr/bin/env python3
"""
DailyPulse AppIcon Generator — 7x7 Anodized Pixel-Tile Pulse Prism
==================================================================
Generates Apple HIG compliant macOS AppIcon.icns and 1024x1024 master PNG:
- 2048x2048 2x supersampled canvas -> downsampled to 1024x1024 via LANCZOS.
- 1648x1648 obsidian anodized aluminum squircle chassis (~80.5% HIG safe area)
  with subtle bottom ambient drop shadow and top chamfer metallic highlight.
- 7x7 rounded pixel-tile matrix (pitch=180, gap=32, tile=148, radius=36)
  with Pulse Prism star geometry and centered vermilion punctum tile.
"""

from __future__ import annotations

import shutil
import subprocess
import sys
import tempfile
from pathlib import Path
from typing import Dict, Tuple

from PIL import Image, ImageDraw, ImageFilter

SCRIPT_DIR = Path(__file__).resolve().parent
if str(SCRIPT_DIR) not in sys.path:
    sys.path.insert(0, str(SCRIPT_DIR))

from mosaic_board_scenes import build_scene, render_mosaic_board

RGB = Tuple[int, int, int]


def hex_rgb(h: str) -> RGB:
    h = h.strip().lstrip("#")
    return (int(h[0:2], 16), int(h[2:4], 16), int(h[4:6], 16))


def mix(c1: RGB, c2: RGB, t: float) -> RGB:
    t = max(0.0, min(1.0, t))
    return (
        int(round(c1[0] * (1.0 - t) + c2[0] * t)),
        int(round(c1[1] * (1.0 - t) + c2[1] * t)),
        int(round(c1[2] * (1.0 - t) + c2[2] * t)),
    )


def make_vertical_gradient(w: int, h: int, top_c: RGB, bot_c: RGB) -> Image.Image:
    strip = Image.new("RGBA", (1, h), (0, 0, 0, 0))
    px = strip.load()
    denom = max(1, h - 1)
    for y in range(h):
        c = mix(top_c, bot_c, y / denom)
        px[0, y] = (*c, 255)
    return strip.resize((w, h), Image.Resampling.NEAREST)


def build_tile_sprite(tile: int, radius: int, rgb: RGB, is_lit: bool) -> Image.Image:
    top_c = mix(rgb, (255, 255, 255), 0.14 if is_lit else 0.05)
    bot_c = mix(rgb, (0, 0, 0), 0.15 if is_lit else 0.08)
    grad = make_vertical_gradient(tile, tile, top_c, bot_c)

    mask = Image.new("L", (tile, tile), 0)
    ImageDraw.Draw(mask).rounded_rectangle([0, 0, tile - 1, tile - 1], radius=radius, fill=255)

    spr = Image.new("RGBA", (tile, tile), (0, 0, 0, 0))
    spr.paste(grad, (0, 0), mask)

    rim = Image.new("RGBA", (tile, tile), (0, 0, 0, 0))
    ImageDraw.Draw(rim).rounded_rectangle(
        [2, 2, tile - 3, tile - 3],
        radius=max(2, radius - 2),
        outline=(255, 255, 255, 58 if is_lit else 18),
        width=3,
    )
    return Image.alpha_composite(spr, rim)


def render_master_icon(out_1024: Path) -> Image.Image:
    w, h = 2048, 2048
    canvas = Image.new("RGBA", (w, h), (0, 0, 0, 0))

    # 1. Apple HIG macOS squircle chassis (~80.5% of canvas) + soft ambient drop shadow
    box_size = 1648
    bx0 = (w - box_size) // 2
    by0 = (h - box_size) // 2 - 10
    squircle_r = 370

    shadow = Image.new("RGBA", (w, h), (0, 0, 0, 0))
    ImageDraw.Draw(shadow).rounded_rectangle(
        [bx0, by0 + 34, bx0 + box_size, by0 + box_size + 34],
        radius=squircle_r,
        fill=(0, 0, 0, 128),
    )
    shadow = shadow.filter(ImageFilter.GaussianBlur(radius=42))
    canvas = Image.alpha_composite(canvas, shadow)

    chassis_grad = make_vertical_gradient(box_size, box_size, hex_rgb("#161E30"), hex_rgb("#090D16"))
    chassis_mask = Image.new("L", (box_size, box_size), 0)
    ImageDraw.Draw(chassis_mask).rounded_rectangle([0, 0, box_size - 1, box_size - 1], radius=squircle_r, fill=255)

    chassis = Image.new("RGBA", (w, h), (0, 0, 0, 0))
    chassis.paste(chassis_grad, (bx0, by0), chassis_mask)

    # Subtle metallic chamfer rim on chassis
    chamfer = Image.new("RGBA", (w, h), (0, 0, 0, 0))
    ImageDraw.Draw(chamfer).rounded_rectangle(
        [bx0 + 3, by0 + 3, bx0 + box_size - 4, by0 + box_size - 4],
        radius=squircle_r - 3,
        outline=(255, 255, 255, 34),
        width=5,
    )
    chassis = Image.alpha_composite(chassis, chamfer)
    canvas = Image.alpha_composite(canvas, chassis)

    # 2. 7x7 Pulse Prism mechanical rounded pixel-tile matrix
    pattern = [
        "...B...",
        "..SWS..",
        ".SWPWS.",
        "BWP@PWB",
        ".SWPWS.",
        "..SWS..",
        "...B...",
    ]
    color_map: Dict[str, Tuple[str, bool]] = {
        "B": ("#5B9DF6", True),
        "S": ("#8FA9CE", True),
        "W": ("#DCE6F7", True),
        "P": ("#F8FBFF", True),
        "@": ("#EE6352", True),
    }

    cols, rows = 7, 7
    pitch = 180
    gap = 32
    tile = pitch - gap
    tile_r = 36
    grid_w = cols * pitch - gap
    grid_h = rows * pitch - gap
    sx = bx0 + (box_size - grid_w) // 2
    sy = by0 + (box_size - grid_h) // 2

    glow_pb = Image.new("RGBA", (w, h), (0, 0, 0, 0))
    pb_draw = ImageDraw.Draw(glow_pb)
    glow_acc = Image.new("RGBA", (w, h), (0, 0, 0, 0))
    acc_draw = ImageDraw.Draw(glow_acc)
    sprites: Dict[Tuple[str, bool], Image.Image] = {}

    for r in range(rows):
        for c in range(cols):
            ch = pattern[r][c]
            if ch == ".":
                dist = abs(r - 3) + abs(c - 3)
                hx = "#182134" if dist <= 4 else "#121928"
                is_lit = False
            else:
                hx, is_lit = color_map[ch]

            key = (hx, is_lit)
            spr = sprites.get(key)
            if spr is None:
                spr = build_tile_sprite(tile, tile_r, hex_rgb(hx), is_lit)
                sprites[key] = spr

            x0 = sx + c * pitch
            y0 = sy + r * pitch
            canvas.alpha_composite(spr, (x0, y0))

            if ch == "@":
                cx, cy = x0 + tile // 2, y0 + tile // 2
                rr = int(tile * 1.18)
                acc_draw.ellipse([cx - rr, cy - rr, cx + rr, cy + rr], fill=(*hex_rgb("#EE6352"), 52))
            elif ch in ("P", "B"):
                cx, cy = x0 + tile // 2, y0 + tile // 2
                rr = int(tile * 0.92)
                pb_draw.ellipse([cx - rr, cy - rr, cx + rr, cy + rr], fill=(*hex_rgb(hx), 22))

    canvas = Image.alpha_composite(canvas, glow_pb.filter(ImageFilter.GaussianBlur(radius=42)))
    canvas = Image.alpha_composite(canvas, glow_acc.filter(ImageFilter.GaussianBlur(radius=48)))

    final_1024 = canvas.resize((1024, 1024), Image.Resampling.LANCZOS)
    out_1024.parent.mkdir(parents=True, exist_ok=True)
    final_1024.save(out_1024, format="PNG", optimize=True)
    return final_1024


def build_icns(master_1024: Image.Image, out_icns: Path) -> None:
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
    out_icns.parent.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory() as tmp:
        iconset = Path(tmp) / "AppIcon.iconset"
        iconset.mkdir(parents=True, exist_ok=True)
        for fname, sz in specs:
            resized = master_1024 if sz == 1024 else master_1024.resize((sz, sz), Image.Resampling.LANCZOS)
            resized.save(iconset / fname, format="PNG")
        subprocess.run(["/usr/bin/iconutil", "-c", "icns", str(iconset), "-o", str(out_icns)], check=True)


def render_preview_sheet(master_1024: Image.Image, sheet_out: Path) -> None:
    sheet = Image.new("RGBA", (1400, 720), (14, 18, 28, 255))
    draw = ImageDraw.Draw(sheet)
    # Light half on the right to verify squircle + shadow contrast on both themes
    draw.rectangle([700, 0, 1400, 720], fill=(236, 240, 246, 255))

    for idx, x_off in enumerate((0, 700)):
        big = master_1024.resize((420, 420), Image.Resampling.LANCZOS)
        med = master_1024.resize((128, 128), Image.Resampling.LANCZOS)
        sml = master_1024.resize((64, 64), Image.Resampling.LANCZOS)
        tiny = master_1024.resize((32, 32), Image.Resampling.LANCZOS)
        sheet.alpha_composite(big, (x_off + 70, 150))
        sheet.alpha_composite(med, (x_off + 530, 155))
        sheet.alpha_composite(sml, (x_off + 562, 330))
        sheet.alpha_composite(tiny, (x_off + 578, 440))

    sheet_out.parent.mkdir(parents=True, exist_ok=True)
    sheet.convert("RGB").save(sheet_out, format="PNG", optimize=True)


def render_saver_thumbnails(out_1x: Path, out_2x: Path) -> None:
    """Render macOS ScreenSaver thumbnails (90x58 @1x, 180x116 @2x) using the signature 80x45 mosaic."""
    sc = build_scene("prism_cipher", time_str="09:41", with_clock=True)
    with tempfile.TemporaryDirectory() as tmp:
        raw_png = Path(tmp) / "saver_raw.png"
        # Render 16:9 board at 720x405 (2x supersampled) then center-crop cleanly to 90:58 aspect
        render_mosaic_board(sc, raw_png, width=720, height=405, with_pill=False)
        with Image.open(raw_png) as im:
            w, h = im.size
            target_w = int(round(h * (90.0 / 58.0)))
            left = max(0, (w - target_w) // 2)
            cropped = im.crop((left, 0, left + target_w, h))
            img_2x = cropped.resize((180, 116), Image.Resampling.LANCZOS)
            img_1x = cropped.resize((90, 58), Image.Resampling.LANCZOS)
            out_2x.parent.mkdir(parents=True, exist_ok=True)
            img_2x.save(out_2x, format="PNG", optimize=True)
            img_1x.save(out_1x, format="PNG", optimize=True)


if __name__ == "__main__":
    root = Path(__file__).resolve().parent.parent
    out_png = root / "client/MenuBarApp/AppIcon-1024.png"
    out_icns = root / "client/MenuBarApp/AppIcon.icns"
    out_sheet = root / "dist/icon-preview-sheet.png"
    saver_1x = root / "client/ScreenSaver/thumbnail.png"
    saver_2x = root / "client/ScreenSaver/thumbnail@2x.png"

    master = render_master_icon(out_png)
    build_icns(master, out_icns)
    render_preview_sheet(master, out_sheet)
    render_saver_thumbnails(saver_1x, saver_2x)
    print(f"[ok] Master PNG: {out_png} ({out_png.stat().st_size} bytes)")
    print(f"[ok] macOS ICNS: {out_icns} ({out_icns.stat().st_size} bytes)")
    print(f"[ok] Saver thumbs: {saver_1x.name} ({saver_1x.stat().st_size}B), {saver_2x.name} ({saver_2x.stat().st_size}B)")
    print(f"[ok] Preview sheet: {out_sheet} ({out_sheet.stat().st_size} bytes)")
