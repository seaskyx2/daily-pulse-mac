#!/usr/bin/env python3
"""
DailyPulse 80x45 Haute Rounded Pixel-Tile Mosaic Engine
=======================================================
100% deterministic museum-grade 80x45 mosaic renderer & 10-scene procedural catalog.
- Physical grid: 80 columns x 45 rows (exact 16:9 alignment).
- Safe clearance zones:
  * Rows 3..9 centered (cols 26..53): calm dark negative space for live screensaver clock.
  * Rows 40..44 centered: calm dark negative space for bottom museum caption pill.
- Each pixel tile is rendered with anodized aluminum gradient (+13% top / -14% bottom
  for lit tiles, +5% / -8% for dark tiles) and subtle 24% corner radius bevels.
"""

from __future__ import annotations

import datetime as dt
import hashlib
import math
import re
import sys
from pathlib import Path
from typing import Any, Callable, Dict, List, Optional, Set, Tuple

from PIL import Image, ImageDraw, ImageFilter, ImageFont

COLS, ROWS = 80, 45

DIGITS: Dict[str, List[str]] = {
    "0": ["1111", "1001", "1001", "1001", "1001", "1001", "1111"],
    "1": ["0010", "0110", "0010", "0010", "0010", "0010", "0111"],
    "2": ["1111", "0001", "0001", "1111", "1000", "1000", "1111"],
    "3": ["1111", "0001", "0001", "0111", "0001", "0001", "1111"],
    "4": ["1001", "1001", "1001", "1111", "0001", "0001", "0001"],
    "5": ["1111", "1000", "1000", "1111", "0001", "0001", "1111"],
    "6": ["1111", "1000", "1000", "1111", "1001", "1001", "1111"],
    "7": ["1111", "0001", "0001", "0010", "0010", "0010", "0010"],
    "8": ["1111", "1001", "1001", "1111", "1001", "1001", "1111"],
    "9": ["1111", "1001", "1001", "1111", "0001", "0001", "1111"],
    ":": ["0", "0", "1", "0", "1", "0", "0"],
}

RGB = Tuple[int, int, int]


def hex_rgb(h: str) -> RGB:
    h = h.strip().lstrip("#")
    if len(h) != 6:
        return (12, 17, 27)
    return (int(h[0:2], 16), int(h[2:4], 16), int(h[4:6], 16))


def rgb_hex(rgb: RGB) -> str:
    return f"#{rgb[0]:02X}{rgb[1]:02X}{rgb[2]:02X}"


def mix(c1: RGB, c2: RGB, t: float) -> RGB:
    t = max(0.0, min(1.0, t))
    return (
        int(round(c1[0] * (1.0 - t) + c2[0] * t)),
        int(round(c1[1] * (1.0 - t) + c2[1] * t)),
        int(round(c1[2] * (1.0 - t) + c2[2] * t)),
    )


def quantize_mix(palette_hexes: List[str], t: float) -> RGB:
    t = max(0.0, min(0.9999, t))
    return hex_rgb(palette_hexes[int(t * len(palette_hexes))])


def make_blank_board(bg_hex: str) -> Tuple[List[List[RGB]], List[List[float]]]:
    c = hex_rgb(bg_hex)
    grid = [[c for _ in range(COLS)] for _ in range(ROWS)]
    lit = [[0.0 for _ in range(COLS)] for _ in range(ROWS)]
    return grid, lit


def stamp_clock_on_grid(
    grid: List[List[RGB]],
    lit_mask: List[List[float]],
    time_str: str,
    fg_rgb: RGB,
    colon_rgb: RGB,
    start_row: int = 3,
) -> None:
    seq = [ch for ch in time_str if ch in DIGITS]
    if not seq:
        return
    widths = [len(DIGITS[ch][0]) for ch in seq]
    total_w = sum(widths) + (len(seq) - 1) * 2
    cx = (COLS - total_w) // 2
    for ch in seq:
        mat = DIGITS[ch]
        col_rgb = colon_rgb if ch == ":" else fg_rgb
        for r, rstr in enumerate(mat):
            for c, bit in enumerate(rstr):
                if bit == "1":
                    gx, gy = cx + c, start_row + r
                    if 0 <= gx < COLS and 0 <= gy < ROWS:
                        grid[gy][gx] = col_rgb
                        lit_mask[gy][gx] = 1.0
        cx += len(mat[0]) + 2


def _apply_metadata(
    scene: Dict[str, Any],
    kicker: Optional[str],
    caption: Optional[str],
    accent_hex: Optional[str],
) -> Dict[str, Any]:
    if kicker:
        scene["kicker"] = kicker
    if caption:
        scene["caption"] = caption
    if accent_hex:
        scene["acc"] = hex_rgb(accent_hex)
    return scene


def _clear_safe_zones(
    grid: List[List[RGB]],
    lit: List[List[float]],
    bg_grid: List[List[RGB]],
) -> None:
    """Guarantee dark calm clearance in clock zone (rows 2..10, cols 24..55) and pill zone (rows 41..44)."""
    for r in range(2, 11):
        for c in range(24, 56):
            if lit[r][c] > 0.25:
                grid[r][c] = bg_grid[r][c]
                lit[r][c] = 0.0
    for r in range(41, ROWS):
        for c in range(12, 68):
            if lit[r][c] > 0.28:
                grid[r][c] = bg_grid[r][c]
                lit[r][c] = 0.0


# ------------------------------------------------------------------------------
# 1. 绯霞富士 · Hokusai Vermilion Dawn (Benchmark Scene)
# ------------------------------------------------------------------------------
def build_scene_fuji(
    time_str: str = "02:18",
    with_clock: bool = False,
    kicker: Optional[str] = None,
    caption: Optional[str] = None,
    accent_hex: Optional[str] = None,
) -> Dict[str, Any]:
    sky_ramp = ["#0D1522", "#121D30", "#182740", "#203352", "#294166"]
    grid, lit = make_blank_board("#0D1522")

    for r in range(ROWS):
        base_c = quantize_mix(sky_ramp, min(1.0, r / 31.0))
        for c in range(COLS):
            grid[r][c] = base_c

    sun_cx, sun_cy, sun_r = 49.5, 19.5, 7.2
    sun_rings = ["#FCE6BA", "#F6B56E", "#EE7B4D", "#D65138"]
    for r in range(11, 29):
        for c in range(38, 61):
            d = math.hypot(c - sun_cx, r - sun_cy)
            if d <= sun_r:
                grid[r][c] = quantize_mix(sun_rings, d / sun_r)
                lit[r][c] = 0.95
            elif d <= sun_r + 2.0 and (r + c) % 2 == 0:
                grid[r][c] = hex_rgb("#593846")
                lit[r][c] = 0.35

    peak_x, peak_y, base_y = 35.0, 15.0, 31
    for r in range(int(peak_y), base_y + 1):
        dy = r - peak_y
        half_w = 2.3 + 0.62 * dy + 0.038 * (dy ** 1.75)
        lx, rx = peak_x - half_w, peak_x + half_w
        for c in range(max(0, int(math.floor(lx))), min(COLS, int(math.ceil(rx)) + 1)):
            rel_x = (c - peak_x) / max(1.0, half_w)
            ridge = 5.0 + 1.3 * math.sin(c * 0.85) + 0.7 * math.cos(c * 1.7)
            if dy <= ridge:
                grid[r][c] = hex_rgb("#FFF4E0" if rel_x > 0.25 else ("#E8EEF5" if rel_x > -0.25 else "#9FB3C8"))
                lit[r][c] = 0.9
            else:
                if rel_x > 0.68 and dy < 12:
                    grid[r][c] = hex_rgb("#6E5A7A")
                elif rel_x > 0.15:
                    grid[r][c] = hex_rgb("#2E5EAA")
                elif rel_x > -0.35:
                    grid[r][c] = hex_rgb("#1F4280")
                else:
                    grid[r][c] = hex_rgb("#152B59")
                lit[r][c] = 0.72

    for mr, c0, c1, mhex in [(24, 10, 27, "#C8D3E0"), (25, 13, 30, "#9BAEC4"), (27, 45, 68, "#E2C2B3"), (28, 49, 72, "#B8999B")]:
        for c in range(c0, c1):
            grid[mr][c] = hex_rgb(mhex)
            lit[mr][c] = 0.65

    sea_ramp = ["#13243B", "#0F1D30", "#0B1524", "#09111E"]
    for r in range(32, ROWS):
        base_sea = quantize_mix(sea_ramp, (r - 32) / 12.0)
        for c in range(COLS):
            grid[r][c] = base_sea
            lit[r][c] = 0.18
            if r <= 39:
                dist_sun = abs(c - sun_cx)
                spread = max(0.8, 6.2 - (r - 32) * 0.72)
                if dist_sun <= spread and ((r + c) % 2 == 0 or dist_sun < 1.6):
                    grid[r][c] = hex_rgb("#F4A261" if dist_sun < 2.2 else "#D95D39")
                    lit[r][c] = 0.88
            elif (r * 7 + c * 5) % 29 == 0 and 8 < c < 72 and r <= 40:
                grid[r][c] = hex_rgb("#203959")
                lit[r][c] = 0.32

    fg_rgb = hex_rgb("#F7F3EA")
    acc_rgb = hex_rgb(accent_hex or "#EE7B4D")
    if with_clock:
        stamp_clock_on_grid(grid, lit, time_str, fg_rgb, acc_rgb, start_row=3)

    return _apply_metadata(
        {
            "id": "fuji_dawn",
            "name_zh": "绯霞富士",
            "name_en": "Hokusai Vermilion Dawn",
            "board_bg": "#070B12",
            "grid": grid,
            "lit": lit,
            "kicker": "HOKUSAI VERMILION DAWN",
            "caption": "绯霞富士 · 浮世普鲁士蓝、朱砂朝阳与湖面金波共构 80×45 机械像素画卷",
            "acc": acc_rgb,
            "fg": fg_rgb,
        },
        kicker,
        caption,
        accent_hex,
    )


