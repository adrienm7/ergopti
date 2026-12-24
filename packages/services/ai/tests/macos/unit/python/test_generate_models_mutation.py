# packages/services/ai/tests/macos/unit/python/test_generate_models_mutation.py

"""
==============================================================================
MODULE: Model Catalogue Generator — Behaviour Tests
DESCRIPTION:
Network-free tests for generate_models.py: every HTTP request goes to a fake
that records the URL and keyword arguments, every file lives in a temporary
directory.

FEATURES & RATIONALE:
1. Shipped layout: the module resolves the shared identifiers and catalogue
   relative to its own file, as mounted under the app tree. The test stages the
   source in that layout instead of pre-loading its imports.
==============================================================================
"""

import contextlib
import io
import sys
import tempfile
import unittest
from pathlib import Path
from unittest import mock

import requests

HERE = str(Path(__file__).resolve().parent)
sys.path.insert(0, HERE)
try:
    from generate_models_support import (
        EMPTY_META,
        HF,
        MANIFEST_ACCEPT,
        OLLAMA,
        REGISTRY,
        FakeWeb,
        GeneratorCase,
        Response,
        load,
        stage,
    )
finally:
    sys.path.remove(HERE)


# ==========================
# ==========================
# ======= 1/ Loading =======
# ==========================
# ==========================


class LoadingTests(unittest.TestCase):
    def test_import_leaves_no_cache_in_shared_data_and_restores_the_flag(self):
        for initial in (False, True):
            with self.subTest(initial=initial), tempfile.TemporaryDirectory() as root:
                script, _ = stage(root)
                _, left = load(script, dont_write_bytecode=initial)
                self.assertEqual(left, initial)
                shared = Path(root) / "src/_shared/core/text/data"
                self.assertEqual([p.name for p in shared.iterdir()], ["identifiers.py"])


# ===================================
# ===================================
# ======= 2/ HuggingFace data =======
# ===================================
# ===================================


class RepoIdTests(GeneratorCase):
    def test_extract_repo_id(self):
        cases = [
            (None, None),
            ("", None),
            ("org/model", "org/model"),
            ("huggingface.co", "huggingface.co"),
            ("https://example.org/org/model/", "https://example.org/org/model/"),
            (f"{HF}/org/model", "org/model"),
            (f"{HF}/org/model/", "org/model"),
            (f"{HF}//org/model", "org/model"),
            (f"{HF}/Xorg/modelX", "Xorg/modelX"),
        ]
        for url, expected in cases:
            with self.subTest(url=url):
                self.assertEqual(self.gm.extract_repo_id(url), expected)


