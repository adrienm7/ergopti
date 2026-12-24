# packages/services/ai/tests/macos/unit/python/bootstrap_http/test_managed_bootstrap_http_install_mutation.py

"""Pin the uv child and the pinned Python of the bootstrap install."""

import json
import os
from pathlib import Path
import signal
import subprocess
import sys
import time
import unittest
from unittest import mock

from bootstrap_install_support import DEADLINE, IDLE, InstallCase


# ====================
# ===== uv child =====
# ====================


class UvChild(InstallCase):
    def setUp(self):
        super().setUp()
        self.children = []
        real = subprocess.Popen

        def spawn(*args, **kwargs):
            child = real(*args, **kwargs)
            self.children.append(child)
            self.addCleanup(lambda: child.poll() is None and child.kill())
            return child

        patcher = mock.patch.object(self.module.subprocess, "Popen", spawn)
        patcher.start()
        self.addCleanup(patcher.stop)

    def run_child(self, code, seconds=60, **options):
        arguments = [sys.executable, "-I", "-c", code]
        return self.module._run_uv(arguments, time.monotonic() + seconds, **options)

    def assert_retired(self, returncode):
        (child,) = self.children
        self.assertEqual(child.returncode, returncode)
        self.assertTrue(child.stdout.closed)

    def test_the_whole_output_is_returned(self):
        code = "import sys; [sys.stdout.write(c * 70000) or sys.stdout.flush() for c in 'abc']"
        self.assertEqual(self.run_child(code), b"a" * 70000 + b"b" * 70000 + b"c" * 70000)
        self.assert_retired(0)

    def test_the_environment_is_the_given_one_or_inherited(self):
        code = "import os; print(os.environ.get('FIXTURE_CHILD'))"
        os.environ["FIXTURE_CHILD"] = "inherited"
        self.assertEqual(self.run_child(code), b"inherited\n")
        given = {**os.environ, "FIXTURE_CHILD": "given"}
        self.assertEqual(self.run_child(code, environment=given), b"given\n")

    def test_a_refusal_by_uv_is_a_dependency_failure(self):
        self.refuses("dependency", self.run_child, "print('text'); raise SystemExit(3)")
        self.assert_retired(3)

    def test_output_is_bounded_at_sixteen_mebibytes(self):
        code = "import sys; sys.stdout.buffer.write(b'x' * (16 * 1024 * 1024 + %d))"
        self.assertEqual(len(self.run_child(code % 0)), 16 * 1024 * 1024)
        self.refuses("dependency", self.run_child, code % 1)

    def test_no_read_is_wider_than_a_pipe_or_reaches_past_the_bound(self):
        limit = 16 * 1024 * 1024
        asked, served = [], [0]

        def read(_descriptor, size):
            asked.append((size, served[0]))
            served[0] += size
            return b"x" * size

        with mock.patch.object(self.module, "os", mock.Mock(read=read)):
            self.refuses("dependency", self.run_child, "pass")
        for size, before in asked:
            self.assertLessEqual(size, 64 * 1024)
            self.assertLessEqual(before + size, limit + 1)
        self.assertEqual(served[0], limit + 1)

    def test_a_silent_child_is_killed_at_the_deadline(self):
        self.refuses("deadline", self.run_child, "import time; time.sleep(60)", 0.3)
        self.assert_retired(-signal.SIGKILL)

    def test_a_child_that_outlives_its_output_is_killed_at_the_deadline(self):
        code = "import os, time; os.close(1); time.sleep(60)"
        failure = self.refuses("deadline", self.run_child, code, 1.0)
        self.assertIsNone(failure.__cause__)
        self.assertTrue(failure.__suppress_context__)
        self.assert_retired(-signal.SIGKILL)

    def test_a_missing_uv_keeps_its_own_error(self):
        with self.assertRaises(FileNotFoundError):
            self.module._run_uv([str(self.tree.root / "absent")], time.monotonic() + 5)


# =========================
# ===== Pinned Python =====
# =========================


def python_entry(architecture, patch=7, build="20260102"):
    """One release record and its key, as the upstream catalogue writes them."""
    version = f"3.11.{patch}"
    return f"cpython-{version}-darwin-{architecture}-none", {
        "name": "cpython",
        "arch": {"family": architecture, "variant": None},
        "os": "darwin",
        "libc": "none",
        "major": 3,
        "minor": 11,
        "patch": patch,
        "prerelease": "",
        "url": "https://forge.example/astral-sh/python-build-standalone/releases/download/"
        f"{build}/cpython-{version}%2B{build}-{architecture}"
        "-apple-darwin-install_only_stripped.tar.gz",
        "sha256": ("a" if architecture == "aarch64" else "b") * 64,
        "variant": None,
        "build": build,
    }


