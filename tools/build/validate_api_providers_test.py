"""Every rule of the API providers validator, on a temporary tree."""

import copy
import unittest

from validate_ai_catalog_mutation_support import PATHS, ValidatorCase, rel

DRIVERS = (
    ("AHK", "ergoptia.windows", "remote.ahk"),
    ("HS", "ergoptia.macos", "remote.lua"),
    ("Linux", "ergoptia.linux", "api_remote.lua"),
)
FORMATS = "['anthropic', 'backboard', 'decisions', 'gemini', 'openai', 'perplexity_agent']"
PROVIDER = {"label": "Modèle", "base_url": "u", "default_model": "m", "format": "openai"}
GOOD = {
    "provider_order": ["one", "two"],
    "providers": {"one": PROVIDER, "two": {**PROVIDER, "format": "decisions"}},
    "model_prices": {
        "m": {"in": 0, "out": 1.5},
        "n": {"in": 2, "out": 3},
        "o": {"in": 1, "out": 1},
    },
}
FAILED = "FAIL: api_providers validation:"


class Case(ValidatorCase):
    script = "validate_api_providers.py"
    data = "api_providers.json"

    def setUp(self):
        super().setUp()
        self.drivers = []
        for _, key, name in DRIVERS:
            source = f"{rel(key, 'ai', 'engine', 'api', name)}"
            self.drivers.append(self.put(source, "-- é\nload api_providers.json\n"))
        self.put_data(GOOD)

    def judged(self, **changes):
        self.put_data({**copy.deepcopy(GOOD), **changes})
        return self.run_validator()

    def refused(self, *errors, **changes):
        status, out, lines = self.judged(**changes)
        self.assertEqual(
            (status, out, lines), (1, "", [FAILED, *[f"  - {error}" for error in errors]])
        )


class Accepted(Case):
    def test_counts(self):
        self.assertEqual(
            self.run_validator(),
            (0, "OK: api_providers.json — 2 providers, 3 price rows\n", []),
        )

    def test_import_runs_nothing_and_main_answers_a_status(self):
        status, out = self.import_validator()
        self.assertEqual((status, out.split()[0]), (0, "OK:"))

    def test_a_stray_module_cannot_stand_for_the_resolver(self):
        self.plant_stray_resolver()
        self.assertEqual(self.run_validator()[0], 0)

    def test_no_prices(self):
        status, out, _ = self.judged(model_prices={})
        self.assertEqual((status, out), (0, "OK: api_providers.json — 2 providers, 0 price rows\n"))


class Shape(Case):
    def test_order_must_be_a_filled_list(self):
        message = "provider_order must be a non-empty array"
        unlisted = "providers not listed in provider_order: ['one', 'two']"
        self.refused(message, unlisted, provider_order=[])
        self.refused(message, provider_order="one")

    def test_providers_must_be_a_filled_object(self):
        message = "providers must be a non-empty object"
        unknown = [f"provider_order references unknown provider: {p}" for p in ("one", "two")]
        self.refused(message, *unknown, providers={})
        self.refused(message, providers=["one"])

    def test_prices_must_be_an_object(self):
        self.refused("model_prices must be an object", model_prices=[])


class Providers(Case):
    def test_order_entries(self):
        empty = "provider_order entries must be non-empty strings"
        self.refused(empty, empty, provider_order=["", 3, "one", "two"])
        # A refused entry does not end the reading of the next ones.
        self.refused(
            "duplicate provider_order entry: one",
            "provider_order references unknown provider: ghost",
            provider_order=["one", "two", "one", "ghost"],
        )

    def test_each_provider(self):
        self.refused(
            "providers.one must be an object",
            f"providers.two missing keys: {['base_url', 'default_model', 'format', 'label']}",
            f"providers.two.format must be one of {FORMATS}",
            providers={"one": 1, "two": {}},
        )
        self.refused(
            f"providers.two.format must be one of {FORMATS}",
            providers={"one": PROVIDER, "two": {**PROVIDER, "format": "grpc"}},
        )

    def test_every_accepted_format(self):
        for name in FORMATS.strip("[]").replace("'", "").split(", "):
            status, _, lines = self.judged(
                providers={"one": PROVIDER, "two": {**PROVIDER, "format": name}}
            )
            self.assertEqual((status, lines), (0, []), name)

    def test_orphans(self):
        self.refused(
            "providers not listed in provider_order: ['a', 'z']",
            providers={**GOOD["providers"], "z": PROVIDER, "a": PROVIDER},
        )


class Prices(Case):
    def test_rows(self):
        status, _, lines = self.judged(model_prices={"a": 1, "b": {}})
        number = "must be a non-negative number"
        self.assertEqual(status, 1)
        self.assertEqual(
            lines[:3],
            [
                FAILED,
                "  - model_prices.a must be an object",
                "  - model_prices.b missing keys: ['in', 'out']",
            ],
        )
        # The two sides come from a set: their order is not fixed.
        self.assertEqual(
            sorted(lines[3:]),
            [f"  - model_prices.b.in {number}", f"  - model_prices.b.out {number}"],
        )

    def test_values(self):
        for value in (-0.5, "1", None):
            self.refused(
                "model_prices.m.in must be a non-negative number",
                model_prices={"m": {"in": value, "out": 0}},
            )


class Sources(Case):
    def test_each_driver_must_load_the_catalogue(self):
        for (label, _, _), path in zip(DRIVERS, self.drivers):
            kept = path.read_text(encoding="utf-8")
            path.write_text("inline catalogue", encoding="utf-8")
            self.refused(
                f"{label} api_remote must load api_providers.json (found stale inline catalogue?)"
            )
            path.unlink()
            self.refused(f"{label} driver file missing: {path}")
            path.write_text(kept, encoding="utf-8")

    def test_all_drivers_are_judged(self):
        for path in self.drivers:
            path.unlink()
        self.refused(
            *[
                f"{label} driver file missing: {path}"
                for (label, _, _), path in zip(DRIVERS, self.drivers)
            ]
        )

    def test_missing_and_invalid_catalogue(self):
        catalogue = next(self.tmp.rglob(self.script)).with_name(self.data)
        catalogue.write_text("{", encoding="utf-8")
        status, out, lines = self.run_validator()
        self.assertEqual((status, out, len(lines)), (1, "", 1))
        self.assertTrue(lines[0].startswith("FAIL: invalid JSON — "), lines)
        catalogue.unlink()
        self.assertEqual(self.run_validator(), (1, "", [f"FAIL: missing {catalogue}"]))

    def test_outside_a_repository(self):
        (self.tmp / PATHS).unlink()
        status, out, lines = self.run_validator()
        self.assertEqual((status, out), (1, ""))
        script = next(self.tmp.rglob(self.script))
        self.assertEqual(lines[-1], f"FileNotFoundError: No manifest/paths.json above {script}")


if __name__ == "__main__":
    unittest.main()