# ------------------------------------------------------------------------------
# 2. 密文色散 · Post-Quantum Prism (Benchmark Scene)
# ------------------------------------------------------------------------------
def build_scene_prism(
    time_str: str = "02:18",
    with_clock: bool = False,
    kicker: Optional[str] = None,
    caption: Optional[str] = None,
    accent_hex: Optional[str] = None,
) -> Dict[str, Any]:
    bg_ramp = ["#0B0F17", "#0E131F", "#111826", "#0C111B"]
    grid, lit = make_blank_board("#0B0F17")

    for r in range(ROWS):
        for c in range(COLS):
            radial = math.hypot((c - 36) / 42.0, (r - 24) / 24.0)
            grid[r][c] = quantize_mix(list(reversed(bg_ramp)), min(1.0, radial))

    apex_x, apex_y, base_y = 35.0, 14.0, 34
    spectrum = [
        (-0.24, "#E65F5C"),
        (-0.14, "#F28F3B"),
        (-0.04, "#F5CB5C"),
        (0.06, "#52B788"),
        (0.16, "#38BDF8"),
        (0.26, "#5E60CE"),
        (0.36, "#9D4EDD"),
    ]
    origin_x, origin_y = 40.5, 24.0
    for c in range(41, 76):
        dx = c - origin_x
        for slope, shex in spectrum:
            cy = origin_y + dx * slope
            for offset in (-0.42, 0.0, 0.42):
                rr = int(round(cy + offset * (0.95 + dx * 0.032)))
                if 11 <= rr <= 39:
                    if dx > 27 and (rr + c) % 3 == 0:
                        continue
                    grid[rr][c] = hex_rgb(shex)
                    lit[rr][c] = 0.92

    for r in range(int(apex_y), base_y + 1):
        dy = r - apex_y
        half_w = dy * 0.62
        lx = int(round(apex_x - half_w))
        rx = int(round(apex_x + half_w))
        for c in range(lx, rx + 1):
            if c <= lx + 1:
                grid[r][c] = hex_rgb("#DCE8FA")
                lit[r][c] = 0.92
            elif c >= rx - 1 or r == base_y:
                grid[r][c] = hex_rgb("#5279B0")
                lit[r][c] = 0.80
            elif c < apex_x:
                grid[r][c] = hex_rgb("#233757")
                lit[r][c] = 0.50
            else:
                grid[r][c] = hex_rgb("#182740")
                lit[r][c] = 0.44

    for c in range(5, 29):
        ry = int(round(27.5 - (c - 5) * 0.12))
        grid[ry][c] = hex_rgb("#F8FAFC")
        lit[ry][c] = 1.0
        if c % 3 == 0:
            grid[ry - 1][c] = hex_rgb("#64748B")
            lit[ry - 1][c] = 0.38

    for c in range(29, 42):
        t = (c - 29) / 12.0
        ry = int(round(24.6 - t * 0.6))
        grid[ry][c] = hex_rgb("#FFFFFF" if t < 0.35 else "#BAE6FD")
        lit[ry][c] = 0.95
        if t > 0.25:
            grid[ry - 1][c] = hex_rgb("#FDE68A")
            lit[ry - 1][c] = 0.78
            grid[ry + 1][c] = hex_rgb("#38BDF8")
            lit[ry + 1][c] = 0.78

    fg_rgb = hex_rgb("#EEF4FF")
    acc_rgb = hex_rgb(accent_hex or "#E65F5C")
    if with_clock:
        stamp_clock_on_grid(grid, lit, time_str, fg_rgb, acc_rgb, start_row=3)

    return _apply_metadata(
        {
            "id": "prism_cipher",
            "name_zh": "密文色散",
            "name_en": "Post-Quantum Dispersion",
            "board_bg": "#06080D",
            "grid": grid,
            "lit": lit,
            "kicker": "POST-QUANTUM DISPERSION",
            "caption": "密文色散 · 当白光击穿黑曜石棱镜，单一密文秩序折射为七重高定光谱",
            "acc": acc_rgb,
            "fg": fg_rgb,
        },
        kicker,
        caption,
        accent_hex,
    )


# ------------------------------------------------------------------------------
# 3. 时间星盘 · The Compounding Astrolabe (Benchmark Scene)
# ------------------------------------------------------------------------------
def build_scene_astrolabe(
    time_str: str = "02:18",
    with_clock: bool = False,
    kicker: Optional[str] = None,
    caption: Optional[str] = None,
    accent_hex: Optional[str] = None,
) -> Dict[str, Any]:
    bg_ramp = ["#12100E", "#161310", "#1A1612", "#1F1A15"]
    grid, lit = make_blank_board("#12100E")

    cx0, cy0 = 39.5, 25.5
    for r in range(ROWS):
        for c in range(COLS):
            d = math.hypot((c - cx0) / 38.0, (r - cy0) / 22.0)
            grid[r][c] = quantize_mix(list(reversed(bg_ramp)), min(1.0, d))

    for r in range(ROWS):
        for c in range(COLS):
            d = math.hypot(c - cx0, r - cy0)
            if 11.8 <= d <= 12.6:
                grid[r][c] = hex_rgb("#735329")
                lit[r][c] = 0.58
            elif 9.2 <= d <= 9.7 and (r + c) % 2 == 0:
                grid[r][c] = hex_rgb("#4A371E")
                lit[r][c] = 0.38

    for ang_deg in range(0, 360, 30):
        rad = math.radians(ang_deg)
        tx = int(round(cx0 + math.cos(rad) * 12.2))
        ty = int(round(cy0 + math.sin(rad) * 12.2))
        if 0 <= tx < COLS and 0 <= ty < ROWS:
            grid[ty][tx] = hex_rgb("#EBBF6E")
            lit[ty][tx] = 0.88

    wing_bars = [
        (9, 38, 36, "#382D20"),
        (12, 38, 35, "#4A3A27"),
        (15, 38, 33, "#614B2F"),
        (18, 38, 30, "#806138"),
        (21, 38, 27, "#9C7540"),
        (57, 38, 27, "#9C7540"),
        (60, 38, 24, "#B88946"),
        (63, 38, 21, "#D4A04D"),
        (66, 38, 18, "#EBB858"),
        (69, 38, 14, "#F7D98C"),
    ]
    for bx, b_bot, b_top, bhex in wing_bars:
        for r in range(b_top, b_bot + 1):
            for w in range(2):
                is_crest = r == b_top and bx >= 63
                grid[r][bx + w] = hex_rgb("#FFF0BE" if is_crest else bhex)
                lit[r][bx + w] = 0.88 if bx >= 60 else 0.52

    hg = [
        "CCCCCCCCCC",
        ".BBBBBBBB.",
        ".bLGGGGgb.",
        "..bLgSHb..",
        "...bLHb...",
        "....b@b...",
        "....bHb...",
        "...bLgGb..",
        "..bLgSHgb.",
        ".bLSSHHSSb",
        ".BBBBBBBB.",
        "CCCCCCCCCC",
    ]
    hg_map = {
        "C": "#F6DFAA",
        "B": "#C49144",
        "b": "#785527",
        "L": "#9BB2C7",
        "G": "#364352",
        "g": "#242D38",
        "S": "#F0A832",
        "H": "#FFE89E",
        "@": "#FFF5CC",
    }
    hsx, hsy = 35, 19
    for r, row in enumerate(hg):
        for c, ch in enumerate(row):
            if ch == ".":
                continue
            grid[hsy + r][hsx + c] = hex_rgb(hg_map[ch])
            lit[hsy + r][hsx + c] = 0.96

    fg_rgb = hex_rgb("#F5ECE0")
    acc_rgb = hex_rgb(accent_hex or "#E8B656")
    if with_clock:
        stamp_clock_on_grid(grid, lit, time_str, fg_rgb, acc_rgb, start_row=3)

    return _apply_metadata(
        {
            "id": "golden_astrolabe",
            "name_zh": "时间星盘",
            "name_en": "The Compounding Astrolabe",
            "board_bg": "#0A0908",
            "grid": grid,
            "lit": lit,
            "kicker": "THE COMPOUNDING ASTROLABE",
            "caption": "时间星盘 · 古铜星轨、指数级复利金阶与琥珀沙漏共镶于 80×45 机械像素盘",
            "acc": acc_rgb,
            "fg": fg_rgb,
        },
        kicker,
        caption,
        accent_hex,
    )


