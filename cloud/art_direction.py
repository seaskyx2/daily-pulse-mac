#!/usr/bin/env python3
"""
DailyPulse Art Direction Engine
===============================
The LLM acts as an *art director*: every day it returns a small, enumerated
art-direction brief (palette family, light, composition, density, mirror).
This module validates that brief, fills gaps deterministically from a seeded
"daily creative brief", and applies it to an 80x45 scene grid inside strict
aesthetic guardrails (low saturation, controlled contrast, crisp grid shifts).

Every day therefore looks different, but always within one coherent house style.
"""

from __future__ import annotations

import datetime as dt
import hashlib
import math
from typing import Any, Dict, Iterable, List, Optional, Sequence, Set, Tuple

RGB = Tuple[int, int, int]
COLS, ROWS = 80, 45

# ------------------------------------------------------------------------------
# Curated house palette families (all low-saturation, museum-grade)
# ------------------------------------------------------------------------------
PALETTE_FAMILIES: Dict[str, Dict[str, Any]] = {
    "ink_jade": {
        "name_zh": "墨玉", "bg": "#0A1412", "tint": (110, 196, 170),
        "accent": "#6FD3B8", "fg": "#EAF5F1", "strength": 0.56,
    },
    "nocturne_indigo": {
        "name_zh": "夜蓝", "bg": "#0A0F1E", "tint": (124, 152, 228),
        "accent": "#8FB4FF", "fg": "#EEF2FF", "strength": 0.54,
    },
    "dusk_amber": {
        "name_zh": "暮琥珀", "bg": "#15100C", "tint": (230, 170, 104),
        "accent": "#F0A854", "fg": "#F7EFE4", "strength": 0.56,
    },
    "porcelain_celadon": {
        "name_zh": "汝窑天青", "bg": "#0E1617", "tint": (160, 205, 200),
        "accent": "#9ED9CF", "fg": "#F1F7F6", "strength": 0.58,
    },
    "vermilion_lacquer": {
        "name_zh": "朱砂漆", "bg": "#160C0C", "tint": (214, 112, 92),
        "accent": "#E8644A", "fg": "#F8EEEA", "strength": 0.52,
    },
    "bronze_patina": {
        "name_zh": "古铜", "bg": "#12110D", "tint": (196, 170, 112),
        "accent": "#D9B36A", "fg": "#F4EFE3", "strength": 0.56,
    },
    "glacier_mist": {
        "name_zh": "冰川雾", "bg": "#0D1216", "tint": (184, 204, 220),
        "accent": "#BFD8EA", "fg": "#F3F7FA", "strength": 0.54,
    },
    "plum_twilight": {
        "name_zh": "紫暮", "bg": "#120D17", "tint": (176, 142, 210),
        "accent": "#C79BF0", "fg": "#F4EFF8", "strength": 0.52,
    },
    "gallery_original": {
        "name_zh": "原作色", "bg": "", "tint": (0, 0, 0),
        "accent": "", "fg": "", "strength": 0.0,
    },
}

LIGHTS: Dict[str, str] = {
    "dawn": "黎明 · 地平线下缘微暖",
    "dusk": "黄昏 · 中下部一线余晖",
    "moonlit": "月夜 · 天顶微冷清辉",
    "mist": "薄雾 · 整体抬升、对比柔和",
    "clear": "晴夜 · 干净暗场与四角暗角",
}

COMPOSITIONS: Dict[str, str] = {
    "center": "居中对称 · 纪念碑式",
    "left_third": "左三分 · 右侧大留白",
    "right_third": "右三分 · 左侧大留白",
}

DENSITIES: Dict[str, int] = {"sparse": 5, "balanced": 11, "rich": 18}

# Subjects that float in space can be re-composed; landscapes stay anchored to their horizon.
FLOATING_SCENES: Set[str] = {"prism_cipher", "quantum_vault", "neural_lattice", "silicon_wafer", "golden_astrolabe"}
# Only scenes with an actual sky receive starlight.
SKY_SCENES: Set[str] = {"orbital_horizon", "aurora_magnetosphere", "tidal_cycle", "golden_astrolabe", "fuji_dawn", "monolith_vigil"}
# Scenes whose signature colours must survive retinting (spectrum, vermilion sun).
TINT_CAP: Dict[str, float] = {
    "prism_cipher": 0.45, "fuji_dawn": 0.7, "aurora_magnetosphere": 0.75,
    "neural_lattice": 1.5, "quantum_vault": 1.35, "silicon_wafer": 1.35,
}

