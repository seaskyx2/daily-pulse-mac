#!/usr/bin/env python3
"""
DailyPulse Composable Kinetic Pixel Stage Engine (v1.1+)
========================================================
Replaces fixed preset scene templates with a 20-primitive declarative scene-graph
DSL (`scene_spec`). Every day, the LLM acts as a stage director—composing 3..6
parameterized kinetic primitives tailored to today's global story.

Both Python (`t=0` for 4K static wallpaper) and macOS Swift (`30 FPS` live
screensaver) interpret the exact same `scene_spec` JSON with identical z-ordering,
horizon snapping, clock safe-zone protection, and house `art_direction` palettes.
"""

from __future__ import annotations

import hashlib
import math
import re
from typing import Any, Dict, List, Optional, Sequence, Set, Tuple

import art_direction as AD

COLS, ROWS = 80, 45
RGB = Tuple[int, int, int]

PRIMITIVE_Z_BAND: Dict[str, int] = {
    # Band 0: Backdrop (exactly 1)
    "sky_gradient": 0,
    "radial_field": 0,
    # Band 1: High sky & celestial
    "starfield": 1,
    "celestial_body": 1,
    "aurora_curtain": 1,
    "cloud_bands": 1,
    "planetary_limb": 1,
    # Band 2: Horizon, terrain & structures
    "mountain_range": 2,
    "city_skyline": 2,
    "monolith_structure": 2,
    "bridge_span": 2,
    "perspective_grid": 2,
    # Band 3: Reflective water plane (mirrors bands 0..2 above horizon)
    "water_plane": 3,
    # Band 4: Foreground kinetic actors & instruments
    "orbit_arc": 4,
    "concentric_rings": 4,
    "network_graph": 4,
    "data_streams": 4,
    "drifting_vessel": 4,
    # Band 5: Weather particles & wildlife
    "weather_particles": 5,
    "flocking_birds": 5,
}

ALLOWED_PRIMITIVES: Set[str] = set(PRIMITIVE_Z_BAND.keys())

PRIMITIVE_CATALOG_PROMPT = """AVAILABLE KINETIC PIXEL PRIMITIVES (pick 3 to 6 complementary layers; engine auto-sorts depth & snaps water reflections):
- sky_gradient: {"type":"sky_gradient", "style":"night|dawn|dusk|abyss|zenith", "horizon_row":24..36}
- radial_field: {"type":"radial_field", "cx":24..56, "cy":18..28, "radius":22..42} (studio/chamber backdrop for abstract tech, math, chips, physics)
- starfield: {"type":"starfield", "density":"sparse|balanced|rich", "max_row":18..40}
- celestial_body: {"type":"celestial_body", "kind":"sun|crescent_moon|full_moon|eclipse|ringed_planet", "cx":14..66, "cy":8..24, "radius":3.0..6.8}
- aurora_curtain: {"type":"aurora_curtain", "base_row":18..25, "height":6..12, "waves":1..3, "speed":0.6..1.5}
- cloud_bands: {"type":"cloud_bands", "count":2..4, "min_row":13..20, "max_row":22..31, "speed":0.7..1.8}
- planetary_limb: {"type":"planetary_limb", "cx":24..56, "apex_row":23..30, "curvature":34..48, "sun_offset":-14..14}
- mountain_range: {"type":"mountain_range", "style":"fuji|alpine|jagged_ice|rolling", "peaks":1..4, "main_col":18..62, "peak_row":12..23, "base_row":28..36, "snow_line":0.0..0.42}
- city_skyline: {"type":"city_skyline", "col_start":6..22, "col_end":58..74, "base_row":28..37, "max_height":6..13, "density":0.3..0.7}
- monolith_structure: {"type":"monolith_structure", "kind":"lighthouse|obelisk|launch_tower|torii_gate", "col":16..64, "top_row":14..21, "base_row":28..38, "beacon":true|false}
- bridge_span: {"type":"bridge_span", "row":25..34, "col_start":6..18, "col_end":62..74, "towers":1..2, "train":true|false}
- perspective_grid: {"type":"perspective_grid", "horizon_row":27..34, "pulse_speed":0.7..1.6}
- water_plane: {"type":"water_plane", "horizon_row":25..36, "style":"still_lake|ocean_waves|ice_floes", "wave_speed":0.6..1.6} (automatically reflects sky, sun/moon, mountains, skyline, bridge & lighthouse!)
- orbit_arc: {"type":"orbit_arc", "col_start":10..26, "col_end":54..70, "base_row":22..35, "arch_height":5..13, "actor":"probe|comet|landing_booster"}
- concentric_rings: {"type":"concentric_rings", "cx":26..54, "cy":22..27, "rings":2..3, "outer_radius":8.0..11.5, "spin_speed":0.3..1.2, "core_glow":true|false}
- network_graph: {"type":"network_graph", "layers":3..5, "span":36..56, "center_row":24..26, "pulse_speed":0.8..1.6}
- data_streams: {"type":"data_streams", "mode":"prism_dispersion|inward_beams|horizontal_lanes|vertical_matrix", "center_row":22..27, "lanes":3..7, "speed":4.5..9.0}
- drifting_vessel: {"type":"drifting_vessel", "kind":"sailboat|icebreaker|cargo", "row":28..38, "direction":1|-1, "searchlight":true|false}
- weather_particles: {"type":"weather_particles", "kind":"rain|snow|rising_embers|fireflies|shooting_stars", "intensity":"light|medium|rich", "wind":-0.6..0.6}
- flocking_birds: {"type":"flocking_birds", "row":14..22, "count":2..4, "direction":1|-1}"""


# ------------------------------------------------------------------------------
# Math, Hashing & Colour Utilities
# ------------------------------------------------------------------------------
def hex_rgb(h: str, fallback: RGB = (11, 15, 23)) -> RGB:
    s = (h or "").strip().lstrip("#")
    if len(s) != 6:
        return fallback
    try:
        return (int(s[0:2], 16), int(s[2:4], 16), int(s[4:6], 16))
    except ValueError:
        return fallback


def rgb_hex(rgb: RGB) -> str:
    return f"#{max(0, min(255, rgb[0])):02X}{max(0, min(255, rgb[1])):02X}{max(0, min(255, rgb[2])):02X}"


def mix(c1: RGB, c2: RGB, t: float) -> RGB:
    k = max(0.0, min(1.0, float(t)))
    inv = 1.0 - k
    return (
        int(round(c1[0] * inv + c2[0] * k)),
        int(round(c1[1] * inv + c2[1] * k)),
        int(round(c1[2] * inv + c2[2] * k)),
    )


def quantize_mix(hexes: Sequence[str], t: float) -> RGB:
    if not hexes:
        return (11, 15, 23)
    k = max(0.0, min(0.9999, float(t)))
    return hex_rgb(hexes[int(k * len(hexes))])


def pos_mod(a: float, m: float) -> float:
    if m <= 0:
        return 0.0
    r = math.fmod(a, m)
    return r + m if r < 0 else r


def hash_unit(seed: int) -> float:
    x = ((seed & 0xFFFFFFFFFFFFFFFF) * 0x9E3779B97F4A7C15) & 0xFFFFFFFFFFFFFFFF
    x = ((x ^ (x >> 30)) * 0xBF58476D1CE4E5B9) & 0xFFFFFFFFFFFFFFFF
    x = ((x ^ (x >> 27)) * 0x94D049BB133111EB) & 0xFFFFFFFFFFFFFFFF
    x = (x ^ (x >> 31)) & 0xFFFFFFFFFFFFFFFF
    return (x & 0xFFFF) / 65535.0


def djb2_seed(text: str) -> int:
    h = 5381
    for ch in text:
        h = (((h << 5) + h) + ord(ch)) & 0x7FFFFFFF
    return h


def _clamp_int(val: Any, default: int, lo: int, hi: int) -> int:
    if isinstance(val, bool):
        return default
    try:
        v = int(round(float(val)))
    except (TypeError, ValueError, OverflowError):
        return default
    return max(lo, min(hi, v))


def _clamp_float(val: Any, default: float, lo: float, hi: float) -> float:
    if isinstance(val, bool):
        return default
    try:
        v = float(val)
        if not math.isfinite(v):
            return default
    except (TypeError, ValueError, OverflowError):
        return default
    return max(lo, min(hi, v))


def _clamp_enum(val: Any, allowed: Sequence[str], default: str) -> str:
    return val if isinstance(val, str) and val in allowed else default


def _clamp_bool(val: Any, default: bool = False) -> bool:
    if isinstance(val, bool):
        return val
    return default


