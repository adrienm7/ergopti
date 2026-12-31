# tools/build/remap-runtime/tests/build/remap_runtime_build_acquire_mutation_test.py
"""A fresh pinned checkout, and the preparation that stops before one.

Covers: Acquisition, Preflight.
"""

import shutil
import unittest
from types import SimpleNamespace
from unittest.mock import patch

from remap_runtime_build_owned_mutation_support import BUILD, OwnedCase, put
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent / "signing"))
from remap_runtime_build_signing_mutation_support import HERE, REPOSITORY

GIT = "/opt/bin/git"
URL = "https://github.com/pqrs-org/Karabiner-Elements.git"
PINS = {"upstream": BUILD.BASE.UPSTREAM, "cpm": BUILD.BASE.CPM, "vhd": BUILD.BASE.VIRTUAL_HID}


class Phases(OwnedCase):
    def setUp(self):
        super().setUp()
        self.calls = []
        self.hooks = {}
        self.pins = dict(PINS)

    def phase(self, name, command, cwd, owner, deadline):
        self.calls.append((name, command, cwd, owner, deadline))
        if name.startswith("identity_"):
            put(owner / (name + ".stdout"), (self.pins[name[9:]] + "\n").encode(), 0o600)
        if name in self.hooks:
            self.hooks[name]()
        return {
            "schema": 1,
            "phase": name,
            "status": "passed",
            "exit_status": 0,
            "elapsed_seconds": 1.0,
        }


class Acquisition(Phases):
    def acquire(self, sink=None, seconds=60):
        phases = []
        deadline = BUILD.time.monotonic() + seconds
        with patch.object(BUILD, "_observed_run_phase", self.phase):
            options = {} if sink is None else {"shipping_sink": sink}
            result = BUILD._acquire_pristine(self.owner, {"git": GIT}, deadline, phases, **options)
        return result, phases, deadline

    def test_the_seven_fixed_commands_build_one_pinned_checkout(self):
        checkout, phases, deadline = self.acquire()
        self.assertEqual(checkout, self.owner / "pristine")
        tree = str(checkout)
        clone = [GIT, "-c", "http.sslVerify=true", "-c", "transfer.fsckObjects=true"]
        expected = [
            ("acquisition", clone + ["clone", "--no-checkout", URL, tree]),
            ("checkout", [GIT, "-C", tree, "checkout", "--detach", BUILD.BASE.UPSTREAM]),
            ("submodules", [GIT, "-C", tree, "submodule", "update", "--init", "--recursive"]),
            ("identity_upstream", [GIT, "-C", tree, "rev-parse", "HEAD"]),
            (
                "identity_cpm",
                [GIT, "-C", tree + "/vendor/cpm-cmake-package-lock", "rev-parse", "HEAD"],
            ),
            (
                "identity_vhd",
                [
                    GIT,
                    "-C",
                    tree + "/vendor/Karabiner-DriverKit-VirtualHIDDevice",
                    "rev-parse",
                    "HEAD",
                ],
            ),
            ("source_clean", [GIT, "-C", tree, "diff", "--exit-code"]),
        ]
        self.assertEqual([(call[0], call[1]) for call in self.calls], expected)
        for call in self.calls:
            self.assertEqual(call[2:], (self.owner, self.owner, deadline))
        self.assertEqual([row["phase"] for row in phases], [name for name, _ in expected])

    def test_the_shipping_sink_is_checked_around_every_command(self):
        seen = []
        sink = SimpleNamespace(current=lambda deadline: seen.append((len(self.calls), deadline)))
        _, _, deadline = self.acquire(sink)
        self.assertEqual(seen, [(index + edge, deadline) for index in range(7) for edge in (0, 1)])

    def test_another_commit_than_a_pin_is_refused_before_the_clean_check(self):
        for name in PINS:
            with self.subTest(pin=name):
                self.setUp()
                self.pins[name] = "0" * 40
                self.refused("invalid_seal", self.acquire)
                self.assertNotIn("source_clean", [call[0] for call in self.calls])

    def test_an_oversized_identity_answer_is_not_read(self):
        self.pins["cpm"] = PINS["cpm"] + " " * 1024
        self.refused("unsafe_path", self.acquire)

    def test_an_existing_checkout_or_link_is_never_reused(self):
        for kind in ("folder", "dangling link"):
            with self.subTest(kind=kind):
                self.setUp()
                if kind == "folder":
                    (self.owner / "pristine").mkdir()
                else:
                    (self.owner / "pristine").symlink_to("nowhere")
                self.refused("unsafe_path", self.acquire, "Pristine acquisition already exists")
                self.assertEqual(self.calls, [])

    def test_an_expired_deadline_stops_after_the_running_command(self):
        for name, count in (("acquisition", 1), ("identity_upstream", 4)):
            with self.subTest(name=name):
                self.setUp()
                real = BUILD.time.monotonic
                late = []
                self.hooks[name] = lambda: late.append(True)
                with patch.object(BUILD.time, "monotonic", lambda: real() + (100 if late else 0)):
                    self.refused("phase_deadline", self.acquire)
                self.assertEqual(len(self.calls), count)


class Preflight(OwnedCase):
    FILES = tuple(
        path.relative_to(REPOSITORY).as_posix()
        for path in (BUILD.BASE_PATH, HERE / "remap-runtime/remap_runtime_patch.py")
    )

    def setUp(self):
        super().setUp()
        self.repository = self.base / "repository"
        for relative in self.FILES:
            (self.repository / relative).parent.mkdir(parents=True, exist_ok=True)
            shutil.copy(REPOSITORY / relative, self.repository / relative)

    def preflight(self, seconds=300):
        return BUILD.preflight(str(self.repository), self.owner, seconds)

    def test_current_dependencies_still_grant_no_source_input(self):
        self.refused(
            "dependency_unreleased",
            self.preflight,
            "Complete pristine source inputs are absent from dependency-only preparation",
        )

    def test_a_missing_or_edited_dependency_is_named_as_such(self):
        for relative in self.FILES:
            with self.subTest(relative=relative):
                self.setUp()
                (self.repository / relative).write_bytes(b"edited")
                self.refused(
                    "source_identity",
                    self.preflight,
                    "Fixed current build dependency is missing or changed",
                )

    def test_only_the_calibration_budget_is_admitted(self):
        for seconds in (299, 3600, 300.0, True):
            self.refused("invalid_budget", lambda: self.preflight(seconds))


if __name__ == "__main__":
    unittest.main()