# ------------------------------------------------------------------------------
# 4. 智核晶格 · Neural Reasoning Lattice (AI / LLM / Open Weights)
# ------------------------------------------------------------------------------
def build_scene_neural_lattice(
    time_str: str = "02:18",
    with_clock: bool = False,
    kicker: Optional[str] = None,
    caption: Optional[str] = None,
    accent_hex: Optional[str] = None,
) -> Dict[str, Any]:
    bg_ramp = ["#0A111A", "#0D1724", "#111E2E", "#0A111A"]
    grid, lit = make_blank_board("#0A111A")
    cx0, cy0 = 39.5, 25.0

    bg_grid = [[(10, 17, 26) for _ in range(COLS)] for _ in range(ROWS)]
    for r in range(ROWS):
        for c in range(COLS):
            d = math.hypot((c - cx0) / 40.0, (r - cy0) / 22.0)
            col = quantize_mix(list(reversed(bg_ramp)), min(1.0, d))
            grid[r][c] = col
            bg_grid[r][c] = col

    # Layered transformer nodes (5 columns of synaptic nodes across rows 14..36)
    layer_cols = [12, 24, 39, 55, 67]
    layer_rows = [
        [18, 25, 32],
        [15, 21, 29, 35],
        [14, 20, 25, 30, 36],
        [15, 21, 29, 35],
        [18, 25, 32],
    ]

    # Synaptic pathways between adjacent layers
    for li in range(len(layer_cols) - 1):
        x1, x2 = layer_cols[li], layer_cols[li + 1]
        for y1 in layer_rows[li]:
            for y2 in layer_rows[li + 1]:
                if abs(y1 - y2) > 9:
                    continue
                is_active = (y1 == 25 or y2 == 25) or ((y1 + y2) % 2 == 0)
                steps = max(1, x2 - x1)
                for step in range(1, steps):
                    t = step / steps
                    gx = x1 + step
                    gy = int(round(y1 * (1.0 - t) + y2 * t))
                    if 12 <= gy <= 38:
                        if is_active:
                            grid[gy][gx] = hex_rgb("#265673" if li in (0, 3) else "#3885A3")
                            lit[gy][gx] = 0.55
                        else:
                            grid[gy][gx] = hex_rgb("#182C40")
                            lit[gy][gx] = 0.25

    # Node clusters (2x2 or 3x3 sculpted tiles)
    for li, lx in enumerate(layer_cols):
        for ly in layer_rows[li]:
            is_core = (li == 2 and ly == 25)
            is_mid = (li == 2) or (ly == 25)
            for dr in (-1, 0, 1):
                for dc in (-1, 0, 1):
                    if not is_core and (abs(dr) + abs(dc) > 1):
                        continue
                    rr, cc = ly + dr, lx + dc
                    if 12 <= rr <= 38 and 4 <= cc < COLS - 4:
                        if is_core:
                            if dr == 0 and dc == 0:
                                grid[rr][cc] = hex_rgb("#FFF6D6")
                                lit[rr][cc] = 1.0
                            else:
                                grid[rr][cc] = hex_rgb("#F4B95A" if abs(dr) + abs(dc) == 1 else "#82D1E8")
                                lit[rr][cc] = 0.94
                        elif is_mid:
                            grid[rr][cc] = hex_rgb("#CBEBF7" if (dr == 0 and dc == 0) else "#4DA3C4")
                            lit[rr][cc] = 0.90 if (dr == 0 and dc == 0) else 0.70
                        else:
                            grid[rr][cc] = hex_rgb("#82B3CE" if (dr == 0 and dc == 0) else "#2B4F6B")
                            lit[rr][cc] = 0.72 if (dr == 0 and dc == 0) else 0.45

    _clear_safe_zones(grid, lit, bg_grid)
    fg_rgb = hex_rgb("#E8F3FA")
    acc_rgb = hex_rgb(accent_hex or "#F4B95A")
    if with_clock:
        stamp_clock_on_grid(grid, lit, time_str, fg_rgb, acc_rgb, start_row=3)

    return _apply_metadata(
        {
            "id": "neural_lattice",
            "name_zh": "智核晶格",
            "name_en": "Neural Reasoning Lattice",
            "board_bg": "#060B12",
            "grid": grid,
            "lit": lit,
            "kicker": "NEURAL REASONING LATTICE",
            "caption": "智核晶格 · 深海钛蓝突触阵列收敛于一点琥珀奇点，凝视模型推理的秩序微光",
            "acc": acc_rgb,
            "fg": fg_rgb,
        },
        kicker,
        caption,
        accent_hex,
    )


# ------------------------------------------------------------------------------
# 5. 深空弧光 · Orbital Horizon (Space / Telescopes / Aerospace)
# ------------------------------------------------------------------------------
def build_scene_orbital_horizon(
    time_str: str = "02:18",
    with_clock: bool = False,
    kicker: Optional[str] = None,
    caption: Optional[str] = None,
    accent_hex: Optional[str] = None,
) -> Dict[str, Any]:
    bg_ramp = ["#070A12", "#0B101D", "#101729"]
    grid, lit = make_blank_board("#070A12")
    bg_grid = [[(7, 10, 18) for _ in range(COLS)] for _ in range(ROWS)]

    for r in range(ROWS):
        c_row = quantize_mix(bg_ramp, min(1.0, r / 38.0))
        for c in range(COLS):
            grid[r][c] = c_row
            bg_grid[r][c] = c_row

    # Sparse distant starfield outside clock and pill zones
    stars = [
        (13, 10, "#94A3B8", 0.50), (16, 18, "#E2E8F0", 0.78), (12, 66, "#CBD5E1", 0.65),
        (15, 72, "#94A3B8", 0.45), (20, 12, "#FDE68A", 0.85), (19, 63, "#E2E8F0", 0.75),
        (23, 7, "#64748B", 0.35), (26, 73, "#93C5FD", 0.70), (14, 21, "#94A3B8", 0.40),
    ]
    for sr, sc, shex, sl in stars:
        grid[sr][sc] = hex_rgb(shex)
        lit[sr][sc] = sl

    # Giant planetary limb curving across lower-center rows 23..39
    pcx, pcy, pr = 39.5, 62.0, 39.2
    for r in range(21, 40):
        for c in range(COLS):
            d = math.hypot(c - pcx, r - pcy)
            if abs(d - pr) <= 1.2:
                # Atmospheric terminator glow
                ang_fade = max(0.0, 1.0 - abs(c - 39.5) / 42.0)
                if d < pr:
                    grid[r][c] = mix(hex_rgb("#224C7A"), hex_rgb("#93D5FF"), ang_fade)
                    lit[r][c] = 0.88 if ang_fade > 0.45 else 0.55
                else:
                    grid[r][c] = mix(hex_rgb("#14263D"), hex_rgb("#3B82C4"), ang_fade)
                    lit[r][c] = 0.50
            elif d < pr - 1.2:
                depth = min(1.0, (pr - d) / 14.0)
                grid[r][c] = mix(hex_rgb("#142742"), hex_rgb("#080D16"), depth)
                lit[r][c] = 0.22

    # Crisp orbital solar crest & gold probe trajectory arc
    for c in range(18, 63):
        t = (c - 18) / 44.0
        arc_y = int(round(23.5 - 8.2 * math.sin(t * math.pi)))
        if 13 <= arc_y <= 27:
            if c % 2 == 0 or c in (51, 52):
                grid[arc_y][c] = hex_rgb("#64748B" if c < 49 else "#F59E0B")
                lit[arc_y][c] = 0.42 if c < 49 else 0.90

    # Spacecraft / telescope silhouette at (52, 16)
    probe = [(15, 51), (15, 53), (16, 50), (16, 51), (16, 52), (16, 53), (16, 54), (17, 52)]
    for pr_r, pr_c in probe:
        is_core = (pr_r == 16 and pr_c == 52)
        grid[pr_r][pr_c] = hex_rgb("#FFF3C4" if is_core else "#E2E8F0")
        lit[pr_r][pr_c] = 1.0 if is_core else 0.86

    # Sunburst limb flare at horizon apex
    for dc in range(-2, 3):
        grid[23][39 + dc] = hex_rgb("#FFF8E6" if abs(dc) <= 1 else "#BAE6FD")
        lit[23][39 + dc] = 0.98

    _clear_safe_zones(grid, lit, bg_grid)
    fg_rgb = hex_rgb("#F1F5F9")
    acc_rgb = hex_rgb(accent_hex or "#F59E0B")
    if with_clock:
        stamp_clock_on_grid(grid, lit, time_str, fg_rgb, acc_rgb, start_row=3)

    return _apply_metadata(
        {
            "id": "orbital_horizon",
            "name_zh": "深空弧光",
            "name_en": "Orbital Horizon",
            "board_bg": "#05070D",
            "grid": grid,
            "lit": lit,
            "kicker": "ORBITAL HORIZON",
            "caption": "深空弧光 · 冰蓝行星晨昏线与琥珀轨道弧交汇于 80×45 机械星幕",
            "acc": acc_rgb,
            "fg": fg_rgb,
        },
        kicker,
        caption,
        accent_hex,
    )