# ------------------------------------------------------------------------------
# Validation, Auto-Horizon Snapping & Composition Guard
# ------------------------------------------------------------------------------
def _sanitize_layer(raw: Any) -> Optional[Dict[str, Any]]:
    if not isinstance(raw, dict):
        return None
    ltype = raw.get("type")
    if not isinstance(ltype, str) or ltype not in ALLOWED_PRIMITIVES:
        return None

    if ltype == "sky_gradient":
        return {
            "type": ltype,
            "style": _clamp_enum(raw.get("style"), ("night", "dawn", "dusk", "abyss", "zenith"), "night"),
            "horizon_row": _clamp_int(raw.get("horizon_row"), 31, 20, 38),
        }
    if ltype == "radial_field":
        return {
            "type": ltype,
            "cx": _clamp_float(raw.get("cx"), 39.5, 18.0, 62.0),
            "cy": _clamp_float(raw.get("cy"), 24.0, 15.0, 32.0),
            "radius": _clamp_float(raw.get("radius"), 34.0, 18.0, 46.0),
        }
    if ltype == "starfield":
        return {
            "type": ltype,
            "density": _clamp_enum(raw.get("density"), ("sparse", "balanced", "rich"), "balanced"),
            "max_row": _clamp_int(raw.get("max_row"), 26, 14, 42),
        }
    if ltype == "celestial_body":
        kind = _clamp_enum(raw.get("kind"), ("sun", "crescent_moon", "full_moon", "eclipse", "ringed_planet"), "crescent_moon")
        radius = _clamp_float(raw.get("radius"), 4.2 if kind != "ringed_planet" else 4.6, 2.6, 6.8)
        cx = _clamp_float(raw.get("cx"), 58.0, 12.0, 68.0)
        cy = _clamp_float(raw.get("cy"), 15.0, 7.5, 25.0)
        # Guard live pixel clock zone (rows 2..11, cols 23..56), accounting for tilted rings
        reach = radius * (2.25 if kind == "ringed_planet" else 1.25)
        if cy - radius < 11.8 and (23.0 - reach) <= cx <= (56.0 + reach):
            left_max = 23.0 - reach - 0.5
            right_min = 56.0 + reach + 0.5
            if cy < 15.5 and left_max >= 12.0 and cx < 39.5:
                cx = min(cx, left_max)
            elif cy < 15.5 and right_min <= 68.0 and cx >= 39.5:
                cx = max(cx, right_min)
            else:
                cy = max(cy, 12.2 + radius)
        return {"type": ltype, "kind": kind, "cx": round(cx, 2), "cy": round(cy, 2), "radius": round(radius, 2)}
    if ltype == "aurora_curtain":
        return {
            "type": ltype,
            "base_row": _clamp_int(raw.get("base_row"), 21, 16, 26),
            "height": _clamp_int(raw.get("height"), 9, 5, 13),
            "waves": _clamp_int(raw.get("waves"), 2, 1, 3),
            "speed": round(_clamp_float(raw.get("speed"), 1.0, 0.4, 1.8), 2),
        }
    if ltype == "cloud_bands":
        min_r = _clamp_int(raw.get("min_row"), 14, 12, 24)
        max_r = _clamp_int(raw.get("max_row"), 25, min_r + 3, 33)
        return {
            "type": ltype,
            "count": _clamp_int(raw.get("count"), 3, 2, 4),
            "min_row": min_r,
            "max_row": max_r,
            "speed": round(_clamp_float(raw.get("speed"), 1.1, 0.5, 2.0), 2),
        }
    if ltype == "planetary_limb":
        return {
            "type": ltype,
            "cx": round(_clamp_float(raw.get("cx"), 39.5, 20.0, 60.0), 2),
            "apex_row": _clamp_int(raw.get("apex_row"), 24, 21, 32),
            "curvature": round(_clamp_float(raw.get("curvature"), 39.5, 30.0, 52.0), 2),
            "sun_offset": round(_clamp_float(raw.get("sun_offset"), 0.0, -18.0, 18.0), 2),
        }
    if ltype == "mountain_range":
        style = _clamp_enum(raw.get("style"), ("fuji", "alpine", "jagged_ice", "rolling"), "alpine")
        main_col = _clamp_int(raw.get("main_col"), 30, 16, 64)
        peak_row = _clamp_int(raw.get("peak_row"), 14, 11, 25)
        if 24 <= main_col <= 55 and peak_row < 12:
            peak_row = 12
        base_row = _clamp_int(raw.get("base_row"), 33, max(peak_row + 6, 25), 40)
        return {
            "type": ltype,
            "style": style,
            "peaks": _clamp_int(raw.get("peaks"), 1 if style == "fuji" else 3, 1, 4),
            "main_col": main_col,
            "peak_row": peak_row,
            "base_row": base_row,
            "snow_line": round(_clamp_float(raw.get("snow_line"), 0.28, 0.0, 0.45), 2),
        }
    if ltype == "city_skyline":
        c0 = _clamp_int(raw.get("col_start"), 8, 2, 30)
        c1 = _clamp_int(raw.get("col_end"), 72, max(c0 + 20, 48), 78)
        return {
            "type": ltype,
            "col_start": c0,
            "col_end": c1,
            "base_row": _clamp_int(raw.get("base_row"), 33, 26, 39),
            "max_height": _clamp_int(raw.get("max_height"), 10, 5, 14),
            "density": round(_clamp_float(raw.get("density"), 0.48, 0.2, 0.75), 2),
        }
    if ltype == "monolith_structure":
        kind = _clamp_enum(raw.get("kind"), ("lighthouse", "obelisk", "launch_tower", "torii_gate"), "lighthouse")
        col = _clamp_int(raw.get("col"), 24, 14, 66)
        top_r = _clamp_int(raw.get("top_row"), 15, 13, 23)
        base_r = _clamp_int(raw.get("base_row"), 34, max(top_r + 8, 27), 39)
        return {
            "type": ltype,
            "kind": kind,
            "col": col,
            "top_row": top_r,
            "base_row": base_r,
            "beacon": _clamp_bool(raw.get("beacon"), kind in ("lighthouse", "launch_tower")),
        }
    if ltype == "bridge_span":
        c0 = _clamp_int(raw.get("col_start"), 6, 0, 22)
        c1 = _clamp_int(raw.get("col_end"), 74, max(c0 + 28, 56), 79)
        return {
            "type": ltype,
            "row": _clamp_int(raw.get("row"), 29, 22, 36),
            "col_start": c0,
            "col_end": c1,
            "towers": _clamp_int(raw.get("towers"), 2, 1, 2),
            "train": _clamp_bool(raw.get("train"), True),
        }
    if ltype == "perspective_grid":
        return {
            "type": ltype,
            "horizon_row": _clamp_int(raw.get("horizon_row"), 30, 25, 36),
            "pulse_speed": round(_clamp_float(raw.get("pulse_speed"), 1.0, 0.4, 2.0), 2),
        }
    if ltype == "water_plane":
        return {
            "type": ltype,
            "horizon_row": _clamp_int(raw.get("horizon_row"), 31, 24, 37),
            "style": _clamp_enum(raw.get("style"), ("still_lake", "ocean_waves", "ice_floes"), "ocean_waves"),
            "wave_speed": round(_clamp_float(raw.get("wave_speed"), 1.0, 0.4, 1.8), 2),
        }
    if ltype == "orbit_arc":
        c0 = _clamp_int(raw.get("col_start"), 14, 6, 32)
        c1 = _clamp_int(raw.get("col_end"), 66, max(c0 + 22, 48), 74)
        base_r = _clamp_int(raw.get("base_row"), 25, 19, 36)
        arch_h = _clamp_int(raw.get("arch_height"), 9, 4, min(14, base_r - 12))
        return {
            "type": ltype,
            "col_start": c0,
            "col_end": c1,
            "base_row": base_r,
            "arch_height": arch_h,
            "actor": _clamp_enum(raw.get("actor"), ("probe", "comet", "landing_booster"), "probe"),
        }
    if ltype == "concentric_rings":
        cy = _clamp_float(raw.get("cy"), 25.0, 20.0, 29.0)
        max_r = min(12.4, cy - 11.8)
        return {
            "type": ltype,
            "cx": round(_clamp_float(raw.get("cx"), 39.5, 22.0, 58.0), 2),
            "cy": round(cy, 2),
            "rings": _clamp_int(raw.get("rings"), 3, 2, 3),
            "outer_radius": round(_clamp_float(raw.get("outer_radius"), 10.5, 6.5, max(7.0, max_r)), 2),
            "spin_speed": round(_clamp_float(raw.get("spin_speed"), 0.55, 0.2, 1.4), 2),
            "core_glow": _clamp_bool(raw.get("core_glow"), True),
        }
    if ltype == "network_graph":
        return {
            "type": ltype,
            "layers": _clamp_int(raw.get("layers"), 4, 3, 5),
            "span": _clamp_int(raw.get("span"), 50, 32, 60),
            "center_row": _clamp_int(raw.get("center_row"), 25, 22, 28),
            "pulse_speed": round(_clamp_float(raw.get("pulse_speed"), 1.15, 0.5, 2.0), 2),
        }
    if ltype == "data_streams":
        return {
            "type": ltype,
            "mode": _clamp_enum(raw.get("mode"), ("prism_dispersion", "inward_beams", "horizontal_lanes", "vertical_matrix"), "prism_dispersion"),
            "center_row": _clamp_int(raw.get("center_row"), 24, 20, 29),
            "lanes": _clamp_int(raw.get("lanes"), 5, 3, 7),
            "speed": round(_clamp_float(raw.get("speed"), 6.8, 3.5, 10.0), 2),
        }
    if ltype == "drifting_vessel":
        d_raw = raw.get("direction", 1)
        direction = -1 if (isinstance(d_raw, (int, float)) and d_raw < 0) else 1
        return {
            "type": ltype,
            "kind": _clamp_enum(raw.get("kind"), ("sailboat", "icebreaker", "cargo"), "sailboat"),
            "row": _clamp_int(raw.get("row"), 34, 26, 39),
            "direction": direction,
            "searchlight": _clamp_bool(raw.get("searchlight"), False),
        }
    if ltype == "weather_particles":
        return {
            "type": ltype,
            "kind": _clamp_enum(raw.get("kind"), ("rain", "snow", "rising_embers", "fireflies", "shooting_stars"), "shooting_stars"),
            "intensity": _clamp_enum(raw.get("intensity"), ("light", "medium", "rich"), "medium"),
            "wind": round(_clamp_float(raw.get("wind"), 0.2, -0.8, 0.8), 2),
        }
    if ltype == "flocking_birds":
        d_raw = raw.get("direction", 1)
        direction = -1 if (isinstance(d_raw, (int, float)) and d_raw < 0) else 1
        return {
            "type": ltype,
            "row": _clamp_int(raw.get("row"), 16, 13, 23),
            "count": _clamp_int(raw.get("count"), 3, 2, 4),
            "direction": direction,
        }
    return None


