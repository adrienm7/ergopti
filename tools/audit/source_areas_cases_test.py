# tools/audit/source_areas_cases_test.py

"""
==============================================================================
MODULE: Source Area Census Cases
DESCRIPTION:
The census on a throwaway Git repository: which tracked files it lists and in
which area, and what the command writes, accepts and refuses.
==============================================================================
"""

from __future__ import annotations

import contextlib
import importlib.util
import io
import json
import os
from pathlib import Path
import subprocess
import sys
import tempfile
import unittest
from unittest.mock import patch

SPEC = importlib.util.spec_from_file_location(
    "source_areas", Path(__file__).with_name("source-areas.py")
)
owner = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(owner)

# The driver folders sit beside the shared tree, which the paths manifest names.
PATHS_SPEC = importlib.util.spec_from_file_location(
    "source_areas_paths", Path(__file__).parents[1] / "lib" / "paths.py"
)
paths = importlib.util.module_from_spec(PATHS_SPEC)
PATHS_SPEC.loader.exec_module(paths)
BASE = paths.SHARED_REL.removesuffix("_shared")
# A nested Git call must not inherit the repository of a hook that runs the tests.
ENVIRONMENT = {name: value for name, value in os.environ.items() if not name.startswith("GIT_")}

FILES = {
    "windows/modules/menu/menu.ahk": "code\n",
    "windows/ui/tray.AHK": "code\n",
    "windows/readme.md": "prose\n",
    "windows/launch": "#!/bin/sh\nexit 0\n",
    "macos/native/helper/main.swift": "code\n",
    "macos/lua/core/init.lua": "code\n",
    "macos/app.dSYM/Contents/Info.plist": "x\n",
    "macos/symbols.dSYM": "x\n",
    "macos/bin/notexecutable": "#!/bin/sh\n",
    "macos/bin/data": "no shebang\n",
    "linux/python/pkg/run": "#!/usr/bin/env python3\n",
    "linux/go/relay/main.go": "code\n",
    "linux/go/relay/main_test.go": "test\n",
    "linux/engine/test_prediction.lua": "code\n",
    "linux/engine/tests/a.lua": "test\n",
    "linux/engine/Test/b.lua": "test\n",
    "linux/engine/__pycache__/c.py": "x\n",
    "linux/engine/node_modules/d.js": "x\n",
    "linux/engine/.cache/e.py": "x\n",
    "linux/engine/.build/f.c": "x\n",
    "linux/engine/build/g.c": "x\n",
    "linux/engine/dist/h.js": "x\n",
    "linux/engine/target/i.c": "x\n",
    "linux/engine/vendor/j.c": "code\n",
    "linux/engine/_generated/k.lua": "code\n",
    "linux/engine/generated/l.toml": "data\n",
    "linux/engine/m.Generated.json": "data\n",
    "linux/engine/vendor": None,
    "_shared/data/é.json": "{}\n",
}
EXECUTABLE = ("windows/launch", "linux/python/pkg/run", "macos/bin/data")


def git(root, *arguments):
    return subprocess.run(
        ["git", "-C", str(root), "-c", "user.name=Ada", "-c", "user.email=ada@example.invalid"]
        + list(arguments),
        check=True,
        capture_output=True,
        text=True,
        env=ENVIRONMENT,
    ).stdout.strip()


def make_repository(root, files):
    git(root, "init", "--quiet")
    for name, content in files.items():
        if content is None:
            continue
        path = root / BASE / name
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_bytes(content.encode("utf-8"))
    (root / "outside.lua").write_text("code\n", encoding="utf-8")
    git(root, "add", "--all", "--force")
    for name in EXECUTABLE:
        if name in files:
            git(root, "update-index", "--chmod=+x", BASE + name)


def commit(root):
    git(root, "commit", "--quiet", "--no-gpg-sign", "--no-verify", "-m", "census")
    return git(root, "rev-parse", "HEAD")