class PinnedPython(InstallCase):
    def setUp(self):
        super().setUp()
        self.downloads = []
        self.runs = []

        def download(*arguments):
            self.downloads.append(arguments)

        def run(arguments, deadline, environment):
            folder = Path(environment["UV_PYTHON_CACHE_DIR"])
            metadata = json.loads(Path(arguments[-1]).read_text(encoding="utf-8"))
            self.runs.append((arguments, deadline, environment, folder, metadata))

        self.replace(download=download, _run_uv=run)

    def release(self, *entries, **overrides):
        content = {"schema_version": 1, "downloads": dict(entries)} | overrides
        self.tree.write("ai/data/managed_python_release.json", content)

    def install(self, request="cpython-3.11-macos-aarch64-none"):
        return self.module.install_python("/opt/uv", request, DEADLINE, IDLE)

    def assert_refused(self, reason="integrity"):
        self.refuses(reason, self.install)
        self.assertEqual((self.downloads, self.runs), ([], []))

    def test_each_architecture_installs_its_own_archive_offline(self):
        entries = python_entry("aarch64"), python_entry("x86_64")
        self.release(*entries)
        for key, entry in entries:
            family = entry["arch"]["family"]
            with self.subTest(family=family):
                self.downloads.clear()
                self.runs.clear()
                self.install(f"cpython-3.11-macos-{family}-none")
                ((arguments, deadline, environment, folder, metadata),) = self.runs
                archive = (
                    entry["sha256"][:9]
                    + f"-cpython-3.11.7-20260102-{family}"
                    + "-apple-darwin-install_only_stripped.tar.gz"
                )
                self.assertEqual(
                    self.downloads,
                    [(entry["url"], folder / archive, entry["sha256"], None, DEADLINE, IDLE)],
                )
                self.assertEqual(
                    arguments,
                    [
                        "/opt/uv",
                        "python",
                        "install",
                        f"cpython-3.11.7-macos-{family}-none",
                        "--offline",
                        "--no-config",
                        "--python-downloads-json-url",
                        str(folder / "downloads.json"),
                    ],
                )
                self.assertEqual(deadline, DEADLINE)
                self.assertEqual(metadata, {key: entry})
                self.assertEqual(environment["UV_PYTHON_DOWNLOADS"], "manual")
                self.assertEqual(environment["FIXTURE_KEPT"], "yes")
                self.assertNotIn("UV_PYTHON_CACHE_DIR", os.environ)
                self.assertTrue(folder.name.startswith("ergopti-python-input-"))
                self.assertFalse(folder.exists())

    def test_an_undeclared_request_is_refused_before_the_release_is_read(self):
        self.refuses("dependency", self.install, "cpython-3.12-macos-aarch64-none")

    def test_the_first_patch_release_is_accepted(self):
        self.release(python_entry("aarch64", 0), python_entry("x86_64", 0))
        self.install()
        self.assertEqual(self.runs[0][0][3], "cpython-3.11.0-macos-aarch64-none")

    def test_the_release_document_shape(self):
        entries = dict((python_entry("aarch64"), python_entry("x86_64")))
        for content in (
            [],
            {"downloads": entries},
            {"schema_version": 2, "downloads": entries},
            {"schema_version": True, "downloads": entries},
            {"schema_version": 1},
            {"schema_version": 1, "downloads": list(entries)},
            {"schema_version": 1, "downloads": dict([python_entry("aarch64")])},
            {"schema_version": 1, "downloads": dict([python_entry("x86_64")])},
            {"schema_version": 1, "downloads": entries | dict([python_entry("aarch64", 8)])},
            {
                "schema_version": 1,
                "downloads": dict((python_entry("aarch64"), python_entry("aarch64", 8))),
            },
        ):
            with self.subTest(content=content):
                self.tree.write("ai/data/managed_python_release.json", content)
                self.assert_refused()

    def test_every_field_of_a_record_is_pinned(self):
        changes = {
            "name": ("pypy",),
            "os": ("linux",),
            "libc": ("gnu",),
            "variant": ("freethreaded",),
            "prerelease": ("rc1", None),
            "major": (2, 3.0),
            "minor": (12, 11.0),
            "build": (20260102, "2026010", "202601022", "2026010a"),
            "sha256": (None, "a" * 63, "a" * 65, "A" * 64),
            "arch": (
                "aarch64",
                ["family", "variant"],
                {"family": "aarch64"},
                {"family": "aarch64", "variant": "v2"},
                {"family": "aarch64", "variant": None, "extra": None},
                {"family": "armv7", "variant": None},
            ),
        }
        for field, values in changes.items():
            for value in values:
                with self.subTest(field=field, value=value):
                    key, entry = python_entry("aarch64")
                    self.release((key, entry | {field: value}), python_entry("x86_64"))
                    self.assert_refused()

    def test_a_patch_is_a_natural_number_even_when_key_and_url_agree(self):
        for patch in (-1, True, 7.0):
            with self.subTest(patch=patch):
                self.release(python_entry("aarch64", patch), python_entry("x86_64"))
                self.assert_refused()

    def test_a_build_is_eight_digits_even_when_the_url_agrees(self):
        for build in ("2026010", "202601022", "2026-1-2"):
            with self.subTest(build=build):
                self.release(python_entry("aarch64", 7, build), python_entry("x86_64"))
                self.assert_refused()

    def test_records_have_exactly_the_known_fields(self):
        key, entry = python_entry("aarch64")
        missing = {name: value for name, value in entry.items() if name != "libc"}
        for record in ([], list(entry), entry | {"extra": 1}, missing):
            with self.subTest(record=record):
                self.release((key, record), python_entry("x86_64"))
                self.assert_refused()

    def test_the_key_and_the_url_name_the_same_archive(self):
        key, entry = python_entry("aarch64")
        for name, record in (
            (key.replace("darwin", "linux"), entry),
            (key.replace("3.11.7", "3.11.8"), entry),
            (key, entry | {"url": entry["url"].replace("forge.example", "mirror.example")}),
            (key, entry | {"url": entry["url"] + "?"}),
        ):
            with self.subTest(name=name, url=record["url"]):
                self.release((name, record), python_entry("x86_64"))
                self.assert_refused()

    def test_an_architecture_that_is_not_a_word_is_an_integrity_refusal(self):
        for family in (None, 64):
            with self.subTest(family=family):
                key, entry = python_entry("aarch64")
                arch = {"family": family, "variant": None}
                self.release((key, entry | {"arch": arch}), python_entry("x86_64"))
                self.assert_refused()

    def test_the_architecture_not_asked_for_is_checked_too(self):
        key, entry = python_entry("x86_64")
        self.release(python_entry("aarch64"), (key, entry | {"os": "linux"}))
        self.assert_refused()


if __name__ == "__main__":
    unittest.main()