def validate_scene_spec(raw: Any, fallback_light: str = "moonlit") -> Dict[str, Any]:
    """Validate, deduplicate, auto-snap horizons, and depth-sort an arbitrary LLM `scene_spec`."""
    raw_layers = raw.get("layers") if isinstance(raw, dict) else (raw if isinstance(raw, list) else [])
    if not isinstance(raw_layers, list):
        raw_layers = []

    cleaned: List[Dict[str, Any]] = []
    seen_types: Set[str] = set()
    has_backdrop = False
    non_backdrop_count = 0

    for item in raw_layers[:12]:
        layer = _sanitize_layer(item)
        if layer is None:
            continue
        lt = layer["type"]
        if lt in seen_types:
            continue
        is_bg = PRIMITIVE_Z_BAND[lt] == 0
        if is_bg:
            if has_backdrop:
                continue
        else:
            if non_backdrop_count >= 6:
                continue
        # Mutual exclusions to prevent visual muddiness
        if lt == "perspective_grid" and "water_plane" in seen_types:
            continue
        if lt == "water_plane" and "perspective_grid" in seen_types:
            continue
        if lt == "planetary_limb" and ("water_plane" in seen_types or "mountain_range" in seen_types or "drifting_vessel" in seen_types):
            continue
        if lt in ("water_plane", "mountain_range", "drifting_vessel") and "planetary_limb" in seen_types:
            continue

        if is_bg:
            has_backdrop = True
        else:
            non_backdrop_count += 1
        seen_types.add(lt)
        cleaned.append(layer)

    # Vessels require a water plane; never float boats in dry sky or outer space
    if "drifting_vessel" in seen_types and "water_plane" not in seen_types:
        cleaned = [x for x in cleaned if x["type"] != "drifting_vessel"]
        seen_types.discard("drifting_vessel")

    # Ensure exactly one backdrop layer
    if not has_backdrop:
        abstract_only = bool(seen_types & {"concentric_rings", "network_graph", "data_streams"}) and not (
            seen_types & {"water_plane", "mountain_range", "city_skyline", "aurora_curtain", "planetary_limb"}
        )
        if abstract_only:
            cleaned.insert(0, {"type": "radial_field", "cx": 39.5, "cy": 24.0, "radius": 36.0})
        else:
            sky_style = "dawn" if fallback_light == "dawn" else ("dusk" if fallback_light == "dusk" else "night")
            cleaned.insert(0, {"type": "sky_gradient", "style": sky_style, "horizon_row": 31})

    # Spatial World Coherence: do not superimpose flat diagram instruments onto horizon landscapes
    landscape_set = {"water_plane", "mountain_range", "city_skyline", "bridge_span", "drifting_vessel", "monolith_structure"}
    instrument_set = {"concentric_rings", "network_graph", "data_streams"}
    if seen_types & landscape_set and seen_types & instrument_set:
        # Keep whichever spatial family appeared earlier as the primary stage concept
        first_land = next((i for i, x in enumerate(cleaned) if x["type"] in landscape_set), 999)
        first_inst = next((i for i, x in enumerate(cleaned) if x["type"] in instrument_set), 999)
        drop_group = instrument_set if first_land <= first_inst else landscape_set
        cleaned = [x for x in cleaned if x["type"] not in drop_group]
        seen_types -= drop_group

    # Ensure at least one meaningful focal subject beyond backdrop/stars/weather
    focal_types = seen_types - {"sky_gradient", "radial_field", "starfield", "weather_particles", "cloud_bands", "flocking_birds"}
    if not focal_types:
        cleaned.append({"type": "celestial_body", "kind": "crescent_moon", "cx": 58.5, "cy": 14.0, "radius": 3.8})
        cleaned.append({"type": "mountain_range", "style": "alpine", "peaks": 3, "main_col": 30, "peak_row": 15, "base_row": 31, "snow_line": 0.28})
        cleaned.append({"type": "water_plane", "horizon_row": 31, "style": "ocean_waves", "wave_speed": 1.0})

    # Auto-snap horizon row across sky, terrain, structures, water, and vessels for 1px precision
    water = next((x for x in cleaned if x["type"] == "water_plane"), None)
    pgrid = next((x for x in cleaned if x["type"] == "perspective_grid"), None)
    shared_horizon: Optional[int] = None
    if water is not None:
        shared_horizon = water["horizon_row"]
    elif pgrid is not None:
        shared_horizon = pgrid["horizon_row"]

    if shared_horizon is not None:
        for layer in cleaned:
            lt = layer["type"]
            if lt == "sky_gradient":
                layer["horizon_row"] = shared_horizon
            elif lt == "mountain_range":
                layer["base_row"] = shared_horizon
                layer["peak_row"] = min(layer["peak_row"], shared_horizon - 7)
            elif lt == "city_skyline":
                layer["base_row"] = shared_horizon
            elif lt == "monolith_structure":
                layer["base_row"] = shared_horizon
                layer["top_row"] = min(layer["top_row"], shared_horizon - 9)
            elif lt == "bridge_span":
                layer["row"] = max(20, min(layer["row"], shared_horizon - 3))
            elif lt == "drifting_vessel":
                layer["row"] = min(ROWS - 4, max(shared_horizon + 2, layer["row"]))
            elif lt == "starfield":
                layer["max_row"] = min(layer["max_row"], shared_horizon - 1)

    # Spatial de-confliction: place monolith in open valley beside mountain or headland beside bridge
    mtn_layer = next((x for x in cleaned if x["type"] == "mountain_range"), None)
    mono_layer = next((x for x in cleaned if x["type"] == "monolith_structure"), None)
    bridge_layer = next((x for x in cleaned if x["type"] == "bridge_span"), None)
    if mono_layer is not None and mtn_layer is not None:
        if abs(mono_layer["col"] - mtn_layer["main_col"]) < 18:
            mono_layer["col"] = 58 if mtn_layer["main_col"] < 40 else 22
    if mono_layer is not None and bridge_layer is not None:
        mc = mono_layer["col"]
        if bridge_layer["col_start"] - 3 <= mc <= bridge_layer["col_end"] + 3:
            if mc < 40:
                bridge_layer["col_start"] = min(42, max(bridge_layer["col_start"], mc + 5))
            else:
                bridge_layer["col_end"] = max(38, min(bridge_layer["col_end"], mc - 5))

    cleaned.sort(key=lambda x: PRIMITIVE_Z_BAND[x["type"]])
    sig = "+".join(x["type"] for x in cleaned if PRIMITIVE_Z_BAND[x["type"]] >= 1)
    return {"version": 1, "signature": sig[:96], "layers": cleaned}


def scene_spec_signature(spec: Any) -> str:
    if not isinstance(spec, dict) or not isinstance(spec.get("layers"), list):
        return ""
    sig = "+".join(
        str(x.get("type")) for x in spec["layers"][:12]
        if isinstance(x, dict) and x.get("type") in ALLOWED_PRIMITIVES and PRIMITIVE_Z_BAND[x["type"]] >= 1
    )
    return sig[:96]


def _has_kw(lower_text: str, keywords: Sequence[str]) -> bool:
    for kw in keywords:
        if re.search(r"(?<![a-z0-9])" + re.escape(kw) + r"(?![a-z0-9])", lower_text):
            return True
    return False