# ------------------------------------------------------------------------------
# 6. 极光磁幕 · Aurora Magnetosphere (Climate / Clean Energy / Physics)
# ------------------------------------------------------------------------------
def build_scene_aurora(
    time_str: str = "02:18",
    with_clock: bool = False,
    kicker: Optional[str] = None,
    caption: Optional[str] = None,
    accent_hex: Optional[str] = None,
) -> Dict[str, Any]:
    bg_ramp = ["#081014", "#0B161B", "#0E1D23", "#091217"]
    grid, lit = make_blank_board("#081014")
    bg_grid = [[(8, 16, 20) for _ in range(COLS)] for _ in range(ROWS)]

    for r in range(ROWS):
        c_row = quantize_mix(bg_ramp, min(1.0, r / 36.0))
        for c in range(COLS):
            grid[r][c] = c_row
            bg_grid[r][c] = c_row

    # Flowing aurora curtains across rows 13..33 (avoiding clock rows 3..9)
    curtain_palette = ["#1B5E5A", "#2C9E8C", "#56D1AF", "#99F0CE", "#63B3ED", "#4C51BF"]
    for c in range(4, 76):
        wave1 = 23.0 + 3.2 * math.sin(c * 0.11) + 1.5 * math.cos(c * 0.23)
        wave2 = 27.0 + 2.5 * math.cos(c * 0.09 + 1.1)
        for r in range(13, 34):
            d1 = r - wave1
            d2 = r - wave2
            if -5.5 <= d1 <= 1.2:
                t = max(0.0, min(1.0, (d1 + 5.5) / 6.7))
                if d1 > 0.2:
                    grid[r][c] = hex_rgb("#A7F3D0")
                    lit[r][c] = 0.94
                elif (r + c) % 4 != 0 or t > 0.45:
                    col = quantize_mix(curtain_palette[:4], t)
                    grid[r][c] = col
                    lit[r][c] = 0.45 + 0.45 * t
            elif -4.0 <= d2 <= 1.0 and (r + c) % 2 == 0:
                t2 = max(0.0, min(1.0, (d2 + 4.0) / 5.0))
                grid[r][c] = mix(hex_rgb("#1E3A5F"), hex_rgb("#5CE1B8"), t2)
                lit[r][c] = 0.40 + 0.40 * t2

    # Dark alpine silhouette ridge & glacial reflection rows 34..39
    for c in range(COLS):
        ridge_h = 35 + int(round(1.6 * math.sin(c * 0.16) + 1.0 * math.cos(c * 0.37)))
        for r in range(ridge_h, 40):
            if r == ridge_h:
                grid[r][c] = hex_rgb("#1E333B")
                lit[r][c] = 0.34
            else:
                grid[r][c] = hex_rgb("#070D10")
                lit[r][c] = 0.12

    _clear_safe_zones(grid, lit, bg_grid)
    fg_rgb = hex_rgb("#E8FAF3")
    acc_rgb = hex_rgb(accent_hex or "#56D1AF")
    if with_clock:
        stamp_clock_on_grid(grid, lit, time_str, fg_rgb, acc_rgb, start_row=3)

    return _apply_metadata(
        {
            "id": "aurora_magnetosphere",
            "name_zh": "极光磁幕",
            "name_en": "Aurora Magnetosphere",
            "board_bg": "#050A0C",
            "grid": grid,
            "lit": lit,
            "kicker": "AURORA MAGNETOSPHERE",
            "caption": "极光磁幕 · 极昼磁层与松石绿光帘在永夜山脊之上静谧舒展",
            "acc": acc_rgb,
            "fg": fg_rgb,
        },
        kicker,
        caption,
        accent_hex,
    )


# ------------------------------------------------------------------------------
# 7. 量子晶盾 · Quantum Vault (Cloud Infrastructure / Zero-Trust / Defense)
# ------------------------------------------------------------------------------
def build_scene_quantum_vault(
    time_str: str = "02:18",
    with_clock: bool = False,
    kicker: Optional[str] = None,
    caption: Optional[str] = None,
    accent_hex: Optional[str] = None,
) -> Dict[str, Any]:
    bg_ramp = ["#0A1217", "#0D1820", "#11202B", "#0B141B"]
    grid, lit = make_blank_board("#0A1217")
    cx0, cy0 = 39.5, 25.0
    bg_grid = [[(10, 18, 23) for _ in range(COLS)] for _ in range(ROWS)]

    for r in range(ROWS):
        for c in range(COLS):
            d = math.hypot((c - cx0) / 40.0, (r - cy0) / 22.0)
            col = quantize_mix(list(reversed(bg_ramp)), min(1.0, d))
            grid[r][c] = col
            bg_grid[r][c] = col

    # Horizontal encrypted data streams flanking the central quantum shield
    for r in (19, 23, 27, 31):
        for c in range(7, 26):
            if (c + r) % 3 != 0:
                grid[r][c] = hex_rgb("#1E4E5F" if c < 20 else "#2E7D8C")
                lit[r][c] = 0.42 if c < 20 else 0.68
        for c in range(54, 73):
            if (c + r) % 3 != 0:
                grid[r][c] = hex_rgb("#2E7D8C" if c < 60 else "#1E4E5F")
                lit[r][c] = 0.68 if c < 60 else 0.42

    # Sculpted hexagonal / heraldic crystal shield centered at (39.5, 25.5), rows 14..37
    for r in range(14, 38):
        dy = r - 14
        if dy <= 11:
            half_w = 10.5
        else:
            half_w = 10.5 * (1.0 - ((dy - 11) / 13.0) ** 1.15)
        lx = int(round(cx0 - half_w))
        rx = int(round(cx0 + half_w))
        for c in range(lx, rx + 1):
            is_border = (r in (14, 15)) or (c <= lx + 1) or (c >= rx - 1)
            if is_border:
                grid[r][c] = hex_rgb("#A5E8EE" if c <= cx0 else "#56B4C4")
                lit[r][c] = 0.90
            else:
                inner_d = math.hypot(c - cx0, r - 24.5)
                if inner_d <= 2.2:
                    grid[r][c] = hex_rgb("#FFF2CC" if inner_d < 1.2 else "#F59E0B")
                    lit[r][c] = 0.98
                elif inner_d <= 5.5 and (abs(c - cx0) <= 1.2 or abs(r - 24.5) <= 1.0):
                    grid[r][c] = hex_rgb("#3898A8")
                    lit[r][c] = 0.72
                else:
                    grid[r][c] = hex_rgb("#16313E" if c < cx0 else "#112630")
                    lit[r][c] = 0.42

    _clear_safe_zones(grid, lit, bg_grid)
    fg_rgb = hex_rgb("#E8F7F9")
    acc_rgb = hex_rgb(accent_hex or "#F59E0B")
    if with_clock:
        stamp_clock_on_grid(grid, lit, time_str, fg_rgb, acc_rgb, start_row=3)

    return _apply_metadata(
        {
            "id": "quantum_vault",
            "name_zh": "量子晶盾",
            "name_en": "Quantum Lattice Vault",
            "board_bg": "#060B0F",
            "grid": grid,
            "lit": lit,
            "kicker": "QUANTUM LATTICE VAULT",
            "caption": "量子晶盾 · 冰青六边形晶盾锁住抗量子密钥核心，守望下一代网络边界",
            "acc": acc_rgb,
            "fg": fg_rgb,
        },
        kicker,
        caption,
        accent_hex,
    )


