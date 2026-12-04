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


if __name__ == "__main__":
    unittest.main()