def run(*arguments):
    """Run the command; return its status, standard output bytes and error text."""
    out = io.TextIOWrapper(io.BytesIO(), encoding="utf-8", newline="")
    err = io.StringIO()
    with (
        patch.dict(os.environ, ENVIRONMENT, clear=True),
        patch.object(owner.sys, "argv", ["source-areas.py", *map(str, arguments)]),
        contextlib.redirect_stdout(out),
        contextlib.redirect_stderr(err),
    ):
        try:
            status = owner.main()
        except SystemExit as exit_:
            status = exit_.code
        out.flush()
    return status, out.buffer.getvalue(), err.getvalue()


class Repository(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        directory = tempfile.TemporaryDirectory(prefix="source-areas-")
        cls.addClassCleanup(directory.cleanup)
        cls.root = Path(directory.name) / "repository"
        cls.root.mkdir()
        cls.scratch = Path(directory.name)
        make_repository(cls.root, FILES)
        # A submodule entry is not a file, whatever its name says.
        first = commit(cls.root)
        git(cls.root, "update-index", "--add", "--cacheinfo", f"160000,{first},{BASE}linux/sub.lua")
        cls.sha = commit(cls.root)
        status, cls.output, error = run("--source-root", cls.root)
        assert status == 0 and error == "", error
        cls.document = json.loads(cls.output)

    def area(self, os_name, area):
        matches = [a for a in self.document["areas"] if (a["os"], a["area"]) == (os_name, area)]
        self.assertEqual(len(matches), 1, (os_name, area))
        return matches[0]


class Census(Repository):
    def test_exactly_the_runtime_sources_are_listed_under_their_area(self):
        listed = {
            (a["os"], a["area"]): [m["path"].removeprefix(BASE) for m in a["members"]]
            for a in self.document["areas"]
        }
        self.assertEqual(
            listed,
            {
                ("linux", "engine"): [
                    "linux/engine/_generated/k.lua",
                    "linux/engine/generated/l.toml",
                    "linux/engine/m.Generated.json",
                    "linux/engine/test_prediction.lua",
                    "linux/engine/vendor/j.c",
                ],
                ("linux", "go/relay"): ["linux/go/relay/main.go"],
                ("linux", "python/pkg"): ["linux/python/pkg/run"],
                ("macos", "lua/core"): ["macos/lua/core/init.lua"],
                ("macos", "native/helper"): ["macos/native/helper/main.swift"],
                ("shared", "data"): ["_shared/data/é.json"],
                ("windows", "launch"): ["windows/launch"],
                ("windows", "modules/menu"): ["windows/modules/menu/menu.ahk"],
                ("windows", "ui/tray.AHK"): ["windows/ui/tray.AHK"],
            },
        )
        self.assertEqual(list(listed), sorted(listed))

    def test_each_member_carries_its_blob_mode_kind_and_path_flags(self):
        members = {m["path"]: m for a in self.document["areas"] for m in a["members"]}
        for name, mode, kind, vendor, generated in (
            ("windows/launch", "100755", "code", False, False),
            ("linux/engine/vendor/j.c", "100644", "code", True, False),
            ("linux/engine/_generated/k.lua", "100644", "code", False, True),
            ("linux/engine/generated/l.toml", "100644", "declaration", False, True),
            ("linux/engine/m.Generated.json", "100644", "declaration", False, True),
            ("_shared/data/é.json", "100644", "declaration", False, False),
        ):
            with self.subTest(name=name):
                self.assertEqual(
                    members[BASE + name],
                    {
                        "path": BASE + name,
                        "git_blob": git(self.root, "rev-parse", f"HEAD:{BASE}{name}"),
                        "git_mode": mode,
                        "kind": kind,
                        "vendor_path": vendor,
                        "generated_path": generated,
                    },
                )

    def test_each_area_counts_its_members_by_kind_and_flag(self):
        counts = {k: v for k, v in self.area("linux", "engine").items() if k != "members"}
        self.assertEqual(
            counts,
            {
                "os": "linux",
                "area": "engine",
                "code_files": 3,
                "declaration_files": 2,
                "vendor_path_files": 1,
                "generated_path_files": 3,
            },
        )

    def test_the_header_states_the_commit_and_the_selection_rules(self):
        header = {k: v for k, v in self.document.items() if k != "areas"}
        self.assertEqual(
            header,
            {
                "schema_version": 1,
                "audited_sha": self.sha,
                "meaning": (
                    "Tracked source/declaration navigation for the stated roots, suffixes and "
                    "exclusions. Not feature availability, inspected coverage or complete audit "
                    "proof. Vendor/generated flags indicate paths only; git_blob uses this "
                    "repository's Git object format."
                ),
                "roots": [BASE + name for name in ("windows", "macos", "linux", "_shared")],
                "code_suffixes": sorted(
                    ".ahk .applescript .c .cpp .cs .css .go .h .hpp .html .js .lua .m .mm .ps1 "
                    ".py .sh .sql .swift".split()
                ),
                "declaration_suffixes": sorted(
                    ".conf .def .entitlements .json .keylayout .lock .mod .plist .resolved "
                    ".rules .service .toml .xml".split()
                ),
                "extensionless_code": "executable Git blob beginning with #!",
                "excluded_components": sorted(
                    "test tests __pycache__ node_modules .cache .build build dist target".split()
                ),
                "exclusion_matching": (
                    "Directory components compare case-insensitively. Test-named files outside "
                    "excluded directories remain unless explicitly listed: test_prediction.lua "
                    "is a runtime feature."
                ),
                "excluded_patterns": ["*_test.go", "*.dSYM/**"],
            },
        )

    def test_the_output_is_one_compact_utf8_line(self):
        self.assertEqual(
            self.output,
            (json.dumps(self.document, ensure_ascii=False, separators=(",", ":")) + "\n").encode(),
        )

    def test_the_commit_is_read_not_the_working_files(self):
        stray = self.root / BASE / "windows/modules/menu/menu.ahk"
        original = stray.read_bytes()
        self.addCleanup(stray.write_bytes, original)
        stray.write_bytes(b"dirty\n")
        self.assertEqual(run("--source-root", self.root)[1], self.output)
        older = run("--source-root", self.root, "--ref", "HEAD~1")
        self.assertEqual(json.loads(older[1])["audited_sha"], git(self.root, "rev-parse", "HEAD~1"))


class OddEntries(unittest.TestCase):
    def test_a_tab_in_a_name_and_a_script_after_a_declaration(self):
        with tempfile.TemporaryDirectory(prefix="source-areas-") as folder:
            root = Path(folder)
            git(root, "init", "--quiet")
            blob = root / "blob"
            blob.write_bytes(b"#!/bin/sh\n")
            identity = git(root, "hash-object", "-w", "blob")
            # Index entries only: not every filesystem accepts a tab in a name.
            for mode, name in (
                ("100644", "windows/x/a.json"),
                ("100755", "windows/x/b"),
                ("100644", "windows/x/c\td.lua"),
            ):
                git(root, "update-index", "--add", "--cacheinfo", f"{mode},{identity},{BASE}{name}")
            commit(root)
            status, output, error = run("--source-root", root)
        self.assertEqual((status, error), (0, ""))
        members = json.loads(output)["areas"][0]["members"]
        self.assertEqual(
            [(m["path"].removeprefix(BASE), m["kind"]) for m in members],
            [
                ("windows/x/a.json", "declaration"),
                ("windows/x/b", "code"),
                ("windows/x/c\td.lua", "code"),
            ],
        )

    def test_members_are_listed_byte_by_byte_across_folders(self):
        names = ["a/b.lua", "a.lua", "Z.lua", "a-b.lua", "a0.lua", "é.lua"]
        with tempfile.TemporaryDirectory(prefix="source-areas-") as folder:
            root = Path(folder)
            make_repository(root, {f"windows/x/{name}": "" for name in names})
            commit(root)
            status, output, error = run("--source-root", root)
        self.assertEqual((status, error), (0, ""))
        listed = [m["path"] for m in json.loads(output)["areas"][0]["members"]]
        self.assertEqual(listed, sorted(f"{BASE}windows/x/{name}" for name in names))

    def test_the_file_run_as_a_script_answers(self):
        script = Path(__file__).with_name("source-areas.py")
        result = subprocess.run(
            [sys.executable, "-B", str(script), "--check"], capture_output=True, text=True
        )
        self.assertEqual(result.returncode, 2)
        self.assertIn("--check requires --output", result.stderr)


class Command(Repository):
    def written(self, content=None):
        path = self.scratch / "census.json"
        self.addCleanup(path.unlink, missing_ok=True)
        if content is not None:
            path.write_bytes(content)
        return path

    def check(self, content):
        path = self.written(content)
        result = run("--source-root", self.root, "--check", "--output", path)
        if content is not None:
            self.assertEqual(path.read_bytes(), content)
        return result

    def test_an_output_file_receives_what_stdout_would(self):
        path = self.written()
        status, out, error = run("--source-root", self.root, "--output", path)
        self.assertEqual((status, out, error), (0, b"", ""))
        self.assertEqual(path.read_bytes(), self.output)

    def test_check_accepts_the_same_values_in_another_layout(self):
        reordered = json.dumps(dict(reversed(self.document.items())), indent=2) + "\n"
        status, out, error = self.check(reordered.encode("utf-8"))
        count = sum(len(a["members"]) for a in self.document["areas"])
        self.assertEqual(count, 13)
        self.assertEqual((status, error), (0, ""))
        self.assertEqual(out.decode(), f"source-areas: OK {count} members at {self.sha}\n")

    def test_check_refuses_other_values_or_types(self):
        for name, replacement in (("value", 2), ("type", True)):
            with self.subTest(name):
                altered = dict(self.document, schema_version=replacement)
                status, out, error = self.check((json.dumps(altered) + "\n").encode("utf-8"))
                self.assertEqual((status, out), (1, b""))
                self.assertEqual(
                    error, "source-areas: output differs from the selected commit census\n"
                )

    def test_check_refuses_crlf_or_a_missing_last_newline(self):
        for content in (self.output[:-1], self.output[:-1] + b"\r\n"):
            status, out, error = self.check(content)
            self.assertEqual((status, out), (1, b""))
            self.assertEqual(error, "source-areas: output must use LF and end with a newline\n")

    def test_unreadable_or_foreign_input_is_reported_not_raised(self):
        for content in (None, b"not json\n", b"\xff\n"):
            with self.subTest(content=content):
                status, out, error = self.check(content)
                self.assertEqual((status, out), (1, b""))
                self.assertTrue(error.startswith("source-areas: "), error)

    def test_an_unknown_revision_and_an_option_like_one_fail(self):
        for ref in ("no-such-branch", "--all"):
            status, out, error = run("--source-root", self.root, f"--ref={ref}")
            self.assertEqual((status, out), (1, b""))
            self.assertTrue(error.startswith("source-areas: "), error)
            self.assertIn("rev-parse", error)

    def test_check_without_an_output_is_a_usage_error(self):
        status, out, error = run("--check")
        self.assertEqual((status, out), (2, b""))
        self.assertIn("error: --check requires --output\n", error)

    def test_help_describes_each_option(self):
        status, out, _ = run("--help")
        text = " ".join(out.decode().split())
        self.assertEqual(status, 0)
        for expected in (
            "Enumerate tracked runtime source areas",
            "Commit or revision to enumerate (default HEAD).",
            "JSON destination; omit to write stdout.",
            "Check parsed JSON values and UTF-8/LF without writing.",
        ):
            self.assertIn(expected, text)

    def test_without_a_source_root_this_checkout_at_head_is_read(self):
        asked = []

        def census(root, ref):
            asked.append((root, ref))
            return {"areas": []}

        with patch.object(owner, "census", census):
            self.assertEqual(run(), (0, b'{"areas":[]}\n', ""))
        self.assertTrue((asked[0][0] / "manifest" / "paths.json").is_file())
        self.assertEqual(asked[0][1], "HEAD")


if __name__ == "__main__":
    unittest.main()