# ------------------------------------------------------------------------------
# 8. 潮汐波律 · Tidal Harmonic Cycle (Ocean / Ecology / Macro Cycles)
# ------------------------------------------------------------------------------
def build_scene_tidal_cycle(
    time_str: str = "02:18",
    with_clock: bool = False,
    kicker: Optional[str] = None,
    caption: Optional[str] = None,
    accent_hex: Optional[str] = None,
) -> Dict[str, Any]:
    bg_ramp = ["#0A121E", "#0D1A2B", "#102338", "#0A1422"]
    grid, lit = make_blank_board("#0A121E")
    bg_grid = [[(10, 18, 30) for _ in range(COLS)] for _ in range(ROWS)]

    for r in range(ROWS):
        c_row = quantize_mix(bg_ramp, min(1.0, r / 36.0))
        for c in range(COLS):
            grid[r][c] = c_row
            bg_grid[r][c] = c_row

    # Lunar crescent / tidal orb off-center at (58, 17)
    mx, my = 58.0, 17.0
    for r in range(13, 22):
        for c in range(53, 64):
            d = math.hypot(c - mx, r - my)
            d_shadow = math.hypot(c - (mx - 1.9), r - (my - 0.8))
            if d <= 3.6 and d_shadow >= 3.1:
                grid[r][c] = hex_rgb("#F7EBD2")
                lit[r][c] = 0.92

    # 3 layered harmonic oceanic swells across rows 22..38
    swells = [
        (23.5, 2.8, 0.14, 0.0, "#62B6CB", "#2D6A8A", "#CAE9FF"),
        (28.5, 2.4, 0.17, 1.4, "#3A86A8", "#1E4B6B", "#90E0EF"),
        (33.5, 1.9, 0.12, 2.7, "#24557A", "#132D46", "#5FA8D3"),
    ]
    for base_y, amp, freq, phase, mid_hex, deep_hex, crest_hex in swells:
        for c in range(3, 77):
            wy = base_y + amp * math.sin(c * freq + phase) + 0.8 * math.cos(c * freq * 2.1)
            crest_r = int(round(wy))
            for r in range(crest_r, 39):
                depth = r - crest_r
                if depth == 0:
                    grid[r][c] = hex_rgb(crest_hex)
                    lit[r][c] = 0.90
                elif depth <= 2:
                    grid[r][c] = hex_rgb(mid_hex)
                    lit[r][c] = 0.65
                elif depth <= 5 and lit[r][c] < 0.5:
                    grid[r][c] = hex_rgb(deep_hex)
                    lit[r][c] = 0.35

    _clear_safe_zones(grid, lit, bg_grid)
    fg_rgb = hex_rgb("#EBF6FC")
    acc_rgb = hex_rgb(accent_hex or "#F4C27A")
    if with_clock:
        stamp_clock_on_grid(grid, lit, time_str, fg_rgb, acc_rgb, start_row=3)

    return _apply_metadata(
        {
            "id": "tidal_cycle",
            "name_zh": "潮汐波律",
            "name_en": "Tidal Harmonic Cycle",
            "board_bg": "#060B13",
            "grid": grid,
            "lit": lit,
            "kicker": "TIDAL HARMONIC CYCLE",
            "caption": "潮汐波律 · 弦月引力牵引三重海蓝涌浪，记录自然生态与周期的呼吸",
            "acc": acc_rgb,
            "fg": fg_rgb,
        },
        kicker,
        caption,
        accent_hex,
    )


# ------------------------------------------------------------------------------
# 9. 静默纪念碑 · Silent Monolith Vigil (Memorials / Humanities / Philosophy)
# ------------------------------------------------------------------------------
def build_scene_monolith_vigil(
    time_str: str = "02:18",
    with_clock: bool = False,
    kicker: Optional[str] = None,
    caption: Optional[str] = None,
    accent_hex: Optional[str] = None,
) -> Dict[str, Any]:
    bg_ramp = ["#100F12", "#151419", "#1B1920", "#121115"]
    grid, lit = make_blank_board("#100F12")
    cx0, cy0 = 39.5, 25.0
    bg_grid = [[(16, 15, 18) for _ in range(COLS)] for _ in range(ROWS)]

    for r in range(ROWS):
        for c in range(COLS):
            d = math.hypot((c - cx0) / 38.0, (r - cy0) / 22.0)
            col = quantize_mix(list(reversed(bg_ramp)), min(1.0, d))
            grid[r][c] = col
            bg_grid[r][c] = col

    # Stepped limestone / basalt plinth & monolith spire (rows 14..38, cols 35..44)
    for r in range(14, 36):
        for c in range(36, 44):
            if c == 36:
                grid[r][c] = hex_rgb("#8C8794")
                lit[r][c] = 0.62
            elif c == 43:
                grid[r][c] = hex_rgb("#2A2830")
                lit[r][c] = 0.30
            elif r == 14:
                grid[r][c] = hex_rgb("#D6D2DC")
                lit[r][c] = 0.85
            else:
                shade = mix(hex_rgb("#5A5663"), hex_rgb("#35323B"), (c - 36) / 7.0)
                grid[r][c] = shade
                lit[r][c] = 0.45

    # Single eternal amber vigil flame inset inside the monolith at (39..40, 21..22)
    grid[20][39] = hex_rgb("#FCE7B2")
    grid[20][40] = hex_rgb("#F59E0B")
    grid[21][39] = hex_rgb("#FFF7DC")
    grid[21][40] = hex_rgb("#FBBF24")
    for rr in (20, 21):
        for cc in (39, 40):
            lit[rr][cc] = 0.98

    # Stepped architectural podium rows 36..38 + calm reflection pool
    for c in range(28, 52):
        grid[36][c] = hex_rgb("#686370")
        lit[36][c] = 0.52
    for c in range(22, 58):
        grid[37][c] = hex_rgb("#48444F")
        lit[37][c] = 0.38
    for c in range(16, 64):
        grid[38][c] = hex_rgb("#2E2B33")
        lit[38][c] = 0.25

    # Warm flanking memorial lanterns on podium
    for lx in (24, 55):
        grid[35][lx] = hex_rgb("#F59E0B")
        lit[35][lx] = 0.88

    _clear_safe_zones(grid, lit, bg_grid)
    fg_rgb = hex_rgb("#F2EFF7")
    acc_rgb = hex_rgb(accent_hex or "#F59E0B")
    if with_clock:
        stamp_clock_on_grid(grid, lit, time_str, fg_rgb, acc_rgb, start_row=3)

    return _apply_metadata(
        {
            "id": "monolith_vigil",
            "name_zh": "静默纪念碑",
            "name_en": "Silent Monolith Vigil",
            "board_bg": "#0A090C",
            "grid": grid,
            "lit": lit,
            "kicker": "SILENT MONOLITH VIGIL",
            "caption": "静默纪念碑 · 玄武岩柱中长明的两簇琥珀微光，致敬跨越时代的远见与记忆",
            "acc": acc_rgb,
            "fg": fg_rgb,
        },
        kicker,
        caption,
        accent_hex,
    )


