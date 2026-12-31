# packages/services/ai/tests/macos/unit/python/generate_models/test_generate_models_mutation.py

"""Pin the loading and the HuggingFace data of the catalogue generator."""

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
                shared = script.parents[3] / "common" / "core" / "text" / "_generated"
                self.assertEqual([p.name for p in shared.iterdir()], ["identifiers.py"])

    def test_the_shared_identifiers_win_over_a_namesake_already_on_the_path(self):
        with tempfile.TemporaryDirectory() as root, tempfile.TemporaryDirectory() as other:
            script, _ = stage(root)
            namesake = 'HOSTS = {"huggingface": "namesake.example"}\n'
            (Path(other) / "identifiers.py").write_text(namesake, encoding="utf-8")
            with mock.patch.object(sys, "path", [other, *sys.path]):
                module, _ = load(script, dont_write_bytecode=True)
            self.assertEqual(module.HOSTS["huggingface"], "huggingface.co")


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
            (f"{HF}/proxy/{HF}/org/model", "org/model"),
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
            # A whole count is written out, never in exponent form.
            ({"total": 10**15}, "1000000B"),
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


if __name__ == "__main__":
    unittest.main()