# ------------------------------------------------------------------------------
# Seeded Procedural Fallback Composer (Zero Fixed Scene Templates!)
# ------------------------------------------------------------------------------
def compose_procedural_fallback_spec(
    headline: str,
    date_str: str,
    brief: Dict[str, Any],
    recent_signatures: Optional[Sequence[str]] = None,
) -> Dict[str, Any]:
    """Assemble a fresh multi-layer `scene_spec` from topic cues + date digest when LLMs are unreachable."""
    lower = (headline or "").lower()
    digest = hashlib.sha256(f"{date_str}:{headline}".encode("utf-8")).digest()
    u0, u1, u2, u3 = digest[0] / 255.0, digest[1] / 255.0, digest[2] / 255.0, digest[3] / 255.0
    light = brief.get("suggested_light", "moonlit")
    sky_style = "dawn" if light == "dawn" else ("dusk" if light == "dusk" else ("abyss" if u0 > 0.6 else "night"))
    horizon = 28 + (digest[4] % 6)
    avoid_set = set(recent_signatures or [])

    branch: str
    layers: List[Dict[str, Any]] = []
    if _has_kw(lower, ("space", "orbit", "galaxy", "mars", "nasa", "esa", "telescope", "rocket", "comet", "satellite", "astronomy", "lunar")):
        branch = "space"
        layers = [
            {"type": "sky_gradient", "style": "abyss", "horizon_row": 32},
            {"type": "starfield", "density": "rich", "max_row": 24},
            {"type": "planetary_limb", "cx": round(30.0 + u1 * 18.0, 1), "apex_row": 24 + (digest[5] % 4), "curvature": 38.0 + u2 * 8.0, "sun_offset": round(-10.0 + u3 * 20.0, 1)},
            {"type": "orbit_arc", "col_start": 12 + (digest[6] % 8), "col_end": 58 + (digest[7] % 12), "base_row": 25, "arch_height": 8 + (digest[8] % 4), "actor": "landing_booster" if _has_kw(lower, ("rocket", "booster")) else "probe"},
            {"type": "weather_particles", "kind": "shooting_stars", "intensity": "medium", "wind": 0.2},
        ]
    elif _has_kw(lower, ("ai", "llm", "neural", "model", "agent", "quantum", "crypto", "cipher", "chip", "silicon", "gpu", "kernel", "rust", "compiler")):
        branch = "tech"
        use_rings = (digest[5] & 1) == 0
        layers = [
            {"type": "radial_field", "cx": 39.5, "cy": 24.5, "radius": 36.0},
            {"type": "perspective_grid", "horizon_row": 32, "pulse_speed": round(0.8 + u1 * 0.7, 2)} if u0 > 0.45 else {"type": "starfield", "density": "sparse", "max_row": 38},
            {"type": "concentric_rings", "cx": 39.5, "cy": 24.5, "rings": 2 + (digest[6] % 2), "outer_radius": round(9.0 + u2 * 2.5, 1), "spin_speed": round(0.4 + u3 * 0.6, 2), "core_glow": True}
            if use_rings
            else {"type": "network_graph", "layers": 3 + (digest[6] % 3), "span": 42 + (digest[7] % 14), "center_row": 25, "pulse_speed": 1.15},
            {"type": "data_streams", "mode": "inward_beams" if use_rings else "prism_dispersion", "center_row": 24, "lanes": 3 + (digest[8] % 3) * 2, "speed": round(5.5 + u1 * 3.0, 1)},
            {"type": "weather_particles", "kind": "rising_embers", "intensity": "light", "wind": 0.0},
        ]
    elif _has_kw(lower, ("city", "urban", "transit", "rail", "train", "bridge", "economy", "market", "grid", "power")):
        branch = "city"
        layers = [
            {"type": "sky_gradient", "style": sky_style, "horizon_row": horizon},
            {"type": "celestial_body", "kind": "crescent_moon" if sky_style != "dawn" else "sun", "cx": 18.0 if u1 < 0.5 else 61.0, "cy": 15.0, "radius": 3.8},
            {"type": "city_skyline", "col_start": 8, "col_end": 72, "base_row": horizon, "max_height": 8 + (digest[5] % 5), "density": 0.45},
            {"type": "bridge_span", "row": horizon - 4, "col_start": 6, "col_end": 74, "towers": 2, "train": True},
            {"type": "water_plane", "horizon_row": horizon, "style": "still_lake", "wave_speed": 0.8},
            {"type": "weather_particles", "kind": "rain" if u2 > 0.45 else "fireflies", "intensity": "medium", "wind": 0.25},
        ]
    else:
        branch = "nature"
        celestial_kinds = ("sun", "crescent_moon", "full_moon", "eclipse", "ringed_planet")
        m_styles = ("alpine", "fuji", "jagged_ice", "rolling")
        w_styles = ("ocean_waves", "still_lake", "ice_floes")
        weather_kinds = ("snow", "shooting_stars", "fireflies", "rising_embers")
        layers = [
            {"type": "sky_gradient", "style": sky_style, "horizon_row": horizon},
            {"type": "starfield", "density": "balanced", "max_row": horizon - 2},
            {"type": "aurora_curtain", "base_row": 20, "height": 8, "waves": 2, "speed": 1.0}
            if u0 > 0.55
            else {"type": "celestial_body", "kind": celestial_kinds[digest[5] % len(celestial_kinds)], "cx": 18.0 if u1 < 0.5 else 60.0, "cy": 15.5, "radius": 4.2},
            {"type": "mountain_range", "style": m_styles[digest[6] % len(m_styles)], "peaks": 1 + (digest[7] % 3), "main_col": 24 + (digest[8] % 32), "peak_row": 13 + (digest[9] % 5), "base_row": horizon, "snow_line": 0.26},
            {"type": "monolith_structure", "kind": "lighthouse" if u2 > 0.5 else "torii_gate", "col": 56 if u1 < 0.5 else 22, "top_row": horizon - 12, "base_row": horizon, "beacon": True},
            {"type": "water_plane", "horizon_row": horizon, "style": w_styles[digest[10] % len(w_styles)], "wave_speed": 1.0},
            {"type": "weather_particles", "kind": weather_kinds[digest[11] % len(weather_kinds)], "intensity": "medium", "wind": 0.2},
        ]

    seed_str = f"{date_str}:composed_stage"
    spec = finalize_scene_spec({"layers": layers}, fallback_light=light, variation_seed=seed_str)
    if avoid_set and spec["signature"] in avoid_set:
        if branch == "space":
            alt = [
                {"type": "sky_gradient", "style": "abyss", "horizon_row": 32},
                {"type": "starfield", "density": "rich", "max_row": 38},
                {"type": "aurora_curtain", "base_row": 21, "height": 8, "waves": 2, "speed": 1.0},
                {"type": "celestial_body", "kind": "ringed_planet", "cx": 58.0, "cy": 22.0, "radius": 4.6},
                {"type": "orbit_arc", "col_start": 12, "col_end": 62, "base_row": 30, "arch_height": 10, "actor": "comet"},
            ]
        elif branch == "tech":
            has_rings = any(x["type"] == "concentric_rings" for x in spec["layers"])
            has_grid = any(x["type"] == "perspective_grid" for x in spec["layers"])
            alt = [
                {"type": "radial_field", "cx": 39.5, "cy": 24.5, "radius": 36.0},
                {"type": "starfield", "density": "sparse", "max_row": 38} if has_grid else {"type": "perspective_grid", "horizon_row": 32, "pulse_speed": 1.1},
                {"type": "network_graph", "layers": 4, "span": 48, "center_row": 25, "pulse_speed": 1.2}
                if has_rings
                else {"type": "concentric_rings", "cx": 39.5, "cy": 24.5, "rings": 3, "outer_radius": 10.2, "spin_speed": 0.6, "core_glow": True},
                {"type": "data_streams", "mode": "horizontal_lanes", "center_row": 24, "lanes": 5, "speed": 6.5},
            ]
        elif branch == "city":
            alt = [x for x in spec["layers"] if x["type"] != "bridge_span"]
            alt.append({"type": "drifting_vessel", "kind": "cargo", "row": horizon + 3, "direction": 1, "searchlight": True})
        else:
            alt = [x for x in spec["layers"] if x["type"] not in ("monolith_structure", "weather_particles")]
            alt.append({"type": "drifting_vessel", "kind": "sailboat", "row": horizon + 3, "direction": 1, "searchlight": False})
            alt.append({"type": "flocking_birds", "row": 16, "count": 3, "direction": 1})
        spec = finalize_scene_spec({"layers": alt}, fallback_light=light, variation_seed=seed_str)
    return spec


# ------------------------------------------------------------------------------
# Deterministic 20-Primitive Renderer (Shared Math with Swift Screensaver)
# ------------------------------------------------------------------------------
class Canvas:
    def __init__(self, bg: RGB = (8, 12, 20), fg: RGB = (238, 244, 255), acc: RGB = (111, 211, 184)) -> None:
        self.grid: List[List[RGB]] = [[bg for _ in range(COLS)] for _ in range(ROWS)]
        self.lit: List[List[float]] = [[0.0 for _ in range(COLS)] for _ in range(ROWS)]
        self.board_bg: RGB = bg
        self.fg: RGB = fg
        self.acc: RGB = acc

    def set(self, r: int, c: int, col: RGB, lv: float) -> None:
        if 0 <= r < ROWS and 0 <= c < COLS:
            self.grid[r][c] = col
            self.lit[r][c] = max(0.0, min(1.0, lv))

    def blend(self, r: int, c: int, col: RGB, t: float, lv: float) -> None:
        if 0 <= r < ROWS and 0 <= c < COLS:
            self.grid[r][c] = mix(self.grid[r][c], col, t)
            self.lit[r][c] = max(self.lit[r][c], max(0.0, min(1.0, lv)))