SOLAR_TERMS: Sequence[Tuple[int, int, str]] = (
    (1, 5, "小寒"), (1, 20, "大寒"), (2, 4, "立春"), (2, 19, "雨水"), (3, 5, "惊蛰"), (3, 20, "春分"),
    (4, 4, "清明"), (4, 20, "谷雨"), (5, 5, "立夏"), (5, 21, "小满"), (6, 5, "芒种"), (6, 21, "夏至"),
    (7, 7, "小暑"), (7, 22, "大暑"), (8, 7, "立秋"), (8, 23, "处暑"), (9, 7, "白露"), (9, 23, "秋分"),
    (10, 8, "寒露"), (10, 23, "霜降"), (11, 7, "立冬"), (11, 22, "小雪"), (12, 7, "大雪"), (12, 21, "冬至"),
)

SEASON_LIGHTS: Dict[str, Sequence[str]] = {
    "冬": ("moonlit", "mist", "clear"),
    "春": ("dawn", "mist", "clear"),
    "夏": ("dusk", "clear", "moonlit"),
    "秋": ("dusk", "moonlit", "mist"),
}

IMAGERY_POOL: Sequence[str] = (
    "霜", "潮", "灯", "砚", "铜", "雾", "雪", "弦", "星", "帆", "桥", "钟", "苔", "烛", "瓷",
    "河", "岸", "风", "云", "松", "石", "羽", "镜", "沙", "汐", "灰烬", "晨钟", "远山", "微光", "长夜",
)

MATERIALS: Sequence[str] = ("阳极氧化铝", "汝窑瓷釉", "宣纸纤维", "黄铜蚀刻", "玄武岩", "磨砂玻璃")


# ------------------------------------------------------------------------------
# Small colour helpers (kept local to avoid circular imports)
# ------------------------------------------------------------------------------
def _hex_rgb(h: str) -> RGB:
    h = (h or "").strip().lstrip("#")
    if len(h) != 6:
        return (12, 17, 27)
    try:
        return (int(h[0:2], 16), int(h[2:4], 16), int(h[4:6], 16))
    except ValueError:
        return (12, 17, 27)


def _rgb_hex(rgb: RGB) -> str:
    return f"#{rgb[0]:02X}{rgb[1]:02X}{rgb[2]:02X}"


def _mix(c1: RGB, c2: RGB, t: float) -> RGB:
    t = max(0.0, min(1.0, t))
    return (
        int(round(c1[0] * (1.0 - t) + c2[0] * t)),
        int(round(c1[1] * (1.0 - t) + c2[1] * t)),
        int(round(c1[2] * (1.0 - t) + c2[2] * t)),
    )


def _lum(rgb: RGB) -> float:
    return (0.2126 * rgb[0] + 0.7152 * rgb[1] + 0.0722 * rgb[2]) / 255.0


def _match_luminance(tint: RGB, target_lum: float, fg: RGB) -> RGB:
    """Return a colour with the family hue but the original tile's luminance (keeps contrast intact)."""
    lt = _lum(tint)
    if lt < 1e-3:
        return tint
    k = target_lum / lt
    scaled = (min(255, int(round(tint[0] * k))), min(255, int(round(tint[1] * k))), min(255, int(round(tint[2] * k))))
    deficit = target_lum - _lum(scaled)
    if deficit > 0.01:
        scaled = _mix(scaled, fg, min(1.0, deficit * 2.5))
    return scaled


def _digest(*parts: str) -> bytes:
    return hashlib.sha256(":".join(parts).encode("utf-8")).digest()