class MetadataTests(GeneratorCase):
    API = f"{HF}/api/models/org/m"
    README = f"{HF}/org/m/raw/main/README.md"

    def meta(self, body, readme=None):
        self.web({self.API: Response(body=body), self.README: readme or Response(404)})
        return self.gm.get_hf_metadata(f"{HF}/org/m")

    def test_no_url_asks_nothing(self):
        web = self.web()
        for url in (None, ""):
            self.assertEqual(self.gm.get_hf_metadata(url), EMPTY_META)
        self.assertEqual(web.calls, [])

    def test_requests_the_api_then_the_readme_with_a_timeout(self):
        web = self.web(
            {
                self.API: Response(body={"lastModified": "2025-03-04T05:06:07.000Z"}),
                self.README: Response(text="hello"),
            }
        )
        self.assertEqual(
            self.gm.get_hf_metadata(f"{HF}/org/m"),
            {"tags": [], "total_params": "N/A", "readme": "hello", "last_updated": "2025-03-04"},
        )
        self.assertEqual(web.calls, [(self.API, {"timeout": 10}), (self.README, {"timeout": 10})])

    def test_api_failures_give_the_default_and_skip_the_readme(self):
        body = {"tags": ["moe"], "lastModified": "2025-01-01T00:00:00Z"}
        answers = {
            "created": Response(201, body),
            "missing": Response(404, body),
            "offline": requests.ConnectionError("offline"),
            "not json": Response(body=requests.exceptions.JSONDecodeError("bad", "", 0)),
        }
        for label, answer in answers.items():
            with self.subTest(label):
                web = FakeWeb({self.API: answer, self.README: Response(text="x")})
                with mock.patch.object(requests, "get", web.get):
                    self.assertEqual(self.gm.get_hf_metadata(f"{HF}/org/m"), EMPTY_META)
                self.assertEqual(len(web.calls), 1)

    def test_readme_is_kept_only_from_a_200(self):
        for readme in (
            Response(404, text="nope"),
            Response(201, text="nope"),
            requests.Timeout("slow"),
        ):
            with self.subTest(readme=readme):
                meta = self.meta({"createdAt": "2024-02-03T00:00:00Z"}, readme)
                self.assertEqual(meta["readme"], "")
                self.assertEqual(meta["last_updated"], "2024-02-03")

    def test_last_modified_wins_over_creation(self):
        both = {"lastModified": "2025-09-09T1", "createdAt": "2024-01-01T1"}
        self.assertEqual(self.meta(both)["last_updated"], "2025-09-09")
        self.assertEqual(self.meta({})["last_updated"], "Unknown")

    def test_relevant_tags_are_filtered_normalised_and_sorted(self):
        cases = [
            (["pytorch", "license:mit"], []),
            (["mixture_of_experts"], ["mixture_of_experts"]),
            (["moe"], ["mixture_of_experts", "moe"]),
            (["text-generation"], ["text", "text-generation"]),
            (["conversational"], ["conversational", "text"]),
            (["reasoning", "instruct", "dsa", "vision"], ["dsa", "instruct", "reasoning"]),
            (
                ["moe", "mixture_of_experts", "conversational", "text-generation"],
                ["conversational", "mixture_of_experts", "moe", "text", "text-generation"],
            ),
        ]
        for raw, expected in cases:
            with self.subTest(raw=raw):
                self.assertEqual(self.meta({"tags": raw})["tags"], expected)

    def test_parameter_count_in_billions(self):
        cases = [
            ({"total": 9_000_000_000}, "9B"),
            ({"total": 30_532_000_000}, "30.53B"),
            ({"total": 7_500_000_000}, "7.5B"),
            ({"total": 1_235_000_001}, "1.24B"),
            ({"total": 1_234_999_999}, "1.23B"),
            ({"total": 1, "parameters": {"F32": 5_000_000_000}}, "0B"),
            ({"parameters": {"F32": 2_000_000_000, "I8": 1_000_000_000, "x": "9"}}, "3B"),
            ({"total": "8", "parameters": {"F32": 4_000_000_000}}, "4B"),
            ({"total": 0, "parameters": {"F32": 4_000_000_000}}, "N/A"),
            ({"total": -5_000_000_000}, "N/A"),
            ({}, "N/A"),
        ]
        for safetensors, expected in cases:
            with self.subTest(safetensors=safetensors):
                meta = self.meta({"safetensors": safetensors})
                self.assertEqual(meta["total_params"], expected)
        self.assertEqual(self.meta({})["total_params"], "N/A")


# ================================
# ================================
# ======= 3/ Build sizes =========
# ================================
# ================================


class RepoSizeTests(GeneratorCase):
    TREE = f"{HF}/api/models/org/m/tree/main"

    def test_sums_the_files_in_binary_gigabytes(self):
        files = [{"size": 1_000_000_000}, {"size": 234_000_000}, {"path": "dir"}, "noise"]
        web = self.web({self.TREE: Response(body=files)})
        self.assertEqual(self.gm.get_hf_repo_size_gb(f"{HF}/org/m"), 1.15)
        self.assertEqual(web.calls, [(self.TREE, {"timeout": 10})])

    def test_entries_without_a_size_weigh_nothing(self):
        # 1.145 GiB is 1229434388.48 bytes: one stray byte per entry crosses it.
        for size, expected in ((1_229_434_388, 1.14), (1_229_434_389, 1.15)):
            with self.subTest(size=size):
                files = [{"size": size}] + [{}] * 100
                web = FakeWeb({self.TREE: Response(body=files)})
                with mock.patch.object(requests, "get", web.get):
                    self.assertEqual(self.gm.get_hf_repo_size_gb(f"{HF}/org/m"), expected)

    def test_unavailable_listing_gives_none(self):
        for answer in (Response(201, [{"size": 1}]), Response(500, []), requests.Timeout()):
            with self.subTest(answer=answer):
                with mock.patch.object(requests, "get", FakeWeb({self.TREE: answer}).get):
                    self.assertIsNone(self.gm.get_hf_repo_size_gb(f"{HF}/org/m"))

    def test_no_url_asks_nothing(self):
        web = self.web()
        self.assertIsNone(self.gm.get_hf_repo_size_gb(None))
        self.assertIsNone(self.gm.get_hf_repo_size_gb(""))
        self.assertEqual(web.calls, [])


