"""A malformed row is reported in the error list, never as a crash."""

import unittest

from validate_ai_catalog_mutation_support import ROOT, ValidatorCase, rel


class ContractRows(ValidatorCase):
    script = "validate_menu_persistence_contract.py"
    data = "menu_persistence_contract.json"

    def setUp(self):
        super().setUp()
        for parts in (
            ("ergoptia.windows", "ai", "ui", "menu", "persist.ahk"),
            ("ergoptia.windows", "_generated", "config_keys.ahk"),
            ("ergoptia.macos", "settings", "engine", "preferences", "preferences.lua"),
        ):
            source = rel(*parts)
            self.put(source, (ROOT / source).read_text(encoding="utf-8"))

    def refused(self, entry, message):
        self.put_data({"entries": [entry]})
        status, _, lines = self.run_validator()
        self.assertEqual(status, 1)
        self.assertNotIn("Traceback (most recent call last):", lines)
        self.assertIn(message, "\n".join(lines))
        return lines

    def test_a_row_of_id_and_ahk_alone_is_still_held_to_the_driver(self):
        ahk = {"tray_key": "nowhere", "section": "s", "key": "k", "sample": 1, "features": "f"}
        self.refused(
            {"id": "x", "ahk": ahk}, "x: tray_key nowhere missing from persist sync/append"
        )

    def test_a_row_without_tray_key(self):
        ahk = {"section": "s", "key": "k", "sample": 1, "features": "f"}
        lines = self.refused({"id": "x", "ahk": ahk, "hs": None}, "x: ahk missing ['tray_key']")
        # Reported once as a missing key, not again as a key the driver lacks.
        self.assertEqual(lines, ["x: ahk missing ['tray_key']"])

    def test_a_row_that_is_no_object(self):
        self.refused("x", "entry must be object")

    def test_a_row_without_id(self):
        ahk = {"tray_key": "nowhere", "section": "s", "key": "k", "sample": 1, "features": "f"}
        self.refused({"ahk": ahk}, "entry missing ['id']")


class Prices(ValidatorCase):
    script = "validate_api_providers.py"
    data = "api_providers.json"

    def test_a_boolean_is_no_price(self):
        for driver, name in (
            ("ergoptia.windows", "remote.ahk"),
            ("ergoptia.macos", "remote.lua"),
            ("ergoptia.linux", "api_remote.lua"),
        ):
            self.put(rel(driver, "ai", "engine", "api", name), "api_providers.json\n")
        provider = {"label": "l", "base_url": "u", "default_model": "m", "format": "openai"}
        self.put_data(
            {
                "provider_order": ["one"],
                "providers": {"one": provider},
                "model_prices": {"m": {"in": True, "out": 1}},
            }
        )
        status, _, lines = self.run_validator()
        self.assertEqual(status, 1)
        self.assertIn("  - model_prices.m.in must be a non-negative number", lines)


if __name__ == "__main__":
    unittest.main()