# ------------------------------------------------------------------------------
# Daily creative brief (seeded, deterministic) + validation
# ------------------------------------------------------------------------------
def solar_term_for(date_str: str) -> Tuple[str, str]:
    try:
        d = dt.date.fromisoformat(date_str)
    except ValueError:
        d = dt.date.today()
    term = SOLAR_TERMS[-1][2]
    for m, day, name in SOLAR_TERMS:
        if (d.month, d.day) >= (m, day):
            term = name
    season = {12: "冬", 1: "冬", 2: "冬", 3: "春", 4: "春", 5: "春", 6: "夏", 7: "夏", 8: "夏"}.get(d.month, "秋")
    return season, term


def _recent_values(recent: Iterable[Dict[str, Any]], key: str, days: int) -> List[str]:
    out: List[str] = []
    for item in list(recent)[:days]:
        ad = item.get("art_direction") if isinstance(item, dict) else None
        allowed = {"palette_family": PALETTE_FAMILIES, "light": LIGHTS, "composition": COMPOSITIONS}.get(key, {})
        if isinstance(ad, dict) and isinstance(ad.get(key), str) and ad[key] in allowed:
            out.append(ad[key])
    return out


def build_creative_brief(date_str: str, scene_id: str = "", recent: Optional[List[Dict[str, Any]]] = None) -> Dict[str, Any]:
    """Seeded daily constraints that push variety while staying on-style."""
    recent = recent or []
    season, term = solar_term_for(date_str)
    digest = _digest(date_str, "brief")

    avoid_palettes = set(_recent_values(recent, "palette_family", 3))
    palette_pool = [p for p in PALETTE_FAMILIES if p != "gallery_original" and p not in avoid_palettes]
    if not palette_pool:
        palette_pool = [p for p in PALETTE_FAMILIES if p != "gallery_original"]
    start = digest[0] % len(palette_pool)
    suggested_palettes = [palette_pool[(start + i * 3) % len(palette_pool)] for i in range(3)]
    suggested_palettes = list(dict.fromkeys(suggested_palettes))

    avoid_lights = set(_recent_values(recent, "light", 2))
    light_pool = [l for l in SEASON_LIGHTS.get(season, tuple(LIGHTS)) if l not in avoid_lights] or list(LIGHTS)
    suggested_light = light_pool[digest[1] % len(light_pool)]

    avoid_comp = set(_recent_values(recent, "composition", 1))
    comp_pool = [c for c in COMPOSITIONS if c not in avoid_comp] or list(COMPOSITIONS)
    suggested_comp = comp_pool[digest[2] % len(comp_pool)]

    imagery = [IMAGERY_POOL[(digest[3 + i] + i * 7) % len(IMAGERY_POOL)] for i in range(3)]
    material = MATERIALS[digest[6] % len(MATERIALS)]
    density = list(DENSITIES)[digest[7] % len(DENSITIES)]

    return {
        "season": season,
        "solar_term": term,
        "suggested_palettes": suggested_palettes,
        "suggested_light": suggested_light,
        "suggested_composition": suggested_comp,
        "suggested_density": density,
        "imagery": list(dict.fromkeys(imagery)),
        "material": material,
        "mirror": bool(digest[8] & 1),
        "avoid_palettes": sorted(avoid_palettes),
    }


def default_art_direction(brief: Dict[str, Any]) -> Dict[str, Any]:
    return {
        "palette_family": brief["suggested_palettes"][0],
        "light": brief["suggested_light"],
        "composition": brief["suggested_composition"],
        "density": brief["suggested_density"],
        "mirror": bool(brief.get("mirror", False)),
        "material_note": brief.get("material", ""),
    }


def validate_art_direction(raw: Any, brief: Dict[str, Any]) -> Dict[str, Any]:
    """Clamp LLM output into the enumerated house style; fill gaps from the brief."""
    base = default_art_direction(brief)
    if not isinstance(raw, dict):
        return base
    out = dict(base)
    pf = raw.get("palette_family")
    if isinstance(pf, str) and pf in PALETTE_FAMILIES and pf not in set(brief.get("avoid_palettes", [])):
        out["palette_family"] = pf
    lt = raw.get("light")
    if isinstance(lt, str) and lt in LIGHTS:
        out["light"] = lt
    cp = raw.get("composition")
    if isinstance(cp, str) and cp in COMPOSITIONS:
        out["composition"] = cp
    dn = raw.get("density")
    if isinstance(dn, str) and dn in DENSITIES:
        out["density"] = dn
    if isinstance(raw.get("mirror"), bool):
        out["mirror"] = raw["mirror"]
    note = raw.get("material_note")
    if isinstance(note, str):
        cleaned = "".join(ch for ch in note if ch.isprintable()).strip()[:24]
        if cleaned:
            out["material_note"] = cleaned
    return out