def _draw_primitive(cv: Canvas, layer: Dict[str, Any], seed: int, t: float) -> None:
    lt = layer["type"]

    if lt == "sky_gradient":
        style = layer["style"]
        horizon = layer["horizon_row"]
        ramps = {
            "night": ("#060A13", "#0E1A2F"),
            "dawn": ("#0B1220", "#5C3D4E"),
            "dusk": ("#0D1021", "#543449"),
            "abyss": ("#04070D", "#0A1422"),
            "zenith": ("#081119", "#132836"),
        }
        top_h, bot_h = ramps.get(style, ramps["night"])
        top_c, bot_c = hex_rgb(top_h), hex_rgb(bot_h)
        cv.board_bg = mix(top_c, (0, 0, 0), 0.35)
        for r in range(ROWS):
            u = min(1.0, r / float(max(1, horizon)))
            row_col = mix(top_c, bot_c, u ** 1.35)
            lv = 0.08 + 0.09 * u if r <= horizon else 0.06
            for c in range(COLS):
                cv.set(r, c, row_col, lv)

    elif lt == "radial_field":
        cx, cy, rad = layer["cx"], layer["cy"], layer["radius"]
        inner, outer = hex_rgb("#131E2E"), hex_rgb("#080C14")
        cv.board_bg = hex_rgb("#05080E")
        for r in range(ROWS):
            for c in range(COLS):
                d = min(1.0, math.hypot((c - cx) / rad, (r - cy) / (rad * 0.58)))
                cv.set(r, c, mix(inner, outer, d), 0.10 * (1.0 - d))

    elif lt == "starfield":
        counts = {"sparse": 10, "balanced": 20, "rich": 32}
        target = counts.get(layer["density"], 20)
        max_r = layer["max_row"]
        added, step = 0, 0
        while added < target and step < target * 6:
            h1 = hash_unit(seed + step * 137 + 19)
            h2 = hash_unit(seed + step * 269 + 57)
            h3 = hash_unit(seed + step * 401 + 91)
            step += 1
            r = 2 + int(h1 * max(1, max_r - 2))
            c = 1 + int(h2 * (COLS - 2))
            if 1 <= r <= 10 and 24 <= c <= 55:
                continue
            if cv.lit[r][c] > 0.22:
                continue
            tw = 0.5 + 0.5 * math.sin(t * (1.2 + h3 * 2.0) + step * 1.9)
            col = hex_rgb("#FDE68A" if step % 6 == 0 else "#E2E8F0")
            cv.blend(r, c, col, 0.35 + 0.55 * tw * h3, 0.38 + 0.55 * tw * h3)
            added += 1

    elif lt == "celestial_body":
        kind = layer["kind"]
        cx, cy, rad = layer["cx"], layer["cy"], layer["radius"]
        pulse = 0.5 + 0.5 * math.sin(t * 1.6)
        r0 = max(1, int(math.floor(cy - rad - 3)))
        r1 = min(ROWS - 1, int(math.ceil(cy + rad + 3)))
        c0 = max(1, int(math.floor(cx - rad * 2.2 - 2)))
        c1 = min(COLS - 1, int(math.ceil(cx + rad * 2.2 + 2)))
        for r in range(r0, r1 + 1):
            for c in range(c0, c1 + 1):
                dx, dy = c - cx, r - cy
                d = math.hypot(dx, dy)
                if kind == "sun":
                    if d <= rad:
                        rings = ["#FFF3C4", "#F7B96D", "#EC7D4E", "#D4523A"]
                        cv.set(r, c, quantize_mix(rings, d / max(0.5, rad)), 0.96)
                    elif d <= rad + 1.6 and (r + c + int(math.floor(t * 2.5))) % 2 == 0:
                        cv.blend(r, c, hex_rgb("#E07A56"), 0.38 * (0.6 + 0.4 * pulse), 0.45)
                elif kind == "full_moon":
                    if d <= rad:
                        crater = math.sin(c * 0.9 + r * 0.7) > 0.55
                        cv.set(r, c, hex_rgb("#D8D2C5" if crater else "#F5EFE0"), 0.94)
                    elif d <= rad + 1.5:
                        cv.blend(r, c, hex_rgb("#64748B"), 0.26 * pulse, 0.28)
                elif kind == "crescent_moon":
                    d_cut = math.hypot(dx - rad * 0.48, dy + rad * 0.24)
                    if d <= rad and d_cut > rad * 0.88:
                        cv.set(r, c, hex_rgb("#F5E9CC" if d < rad - 0.7 else "#CDBE9C"), 0.95)
                elif kind == "eclipse":
                    if rad - 0.85 <= d <= rad + 0.65:
                        flare = 0.75 + 0.25 * math.sin(math.atan2(dy, dx) * 3.0 - t * 1.8)
                        cv.set(r, c, mix(hex_rgb("#F59E0B"), hex_rgb("#FFF8DC"), flare), 0.98)
                    elif d < rad - 0.85:
                        cv.set(r, c, hex_rgb("#07090E"), 0.14)
                elif kind == "ringed_planet":
                    # Tilted orbital ring behind & in front of gas giant
                    rx = dx * 0.92 + dy * 0.38
                    ry = (-dx * 0.38 + dy * 0.92) * 2.6
                    ring_d = math.hypot(rx, ry)
                    in_ring = rad * 1.32 <= ring_d <= rad * 2.05
                    if d <= rad:
                        band = 0.5 + 0.5 * math.sin(dy * 1.6 - t * 0.8)
                        body = mix(hex_rgb("#3B6E8C"), hex_rgb("#93D5EE"), band * 0.7)
                        cv.set(r, c, body, 0.86)
                    if in_ring and (dy >= 0 or d > rad):
                        glint = 0.7 + 0.3 * math.sin(rx * 0.5 - t * 2.0)
                        cv.set(r, c, mix(hex_rgb("#94A3B8"), hex_rgb("#FDE68A"), glint), 0.88)

    elif lt == "aurora_curtain":
        base_r = layer["base_row"]
        h_base = layer["height"]
        waves = layer["waves"]
        spd = layer["speed"]
        ramp = ["#D4FBE8", "#7EE6BD", "#36B992", "#24806F", "#2A5A78", "#33456E"]
        for c in range(2, COLS - 2):
            cd = float(c)
            hem = base_r + 3.6 * math.sin(cd * 0.09 * waves - t * 0.85 * spd + 0.6) + 1.6 * math.sin(cd * 0.25 + t * 1.3 * spd)
            substorm = 0.5 + 0.5 * math.sin(cd * 0.14 - t * 1.5 * spd + 1.1)
            strength = 0.48 + 0.52 * substorm
            h_col = int(round(h_base * (0.55 + 0.55 * strength)))
            bottom = int(round(hem))
            edge_fade = min(1.0, min(c - 2, COLS - 3 - c) / 8.0)
            ray_shift = math.sin(cd * 0.9 - t * 2.3 * spd)
            clock_ceil = 11 if 23 <= c <= 56 else (9 if 20 <= c <= 59 else 2)
            for k in range(h_col):
                rr = bottom - k
                if rr < clock_ceil:
                    break
                u = k / float(max(1, h_col - 1))
                if u > 0.42 and ray_shift < -0.15:
                    continue
                if u > 0.74 and math.sin(cd * 1.7 + t * 3.0 * spd) < 0.1:
                    continue
                lv = max(0.22, (0.95 - 0.58 * u) * (0.62 + 0.38 * strength) * (0.52 + 0.48 * edge_fade))
                cv.set(rr, c, quantize_mix(ramp, u), lv)

    elif lt == "cloud_bands":
        cnt = layer["count"]
        min_r, max_r = layer["min_row"], layer["max_row"]
        spd = layer["speed"]
        for i in range(cnt):
            u = i / float(max(1, cnt - 1))
            row = int(round(min_r + u * (max_r - min_r)))
            clen = 14 + (i * 5) % 11
            vel = spd * (0.75 + 0.35 * i)
            base_x = pos_mod(hash_unit(seed + i * 71) * 70.0 + t * vel, float(COLS + clen)) - clen
            for k in range(clen):
                cc = int(round(base_x + k))
                if 0 <= cc < COLS:
                    arch = math.sin(k / float(max(1, clen - 1)) * math.pi)
                    cv.blend(row, cc, hex_rgb("#7A8299"), 0.38 * arch, 0.32 * arch)
                    if arch > 0.62:
                        cv.blend(row - 1, cc, hex_rgb("#A3ADC2"), 0.28 * arch, 0.26)

    elif lt == "planetary_limb":
        pcx = layer["cx"]
        pr = layer["curvature"]
        pcy = layer["apex_row"] + pr
        sun_c = pcx + layer["sun_offset"] + 9.5 * math.sin(t * 0.32)
        for r in range(max(14, layer["apex_row"] - 2), ROWS):
            for c in range(COLS):
                d = math.hypot(c - pcx, r - pcy)
                if abs(d - pr) <= 1.25:
                    ang_fade = max(0.0, 1.0 - abs(c - sun_c) / 38.0)
                    if d < pr:
                        cv.set(r, c, mix(hex_rgb("#224C7A"), hex_rgb("#9EE0FF"), ang_fade), 0.90 if ang_fade > 0.42 else 0.56)
                    else:
                        cv.set(r, c, mix(hex_rgb("#14263D"), hex_rgb("#3B82C4"), ang_fade), 0.50)
                elif d < pr - 1.25:
                    depth = min(1.0, (pr - d) / 14.0)
                    body = mix(hex_rgb("#142742"), hex_rgb("#080D16"), depth)
                    band = math.sin(c * 0.22 - t * 0.65 + r * 0.14) * math.cos(r * 0.31 - t * 0.22)
                    lv = 0.20
                    if band > 0.68 and depth < 0.78:
                        gt = (band - 0.68) / 0.32
                        body = mix(body, hex_rgb("#3882A8"), 0.48 * gt)
                        lv = 0.28 + 0.28 * gt
                    cv.set(r, c, body, lv)

    elif lt == "mountain_range":
        style = layer["style"]
        peaks = layer["peaks"]
        main_col = layer["main_col"]
        peak_row = layer["peak_row"]
        base_row = layer["base_row"]
        snow_ratio = layer["snow_line"]
        span_h = max(6, base_row - peak_row)

        if style == "fuji" and peaks == 1:
            for r in range(peak_row, base_row):
                dy = r - peak_row
                half_w = 1.6 + 0.78 * dy + 0.012 * dy * dy
                c0 = max(0, int(math.floor(main_col - half_w)))
                c1 = min(COLS - 1, int(math.ceil(main_col + half_w)))
                for c in range(c0, c1 + 1):
                    rel = (c - main_col) / max(1.0, half_w)
                    snow_d = span_h * snow_ratio + 1.2 * math.sin(c * 0.9)
                    if dy <= snow_d and snow_ratio > 0.05:
                        cv.set(r, c, hex_rgb("#FFF6E8" if rel > 0.15 else "#CBD5E1"), 0.90)
                    else:
                        cv.set(r, c, hex_rgb("#263452" if rel > 0 else "#182238"), 0.48)
        else:
            # Multi-peak silhouette with optional snowy crest
            for c in range(COLS):
                elev = 0.0
                for p in range(peaks):
                    pc = (main_col + (p - peaks // 2) * 19 + int(hash_unit(seed + p * 31) * 9 - 4)) % COLS
                    ph = span_h * (1.0 if p == 0 else (0.62 + 0.28 * hash_unit(seed + p * 59)))
                    dist = abs(c - pc)
                    slope = 0.55 if style == "jagged_ice" else (0.36 if style == "rolling" else 0.44)
                    h_here = max(0.0, ph - dist * slope * (1.0 + 0.18 * math.sin(c * 0.7 + p)))
                    elev = max(elev, h_here)
                if style == "rolling":
                    elev = max(elev, span_h * (0.32 + 0.16 * math.sin(c * 0.09 + 0.8)))
                top_r = int(round(base_row - elev))
                for r in range(max(11, top_r), base_row):
                    dy = r - top_r
                    snow_lim = elev * snow_ratio + 0.8 * math.sin(c * 1.1)
                    if dy <= snow_lim and elev >= span_h * 0.45 and snow_ratio > 0.05:
                        cv.set(r, c, hex_rgb("#E2F1F8" if style == "jagged_ice" else "#F1F5F9"), 0.88)
                    elif r == top_r:
                        cv.set(r, c, hex_rgb("#4B6478"), 0.54)
                    else:
                        shade = mix(hex_rgb("#1E2D3D"), hex_rgb("#101924"), min(1.0, dy / float(max(4, span_h))))
                        cv.set(r, c, shade, 0.36)

    elif lt == "city_skyline":
        c0, c1 = layer["col_start"], layer["col_end"]
        base_r = layer["base_row"]
        max_h = layer["max_height"]
        win_d = layer["density"]
        c = c0
        b_idx = 0
        while c < c1:
            bw = 3 + int(hash_unit(seed + b_idx * 43) * 3.5)
            actual_bw = min(c1, c + bw) - c
            if actual_bw < 2:
                break
            bh = 3 + int(hash_unit(seed + b_idx * 89 + 7) * max_h)
            top_r = max(13, base_r - bh)
            for rr in range(top_r, base_r):
                for cc in range(c, c + actual_bw):
                    is_edge = cc == c or rr == top_r
                    cv.set(rr, cc, hex_rgb("#243044" if is_edge else "#141C2B"), 0.38 if is_edge else 0.26)
                    if rr > top_r and cc > c and cc < c + actual_bw - 1 and (rr - top_r) % 2 == 1:
                        wh = hash_unit(seed + rr * 97 + cc * 31)
                        if wh < win_d:
                            flick = 0.5 + 0.5 * math.sin(t * (0.6 + wh * 1.8) + rr + cc)
                            if flick > 0.25:
                                wcol = hex_rgb("#FDE68A" if wh < win_d * 0.6 else "#7DD3FC")
                                cv.set(rr, cc, wcol, 0.65 + 0.30 * flick)
            # Rooftop aviation beacon on tall towers (centered on actual clipped width)
            if bh >= max_h - 2 and b_idx % 2 == 0:
                blink = 0.5 + 0.5 * math.sin(t * 3.4 + b_idx)
                cv.set(top_r - 1, c + actual_bw // 2, hex_rgb("#FB7185"), 0.55 + 0.42 * blink)
            c += bw + 1
            b_idx += 1

    elif lt == "monolith_structure":
        kind = layer["kind"]
        col = layer["col"]
        top_r, base_r = layer["top_row"], layer["base_row"]
        beacon = layer["beacon"]

        if kind == "lighthouse":
            for r in range(top_r + 2, base_r):
                u = (r - top_r) / float(max(1, base_r - top_r))
                hw = 1 if u < 0.55 else 2
                stripe = ((r - top_r) // 3) % 2 == 0
                for cc in range(col - hw, col + hw + 1):
                    cv.set(r, cc, hex_rgb("#E2E8F0" if stripe else "#C85A48"), 0.78 if stripe else 0.64)
            # Lantern room + rotating searchlight cone
            for cc in range(col - 1, col + 2):
                cv.set(top_r + 1, cc, hex_rgb("#FFF7D6"), 0.98)
            cv.set(top_r, col, hex_rgb("#475569"), 0.58)
            if beacon:
                sweep = math.sin(t * 1.25)
                dir_sign = 1 if sweep >= 0 else -1
                reach = int(round(6 + 22 * abs(sweep)))
                for step in range(2, reach):
                    bc = col + dir_sign * step
                    br = top_r + 1 - step // 7
                    fade = (1.0 - step / float(max(3, reach))) * abs(sweep)
                    cv.blend(br, bc, hex_rgb("#FEF3C7"), 0.52 * fade, 0.78 * fade)
                    if step > 6:
                        cv.blend(br + 1, bc, hex_rgb("#FDE68A"), 0.32 * fade, 0.55 * fade)

        elif kind == "obelisk":
            for r in range(top_r, base_r):
                hw = 1 if r < top_r + 3 else 2
                for cc in range(col - hw, col + hw + 1):
                    shade = "#94A3B8" if cc == col - hw else ("#2A2E39" if cc == col + hw else "#525866")
                    cv.set(r, cc, hex_rgb(shade), 0.56 if cc == col - hw else 0.40)
            if beacon:
                fl = 0.75 + 0.25 * math.sin(t * 4.5)
                cv.set(top_r + 4, col, hex_rgb("#FFF7D6"), 0.98 * fl)
                cv.set(top_r + 5, col, hex_rgb("#F59E0B"), 0.92 * fl)

        elif kind == "launch_tower":
            for r in range(top_r, base_r):
                cv.set(r, col - 2, hex_rgb("#64748B"), 0.58)
                if (r - top_r) % 2 == 0:
                    cv.set(r, col - 1, hex_rgb("#475569"), 0.45)
                if r >= top_r + 3:
                    cv.set(r, col + 1, hex_rgb("#F8FAFC"), 0.90)
            cv.set(top_r + 2, col + 1, hex_rgb("#EF4444"), 0.88)
            if beacon:
                glow = 0.65 + 0.35 * math.sin(t * 5.0)
                for dc in range(-2, 4):
                    cv.blend(base_r - 1, col + dc, hex_rgb("#FDE68A"), 0.75 * glow, 0.94 * glow)

        elif kind == "torii_gate":
            span = 6
            for cc in range(col - span, col + span + 1):
                cv.set(top_r, cc, hex_rgb("#D9534F"), 0.86)
                if abs(cc - col) <= span - 1:
                    cv.set(top_r + 2, cc, hex_rgb("#B53F3B"), 0.76)
            for r in range(top_r + 1, base_r):
                cv.set(r, col - span + 2, hex_rgb("#C94A46"), 0.80)
                cv.set(r, col + span - 2, hex_rgb("#9E3532"), 0.72)

    elif lt == "bridge_span":
        row = layer["row"]
        c0, c1 = layer["col_start"], layer["col_end"]
        towers = layer["towers"]
        for c in range(c0, c1 + 1):
            cv.set(row, c, hex_rgb("#64748B"), 0.62)
        t_cols = [c0 + (c1 - c0) // 2] if towers == 1 else [c0 + (c1 - c0) // 3, c0 + 2 * (c1 - c0) // 3]
        for tc in t_cols:
            for r in range(max(13, row - 8), min(ROWS - 2, row + 6)):
                cv.set(r, tc, hex_rgb("#94A3B8"), 0.74)
            cv.set(max(13, row - 8), tc, hex_rgb("#F59E0B"), 0.90)
        # Parabolic suspension cables
        for c in range(c0, c1 + 1, 2):
            nearest = min(abs(c - tc) for tc in t_cols)
            sag = min(6, int(round(nearest * 0.32)))
            cr = max(14, row - 7 + sag)
            if cr < row:
                cv.set(cr, c, hex_rgb("#475569"), 0.44)
        # Gliding illuminated light-rail train
        if layer["train"]:
            span_len = max(12, c1 - c0)
            head = c0 + int(pos_mod(t * 9.5, float(span_len + 12))) - 6
            for k in range(7):
                tc = head - k
                if c0 <= tc <= c1:
                    cv.set(row - 1, tc, hex_rgb("#FFF7D6" if k == 0 else "#7DD3FC"), 0.98 if k == 0 else 0.86)

    elif lt == "perspective_grid":
        hz = layer["horizon_row"]
        spd = layer["pulse_speed"]
        for c in range(COLS):
            cv.set(hz, c, hex_rgb("#386682"), 0.62)
        for r in range(hz + 1, ROWS):
            depth = (r - hz) / float(max(1, ROWS - 1 - hz))
            for c in range(COLS):
                cv.set(r, c, mix(hex_rgb("#0A1320"), hex_rgb("#060A12"), depth), 0.12)
            # Horizontal receding scan bars advancing forward
            scan = pos_mod(math.sqrt(depth) * 5.0 - t * spd * 0.65, 1.0)
            if scan < 0.18:
                for c in range(COLS):
                    cv.blend(r, c, hex_rgb("#2C5875"), 0.55, 0.42)
        for beam in range(-6, 7):
            for r in range(hz + 1, ROWS):
                depth = (r - hz) / float(max(1, ROWS - 1 - hz))
                cc = int(round(39.5 + beam * (3.2 + depth * 9.5)))
                if 0 <= cc < COLS:
                    is_pulse = abs(pos_mod(depth * 3.0 - t * spd + abs(beam) * 0.2, 1.0) - 0.5) < 0.14
                    cv.set(r, cc, hex_rgb("#7DD3FC" if is_pulse else "#1E3F58"), 0.88 if is_pulse else 0.40)

    elif lt == "water_plane":
        hz = layer["horizon_row"]
        style = layer["style"]
        wspd = layer["wave_speed"]
        # Snapshot above-horizon pixels BEFORE writing water so reflections mirror sky/celestial/terrain/skyline!
        snap_g = [row[:] for row in cv.grid]
        snap_l = [row[:] for row in cv.lit]

        for c in range(COLS):
            cv.set(hz, c, hex_rgb("#2E4A66"), 0.50)

        for r in range(hz + 1, ROWS):
            dy = r - hz
            depth = dy / float(max(1, ROWS - 1 - hz))
            mirror_r = max(1, hz - dy)
            ripple_shift = int(round(1.1 * math.sin(t * 2.2 * wspd + dy * 0.85)))
            for c in range(COLS):
                base_sea = mix(hex_rgb("#0E1C2E"), hex_rgb("#07101C"), depth)
                sc = max(0, min(COLS - 1, c + ripple_shift))
                above_c = snap_g[mirror_r][sc]
                above_l = snap_l[mirror_r][sc]

                col = mix(base_sea, above_c, 0.36 * (1.0 - 0.45 * depth))
                lv = 0.15 + 0.35 * above_l * (1.0 - 0.5 * depth)

                # Sparkling vertical glitter path for bright celestial/beacon lights above horizon
                if above_l >= 0.82 and math.sin(c * 1.7 + r * 1.3 - t * 4.0 * wspd) > -0.15:
                    col = mix(col, above_c, 0.72)
                    lv = max(lv, 0.82 * (1.0 - 0.3 * depth))

                cv.set(r, c, col, lv)

        if style == "ocean_waves":
            flow = pos_mod(t * 0.46 * wspd, 1.0)
            for k in range(6):
                kf = k + flow
                base_y = hz + 1.5 + kf * 1.1 + kf * kf * 0.28
                if base_y >= ROWS:
                    continue
                near = min(1.0, kf / 5.5)
                fade = kf / 0.7 if kf < 0.7 else (max(0.0, (6.0 - kf) / 0.7) if kf > 5.3 else 1.0)
                crest = mix(hex_rgb("#5D87A8"), hex_rgb("#D6EEF8"), near)
                for c in range(COLS):
                    # Natural broken wave segments so reflections breathe through calm dark water
                    seg_mask = math.sin(c * 0.17 + k * 2.3 - t * 0.6 * wspd)
                    if seg_mask < (-0.10 if kf >= 2.0 else 0.12):
                        continue
                    wy = int(round(base_y + (0.28 + kf * 0.18) * math.sin(c * (0.38 - kf * 0.03) + k * 1.7 - t * 1.6 * wspd)))
                    if hz < wy < ROWS:
                        cv.blend(wy, c, crest, 0.72 * fade, (0.48 + 0.36 * near) * fade)
        elif style == "ice_floes":
            for idx in range(7):
                floe_w = 4 + (idx % 4) * 2
                fy = hz + 2 + int(hash_unit(seed + idx * 61) * max(2, ROWS - hz - 4))
                fx = int(pos_mod(hash_unit(seed + idx * 103) * COLS + t * 0.55 * wspd * (1 if idx % 2 == 0 else -1), float(COLS)))
                for k in range(floe_w):
                    cc = (fx + k) % COLS
                    cv.set(fy, cc, hex_rgb("#D8ECF4" if k < floe_w - 1 else "#8FB4C9"), 0.80)

    elif lt == "orbit_arc":
        c0, c1 = layer["col_start"], layer["col_end"]
        base_r, arch_h = layer["base_row"], layer["arch_height"]
        actor = layer["actor"]
        span = max(12.0, float(c1 - c0))
        prog = pos_mod(t * 0.065, 1.0)
        head_c = c0 + prog * span

        for c in range(c0, c1 + 1):
            u = (c - c0) / span
            ay = int(round(base_r - arch_h * math.sin(u * math.pi)))
            if 11 <= ay < ROWS:
                trail = head_c - c
                if 0 <= trail <= 10.0:
                    k = 1.0 - trail / 10.0
                    cv.set(ay, c, mix(hex_rgb("#64748B"), hex_rgb("#FBBF24"), k), 0.45 + 0.50 * k)
                elif c % 2 == 0:
                    cv.set(ay, c, hex_rgb("#475569"), 0.34)

        pc = int(round(head_c))
        pu = max(0.0, min(1.0, (pc - c0) / span))
        pr_row = int(round(base_r - arch_h * math.sin(pu * math.pi)))
        if actor == "probe":
            for dr, dc in ((-1, -1), (-1, 1), (0, -2), (0, -1), (0, 0), (0, 1), (0, 2), (1, 0)):
                core = dr == 0 and dc == 0
                cv.set(pr_row + dr, pc + dc, hex_rgb("#FFF6CC" if core else "#E2E8F0"), 1.0 if core else 0.85)
        elif actor == "comet":
            for dc in range(-1, 2):
                for dr in range(-1, 2):
                    if abs(dr) + abs(dc) <= 1:
                        cv.set(pr_row + dr, pc + dc, hex_rgb("#FFF9E6" if dr == 0 and dc == 0 else "#7DD3FC"), 0.96)
        else:  # landing_booster
            cv.set(pr_row - 1, pc, hex_rgb("#F8FAFC"), 0.90)
            cv.set(pr_row, pc, hex_rgb("#E2E8F0"), 0.92)
            cv.set(pr_row + 1, pc, hex_rgb("#FFF3B0"), 0.98)
            cv.blend(pr_row + 2, pc, hex_rgb("#F97316"), 0.85, 0.90)

    elif lt == "concentric_rings":
        cx, cy = layer["cx"], layer["cy"]
        rings = layer["rings"]
        outer_r = layer["outer_radius"]
        spd = layer["spin_speed"]
        for idx in range(rings):
            rad = outer_r * (1.0 - idx * 0.27)
            rot = t * spd * (1.0 if idx % 2 == 0 else -1.4)
            r0, r1 = max(11, int(cy - rad - 1)), min(ROWS - 1, int(cy + rad + 1))
            c0, c1 = max(1, int(cx - rad - 1)), min(COLS - 1, int(cx + rad + 1))
            for r in range(r0, r1 + 1):
                for c in range(c0, c1 + 1):
                    d = math.hypot(c - cx, r - cy)
                    if abs(d - rad) <= 0.48:
                        ang = math.atan2(r - cy, c - cx) - rot
                        if idx == 0 or int(math.floor(pos_mod(ang, math.pi * 2.0) * 5.0)) % 2 == 0:
                            cv.set(r, c, hex_rgb("#8B6E42" if idx == 0 else "#4A7C94"), 0.58)
            beads = 12 if idx == 0 else 6
            for b in range(beads):
                ang = b * (2.0 * math.pi / beads) + rot
                bx, by = int(round(cx + math.cos(ang) * rad)), int(round(cy + math.sin(ang) * rad))
                if by >= 11:
                    cv.set(by, bx, hex_rgb("#FFF5CC" if b == 0 else "#EBBF6E"), 0.96 if b == 0 else 0.86)
        if layer["core_glow"]:
            pulse = 0.82 + 0.18 * math.sin(t * 3.6)
            icx, icy = int(round(cx)), int(round(cy))
            for dr in range(-1, 2):
                for dc in range(-1, 2):
                    if abs(dr) + abs(dc) <= 1:
                        cv.set(icy + dr, icx + dc, hex_rgb("#FFF8DE" if dr == 0 and dc == 0 else "#F4B95A"), pulse)

    elif lt == "network_graph":
        lcnt = layer["layers"]
        span = layer["span"]
        crow = layer["center_row"]
        spd = layer["pulse_speed"]
        start_c = (COLS - span) // 2
        lcols = [start_c + int(round(i * span / float(max(1, lcnt - 1)))) for i in range(lcnt)]
        lrows: List[List[int]] = []
        for i in range(lcnt):
            n_nodes = 4 if (i % 2 == 1) else 3
            spread = 5
            lrows.append([crow + int(round((k - (n_nodes - 1) / 2.0) * spread)) for k in range(n_nodes)])

        wave = pos_mod(t * spd, float(lcnt) + 0.6)
        for li in range(lcnt - 1):
            x1, x2 = lcols[li], lcols[li + 1]
            seg = wave - li
            steps = max(1, x2 - x1)
            for y1 in lrows[li]:
                for y2 in lrows[li + 1]:
                    if abs(y1 - y2) > 8:
                        continue
                    for st in range(1, steps):
                        u = st / float(steps)
                        gx, gy = x1 + st, int(round(y1 * (1.0 - u) + y2 * u))
                        col = hex_rgb("#2C6485")
                        lv = 0.44
                        if abs(u - seg) < 0.24:
                            boost = 1.0 - abs(u - seg) / 0.24
                            col = mix(col, hex_rgb("#FDE68A"), 0.85 * boost)
                            lv = 0.55 + 0.42 * boost
                        cv.set(gy, gx, col, lv)

        for li, lx in enumerate(lcols):
            fire = max(0.0, 1.0 - abs(wave - li) * 1.3)
            for ly in lrows[li]:
                for dr, dc in ((0, 0), (-1, 0), (1, 0), (0, -1), (0, 1)):
                    core = dr == 0 and dc == 0
                    base = hex_rgb("#FFF6D6" if core else "#5BA8C9")
                    cv.set(ly + dr, lx + dc, mix(base, hex_rgb("#FFE89E"), 0.5 * fire), (0.94 if core else 0.68) + 0.06 * fire)

    elif lt == "data_streams":
        mode = layer["mode"]
        crow = layer["center_row"]
        lanes = layer["lanes"]
        spd = layer["speed"]
        spectrum = ["#E65F5C", "#F28F3B", "#F5CB5C", "#52B788", "#38BDF8", "#5E60CE", "#9D4EDD"]

        if mode == "prism_dispersion":
            sc0, sc1 = 28, 34
            for r in range(crow - 9, crow + 10):
                for c in range(sc0, sc1 + 1):
                    edge = c in (sc0, sc1) or r in (crow - 9, crow + 9)
                    cv.set(r, c, hex_rgb("#CFE2F8" if c == sc0 else ("#6D8EB8" if edge else "#162236")), 0.86 if c == sc0 else (0.68 if edge else 0.38))
            pulse_c = 3.0 + pos_mod(t * spd * 2.2, float(sc0 - 3))
            for c in range(3, sc0):
                rr = int(round(crow + 5 - (c - 3) * 5.0 / float(sc0 - 3)))
                hot = abs(c - pulse_c) < 2.0
                cv.set(rr, c, hex_rgb("#FFFFFF" if hot else "#E2E8F0"), 1.0 if hot else 0.78)
            for i in range(lanes):
                rr = crow - (lanes - 1) + i * 2
                s_col = hex_rgb(spectrum[i % len(spectrum)])
                dyn_len = 28 + (i * 5) % 13
                off = t * (spd + i * 0.6) + i * 3.1
                head = int(pos_mod(off, float(dyn_len)))
                for k in range(dyn_len):
                    cc = sc1 + 2 + k
                    if cc >= COLS - 2:
                        break
                    slot = int(math.floor(k - off))
                    if (slot * 7 + i * 3) % 5 == 0 and k > dyn_len // 2:
                        continue
                    is_h = abs(k - head) <= 1
                    cv.set(rr, cc, mix(s_col, (255, 255, 255), 0.6 if is_h else 0.0), 0.98 if is_h else 0.82)

        elif mode == "inward_beams":
            for i in range(lanes):
                rr = crow - (lanes - 1) * 2 + i * 4
                if not (12 <= rr <= ROWS - 5):
                    continue
                pkt_l = 6 + int(pos_mod(t * spd + i * 4.0, 22.0))
                pkt_r = 73 - int(pos_mod(t * spd + i * 4.0 + 2.0, 22.0))
                for c in range(6, 28):
                    if (c + i) % 3 != 0:
                        hot = abs(c - pkt_l) <= 1
                        cv.set(rr, c, hex_rgb("#FFF3B0" if hot else "#3885A3"), 0.96 if hot else 0.62)
                for c in range(52, 74):
                    if (c + i) % 3 != 0:
                        hot = abs(c - pkt_r) <= 1
                        cv.set(rr, c, hex_rgb("#FFF3B0" if hot else "#3885A3"), 0.96 if hot else 0.62)

        elif mode == "horizontal_lanes":
            for i in range(lanes):
                rr = crow - (lanes - 1) * 2 + i * 4
                if not (12 <= rr <= ROWS - 5):
                    continue
                s_col = hex_rgb(spectrum[(i * 2) % len(spectrum)])
                head = 6 + int(pos_mod(t * (spd + i * 0.9) + i * 9.0, 68.0))
                for c in range(6, 74):
                    dist = pos_mod(head - c, 68.0)
                    if dist < 18:
                        fade = 1.0 - dist / 18.0
                        cv.blend(rr, c, mix(s_col, (255, 255, 255), 0.55 if dist < 2 else 0.0), 0.85 * fade, 0.94 * fade)

        else:  # vertical_matrix
            step_c = max(6, 56 // max(1, lanes))
            for i in range(lanes):
                cc = 12 + i * step_c
                if cc >= COLS - 8:
                    break
                head_r = 12 + int(pos_mod(t * (spd * 0.7 + i * 0.4) + i * 5.0, 28.0))
                for r in range(12, 40):
                    dist = pos_mod(head_r - r, 28.0)
                    if dist < 9:
                        fade = 1.0 - dist / 9.0
                        cv.blend(r, cc, hex_rgb("#CCFBF1" if dist < 1.5 else "#34D399"), 0.82 * fade, 0.92 * fade)

    elif lt == "drifting_vessel":
        kind = layer["kind"]
        row = layer["row"]
        d_sign = layer["direction"]
        cx = int(round(pos_mod(20.0 + t * 1.15 * d_sign, float(COLS + 16)) - 8.0))
        # Hull
        hull_w = 3 if kind == "sailboat" else 5
        for dc in range(-hull_w, hull_w + 1):
            cv.set(row, cx + dc, hex_rgb("#D97706" if kind == "icebreaker" else "#CBD5E1"), 0.80)
        if kind == "sailboat":
            for dr in range(1, 5):
                for dc in range(0, max(1, 4 - dr)):
                    cv.set(row - dr, cx - dc * d_sign, hex_rgb("#F8FAFC"), 0.92)
        else:
            cv.set(row - 1, cx - d_sign, hex_rgb("#E2E8F0"), 0.84)
            cv.set(row - 2, cx - d_sign, hex_rgb("#FBBF24"), 0.94)
        if layer["searchlight"]:
            for step in range(1, 11):
                bc = cx + d_sign * (hull_w + step)
                br = row - 1 - step // 5
                fade = 1.0 - step / 11.0
                cv.blend(br, bc, hex_rgb("#FEF3C7"), 0.48 * fade, 0.72 * fade)

    elif lt == "weather_particles":
        kind = layer["kind"]
        counts = {"light": 8, "medium": 16, "rich": 26}
        cnt = counts.get(layer["intensity"], 16)
        wind = layer["wind"]

        if kind == "shooting_stars":
            n_meteors = 1 if layer["intensity"] == "light" else 2
            for m in range(n_meteors):
                period = 6.5 + m * 3.2
                cyc = math.floor((t + m * 2.7) / period)
                loc = (t + m * 2.7) - cyc * period
                if 0.0 <= loc <= 1.35:
                    u1 = hash_unit(seed + int(cyc) * 977 + m * 31)
                    u2 = hash_unit(seed + int(cyc) * 613 + m * 73)
                    d_dir = 1.0 if u2 >= 0.5 else -1.0
                    sc = (10.0 + u1 * 36.0) if d_dir > 0 else (34.0 + u1 * 36.0)
                    sr = 3.0 + u2 * 11.0
                    prog = loc / 1.35
                    hc, hr = sc + d_dir * prog * 17.0, sr + prog * 6.0
                    for tail in range(5):
                        tc, tr = int(round(hc - d_dir * tail)), int(round(hr - tail * 0.36))
                        if 1 <= tr <= 22 and 1 <= tc < COLS - 1 and cv.lit[tr][tc] < 0.45:
                            fade = (1.0 - tail / 5.0) * math.sin(prog * math.pi)
                            if fade > 0.1:
                                cv.blend(tr, tc, hex_rgb("#FFF9E6" if tail == 0 else "#93C5FD"), 0.90 * fade, 0.95 * fade)
        else:
            for i in range(cnt):
                h1 = hash_unit(seed + i * 173 + 11)
                h2 = hash_unit(seed + i * 311 + 47)
                if kind == "rain":
                    spd = 16.0 + h2 * 8.0
                    ry = pos_mod(h1 * ROWS + t * spd, float(ROWS))
                    rx = pos_mod(h2 * COLS + t * wind * 8.0, float(COLS))
                    ir, ic = int(ry), int(rx)
                    if not (2 <= ir <= 10 and 24 <= ic <= 55):
                        cv.blend(ir, ic, hex_rgb("#93C5FD"), 0.55, 0.62)
                        cv.blend(ir - 1, int(rx - wind * 0.5), hex_rgb("#60A5FA"), 0.32, 0.40)
                elif kind == "snow":
                    spd = 3.2 + h2 * 2.2
                    ry = pos_mod(h1 * ROWS + t * spd, float(ROWS))
                    sway = 1.8 * math.sin(t * 1.4 + i)
                    rx = pos_mod(h2 * COLS + sway + t * wind * 3.0, float(COLS))
                    ir, ic = int(ry), int(rx)
                    if not (2 <= ir <= 10 and 24 <= ic <= 55):
                        cv.blend(ir, ic, hex_rgb("#F1F5F9"), 0.72, 0.80)
                elif kind == "rising_embers":
                    period = 6.5 + h2 * 3.5
                    u = pos_mod(t * 0.85 + h1 * period, period) / period
                    ir = int(round(39.0 - u * 26.0))
                    ic = int(round(pos_mod(14.0 + h2 * 52.0 + 2.4 * math.sin(u * 5.0 + i) + u * wind * 8.0, float(COLS))))
                    fade = math.sin(u * math.pi)
                    if 11 <= ir < ROWS and fade > 0.15:
                        cv.blend(ir, ic, hex_rgb("#FCD34D"), 0.78 * fade, 0.88 * fade)
                elif kind == "fireflies":
                    ir = 14 + int(h1 * 24.0 + 1.8 * math.sin(t * 0.9 + i))
                    ic = int(pos_mod(h2 * COLS + 2.5 * math.cos(t * 0.7 + i * 1.7), float(COLS)))
                    glow = max(0.0, math.sin(t * (1.8 + h2 * 1.5) + i * 2.3))
                    if glow > 0.25:
                        cv.blend(ir, ic, hex_rgb("#FDE68A"), 0.80 * glow, 0.90 * glow)

    elif lt == "flocking_birds":
        base_r = layer["row"]
        cnt = layer["count"]
        d_sign = layer["direction"]
        lead_x = int(round(pos_mod(15.0 + t * 2.3 * d_sign, float(COLS + 20)) - 10.0))
        lead_y = base_r + int(round(1.1 * math.sin(t * 0.85)))
        for idx in range(cnt):
            bx = lead_x - idx * 4 * d_sign
            by = lead_y + (idx % 2) * 2
            wing_up = int(math.floor(t * 4.6 + idx)) % 2 == 0
            if 11 <= by < ROWS - 6:
                cv.blend(by, bx, hex_rgb("#CBD5E1"), 0.65, 0.60)
                wy = by - 1 if wing_up else by
                cv.blend(wy, bx - 1, hex_rgb("#94A3B8"), 0.55, 0.50)
                cv.blend(wy, bx + 1, hex_rgb("#94A3B8"), 0.55, 0.50)


def finalize_scene_spec(
    scene_spec: Any,
    fallback_light: str = "moonlit",
    variation_seed: str = "2026-12-06:composed_stage",
) -> Dict[str, Any]:
    """Validate `scene_spec` and apply deterministic t=0 density pruning so signatures match at all times `t`."""
    valid_spec = validate_scene_spec(scene_spec, fallback_light=fallback_light)
    seed = djb2_seed(variation_seed)
    layers = list(valid_spec["layers"])

    def probe_lit(cur_layers: List[Dict[str, Any]]) -> int:
        cv = Canvas()
        for lyr in cur_layers:
            _draw_primitive(cv, lyr, seed=seed, t=0.0)
        return sum(1 for row in cv.lit for v in row if v >= 0.26)

    lit_count = probe_lit(layers)
    while lit_count > int(COLS * ROWS * 0.46) and len(layers) > 3:
        droppable = [i for i, x in enumerate(layers) if PRIMITIVE_Z_BAND[x["type"]] >= 4 or x["type"] == "cloud_bands"]
        if not droppable and lit_count > int(COLS * ROWS * 0.48):
            # Secondary relief when multiple Band-1 phenomena stack (e.g. sun + full aurora)
            band1 = [i for i, x in enumerate(layers) if x["type"] in ("aurora_curtain", "celestial_body")]
            if len(band1) >= 2:
                droppable = [band1[-1]]
        if not droppable:
            break
        layers.pop(droppable[-1])
        lit_count = probe_lit(layers)

    valid_spec["layers"] = layers
    valid_spec["signature"] = scene_spec_signature(valid_spec)
    return valid_spec


def build_composed_scene(
    scene_spec: Dict[str, Any],
    art_direction: Optional[Dict[str, Any]] = None,
    variation_seed: str = "2026-12-06:composed_stage",
    t: float = 0.0,
) -> Dict[str, Any]:
    """Render a finalized `scene_spec` into DailyPulse's `80x45` scene dict + apply stateless `art_direction`."""
    ad_light = (art_direction or {}).get("light", "moonlit") if isinstance(art_direction, dict) else "moonlit"
    valid_spec = finalize_scene_spec(scene_spec, fallback_light=ad_light, variation_seed=variation_seed)
    seed = djb2_seed(variation_seed)
    layers = valid_spec["layers"]

    cv = Canvas()
    for lyr in layers:
        _draw_primitive(cv, lyr, seed=seed, t=t)

    scene: Dict[str, Any] = {
        "id": "composed_stage",
        "name_zh": "今日像素剧场",
        "name_en": "Daily Kinetic Stage",
        "board_bg": rgb_hex(cv.board_bg),
        "grid": cv.grid,
        "lit": cv.lit,
        "kicker": "DAILY PULSE",
        "caption": "",
        "acc": cv.acc,
        "fg": cv.fg,
        "scene_spec": valid_spec,
    }

    if art_direction is not None:
        has_prism = any(x["type"] == "data_streams" and x.get("mode") == "prism_dispersion" for x in layers)
        ad_no_mirror = dict(art_direction, mirror=False) if isinstance(art_direction, dict) else {"mirror": False}
        AD.apply_art_direction(
            scene,
            ad_no_mirror,
            variation_seed,
            tint_cap_override=0.50 if has_prism else 1.05,
        )
        scene["art_direction"] = ad_no_mirror
    else:
        scene["accent_hex"] = rgb_hex(scene["acc"])
    return scene
