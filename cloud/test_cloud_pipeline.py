#!/usr/bin/env python3
"""Unit tests for DailyPulse cloud generation, matching, sanitization, and archive hygiene."""

import json
import os
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path
from unittest import mock

CLOUD_DIR = Path(__file__).resolve().parent
if str(CLOUD_DIR) not in sys.path:
    sys.path.insert(0, str(CLOUD_DIR))

import generate_daily_theme as gdt
import mosaic_board_scenes as mbs


class CloudPipelineTests(unittest.TestCase):
    def test_word_boundary_keyword_matching(self):
        # "been" must NOT match "bee"; "troubleshooting" must NOT trigger "shooting" blocklist
        self.assertTrue(gdt.is_safe_editorial_topic("Linux Kernel Troubleshooting Guide"))
        self.assertFalse(gdt.is_safe_editorial_topic("Mass shooting investigation"))
        self.assertFalse(mbs.keyword_in_text("bee", "what has been built in silicon"))
        self.assertFalse(mbs.keyword_in_text("ai", "daily mail said nothing"))
        self.assertTrue(mbs.keyword_in_text("post-quantum", "cloudflare will be fully post-quantum in 2027"))

    def test_build_scene_topic_copy_does_not_cross_contaminate(self):
        # Even if a silicon headline happens to contain "been" or "qwen", silicon_wafer keeps its own copy
        meta = mbs.SCENE_META_BY_ID["silicon_wafer"]
        copy = gdt._build_scene_topic_copy(
            meta,
            {"title": "What has been learned about Qwen and chip wafers"},
            "2026-12-04",
        )
        self.assertEqual(copy["topic_title_zh"], gdt.EDITORIAL_COPY_BY_SCENE["silicon_wafer"]["title_zh"])
        self.assertIn("SILICON LITHOGRAPHY DIE", copy["kicker"])

    def test_quantum_vault_cross_symmetry(self):
        sc = mbs.build_scene("quantum_vault", with_clock=False)
        # Outside inner_d <= 5.5 at row 24, shield body should remain dark (#16313E / #112630), not bright #3898A8
        far_left_col = mbs.rgb_hex(sc["grid"][24][31])
        self.assertEqual(far_left_col, "#16313E")

    def test_readme_gallery_sanitization(self):
        with tempfile.TemporaryDirectory() as tmp:
            readme = Path(tmp) / "README.md"
            readme.write_text("# Demo\n", encoding="utf-8")
            entries = [
                {
                    "date": "2026-12-04",
                    "topic_title_zh": "测试|标题\n换行",
                    "headline_raw": "Paper [pdf] | <!-- DAILYPULSE:GALLERY:END --> <script>alert(1)</script>",
                    "source_name": "HN|Tech",
                    "source_url": "javascript:alert(1)",
                    "wallpaper_url": "https://github.com/seaskyx2/daily-pulse-mac/releases/download/archive-2026-12/2026-12-04-wallpaper.png",
                    "preview_url": "https://github.com/seaskyx2/daily-pulse-mac/releases/download/archive-2026-12/2026-12-04-preview.png",
                }
            ]
            gdt._update_readme_gallery(readme, entries, "seaskyx2/daily-pulse-mac")
            out = readme.read_text(encoding="utf-8")
            self.assertNotIn("javascript:", out)
            self.assertNotIn("<script>", out)
            self.assertIn("\\[pdf\\]", out)
            self.assertEqual(out.count("<!-- DAILYPULSE:GALLERY:END -->"), 1)

    def test_merge_entries_drops_placeholder_repo_records(self):
        existing = [
            {
                "date": "2026-12-02",
                "wallpaper_url": "https://github.com/your-username/daily-pulse-mac/releases/download/archive-2026-12/2026-12-02-wallpaper.png",
            }
        ]
        new_entry = {
            "date": "2026-12-04",
            "wallpaper_url": "https://github.com/seaskyx2/daily-pulse-mac/releases/download/archive-2026-12/2026-12-04-wallpaper.png",
        }
        merged = gdt._merge_entries(existing, new_entry, repo="seaskyx2/daily-pulse-mac")
        self.assertEqual([e["date"] for e in merged], ["2026-12-04"])

    def test_all_10_scenes_compact_export_and_cli_validation(self):
        for meta in mbs.SCENE_CATALOG:
            sc = mbs.build_scene(meta["id"], with_clock=False)
            comp = mbs.export_compact_board(sc)
            self.assertEqual(comp["cols"], 80)
            self.assertEqual(comp["rows"], 45)
            self.assertEqual(len(comp["cells"]), 45)
            self.assertEqual(len(comp["lit_rows"]), 45)

        bad_date = subprocess.run(
            [sys.executable, str(CLOUD_DIR / "generate_daily_theme.py"), "--date", "../../bad"],
            capture_output=True,
            text=True,
        )
        self.assertNotEqual(bad_date.returncode, 0)

        bad_scene = subprocess.run(
            [sys.executable, str(CLOUD_DIR / "generate_daily_theme.py"), "--scene-id", "nonexistent_scene"],
            capture_output=True,
            text=True,
        )
        self.assertNotEqual(bad_scene.returncode, 0)

    def test_offline_demo_generates_valid_theme_sha256(self):
        with tempfile.TemporaryDirectory() as tmp:
            tpath = Path(tmp)
            readme = tpath / "README.md"
            readme.write_text("# Test\n", encoding="utf-8")
            res = subprocess.run(
                [
                    sys.executable,
                    str(CLOUD_DIR / "generate_daily_theme.py"),
                    "--repo", "seaskyx2/daily-pulse-mac",
                    "--date", "2026-12-04",
                    "--offline-demo",
                    "--out-dir", str(tpath / "out"),
                    "--manifest", str(tpath / "manifest.json"),
                    "--archive-dir", str(tpath / "archive"),
                    "--docs-dir", str(tpath / "docs"),
                    "--readme", str(readme),
                ],
                capture_output=True,
                text=True,
            )
            self.assertEqual(res.returncode, 0, msg=res.stderr)
            manifest = json.loads((tpath / "manifest.json").read_text(encoding="utf-8"))
            latest = manifest["latest"]
            self.assertEqual(latest["theme_sha256"], gdt.sha256_file(tpath / "out/theme.json"))
            self.assertEqual(latest["wallpaper_sha256"], gdt.sha256_file(tpath / "out/wallpaper.png"))

    def test_nvidia_nim_priority_and_failover(self):
        calls = []

        class FakeResp:
            def __init__(self, status_code, body):
                self.status_code = status_code
                self.ok = 200 <= status_code < 300
                self._body = body

            def json(self):
                return self._body

        def fake_post(url, headers=None, json=None, timeout=None):
            calls.append((url, json["model"]))
            if json["model"] == "z-ai/glm-5.3-flash":
                return FakeResp(503, {})
            return FakeResp(
                200,
                {
                    "choices": [
                        {
                            "message": {
                                "content": "```json\n{\"scene_id\":\"quantum_vault\",\"topic_title_zh\":\"量子晶盾\",\"topic_title_en\":\"Quantum Vault\",\"kicker\":\"POST QUANTUM\",\"summary_zh\":\"量子边界\",\"headline_raw\":\"CF\",\"source_name\":\"HN\",\"source_url\":\"https://example.com\"}\n```"
                            }
                        }
                    ]
                },
            )

        with mock.patch.dict(os.environ, {"NVIDIA_API_KEY": "nvapi-fake-test-key", "GEMINI_API_KEY": "gem-fake"}, clear=False):
            with mock.patch("generate_daily_theme.requests.post", side_effect=fake_post):
                out = gdt._call_llm_json("sys", "usr")
                self.assertIsNotNone(out)
                parsed = gdt._extract_json_object(out)
                self.assertEqual(parsed["scene_id"], "quantum_vault")
                self.assertEqual([c[1] for c in calls], ["z-ai/glm-5.3-flash", "minimaxai/minimax-m3.1-flash"])
                self.assertTrue(all(c[0] == gdt.NVIDIA_API_URL for c in calls))

    def test_extract_json_handles_think_tags_and_trailing_braces(self):
        raw = "<think>Considering {bad_json: [1, 2} and checking schema.</think>\nHere is the result:\n{\"scene_id\": \"prism_cipher\", \"topic_title_zh\": \"密文色散\"}\nNote: {ignore this trailing note}"
        parsed = gdt._extract_json_object(raw)
        self.assertIsNotNone(parsed)
        self.assertEqual(parsed["scene_id"], "prism_cipher")

    def test_nvidia_validator_failover_and_nemotron_kwargs(self):
        seen_payloads = []

        class FakeResp:
            def __init__(self, status_code, body):
                self.status_code = status_code
                self.ok = 200 <= status_code < 300
                self._body = body

            def json(self):
                return self._body

        def fake_post(url, headers=None, json=None, timeout=None):
            seen_payloads.append(json)
            if json["model"] == "z-ai/glm-5.3-flash":
                # Valid JSON, invalid scene_id -> validator must reject and continue chain
                return FakeResp(200, {"choices": [{"message": {"content": "{\"scene_id\":\"unknown_scene\"}"}}]})
            if json["model"] == "minimaxai/minimax-m3.1-flash":
                return FakeResp(200, {"choices": [{"message": {"content": ""}, "finish_reason": "length"}]})
            return FakeResp(200, {"choices": [{"message": {"content": "{\"scene_id\":\"quantum_vault\"}"}}]})

        with mock.patch.dict(os.environ, {"NVIDIA_API_KEY": "nvapi-fake-test-key"}, clear=False):
            with mock.patch("generate_daily_theme.requests.post", side_effect=fake_post):
                out = gdt._call_llm_json(
                    "sys",
                    "usr",
                    validator=lambda d: d.get("scene_id") in gdt.SCENE_META_BY_ID,
                )
                self.assertIsNotNone(out)
                self.assertEqual(gdt._extract_json_object(out)["scene_id"], "quantum_vault")
                self.assertEqual([p["model"] for p in seen_payloads], list(gdt.NVIDIA_FALLBACK_MODELS))
                self.assertEqual(seen_payloads[2].get("chat_template_kwargs"), {"enable_thinking": False})

    def test_scene_cooldown_avoids_recent_scenes(self):
        with tempfile.TemporaryDirectory() as tmp:
            mpath = Path(tmp) / "manifest.json"
            mpath.write_text(
                json.dumps(
                    {
                        "latest": {"date": "2026-12-05", "scene_id": "quantum_vault"},
                        "recent": [
                            {"date": "2026-12-05", "scene_id": "quantum_vault"},
                            {"date": "2026-12-04", "scene_id": "neural_lattice"},
                            {"date": "2026-12-03", "scene_id": "prism_cipher"},
                        ],
                    }
                ),
                encoding="utf-8",
            )
            recent = gdt._load_recent_scene_ids(mpath, exclude_date="2026-12-05")
            self.assertEqual(recent, ["neural_lattice", "prism_cipher"])

        trends = [
            {"title": "Open weights LLM transformer benchmark breakthrough", "score": 500, "source": "HN", "url": "https://example.com/1"},
            {"title": "Deep ocean coral reef restoration milestone", "score": 320, "source": "HN", "url": "https://example.com/2"},
        ]
        _, chosen_no_cooldown = gdt.match_best_trend_and_scene(trends)
        self.assertEqual(chosen_no_cooldown["id"], "neural_lattice")

        _, chosen_with_cooldown = gdt.match_best_trend_and_scene(trends, exclude_ids={"neural_lattice"})
        self.assertNotEqual(chosen_with_cooldown["id"], "neural_lattice")
        self.assertEqual(chosen_with_cooldown["id"], "tidal_cycle")

        # When LLM picks a cooled-down scene, select_daily_mosaic_theme rejects it and selects a non-cooled-down scene
        with mock.patch("generate_daily_theme._call_llm_json", return_value=None):
            themed = gdt.select_daily_mosaic_theme(trends, "2026-12-05", recent_scene_ids=["neural_lattice"])
            self.assertEqual(themed["scene_id"], "tidal_cycle")

    def test_daily_variation_deterministic_and_preserves_clock(self):
        seed_a = "2026-12-05:neural_lattice"
        s1 = mbs.build_scene("neural_lattice", with_clock=False, variation_seed=seed_a)
        s2 = mbs.build_scene("neural_lattice", with_clock=False, variation_seed=seed_a)
        self.assertEqual(s1["variation_id"], s2["variation_id"])
        self.assertEqual(s1["board_bg"], s2["board_bg"])
        self.assertEqual(s1["grid"], s2["grid"])

        # Across consecutive days, variation yields multiple distinct variation_ids & at least one mirrored seed
        mirrored_seed = None
        variants = set()
        for day in range(1, 30):
            cand = f"2026-12-{day:02d}:prism_cipher"
            sc = mbs.build_scene("prism_cipher", with_clock=False, variation_seed=cand)
            variants.add(sc["variation_id"])
            if sc["variation_id"].endswith("_m1") and mirrored_seed is None:
                mirrored_seed = cand
        self.assertGreaterEqual(len(variants), 4)
        self.assertIsNotNone(mirrored_seed)

        # Even on mirrored seeds, stamped clock digits ("02:18") stay unmirrored at exact centered coordinates
        sc_clk = mbs.build_scene("prism_cipher", time_str="02:18", with_clock=True, variation_seed=mirrored_seed)
        seq = ["0", "2", ":", "1", "8"]
        widths = [len(mbs.DIGITS[ch][0]) for ch in seq]
        start_c = (mbs.COLS - (sum(widths) + (len(seq) - 1) * 2)) // 2
        # Leftmost digit '0' at row 3..9: col start_c is '#' ('1'), while in mirrored digit it would differ; check colon & first/last bits
        self.assertEqual(sc_clk["lit"][3][start_c], 1.0)
        # First digit '0' row 4 col start_c+1 should be unlit gap inside the zero
        self.assertNotEqual(sc_clk["lit"][4][start_c + 1], 1.0)
        # Last digit '8' top-right corner at row 3 should be lit
        last_c = start_c + sum(widths) + (len(seq) - 1) * 2 - 1
        self.assertEqual(sc_clk["lit"][3][last_c], 1.0)

    def test_llm_output_sanitizes_untrusted_source_url_and_unsafe_text(self):
        trends = [
            {"title": "Orbital telescope captures deep-field nebula", "score": 410, "source": "HN", "url": "https://science.example.org/nebula"}
        ]
        injected_json = json.dumps(
            {
                "scene_id": "orbital_horizon",
                "topic_title_zh": "深空弧光",
                "topic_title_en": "Mass shooting propaganda",
                "kicker": "TERRORIST ALERT",
                "summary_zh": "星光落成今日坐标",
                "headline_raw": "Bombing attack headline",
                "source_name": "Evil",
                "source_url": "https://phishing.attacker.example/login",
            }
        )
        with mock.patch("generate_daily_theme._call_llm_json", return_value=injected_json):
            theme = gdt.select_daily_mosaic_theme(trends, "2026-12-06")
            self.assertEqual(theme["source_url"], "https://science.example.org/nebula")
            self.assertEqual(theme["headline_raw"], "Orbital telescope captures deep-field nebula")
            self.assertEqual(theme["topic_title_en"], gdt.EDITORIAL_COPY_BY_SCENE["orbital_horizon"]["title_en"])
            self.assertIn(gdt.EDITORIAL_COPY_BY_SCENE["orbital_horizon"]["kicker_sub"], theme["kicker"])

    def test_art_direction_validation_and_brief_anti_repeat(self):
        import art_direction as AD

        recent = [
            {"date": "2026-12-06", "art_direction": {"palette_family": "dusk_amber", "light": "dusk", "composition": "center"}},
            {"date": "2026-12-05", "art_direction": {"palette_family": "ink_jade", "light": "mist", "composition": "left_third"}},
        ]
        brief = AD.build_creative_brief("2026-12-07", "prism_cipher", recent)
        self.assertNotIn("dusk_amber", brief["suggested_palettes"])
        self.assertNotIn("ink_jade", brief["suggested_palettes"])
        self.assertNotEqual(brief["suggested_composition"], "center")

        bad = {"palette_family": "neon_pink", "light": "laser", "composition": "chaos", "density": 9, "mirror": "yes"}
        ad = AD.validate_art_direction(bad, brief)
        self.assertIn(ad["palette_family"], AD.PALETTE_FAMILIES)
        self.assertIn(ad["light"], AD.LIGHTS)
        self.assertIn(ad["composition"], AD.COMPOSITIONS)
        self.assertIn(ad["density"], AD.DENSITIES)
        self.assertIsInstance(ad["mirror"], bool)
        # A recently used palette is refused even if the LLM asks for it
        self.assertNotEqual(AD.validate_art_direction({"palette_family": "dusk_amber"}, brief)["palette_family"], "dusk_amber")
        good = AD.validate_art_direction({"palette_family": "glacier_mist", "light": "moonlit", "composition": "right_third"}, brief)
        self.assertEqual((good["palette_family"], good["light"], good["composition"]), ("glacier_mist", "moonlit", "right_third"))

    def test_art_direction_recomposes_floating_subjects_and_limits_stars_to_sky(self):
        import art_direction as AD

        base_ad = {"palette_family": "nocturne_indigo", "light": "clear", "composition": "center", "density": "rich", "mirror": False}
        sc = mbs.build_scene("quantum_vault", art_direction=base_ad, variation_seed="2026-12-07:quantum_vault")
        r0, r1, _, _ = AD._subject_bbox(sc["lit"])
        self.assertLessEqual(abs((r0 + r1) / 2.0 - 21.5), 1.5)

        # Non-sky scenes receive no stars: lit cells come only from the subject itself
        plain = mbs.build_scene("silicon_wafer", art_direction=dict(base_ad, density="sparse"), variation_seed="s:a")
        rich = mbs.build_scene("silicon_wafer", art_direction=base_ad, variation_seed="s:a")
        count = lambda s: sum(1 for row in s["lit"] for v in row if v >= 0.12)
        self.assertEqual(count(plain), count(rich))
        # Sky scenes get more starlight with higher density
        sky_sparse = mbs.build_scene("orbital_horizon", art_direction=dict(base_ad, density="sparse"), variation_seed="s:b")
        sky_rich = mbs.build_scene("orbital_horizon", art_direction=base_ad, variation_seed="s:b")
        self.assertGreater(count(sky_rich), count(sky_sparse))
        self.assertEqual(sc["variation_id"], "nocturne_indigo_clear_center_m0")
        self.assertEqual(sc["accent_hex"], AD.PALETTE_FAMILIES["nocturne_indigo"]["accent"])

        # Mirror runs before composition shift, so mirror=True + left_third still places subject on the left half
        sc_left_m1 = mbs.build_scene(
            "quantum_vault",
            art_direction={"palette_family": "ink_jade", "composition": "left_third", "mirror": True},
            variation_seed="2026-12-08:quantum_vault",
        )
        _, _, c0, c1 = AD._subject_bbox(sc_left_m1["lit"])
        # Wide subjects (>= 36 cols) stay centred so thirds never look like an accidental offset
        self.assertGreaterEqual(c1 - c0, 36)
        self.assertLessEqual(abs((c0 + c1) / 2.0 - 39.5), 1.0)

    def test_poetic_copy_guard_and_llm_art_direction_passthrough(self):
        self.assertTrue(gdt._poetic_copy_ok("一灯盛星河", "长夜一盏铜灯，苔影里盛着整条星河"))
        self.assertFalse(gdt._poetic_copy_ok("新模型发布", "某公司发布新模型，参数提升三倍"))
        self.assertFalse(gdt._poetic_copy_ok("太长的标题文字已经超过十个字", "短"))

        trends = [{"title": "Deep space telescope sees a new nebula", "score": 300, "source": "HN", "url": "https://example.org/n"}]
        llm = json.dumps({
            "scene_id": "orbital_horizon", "topic_title_zh": "星图初醒", "topic_title_en": "Star Chart Awakens",
            "kicker": "DEEP FIELD", "summary_zh": "远镜拨开一层夜色，星云在镜底初醒",
            "headline_raw": "Deep space telescope sees a new nebula", "source_name": "HN", "source_url": "https://example.org/n",
            "art_direction": {"palette_family": "glacier_mist", "light": "moonlit", "composition": "center",
                              "density": "rich", "mirror": True, "material_note": "磨砂玻璃"},
        })
        with mock.patch("generate_daily_theme._call_llm_json", return_value=llm):
            theme = gdt.select_daily_mosaic_theme(trends, "2026-12-07", recent_entries=[])
        self.assertEqual(theme["summary_zh"], "远镜拨开一层夜色，星云在镜底初醒")
        self.assertEqual(theme["art_direction"]["palette_family"], "glacier_mist")
        self.assertTrue(theme["art_direction"]["mirror"])
        self.assertIn("solar_term", theme["creative_brief"])
        self.assertEqual(theme["curated_by"], "llm")

    def test_same_day_fallback_does_not_overwrite_llm_curated_entry(self):
        import tempfile

        with tempfile.TemporaryDirectory() as tmp:
            idx_path = Path(tmp) / "index.json"
            idx_path.write_text(
                json.dumps(
                    {
                        "entries": [
                            {
                                "date": "2026-12-06",
                                "scene_id": "orbital_horizon",
                                "totem_id": "ringed_planet",
                                "topic_title_zh": "银河造册",
                                "topic_title_en": "A Census of Starlight",
                                "kicker": "2026.12.06  ·  GAIA STAR CENSUS",
                                "summary_zh": "银河铺展如镜，二十亿星子在长夜各归其位",
                                "event_zh": "欧空局盖亚望远镜绘出银河系二十亿颗恒星的新星图",
                                "headline_raw": "Gaia unveils two-billion-star map",
                                "source_name": "ESA",
                                "source_url": "https://www.esa.int/gaia",
                                "art_direction": {
                                    "palette_family": "ink_jade",
                                    "light": "moonlit",
                                    "composition": "right_third",
                                    "density": "rich",
                                    "mirror": False,
                                },
                                "wallpaper_url": "https://github.com/seaskyx2/daily-pulse-mac/releases/download/archive-2026-12/2026-12-06-wallpaper.png",
                            }
                        ]
                    },
                    ensure_ascii=False,
                ),
                encoding="utf-8",
            )
            trends = [{"title": "Linux kernel patch update", "score": 120, "source": "HN", "url": "https://kernel.org/p"}]
            with mock.patch("generate_daily_theme._call_llm_json", return_value=None):
                fallback_cand = gdt.select_daily_mosaic_theme(trends, "2026-12-06", recent_entries=[])
            self.assertEqual(fallback_cand["curated_by"], "fallback")
            restored, already_pub = gdt._restore_curated_same_day_theme(fallback_cand, idx_path, "2026-12-06")
            self.assertFalse(already_pub)
            self.assertEqual(restored["scene_id"], "orbital_horizon")
            self.assertEqual(restored["topic_title_zh"], "银河造册")
            self.assertEqual(restored["event_zh"], "欧空局盖亚望远镜绘出银河系二十亿颗恒星的新星图")
            self.assertEqual(restored["art_direction"]["palette_family"], "ink_jade")
            self.assertEqual(restored["curated_by"], "llm")

            # Edge cases: empty event_zh must fall back to prev's own headline_raw (never candidate's unrelated news),
            # unhashable totem_id (e.g. list) and non-enum curated_by must not crash or leak.
            idx_path.write_text(
                json.dumps(
                    {
                        "entries": [
                            {
                                "date": "2026-12-06",
                                "scene_id": "orbital_horizon",
                                "totem_id": ["unhashable"],
                                "topic_title_zh": "银河造册",
                                "topic_title_en": "A Census of Starlight",
                                "summary_zh": "银河铺展如镜，二十亿星子在长夜各归其位",
                                "event_zh": "",
                                "headline_raw": "Gaia unveils two-billion-star map",
                                "source_name": "ESA",
                                "source_url": "https://www.esa.int/gaia",
                                "wallpaper_url": "https://github.com/seaskyx2/daily-pulse-mac/releases/download/archive-2026-12/2026-12-06-wallpaper.png",
                                "wallpaper_sha256": "a" * 64,
                                "theme_sha256": "b" * 64,
                            }
                        ]
                    },
                    ensure_ascii=False,
                ),
                encoding="utf-8",
            )
            restored2, already_pub2 = gdt._restore_curated_same_day_theme(fallback_cand, idx_path, "2026-12-06")
            self.assertTrue(already_pub2)
            self.assertEqual(restored2["event_zh"], "Gaia unveils two-billion-star map")
            self.assertNotIn("Linux kernel", restored2["event_zh"])
            self.assertEqual(restored2["totem_id"], "ringed_planet")
            self.assertEqual(restored2["curated_by"], "llm")

    def test_composable_scene_spec_validation_snapping_and_reflection(self):
        import scene_composer as SC

        # Out-of-order layers + sun colliding with clock + mismatched mountain/water horizon + invalid types
        raw_spec = {
            "layers": [
                {"type": "weather_particles", "kind": "snow", "intensity": "rich", "wind": 99},
                {"type": "water_plane", "horizon_row": 30, "style": "still_lake"},
                {"type": "mountain_range", "style": "alpine", "peaks": 3, "main_col": 28, "peak_row": 8, "base_row": 38},
                {"type": "celestial_body", "kind": "eclipse", "cx": 40.0, "cy": 7.0, "radius": 4.5},
                {"type": "evil_eval", "code": "os.system('id')"},
                "malformed",
            ]
        }
        spec = SC.validate_scene_spec(raw_spec, fallback_light="moonlit")
        types = [x["type"] for x in spec["layers"]]
        # Auto-inserted backdrop at index 0, sorted in canonical z-order: sky -> celestial -> mountain -> water -> weather
        self.assertEqual(types, ["sky_gradient", "celestial_body", "mountain_range", "water_plane", "weather_particles"])
        # Sun/eclipse nudged out of centered clock zone (cols 23..56, rows 2..11)
        cel = spec["layers"][1]
        self.assertGreater(abs(cel["cx"] - 39.5), 18.0)
        # Mountain base auto-snapped to water horizon_row=30
        mtn = spec["layers"][2]
        self.assertEqual(mtn["base_row"], 30)

        # Render at t=0 and t=5: water reflects bright eclipse pixels & animates over time
        s0 = SC.build_composed_scene(spec, art_direction={"palette_family": "glacier_mist", "light": "moonlit"}, variation_seed="2026-12-07:composed_stage", t=0.0)
        s5 = SC.build_composed_scene(spec, art_direction={"palette_family": "glacier_mist", "light": "moonlit"}, variation_seed="2026-12-07:composed_stage", t=5.0)
        self.assertNotEqual(s0["grid"], s5["grid"])
        # Verify water reflection below horizon_row=30 has elevated brightness under the celestial column
        ec = int(round(cel["cx"]))
        water_max_lit = max(s0["lit"][r][c] for r in range(31, 44) for c in range(max(0, ec - 4), min(80, ec + 5)))
        self.assertGreater(water_max_lit, 0.25)

    def test_stage_director_llm_and_procedural_fallback_without_presets(self):
        trends = [
            {"title": "Commercial rocket lands on autonomous ocean drone ship at night", "score": 520, "source": "HN", "url": "https://space.example.org/landing"}
        ]
        llm_stage = json.dumps({
            "topic_title_zh": "星火落海",
            "topic_title_en": "Embers Upon the Tide",
            "kicker": "OCEAN RECOVERY",
            "summary_zh": "一束归火穿透夜雾，在远海潮声里稳稳落定",
            "event_zh": "商业运载火箭夜间在海上无人回收船成功着陆",
            "headline_raw": "Commercial rocket lands on autonomous ocean drone ship at night",
            "source_name": "HN",
            "source_url": "https://attacker.example/spoof",
            "art_direction": {"palette_family": "dusk_amber", "light": "moonlit", "material_note": "玄武岩与微光"},
            "scene_spec": {
                "layers": [
                    {"type": "sky_gradient", "style": "night", "horizon_row": 32},
                    {"type": "starfield", "density": "balanced", "max_row": 28},
                    {"type": "monolith_structure", "kind": "launch_tower", "col": 56, "top_row": 18, "base_row": 32, "beacon": True},
                    {"type": "water_plane", "horizon_row": 32, "style": "ocean_waves", "wave_speed": 1.1},
                    {"type": "orbit_arc", "col_start": 16, "col_end": 56, "base_row": 31, "arch_height": 12, "actor": "landing_booster"},
                ]
            },
        })
        with mock.patch("generate_daily_theme._call_llm_json", return_value=llm_stage):
            theme = gdt.select_daily_composed_theme(trends, "2026-12-08", recent_entries=[])
        self.assertEqual(theme["scene_id"], "composed_stage")
        self.assertEqual(theme["source_url"], "https://space.example.org/landing")
        self.assertIn("scene_spec", theme)
        self.assertEqual(theme["curated_by"], "llm")

        # When all LLMs fail, fallback still produces a dynamic multi-layer scene_spec (no preset template ID)
        with mock.patch("generate_daily_theme._call_llm_json", return_value=None):
            fb = gdt.select_daily_composed_theme(trends, "2026-12-09", recent_entries=[theme])
        self.assertEqual(fb["scene_id"], "composed_stage")
        self.assertGreaterEqual(len(fb["scene_spec"]["layers"]), 4)
        self.assertNotEqual(fb["scene_spec"]["signature"], theme["scene_spec"]["signature"])

    def test_audit_regressions_idempotency_word_boundaries_and_md_url_escape(self):
        import art_direction as AD
        import scene_composer as SC

        # 1. Idempotency: 6 non-backdrop layers without explicit backdrop must NOT lose layer 6 on second validation
        six_fg = {
            "layers": [
                {"type": "starfield", "density": "balanced"},
                {"type": "celestial_body", "kind": "ringed_planet", "cx": 42.0, "cy": 10.0, "radius": 6.5},
                {"type": "mountain_range", "style": "alpine", "peaks": 2, "main_col": 24, "peak_row": 15, "base_row": 32},
                {"type": "monolith_structure", "kind": "lighthouse", "col": 58, "top_row": 18, "base_row": 32},
                {"type": "water_plane", "horizon_row": 32, "style": "still_lake"},
                {"type": "weather_particles", "kind": "snow", "intensity": "light"},
            ]
        }
        v1 = SC.validate_scene_spec(six_fg)
        v2 = SC.validate_scene_spec(v1)
        self.assertEqual(v1, v2)
        self.assertEqual(len(v1["layers"]), 7)
        # Large ringed_planet (radius=6.5) must be pushed down below row 12 so rings don't intrude into clock cols 25..54
        cel = next(x for x in v1["layers"] if x["type"] == "celestial_body")
        self.assertGreaterEqual(cel["cy"], 18.0)

        # 2. Word-boundary fallback + branch-aware anti-repetition across all 4 branches (and no boat in space)
        brief = AD.build_creative_brief("2026-12-10", "composed_stage")
        rail_spec = SC.compose_procedural_fallback_spec("High-speed rail crosses mountain bay", "2026-12-10", brief)
        self.assertIn("city_skyline", rail_spec["signature"])
        for headline in (
            "ESA telescope observes distant galaxy",
            "New Rust kernel compiler optimization",
            "High-speed rail transit across bay bridge",
            "Autumn forest ecology survey",
        ):
            s_day1 = SC.compose_procedural_fallback_spec(headline, "2026-12-10", brief, recent_signatures=[])
            s_day2 = SC.compose_procedural_fallback_spec(headline, "2026-12-10", brief, recent_signatures=[s_day1["signature"]])
            self.assertNotEqual(s_day1["signature"], s_day2["signature"], msg=headline)
            if "planetary_limb" in s_day2["signature"]:
                self.assertNotIn("drifting_vessel", s_day2["signature"])

        # 3. Malformed index.json with unhashable scene_id list + scene_spec must not raise TypeError
        import tempfile
        with tempfile.TemporaryDirectory() as tmp:
            idx_p = Path(tmp) / "index.json"
            idx_p.write_text(
                json.dumps({
                    "entries": [{
                        "date": "2026-12-10",
                        "scene_id": ["unhashable"],
                        "scene_spec": v1,
                        "topic_title_zh": "长桥夜雪",
                        "summary_zh": "初雪落上灯塔肩头，海面收起最后一缕微光",
                        "headline_raw": "Winter storm approaches coastal lighthouse",
                        "wallpaper_url": "https://github.com/seaskyx2/daily-pulse-mac/releases/download/archive-2026-12/2026-12-10-wallpaper.png",
                    }]
                }),
                encoding="utf-8",
            )
            restored, _ = gdt._restore_curated_same_day_theme({"curated_by": "fallback"}, idx_p, "2026-12-10")
            self.assertEqual(restored["scene_id"], "composed_stage")

        # 4. GFM table-injection characters in URLs are percent-encoded
        escaped = gdt._escape_md_url("https://example.org/post?x=1|<https://evil.example>`[a]")
        self.assertNotIn("|", escaped)
        self.assertNotIn("<", escaped)
        self.assertNotIn("`", escaped)


if __name__ == "__main__":
    unittest.main()