class OllamaTests(GeneratorCase):
    PAGE = f"{OLLAMA}/library/qwen:9b"
    MANIFEST = f"{REGISTRY}/qwen/manifests/9b"

    def test_manifest_url(self):
        cases = [
            (self.PAGE, self.MANIFEST),
            (f"{OLLAMA}/library/qwen", f"{REGISTRY}/qwen/manifests/latest"),
            (None, None),
            ("", None),
            ("https://example.org/library/qwen:9b", None),
            (f"{OLLAMA}/someone/qwen", None),
            (f"{OLLAMA}/library/qwen/tags", None),
            (f"{OLLAMA}/library/qwen:9b/x", None),
            (f"{OLLAMA}/library/qwen?tab=1", None),
            (f"{OLLAMA}/library/qwen:9b#top", None),
        ]
        for url, expected in cases:
            with self.subTest(url=url):
                self.assertEqual(self.gm.ollama_manifest_url(url), expected)

    def size(self, body, status=200):
        self.web({self.MANIFEST: Response(status, body)})
        return self.gm.get_ollama_size_gb(self.PAGE)

    def test_sums_the_layers_in_decimal_gigabytes(self):
        web = self.web(
            {
                self.MANIFEST: Response(
                    body={"layers": [{"size": 5_000_000_000}, {"size": 234_567_890}, {}, 7]}
                )
            }
        )
        self.assertEqual(self.gm.get_ollama_size_gb(self.PAGE), 5.23)
        self.assertEqual(web.calls, [(self.MANIFEST, {"headers": MANIFEST_ACCEPT, "timeout": 10})])

    def test_rounding_is_decimal_and_layers_without_a_size_weigh_nothing(self):
        for size, expected in ((1_234_999_999, 1.23), (1_235_000_001, 1.24)):
            with self.subTest(size=size):
                self.assertEqual(self.size({"layers": [{"size": size}] + [{}] * 100}), expected)

    def test_empty_manifest_is_no_size(self):
        self.assertIsNone(self.size({}))
        self.assertIsNone(self.size({"layers": [{"size": 0}]}))
        self.assertEqual(self.size({"layers": [{"size": 1}]}), 0.0)

    def test_failures_are_reported_and_give_none(self):
        failures = [(404, {"layers": [{"size": 9}]}), (200, ValueError("not json"))]
        for status, body in failures:
            with self.subTest(status=status):
                out = io.StringIO()
                with contextlib.redirect_stdout(out):
                    self.assertIsNone(self.size(body, status))
                self.assertIn(f"Ollama ({self.PAGE}): ", out.getvalue())

    def test_page_outside_the_library_asks_nothing(self):
        web = self.web()
        self.assertIsNone(self.gm.get_ollama_size_gb(None))
        self.assertIsNone(self.gm.get_ollama_size_gb(f"{OLLAMA}/someone/m"))
        self.assertEqual(web.calls, [])


# =============================
# =============================
# ======= 4/ Estimates ========
# =============================
# =============================


class ActiveParamsTests(GeneratorCase):
    def test_name_then_readme_then_total(self):
        cases = [
            ("Q-30B-A3B", "", "3B"),
            ("q-30b-a2.5b", "", "2.5B"),
            ("gemma-E4B", "", "4B"),
            ("gemma-e1.5b", "", "1.5B"),
            ("m-E4B-A3B", "", "3B"),
            ("Q-A3B", "9B active", "3B"),
            ("Q-E4B", "9B active", "4B"),
            ("m", "only 3b active here", "3B"),
            ("m", "2.4B-Active", "2.4B"),
            ("m", "12Bactive", "12B"),
            ("m", "6B  - active", "6B"),
            ("m", "6B parameters", "99B"),
            ("m", "", "99B"),
            ("m", None, "99B"),
        ]
        for name, readme, expected in cases:
            with self.subTest(name=name, readme=readme):
                self.assertEqual(self.gm.extract_active_params(name, readme, "99B"), expected)