# ------------------------------------------------------------------------------
# 10. 光刻晶圆 · Silicon Lithography Wafer (Chips / Compilers / Systems)
# ------------------------------------------------------------------------------
def build_scene_silicon_wafer(
    time_str: str = "02:18",
    with_clock: bool = False,
    kicker: Optional[str] = None,
    caption: Optional[str] = None,
    accent_hex: Optional[str] = None,
) -> Dict[str, Any]:
    bg_ramp = ["#0C1018", "#101622", "#141D2D", "#0D131E"]
    grid, lit = make_blank_board("#0C1018")
    cx0, cy0 = 39.5, 25.0
    bg_grid = [[(12, 16, 24) for _ in range(COLS)] for _ in range(ROWS)]

    for r in range(ROWS):
        for c in range(COLS):
            d = math.hypot((c - cx0) / 40.0, (r - cy0) / 22.0)
            col = quantize_mix(list(reversed(bg_ramp)), min(1.0, d))
            grid[r][c] = col
            bg_grid[r][c] = col

    # Gold/copper micro-bus traces radiating horizontally and vertically from central silicon die
    for r in (18, 22, 28, 32):
        for c in range(8, 28):
            grid[r][c] = hex_rgb("#5A4A2E" if c < 21 else "#9C7A3C")
            lit[r][c] = 0.42 if c < 21 else 0.65
        for c in range(52, 72):
            grid[r][c] = hex_rgb("#9C7A3C" if c < 59 else "#5A4A2E")
            lit[r][c] = 0.65 if c < 59 else 0.42

    # Precision silicon die wafer (rows 15..35, cols 29..50) with checkered photolithography dies
    for r in range(15, 36):
        for c in range(29, 51):
            in_border = r in (15, 35) or c in (29, 50)
            if in_border:
                grid[r][c] = hex_rgb("#94A3B8")
                lit[r][c] = 0.72
            else:
                # 4x4 internal reticle grid
                is_street = ((r - 16) % 5 == 4) or ((c - 30) % 5 == 4)
                if is_street:
                    grid[r][c] = hex_rgb("#1E293B")
                    lit[r][c] = 0.30
                else:
                    ir = (r - 16) // 5
                    ic = (c - 30) // 5
                    if ir in (1, 2) and ic in (1, 2):
                        # Hot compute core tiles
                        is_hot = (r in (23, 24, 26, 27) and c in (37, 38, 41, 42))
                        grid[r][c] = hex_rgb("#FDE68A" if is_hot else "#E09F3E")
                        lit[r][c] = 0.96 if is_hot else 0.82
                    else:
                        # Iridescent silicon lithography sheen
                        sheen = ["#2A4D69", "#3B6E8C", "#4B86A8", "#5FA8C4"][(ir + ic) % 4]
                        grid[r][c] = hex_rgb(sheen)
                        lit[r][c] = 0.66

    _clear_safe_zones(grid, lit, bg_grid)
    fg_rgb = hex_rgb("#F1F5F9")
    acc_rgb = hex_rgb(accent_hex or "#E09F3E")
    if with_clock:
        stamp_clock_on_grid(grid, lit, time_str, fg_rgb, acc_rgb, start_row=3)

    return _apply_metadata(
        {
            "id": "silicon_wafer",
            "name_zh": "光刻晶圆",
            "name_en": "Silicon Lithography Die",
            "board_bg": "#070A0F",
            "grid": grid,
            "lit": lit,
            "kicker": "SILICON LITHOGRAPHY DIE",
            "caption": "光刻晶圆 · 靛蓝纳米硅片与蚀刻金线阵列，记录底层算力与系统的精密脉动",
            "acc": acc_rgb,
            "fg": fg_rgb,
        },
        kicker,
        caption,
        accent_hex,
    )


# ------------------------------------------------------------------------------
# Unified Scene Catalog & Registry (10 Procedural Haute Scenes)
# ------------------------------------------------------------------------------
SCENE_BUILDERS: Dict[str, Callable[..., Dict[str, Any]]] = {
    "prism_cipher": build_scene_prism,
    "fuji_dawn": build_scene_fuji,
    "golden_astrolabe": build_scene_astrolabe,
    "neural_lattice": build_scene_neural_lattice,
    "orbital_horizon": build_scene_orbital_horizon,
    "aurora_magnetosphere": build_scene_aurora,
    "quantum_vault": build_scene_quantum_vault,
    "tidal_cycle": build_scene_tidal_cycle,
    "monolith_vigil": build_scene_monolith_vigil,
    "silicon_wafer": build_scene_silicon_wafer,
}

SCENE_CATALOG: List[Dict[str, Any]] = [
    {
        "id": "prism_cipher",
        "category": "安全与密码",
        "name_zh": "密文色散",
        "name_en": "Post-Quantum Dispersion",
        "fallback_totem_id": "cipher_unlatched",
        "keywords": [
            "post-quantum", "quantum", "cipher", "crypto", "cryptography", "encryption",
            "rsa", "lattice", "prism", "tls", "cloudflare", "zero-day", "key", "security",
        ],
        "palette": {"bg_hex": "#0B0F17", "fg_hex": "#EEF4FF", "accent_hex": "#E65F5C"},
    },
    {
        "id": "quantum_vault",
        "category": "网络与防护",
        "name_zh": "量子晶盾",
        "name_en": "Quantum Lattice Vault",
        "fallback_totem_id": "aegis_shield",
        "keywords": [
            "firewall", "vault", "shield", "defense", "sandbox", "zero-trust", "ebpf",
            "patch", "audit", "vulnerability", "cve", "breach", "network", "infrastructure",
        ],
        "palette": {"bg_hex": "#0A1217", "fg_hex": "#E8F7F9", "accent_hex": "#F59E0B"},
    },
    {
        "id": "neural_lattice",
        "category": "智核与算力",
        "name_zh": "智核晶格",
        "name_en": "Neural Reasoning Lattice",
        "fallback_totem_id": "neural_spark",
        "keywords": [
            "ai", "llm", "model", "models", "open-weight", "inference", "neural", "agent",
            "transformer", "reasoning", "minimax", "qwen", "gemini", "openai", "claude", "thought",
        ],
        "palette": {"bg_hex": "#0A111A", "fg_hex": "#E8F3FA", "accent_hex": "#F4B95A"},
    },
    {
        "id": "silicon_wafer",
        "category": "芯片与系统",
        "name_zh": "光刻晶圆",
        "name_en": "Silicon Lithography Die",
        "fallback_totem_id": "silicon_wafer",
        "keywords": [
            "chip", "silicon", "cpu", "gpu", "wafer", "semiconductor", "compiler", "kernel",
            "linux", "nixos", "rust", "cobol", "laravel", "hardware", "risc", "mac", "apple", "svg",
        ],
        "palette": {"bg_hex": "#0C1018", "fg_hex": "#F1F5F9", "accent_hex": "#E09F3E"},
    },
    {
        "id": "orbital_horizon",
        "category": "太空与探索",
        "name_zh": "深空弧光",
        "name_en": "Orbital Horizon",
        "fallback_totem_id": "ringed_planet",
        "keywords": [
            "space", "orbit", "orbital", "telescope", "rocket", "nasa", "spacex", "moon",
            "mars", "satellite", "galaxy", "astronomy", "exoplanet", "james webb", "star",
        ],
        "palette": {"bg_hex": "#070A12", "fg_hex": "#F1F5F9", "accent_hex": "#F59E0B"},
    },
    {
        "id": "aurora_magnetosphere",
        "category": "气候与能源",
        "name_zh": "极光磁幕",
        "name_en": "Aurora Magnetosphere",
        "fallback_totem_id": "earth_pulse",
        "keywords": [
            "aurora", "climate", "energy", "solar", "fusion", "geomagnetic", "wind",
            "carbon", "grid", "physics", "battery", "clean", "renewable",
        ],
        "palette": {"bg_hex": "#081014", "fg_hex": "#E8FAF3", "accent_hex": "#56D1AF"},
    },
    {
        "id": "tidal_cycle",
        "category": "海洋与生态",
        "name_zh": "潮汐波律",
        "name_en": "Tidal Harmonic Cycle",
        "fallback_totem_id": "polar_iceberg",
        "keywords": [
            "ocean", "sea", "marine", "wave", "tide", "biology", "ecology", "bee",
            "wildlife", "species", "extinction", "mammal", "nature", "forest", "river",
        ],
        "palette": {"bg_hex": "#0A121E", "fg_hex": "#EBF6FC", "accent_hex": "#F4C27A"},
    },
    {
        "id": "golden_astrolabe",
        "category": "财经与价值",
        "name_zh": "时间星盘",
        "name_en": "The Compounding Astrolabe",
        "fallback_totem_id": "compound_steps",
        "keywords": [
            "finance", "compound", "economy", "market", "stock", "investment", "fed",
            "rate", "inflation", "gdp", "treasury", "gold", "bank", "astrolabe",
        ],
        "palette": {"bg_hex": "#12100E", "fg_hex": "#F5ECE0", "accent_hex": "#E8B656"},
    },
    {
        "id": "fuji_dawn",
        "category": "自然与人文",
        "name_zh": "绯霞富士",
        "name_en": "Hokusai Vermilion Dawn",
        "fallback_totem_id": "eclipse_corona",
        "keywords": [
            "dawn", "fuji", "japan", "art", "design", "architecture", "floor plan",
            "culture", "festival", "travel", "mountain", "sunrise", "museum",
        ],
        "palette": {"bg_hex": "#0D1522", "fg_hex": "#F7F3EA", "accent_hex": "#EE7B4D"},
    },
    {
        "id": "monolith_vigil",
        "category": "人文与纪念",
        "name_zh": "静默纪念碑",
        "name_en": "Silent Monolith Vigil",
        "fallback_totem_id": "silent_monolith",
        "keywords": [
            "memorial", "tribute", "history", "philosophy", "vigil", "legacy", "monument",
            "pioneer", "century", "nobel", "humanity", "memory",
        ],
        "palette": {"bg_hex": "#100F12", "fg_hex": "#F2EFF7", "accent_hex": "#F59E0B"},
    },
]

