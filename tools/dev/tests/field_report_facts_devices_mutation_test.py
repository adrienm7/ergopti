#!/usr/bin/env python3
# tools/dev/tests/field_report_facts_devices_mutation_test.py
"""Karabiner and ioreg summaries of field-report-facts.py: counts, never user text."""

from __future__ import annotations

import contextlib
import io
import json
import plistlib
import tempfile
import unittest
from pathlib import Path

from script_loading_mutation_test import DEV, load_script, run_script

SCRIPT = DEV / "field-report/field-report-facts.py"
MODULE = load_script(SCRIPT, "field_report_facts_devices_m")


class Files(unittest.TestCase):
    def setUp(self) -> None:
        temporary = tempfile.TemporaryDirectory()
        self.addCleanup(temporary.cleanup)
        self.dir = Path(temporary.name)

    def write(self, name, document):
        path = self.dir / name
        data = document if isinstance(document, bytes) else json.dumps(document).encode()
        path.write_bytes(data)
        return str(path)

    def capture(self, function, *arguments):
        with contextlib.redirect_stdout(io.StringIO()) as out:
            status = function(*arguments)
        return status, out.getvalue().splitlines()


class KarabinerTests(Files):
    CONFIG = {
        "profiles": [
            {"name": "private", "devices": [{"ignore": True, "identifiers": {"vendor_id": 9}}]},
            {
                "selected": True,
                "simple_modifications": [1, 2],
                "fn_function_keys": [1],
                "complex_modifications": {
                    "rules": [
                        {
                            "manipulators": [
                                {
                                    "to": [
                                        {"shell_command": "secret"},
                                        "shell_command",
                                        {"key_code": "a"},
                                    ],
                                    "to_if_alone": [{"shell_command": "s"}],
                                },
                                {},
                            ]
                        },
                        {},
                    ]
                },
                "virtual_hid_keyboard": {"keyboard_type_v2": "iso"},
                "devices": [
                    {
                        "identifiers": {
                            "vendor_id": 1,
                            "product_id": 2,
                            "is_keyboard": True,
                            "device_address": "private",
                        },
                        "ignore": True,
                        "simple_modifications": [1],
                        "disable_built_in_keyboard_if_exists": True,
                    },
                    {
                        "identifiers": {
                            "vendor_id": 3,
                            "product_id": 4,
                            "is_pointing_device": True,
                            "is_game_pad": False,
                        }
                    },
                ],
            },
        ]
    }
    SUMMARY = [
        "profiles: 2",
        "profile 0: selected=False simple_modifications=0 fn_function_keys=0 complex_rules=0 "
        "manipulators=0 shell_commands=0 device_entries=1 virtual_keyboard_type=default",
        "profile 1: selected=True simple_modifications=2 fn_function_keys=1 complex_rules=2 "
        "manipulators=2 shell_commands=2 device_entries=2 virtual_keyboard_type=iso",
        "  device vendor_id=1 product_id=2 is_keyboard=True: ignore=True simple_modifications=1 "
        "disable_built_in_keyboard_if_exists=True",
        "  device vendor_id=3 product_id=4 is_pointing_device=True is_game_pad=False: "
        "ignore=default simple_modifications=0 disable_built_in_keyboard_if_exists=False",
    ]

    def test_the_configuration(self) -> None:
        config = self.write("k.json", self.CONFIG)
        self.assertEqual(self.capture(MODULE.karabiner_summary, config, None), (0, self.SUMMARY))

    def test_connected_devices_say_what_is_grabbed(self) -> None:
        def device(vendor, product, **more):
            return {"device_identifiers": dict(vendor_id=vendor, product_id=product), **more}

        keyboard = {
            "device_identifiers": {"vendor_id": 5, "product_id": 6, "is_keyboard": True},
            "product": "K" * 70,
            "is_built_in_keyboard": True,
        }
        ignored = device(1, 2)
        devices = self.write("d.json", [ignored, keyboard, device(3, 4), {}])
        config = self.write("k.json", self.CONFIG)
        status, lines = self.capture(MODULE.karabiner_summary, config, devices)

        def fact(name, vendor, product, keyboard, builtin, grabbed):
            return "\t".join(
                [
                    "fact",
                    "device",
                    "source=karabiner",
                    f"name={name}",
                    f"vendor_id={vendor}",
                    f"product_id={product}",
                    f"keyboard={keyboard}",
                    f"builtin={builtin}",
                    f"grabbed={grabbed}",
                ]
            )

        self.assertEqual(status, 0)
        self.assertEqual(
            lines[5:],
            [
                fact("?", 1, 2, "no", "no", "no"),
                fact("K" * 60, 5, 6, "yes", "yes", "yes"),
                fact("?", 3, 4, "no", "no", "default_off"),
                fact("?", "?", "?", "no", "no", "default_off"),
            ],
        )
        status, lines = self.capture(
            MODULE.karabiner_summary, config, self.write("d2.json", {"a": 1})
        )
        self.assertEqual((status, len(lines)), (0, 5))

    def test_no_selected_profile(self) -> None:
        config = self.write("k.json", {"profiles": [{}]})
        devices = self.write("d.json", [{}])
        status, lines = self.capture(MODULE.karabiner_summary, config, devices)
        self.assertEqual((status, len(lines)), (0, 3))
        for document in ([], {}):
            config = self.write("k.json", document)
            self.assertEqual(
                self.capture(MODULE.karabiner_summary, config, None), (0, ["profiles: 0"])
            )

    def test_unreadable_files(self) -> None:
        self.assertEqual(
            self.capture(MODULE.karabiner_summary, str(self.dir / "no"), None),
            (1, ["karabiner.json unreadable: FileNotFoundError"]),
        )
        config = self.write("k.json", {"profiles": []})
        bad = self.write("d.json", b"{")
        self.assertEqual(
            self.capture(MODULE.karabiner_summary, config, bad),
            (0, ["profiles: 0", "connected devices unreadable: JSONDecodeError"]),
        )

    def test_the_command(self) -> None:
        config = self.write("k.json", self.CONFIG)
        code, out, _ = run_script(SCRIPT, "karabiner", config)
        self.assertEqual((code, out.splitlines()), (0, self.SUMMARY))
        code, out, _ = run_script(SCRIPT, "karabiner", config, self.write("d.json", [{}]))
        self.assertEqual((code, len(out.splitlines())), (0, 6))