class EstimateTests(GeneratorCase):
    def test_parse_params_billions(self):
        cases = [
            ("30.53B", 30.53),
            ("3b", 3.0),
            ("~7 B", 7.0),
            ("8x7B", 8 * 7 * 0.85),
            ("2X10b", 17.0),
            (None, None),
            ("", None),
            ("N/A", None),
            ("0B", None),
            ("0.0B", None),
            ("unknown", None),
            ("1x2x3B", None),
        ]
        for text, expected in cases:
            with self.subTest(text=text):
                self.assertEqual(self.gm.parse_params_billions(text), expected)

    def test_download_estimate(self):
        self.assertEqual(self.gm.estimate_download_gb("7B"), 3.85)
        self.assertEqual(self.gm.estimate_download_gb("3.333B"), 1.83)
        self.assertIsNone(self.gm.estimate_download_gb("N/A"))

    def test_ram_from_download(self):
        cases = [
            (None, None),
            (0, None),
            (-4.0, None),
            (-0.5, None),
            (0.5, 1.6),
            (2.0, 3.3),
            (10.0, 12.5),
        ]
        for download, expected in cases:
            with self.subTest(download=download):
                self.assertEqual(self.gm.estimate_ram_gb(download), expected)

    def test_hardware_prefers_the_real_download(self):
        cases = [
            ((19.0, "7B"), {"download_gb": 19.0, "ram_gb": 22.8}),
            ((None, "7B"), {"download_gb": 3.85, "ram_gb": 5.4}),
            ((0, "7B"), {"download_gb": 3.85, "ram_gb": 5.4}),
            ((None, "N/A"), {"download_gb": None, "ram_gb": None}),
            ((5.678, "7B"), {"download_gb": 5.68, "ram_gb": 7.5}),
        ]
        for args, expected in cases:
            with self.subTest(args=args):
                self.assertEqual(self.gm.calculate_hardware_requirements(*args), expected)

    def test_speed_tiers_and_their_boundaries(self):
        cases = [
            ("0.5B", 80, "Very Fast"),
            ("4B", 80, "Very Fast"),
            ("4.01B", 50, "Fast"),
            ("10B", 50, "Fast"),
            ("10.01B", 25, "Moderate"),
            ("35B", 25, "Moderate"),
            ("35.01B", 10, "Slow"),
            ("75B", 10, "Slow"),
            ("75.01B", 3, "Very Slow"),
            ("N/A", 50, "Unknown"),
            ("", 50, "Unknown"),
        ]
        for params, speed, tier in cases:
            with self.subTest(params=params):
                self.assertEqual(
                    self.gm.estimate_speed(params), {"speed_tok_s": speed, "speed_tier": tier}
                )

    def test_runtimes_and_which_url_each_lookup_receives(self):
        asked = []

        def lookup(runtime, size):
            return lambda url: asked.append((runtime, url)) or size

        lookups = {
            "mlx": lookup("mlx", 5.0),
            "ollama": lookup("ollama", 6.0),
            "mtplx": lookup("mtplx", 8.0),
        }
        full = self.gm.hardware_for_runtimes(
            {"mlx": "a", "ollama": "b", "mtplx": "c", "hf": "d"}, "7B", lookups
        )
        self.assertEqual(
            {runtime: row["download_gb"] for runtime, row in full.items()},
            {"mlx": 5.0, "ollama": 6.0, "mtplx": 8.0},
        )
        self.assertEqual(asked, [("mlx", "a"), ("ollama", "b"), ("mtplx", "c")])
        asked.clear()
        bare = self.gm.hardware_for_runtimes({"mtplx": ""}, "7B", lookups)
        estimate = {"download_gb": 3.85, "ram_gb": 5.4}
        self.assertEqual(bare, {"mlx": estimate, "ollama": estimate})
        self.assertEqual(asked, [])


# =================================
# =================================
# ======= 5/ Model entries ========
# =================================
# =================================