SCENE_META_BY_ID: Dict[str, Dict[str, Any]] = {s["id"]: s for s in SCENE_CATALOG}


_VARIATION_PROFILES: Dict[int, Tuple[RGB, float, RGB, float, str]] = {
    # variant_idx: (tile_tint_rgb, tile_mix, bg_tint_rgb, bg_mix, harmonized_accent_hex)
    1: ((88, 168, 224), 0.22, (10, 18, 30), 0.14, "#5EC8E5"),   # Nocturne Cool
    2: ((236, 168, 92), 0.22, (22, 16, 14), 0.14, "#F0A854"),   # Amber Dusk
    3: ((92, 206, 174), 0.22, (10, 22, 20), 0.14, "#5AD1B2"),   # Jade Mineral
}


def _apply_daily_variation(
    scene: Dict[str, Any],
    variation_seed: str,
    custom_accent_provided: bool = False,
) -> Dict[str, Any]:
    """Deterministically apply mirror flip, curated palette shift, and subtle sky stars from a date seed."""
    digest = hashlib.sha256(variation_seed.encode("utf-8")).digest()
    mirror = (digest[0] & 1) == 1
    variant_idx = digest[1] % 4

    grid = scene["grid"]
    lit = scene["lit"]

    if mirror:
        scene["grid"] = [list(reversed(row)) for row in grid]
        scene["lit"] = [list(reversed(row)) for row in lit]
        grid = scene["grid"]
        lit = scene["lit"]

    orig_bg = hex_rgb(scene["board_bg"])
    profile = _VARIATION_PROFILES.get(variant_idx)
    if profile is not None:
        tint_rgb, tint_frac, bg_tint_rgb, bg_frac, harm_accent_hex = profile
        new_bg = mix(orig_bg, bg_tint_rgb, bg_frac)
        scene["board_bg"] = rgb_hex(new_bg)
        for r in range(ROWS):
            for c in range(COLS):
                lv = lit[r][c]
                if lv >= 0.12:
                    grid[r][c] = mix(grid[r][c], tint_rgb, tint_frac * min(1.0, 0.55 + lv * 0.45))
                elif grid[r][c] == orig_bg:
                    grid[r][c] = new_bg
                else:
                    grid[r][c] = mix(grid[r][c], bg_tint_rgb, bg_frac)
        if not custom_accent_provided:
            scene["acc"] = mix(scene["acc"], hex_rgb(harm_accent_hex), 0.72)

    # Sprinkle 10 deterministic micro-stars in dark upper canvas outside clock safe band (rows 2..10, cols 24..55)
    bg_rgb = hex_rgb(scene["board_bg"])
    star_fg = scene["fg"]
    star_acc = scene["acc"]
    added = 0
    step_idx = 0
    while added < 10 and step_idx < 48:
        h = hashlib.sha256(f"{variation_seed}:star:{step_idx}".encode("utf-8")).digest()
        step_idx += 1
        r = h[0] % 22
        c = h[1] % COLS
        if 2 <= r <= 10 and 24 <= c <= 55:
            continue
        if lit[r][c] <= 0.05:
            star_lv = 0.28 + (h[2] % 19) * 0.01
            star_col = mix(bg_rgb, star_acc if (h[3] % 4 == 0) else star_fg, 0.35 + (h[4] % 20) * 0.015)
            grid[r][c] = star_col
            lit[r][c] = round(star_lv, 3)
            added += 1

    scene["accent_hex"] = rgb_hex(scene["acc"])
    scene["variation_id"] = f"v{variant_idx}_{'m1' if mirror else 'm0'}"
    return scene


def build_scene(
    scene_id: str,
    time_str: str = "02:18",
    with_clock: bool = False,
    kicker: Optional[str] = None,
    caption: Optional[str] = None,
    accent_hex: Optional[str] = None,
    variation_seed: Optional[str] = None,
) -> Dict[str, Any]:
    builder = SCENE_BUILDERS.get(scene_id, build_scene_prism)
    if not variation_seed:
        scene = builder(
            time_str=time_str,
            with_clock=with_clock,
            kicker=kicker,
            caption=caption,
            accent_hex=accent_hex,
        )
        scene.setdefault("accent_hex", rgb_hex(scene["acc"]))
        return scene

    scene = builder(
        time_str=time_str,
        with_clock=False,
        kicker=kicker,
        caption=caption,
        accent_hex=accent_hex,
    )
    _apply_daily_variation(
        scene,
        variation_seed=variation_seed,
        custom_accent_provided=(accent_hex is not None),
    )
    if with_clock:
        stamp_clock_on_grid(scene["grid"], scene["lit"], time_str, scene["fg"], scene["acc"])
    return scene


def keyword_in_text(kw: str, lower_text: str) -> bool:
    """Match keyword with alphanumeric boundaries to prevent 'bee' matching 'been'."""
    pattern = r"(?<![a-z0-9])" + re.escape(kw.lower()) + r"(?![a-z0-9])"
    return re.search(pattern, lower_text) is not None


def match_scene_meta_by_keywords(text: str, exclude_ids: Optional[Set[str]] = None) -> Dict[str, Any]:
    lower = text.lower()
    pool = [item for item in SCENE_CATALOG if not exclude_ids or item["id"] not in exclude_ids]
    if not pool:
        pool = SCENE_CATALOG
    best_score = -1
    best = pool[0]
    for item in pool:
        score = 0
        for kw in item["keywords"]:
            if keyword_in_text(kw, lower):
                score += 4 if "-" in kw or " " in kw else 3
        if score > best_score:
            best_score = score
            best = item
    return best


def export_compact_board(scene_data: Dict[str, Any]) -> Dict[str, Any]:
    """Export 80x45 board into compact palette-indexed format (~12KB) for theme.json."""
    palette_map: Dict[str, int] = {}
    palette_hexes: List[str] = []
    cells: List[List[int]] = []
    lit_rows: List[str] = []

    grid = scene_data["grid"]
    lit = scene_data["lit"]
    for r in range(ROWS):
        row_indices: List[int] = []
        lit_chars: List[str] = []
        for c in range(COLS):
            hx = rgb_hex(grid[r][c])
            idx = palette_map.get(hx)
            if idx is None:
                idx = len(palette_hexes)
                palette_map[hx] = idx
                palette_hexes.append(hx)
            row_indices.append(idx)
            lv = max(0, min(9, int(round(lit[r][c] * 9))))
            lit_chars.append(str(lv))
        cells.append(row_indices)
        lit_rows.append("".join(lit_chars))

    return {
        "cols": COLS,
        "rows": ROWS,
        "board_bg": scene_data["board_bg"],
        "palette_hexes": palette_hexes,
        "cells": cells,
        "lit_rows": lit_rows,
    }


def _load_font(
    candidates: List[str],
    size: int,
    warn_label: Optional[str] = None,
) -> ImageFont.FreeTypeFont | ImageFont.ImageFont:
    for p in candidates:
        if Path(p).exists():
            try:
                return ImageFont.truetype(p, size)
            except Exception:
                continue
    if warn_label:
        print(f"[warn] No matching {warn_label} font found; falling back to PIL default.", file=sys.stderr)
    return ImageFont.load_default()