def art_direction_id(ad: Dict[str, Any]) -> str:
    return f"{ad['palette_family']}_{ad['light']}_{ad['composition']}_m{1 if ad.get('mirror') else 0}"


# ------------------------------------------------------------------------------
# Applying the art direction to an 80x45 scene grid
# ------------------------------------------------------------------------------
def _subject_bbox(lit: List[List[float]], threshold: float = 0.3) -> Optional[Tuple[int, int, int, int]]:
    rows = [r for r in range(ROWS) if any(lit[r][c] >= threshold for c in range(COLS))]
    cols = [c for c in range(COLS) if any(lit[r][c] >= threshold for r in range(ROWS))]
    if not rows or not cols:
        return None
    return rows[0], rows[-1], cols[0], cols[-1]


def _shift(grid: List[List[RGB]], lit: List[List[float]], dr: int, dc: int, fill: RGB) -> None:
    if dr == 0 and dc == 0:
        return
    src_g = [row[:] for row in grid]
    src_l = [row[:] for row in lit]
    for r in range(ROWS):
        for c in range(COLS):
            sr, sc = r - dr, c - dc
            if 0 <= sr < ROWS and 0 <= sc < COLS:
                grid[r][c] = src_g[sr][sc]
                lit[r][c] = src_l[sr][sc]
            else:
                grid[r][c] = fill
                lit[r][c] = 0.0


def _light_background(bg: RGB, light: str, r: int, c: int) -> RGB:
    t = r / float(ROWS - 1)
    radial = min(1.0, math.hypot((c - 39.5) / 46.0, (r - 22.0) / 28.0))
    base = _mix(bg, (0, 0, 0), 0.30 * radial)
    if light == "dawn":
        return _mix(_mix(base, (0, 0, 0), 0.18 * (1 - t)), (236, 170, 122), 0.13 * (t ** 1.8))
    if light == "dusk":
        band = math.exp(-((r - 31.0) / 7.5) ** 2)
        return _mix(base, (226, 138, 98), 0.12 * band)
    if light == "moonlit":
        return _mix(base, (150, 176, 222), 0.08 * (1 - t) ** 1.4)
    if light == "mist":
        return _mix(base, (150, 160, 172), 0.07 + 0.05 * t)
    return base