class HidTests(Files):
    def keyboard(self, **more):
        return {"PrimaryUsagePage": 1, "PrimaryUsage": 6, **more}

    def fact(self, *values):
        keys = ("name", "manufacturer", "vendor_id", "product_id", "transport", "builtin")
        pairs = [f"{k}={v}" for k, v in zip(keys, values[:6])]
        return "\t".join(
            [
                "fact",
                "device",
                "source=ioreg",
                *pairs,
                "keyboard=yes",
                f"virtual={values[6]}",
                "grabbed=unknown",
            ]
        )

    def test_only_keyboards_without_serials(self) -> None:
        devices = [
            self.keyboard(
                Product="P" * 70,
                Manufacturer="M" * 50,
                VendorID=1,
                ProductID=2,
                Transport="USB",
                SerialNumber="secret",
                **{"Built-In": True},
            ),
            self.keyboard(Product="Karabiner keyboard", **{"Built-In": 1}),
            self.keyboard(Product="x VirtualHID"),
            {"PrimaryUsagePage": 1, "PrimaryUsage": 2},
            {"PrimaryUsagePage": 12, "PrimaryUsage": 6},
        ]
        path = self.write("i.plist", plistlib.dumps(devices))
        status, lines = self.capture(MODULE.hid_summary, path)
        self.assertEqual(status, 0)
        self.assertEqual(
            lines,
            [
                self.fact("P" * 60, "M" * 40, 1, 2, "USB", "yes", "no"),
                self.fact("Karabiner keyboard", "?", "?", "?", "?", "no", "yes"),
                self.fact("x VirtualHID", "?", "?", "?", "?", "no", "yes"),
                "fact\tenv\tkeyboards=3",
            ],
        )

    def test_another_document_or_an_unreadable_one(self) -> None:
        path = self.write("i.plist", plistlib.dumps({"a": 1}))
        self.assertEqual(self.capture(MODULE.hid_summary, path), (0, ["fact\tenv\tkeyboards=0"]))
        for target, error in (
            (str(self.dir / "no"), "FileNotFoundError"),
            (self.write("bad.plist", b"<?xml nope"), None),
            (self.write("bad2.plist", b"bplist00garbage"), "InvalidFileException"),
        ):
            try:
                status, lines = self.capture(MODULE.hid_summary, target)
            except Exception as raised:  # noqa: BLE001  (reported as a product defect)
                self.assertIsNone(error, raised)
                continue
            self.assertEqual(status, 0)
            if error:
                self.assertEqual(lines, [f"ioreg output unreadable: {error}"])

    def test_the_command_writes_utf8(self) -> None:
        path = self.write("i.plist", plistlib.dumps([self.keyboard(Product="★")]))
        raw = io.BytesIO()
        stream = io.TextIOWrapper(raw, encoding="ascii")
        import runpy
        import sys
        from unittest import mock

        with mock.patch.object(sys, "argv", [str(SCRIPT), "hid", path]):
            with contextlib.redirect_stdout(stream), self.assertRaises(SystemExit) as caught:
                runpy.run_path(str(SCRIPT), run_name="__main__")
        stream.flush()
        self.assertEqual(caught.exception.code, 0)
        self.assertIn("name=★".encode(), raw.getvalue())


if __name__ == "__main__":
    unittest.main()