def render_mosaic_board(
    scene_data: Dict[str, Any],
    out_path: Path,
    width: int = 3840,
    height: int = 2160,
    with_pill: bool = False,
    pill_kicker: Optional[str] = None,
    pill_caption: Optional[str] = None,
) -> Path:
    """
    2x supersampled 80x45 anodized rounded pixel-tile renderer.
    - 3840x2160 -> internal 7680x4320 (pitch=96, gap=16, tile=80, radius=19)
    - 2560x1440 -> internal 5120x2880 (pitch=64, gap=10, tile=54, radius=13)
    """
    ss = 2
    w, h = width * ss, height * ss
    pitch = w // COLS
    gap = max(4, int(round(pitch * 16 / 96)))
    if gap % 2 == 1:
        gap += 1
    tile = pitch - gap
    radius = max(2, int(round(tile * 0.24)))

    board_bg = hex_rgb(scene_data["board_bg"])
    img = Image.new("RGBA", (w, h), (*board_bg, 255))

    grid = scene_data["grid"]
    lit = scene_data["lit"]

    sprite_cache: Dict[Tuple[RGB, bool], Image.Image] = {}
    rounded_mask = Image.new("L", (tile, tile), 0)
    ImageDraw.Draw(rounded_mask).rounded_rectangle([0, 0, tile - 1, tile - 1], radius=radius, fill=255)

    def get_tile(rgb: RGB, is_lit: bool) -> Image.Image:
        key = (rgb, is_lit)
        cached = sprite_cache.get(key)
        if cached is not None:
            return cached

        top_c = mix(rgb, (255, 255, 255), 0.13 if is_lit else 0.05)
        bot_c = mix(rgb, (0, 0, 0), 0.14 if is_lit else 0.08)

        # Fast 1px vertical gradient strip stretched horizontally via NEAREST
        strip = Image.new("RGBA", (1, tile), (0, 0, 0, 0))
        spx = strip.load()
        denom = max(1, tile - 1)
        for y in range(tile):
            c = mix(top_c, bot_c, y / denom)
            spx[0, y] = (*c, 255)
        grad = strip.resize((tile, tile), Image.Resampling.NEAREST)

        spr = Image.new("RGBA", (tile, tile), (0, 0, 0, 0))
        spr.paste(grad, (0, 0), rounded_mask)
        rim_w = max(1, tile // 30)
        rim_layer = Image.new("RGBA", (tile, tile), (0, 0, 0, 0))
        ImageDraw.Draw(rim_layer).rounded_rectangle(
            [1, 1, tile - 2, tile - 2],
            radius=max(1, radius - 1),
            outline=(255, 255, 255, 44 if is_lit else 15),
            width=rim_w,
        )
        spr = Image.alpha_composite(spr, rim_layer)
        sprite_cache[key] = spr
        return spr

    # Downscaled glow layer (1920x1080) for crisp & fast Gaussian diffuse halo
    gw, gh = 1920, 1080
    glow_small = Image.new("RGBA", (gw, gh), (0, 0, 0, 0))
    gdraw = ImageDraw.Draw(glow_small)
    scale_gx = gw / float(w)
    scale_gy = gh / float(h)

    x_offset = (w - COLS * pitch) // 2
    y_offset = (h - ROWS * pitch) // 2

    for r in range(ROWS):
        y0 = y_offset + r * pitch + gap // 2
        for c in range(COLS):
            x0 = x_offset + c * pitch + gap // 2
            rgb = grid[r][c]
            lval = lit[r][c]
            img.paste(get_tile(rgb, lval > 0.3), (x0, y0), rounded_mask)
            if lval >= 0.85:
                cx = (x0 + tile / 2.0) * scale_gx
                cy = (y0 + tile / 2.0) * scale_gy
                rr = tile * 0.92 * scale_gx
                gdraw.ellipse([cx - rr, cy - rr, cx + rr, cy + rr], fill=(*rgb, 26))

    glow_small = glow_small.filter(ImageFilter.GaussianBlur(radius=14))
    glow_full = glow_small.resize((w, h), Image.Resampling.BILINEAR)
    img = Image.alpha_composite(img, glow_full)

    if with_pill:
        scale_h = h / 2880.0
        kicker_size = max(16, int(round(25 * scale_h)))
        sub_size = max(20, int(round(34 * scale_h)))

        kicker_candidates = [
            "/System/Library/Fonts/SFNS.ttf",
            "/System/Library/Fonts/Supplemental/Arial Bold.ttf",
            "/usr/share/fonts/truetype/dejavu/DejaVuSans-Bold.ttf",
            "/usr/share/fonts/truetype/liberation/LiberationSans-Bold.ttf",
        ]
        sub_candidates = [
            "/System/Library/Fonts/Hiragino Sans GB.ttc",
            "/System/Library/Fonts/STHeiti Medium.ttc",
            "/usr/share/fonts/opentype/noto/NotoSansCJK-Regular.ttc",
            "/usr/share/fonts/opentype/noto/NotoSansCJK-Medium.ttc",
            "/usr/share/fonts/truetype/noto/NotoSansCJK-Regular.ttc",
            "/usr/share/fonts/truetype/noto/NotoSansSC-Regular.otf",
            "/usr/share/fonts/opentype/noto/NotoSansSC-Regular.otf",
        ]
        f_kicker = _load_font(kicker_candidates, kicker_size, warn_label="kicker")
        f_sub = _load_font(sub_candidates, sub_size, warn_label="CJK subtitle")

        kicker_raw = pill_kicker or scene_data["kicker"]
        caption_raw = pill_caption or scene_data["caption"]
        spaced_k = " ".join(list(kicker_raw))

        draw = ImageDraw.Draw(img)
        kb = draw.textbbox((0, 0), spaced_k, font=f_kicker)
        sb = draw.textbbox((0, 0), caption_raw, font=f_sub)
        max_text_w = int(w * 0.80)

        # Shrink kicker & subtitle gently if needed so pill never overflows 86% canvas width
        while (kb[2] - kb[0]) > max_text_w and kicker_size > 12:
            kicker_size = max(12, int(kicker_size * 0.9))
            f_kicker = _load_font(kicker_candidates, kicker_size)
            kb = draw.textbbox((0, 0), spaced_k, font=f_kicker)

        while (sb[2] - sb[0]) > max_text_w and sub_size > 18:
            sub_size = max(18, int(sub_size * 0.9))
            f_sub = _load_font(sub_candidates, sub_size)
            sb = draw.textbbox((0, 0), caption_raw, font=f_sub)

        pill_pad = int(round(110 * scale_h))
        pill_w = min(int(w * 0.86), max(kb[2] - kb[0], sb[2] - sb[0]) + pill_pad)
        pill_h = int(round(122 * scale_h))
        pill_x = (w - pill_w) // 2
        pill_y = h - int(round(166 * scale_h))

        pill_layer = Image.new("RGBA", (w, h), (0, 0, 0, 0))
        ImageDraw.Draw(pill_layer).rounded_rectangle(
            [pill_x, pill_y, pill_x + pill_w, pill_y + pill_h],
            radius=pill_h // 2,
            fill=(*board_bg, 224),
            outline=(255, 255, 255, 34),
            width=max(1, int(round(2 * scale_h))),
        )
        img = Image.alpha_composite(img, pill_layer)
        draw = ImageDraw.Draw(img)
        draw.text(
            ((w - (kb[2] - kb[0])) // 2, pill_y + int(round(20 * scale_h))),
            spaced_k,
            font=f_kicker,
            fill=(*scene_data["acc"], 245),
        )
        draw.text(
            ((w - (sb[2] - sb[0])) // 2, pill_y + int(round(58 * scale_h))),
            caption_raw,
            font=f_sub,
            fill=(*scene_data["fg"], 232),
        )

    out_path.parent.mkdir(parents=True, exist_ok=True)
    final = img.convert("RGB").resize((width, height), Image.Resampling.LANCZOS)
    final.save(out_path, format="PNG", optimize=True)
    return out_path


if __name__ == "__main__":
    import argparse

    parser = argparse.ArgumentParser(description="Render an 80x45 DailyPulse mosaic scene")
    parser.add_argument("--scene-id", default="prism_cipher", choices=list(SCENE_BUILDERS.keys()))
    parser.add_argument("--out", default="dist/mosaic_preview.png")
    parser.add_argument("--width", type=int, default=2560)
    parser.add_argument("--height", type=int, default=1440)
    parser.add_argument("--clock", action="store_true")
    parser.add_argument("--pill", action="store_true")
    parser.add_argument("--time-str", default=dt.datetime.now().strftime("%H:%M"))
    args = parser.parse_args()

    sc = build_scene(args.scene_id, time_str=args.time_str, with_clock=args.clock)
    render_mosaic_board(sc, Path(args.out), width=args.width, height=args.height, with_pill=args.pill)
    print(f"[ok] Rendered {args.scene_id} -> {args.out}")