def apply_art_direction(
    scene: Dict[str, Any],
    ad: Dict[str, Any],
    seed: str,
    tint_cap_override: Optional[float] = None,
) -> Dict[str, Any]:
    """Mutate scene in-place according to a validated art direction."""
    ad = {
        "palette_family": ad.get("palette_family", "gallery_original") if isinstance(ad, dict) else "gallery_original",
        "light": ad.get("light", "clear") if isinstance(ad, dict) else "clear",
        "composition": ad.get("composition", "center") if isinstance(ad, dict) else "center",
        "density": ad.get("density", "balanced") if isinstance(ad, dict) else "balanced",
        "mirror": bool(ad.get("mirror", False)) if isinstance(ad, dict) else False,
        "material_note": ad.get("material_note", "") if isinstance(ad, dict) else "",
    }
    if ad["palette_family"] not in PALETTE_FAMILIES:
        ad["palette_family"] = "gallery_original"
    if ad["light"] not in LIGHTS:
        ad["light"] = "clear"
    if ad["composition"] not in COMPOSITIONS:
        ad["composition"] = "center"
    if ad["density"] not in DENSITIES:
        ad["density"] = "balanced"

    sid = scene.get("id", "")
    grid: List[List[RGB]] = scene["grid"]
    lit: List[List[float]] = scene["lit"]
    family = PALETTE_FAMILIES.get(ad["palette_family"], PALETTE_FAMILIES["gallery_original"])
    orig_board = _hex_rgb(scene["board_bg"])

    # 1. Mirror first (never applied to the clock — clocks are stamped afterwards),
    #    so subsequent left_third / right_third shifts always land on the requested side.
    if ad.get("mirror"):
        scene["grid"] = grid = [list(reversed(row)) for row in grid]
        scene["lit"] = lit = [list(reversed(row)) for row in lit]

    # 2. Re-compose floating subjects onto the optical centre / thirds with crisp integer shifts
    if sid in FLOATING_SCENES:
        bbox = _subject_bbox(lit)
        if bbox:
            r0, r1, c0, c1 = bbox
            cur_r = (r0 + r1) / 2.0
            cur_c = (c0 + c1) / 2.0
            target_r = 21.5
            narrow = (c1 - c0) < 36  # thirds only read as intentional when the subject is narrow
            target_c = {"left_third": 39.5 - 12.0, "right_third": 39.5 + 12.0}.get(ad["composition"], 39.5) if narrow else 39.5
            dr = int(round(target_r - cur_r))
            dc = int(round(target_c - cur_c))
            dr = max(-(r0 - 2), min(dr, (ROWS - 3) - r1))
            dc = max(-(c0 - 2), min(dc, (COLS - 3) - c1))
            _shift(grid, lit, dr, dc, orig_board)

    # 3. Palette family retint + light-shaped background field
    if family["strength"] > 0:
        bg = _hex_rgb(family["bg"])
        tint = family["tint"]
        fg = _hex_rgb(family["fg"])
        cap = tint_cap_override if tint_cap_override is not None else TINT_CAP.get(sid, 1.0)
        strength = min(0.88, family["strength"] * cap)
        mist = ad["light"] == "mist"
        for r in range(ROWS):
            for c in range(COLS):
                lv = lit[r][c]
                if lv < 0.12:
                    grid[r][c] = _light_background(bg, ad["light"], r, c)
                    continue
                rgb = grid[r][c]
                target = _match_luminance(tint, _lum(rgb), fg)
                out = _mix(rgb, target, strength * (0.6 + 0.4 * min(1.0, lv)))
                if lv < 0.22:
                    # atmospheric cells (dawn sky, still water) breathe with today's light and wall tone
                    out = _mix(out, _mix(_light_background(bg, ad["light"], r, c), out, 0.35), 0.5)
                if mist:
                    out = _mix(out, _light_background(bg, "mist", r, c), 0.10)
                grid[r][c] = out
        scene["board_bg"] = _rgb_hex(_mix(bg, (0, 0, 0), 0.35))
        scene["acc"] = _hex_rgb(family["accent"])
        scene["fg"] = fg
        scene["palette_bg_hex"] = family["bg"]
    else:
        for r in range(ROWS):
            for c in range(COLS):
                if lit[r][c] < 0.12:
                    grid[r][c] = _light_background(_mix(orig_board, grid[r][c], 0.6), ad["light"], r, c)
        scene["palette_bg_hex"] = scene["board_bg"]

    # 4. Starlight only for scenes that actually have a sky
    if sid in SKY_SCENES:
        count = DENSITIES.get(ad["density"], 11)
        sky_limit = 44 if sid == "golden_astrolabe" else 24
        star_fg = scene.get("fg", (238, 242, 250))
        star_acc = scene.get("acc", (230, 95, 92))
        added, step = 0, 0
        while added < count and step < count * 8:
            h = _digest(seed, "star", str(step))
            step += 1
            r = h[0] % sky_limit
            c = h[1] % COLS
            neighbourhood = [
                lit[rr][cc]
                for rr in range(max(0, r - 1), min(ROWS, r + 2))
                for cc in range(max(0, c - 1), min(COLS, c + 2))
            ]
            if max(neighbourhood) > 0.2:
                continue
            base_bg = grid[r][c]
            grid[r][c] = _mix(base_bg, star_acc if h[3] % 5 == 0 else star_fg, 0.32 + (h[4] % 20) * 0.016)
            lit[r][c] = round(0.26 + (h[2] % 16) * 0.01, 3)
            added += 1

    scene["accent_hex"] = _rgb_hex(scene["acc"])
    scene["art_direction"] = dict(ad)
    scene["variation_id"] = art_direction_id(ad)
    return scene