class EntryTests(GeneratorCase):
    def entry(self, item, total="N/A", readme="", tags=()):
        self.quiet()
        meta = {
            "tags": list(tags),
            "total_params": total,
            "readme": readme,
            "last_updated": "2025-05-05",
        }
        with mock.patch.object(self.gm, "get_hf_metadata", return_value=meta):
            return self.gm.build_model_entry(item)

    def test_full_entry_reads_each_build_from_its_own_url(self):
        out = self.quiet()
        urls = {
            "hf": f"{HF}/org/base",
            "mlx": f"{HF}/org/mlx",
            "ollama": f"{OLLAMA}/library/base:30b",
            "mtplx": f"{HF}/org/pack",
        }
        gib = 1024**3
        self.web(
            {
                f"{HF}/api/models/org/base": Response(
                    body={
                        "tags": ["instruct"],
                        "safetensors": {"total": 30_000_000_000},
                        "lastModified": "2025-06-07T00:00:00Z",
                    }
                ),
                f"{HF}/org/base/raw/main/README.md": Response(text="3B active"),
                f"{HF}/api/models/org/mlx/tree/main": Response(body=[{"size": 17 * gib}]),
                f"{HF}/api/models/org/pack/tree/main": Response(body=[{"size": 20 * gib}]),
                f"{REGISTRY}/base/manifests/30b": Response(
                    body={"layers": [{"size": 19_000_000_000}]}
                ),
            }
        )
        item = {"name": "Base 30B", "type": "completion", "urls": urls}
        self.assertEqual(
            self.gm.build_model_entry(item),
            {
                "name": "Base 30B",
                "type": "completion",
                "last_updated": "2025-06-07",
                "parameters": {"total": "30B", "active": "3B"},
                "capabilities": {
                    "speed_tok_s": 80,
                    "speed_tier": "Very Fast",
                    "tags": ["instruct"],
                },
                "hardware_requirements": {
                    "mlx": {"download_gb": 17.0, "ram_gb": 20.5},
                    "ollama": {"download_gb": 19.0, "ram_gb": 22.8},
                    "mtplx": {"download_gb": 20.0, "ram_gb": 24.0},
                },
                "urls": urls,
            },
        )
        self.assertEqual(out.getvalue(), "Traitement en cours : Base 30B…\n")

    def test_bare_item_gets_defaults(self):
        unknown = {"download_gb": None, "ram_gb": None}
        self.assertEqual(
            self.entry({}),
            {
                "name": "Unknown Model",
                "type": "chat",
                "last_updated": "2025-05-05",
                "parameters": {"total": "N/A", "active": "N/A"},
                "capabilities": {
                    "speed_tok_s": 50,
                    "speed_tier": "Unknown",
                    "tags": ["dense", "text"],
                },
                "hardware_requirements": {"mlx": unknown, "ollama": unknown},
                "urls": {},
            },
        )

    def test_missing_count_is_read_from_the_name(self):
        cases = [
            ("llama 3b", "3B"),
            ("Phi 3.8B", "3.8B"),
            ("Mixtral 8x7b", "8X7B"),
            ("Smol 135M", "0.14B"),
            ("tiny 500m", "0.5B"),
            ("tiny 1.5M", "0B"),
            ("tiny 125M", "0.12B"),
            ("nameless", "N/A"),
        ]
        for missing in ("N/A", "0.0B", "0B"):
            for name, expected in cases:
                if missing != "N/A" and expected == "N/A":
                    expected = missing
                with self.subTest(missing=missing, name=name):
                    entry = self.entry({"name": name}, total=missing)
                    self.assertEqual(entry["parameters"]["total"], expected)

    def test_known_count_is_not_replaced_by_the_name(self):
        entry = self.entry({"name": "llama 3B"}, total="2.9B")
        self.assertEqual(entry["parameters"], {"total": "2.9B", "active": "2.9B"})

    def test_empty_active_count_falls_back_to_the_total(self):
        for readme in ("0B active", "0.0B active"):
            with self.subTest(readme=readme):
                entry = self.entry({"name": "m"}, total="12B", readme=readme)
                self.assertEqual(entry["parameters"], {"total": "12B", "active": "12B"})
                self.assertEqual(entry["capabilities"]["speed_tier"], "Moderate")


if __name__ == "__main__":
    unittest.main()
