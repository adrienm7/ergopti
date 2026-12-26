#!/usr/bin/env python3
# tools/dev/tests/field_report_paths_mutation_test.py
"""Mutation-killing tests for field-report-paths.py under a synthetic HOME."""

from __future__ import annotations

import contextlib
import io
import json
import os
import shlex
import tempfile
import unittest
from pathlib import Path
from unittest import mock

from script_loading_mutation_test import DEV, PRODUCTS, ROOT, load_script, rel, run_script

SCRIPT = DEV / "field-report/field-report-paths.py"
MODULE = load_script(SCRIPT, "field_report_paths_m")

SHARED = ROOT / rel("ergoptia.shared")
APP = PRODUCTS["app.file_stem"]
FOLDER = PRODUCTS["app.folder"]
MANIFEST = json.loads((ROOT / "manifest" / "products.json").read_text("utf-8"))


class HelperTests(unittest.TestCase):
    def test_folder_names_the_app_in_both_cases(self) -> None:
        with mock.patch.dict(os.environ, {"ROOT_X": "/r"}):
            self.assertEqual(
                MODULE.folder("ROOT_X", ["a", "{app}", "{xdg_app}"], "Name"), "/r/a/Name/name"
            )

    def test_folder_needs_its_root(self) -> None:
        for environment in ({}, {"ROOT_X": ""}):
            with mock.patch.dict(os.environ, environment, clear=True):
                with self.assertRaises(SystemExit) as caught:
                    MODULE.folder("ROOT_X", [], "n")
            self.assertEqual(
                str(caught.exception), "ROOT_X is not set: the driver folders cannot be resolved."
            )

    def test_override(self) -> None:
        self.assertIsNone(MODULE.override({}, "K"))
        self.assertIsNone(MODULE.override({"K": ""}, "K"))
        self.assertEqual(MODULE.override({"K": "/a/b//"}, "K"), "/a/b")
        self.assertEqual(MODULE.override({"K": "/"}, "K"), "/")
        self.assertEqual(MODULE.override({"K": "/a/X"}, "K"), "/a/X")
        with mock.patch.dict(os.environ, {"HOME": "/h/me"}):
            self.assertEqual(MODULE.override({"K": "~"}, "K"), "/h/me")
            self.assertEqual(MODULE.override({"K": "~/logs"}, "K"), "/h/me/logs")
        for value, message in (
            (0, "K in paths.toml must be a string."),
            ("rel", "K in paths.toml must be an absolute path."),
            ("~user/x", "K in paths.toml must be an absolute path."),
        ):
            with self.assertRaises(SystemExit) as caught:
                MODULE.override({"K": value}, "K")
            self.assertEqual(str(caught.exception), message)


class MainTests(unittest.TestCase):
    def run_main(self, paths_toml=None, home_name="home"):
        with tempfile.TemporaryDirectory() as temporary:
            home = Path(temporary) / home_name
            support = home / "Library/Application Support" / APP
            support.mkdir(parents=True)
            if paths_toml is not None:
                (support / "paths.toml").write_text(paths_toml, encoding="utf-8")
            out = io.StringIO()
            with (
                mock.patch.dict(os.environ, {"HOME": str(home)}),
                mock.patch("sys.argv", ["t", str(SHARED)]),
                contextlib.redirect_stdout(out),
            ):
                self.assertEqual(MODULE.main(), 0)
        values = {}
        for line in out.getvalue().splitlines():
            name, _, value = line.partition("=")
            values[name] = shlex.split(value)[0]
        return str(home), values, out.getvalue()

    def expected(self, home, log_dir=None, config_dir=None):
        default = f"{home}/Library/Logs/{APP}"
        config = config_dir or f"{home}/.config/{FOLDER}"
        return [
            ("LOG_DIR", log_dir or default),
            ("LOG_UNIFIED_PREFIX", f"{APP}_"),
            ("LOG_ERRORS_PREFIX", f"{APP}_errors_"),
            ("LOG_EXTENSION", ".log"),
            ("LOG_DEFAULT_DIR", default),
            ("LOG_LAUNCHER", "launcher.log"),
            ("LOG_FATAL_REPORT", "hammerspoon-fatal.txt"),
            ("RELOAD_BREADCRUMB", f"{default}/reload_breadcrumb.txt"),
            ("PERSONAL_HOTSTRINGS", f"{config}/hotstrings/personal_hotstrings.toml"),
        ]

    def test_the_defaults(self) -> None:
        home, values, text = self.run_main(home_name="a home")
        self.assertEqual(list(values.items()), self.expected(home))
        self.assertIn(f"LOG_DIR='{home}/Library/Logs/{APP}'\n", text)

    def test_the_overrides_gain_the_app_folder(self) -> None:
        home, values, _ = self.run_main('ConfigDirPath = "/cfg/"\nLogsDirPath = "/logs"\n')
        self.assertEqual(
            list(values.items()), self.expected(home, log_dir=f"/logs/{APP}", config_dir="/cfg")
        )

    def test_a_folder_named_after_the_app_or_a_former_name_is_used_as_is(self) -> None:
        former = MANIFEST["products"]["app"]["former"]
        names = [e[k] for e in former for k in ("file_stem", "folder") if k in e]
        for name in (APP, *names):
            _, values, _ = self.run_main(f'LogsDirPath = "/x/{name}"\n')
            self.assertEqual(values["LOG_DIR"], f"/x/{name}", name)
        # A former slug or display name is not a folder name.
        slug = next(e["slug"] for e in former if e.get("slug") not in (None, *names))
        _, values, _ = self.run_main(f'LogsDirPath = "/x/{slug}"\n')
        self.assertEqual(values["LOG_DIR"], f"/x/{slug}/{APP}")

    def test_a_former_entry_without_a_folder_is_tolerated(self) -> None:
        products = json.loads(json.dumps(MANIFEST))
        products["products"]["app"]["former"] = [{"file_stem": "Old"}]
        with mock.patch.object(MODULE.json, "loads", return_value=products):
            _, values, _ = self.run_main('LogsDirPath = "/x/Old"\n')
        self.assertEqual(values["LOG_DIR"], "/x/Old")

    def test_help(self) -> None:
        out = io.StringIO()
        with mock.patch("sys.argv", ["t", "-h"]), contextlib.redirect_stdout(out):
            with self.assertRaises(SystemExit):
                MODULE.main()
        text = " ".join(out.getvalue().split())
        self.assertIn(
            "Print the macOS driver's folders and file names as shell assignments. pos", text
        )
        self.assertIn("shared the _shared folder of the clone options:", text)

    def test_run_as_a_script_it_exits_with_the_status_of_main(self) -> None:
        self.assertEqual(run_script(SCRIPT)[0], 2)


if __name__ == "__main__":
    unittest.main()
