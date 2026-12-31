# tools/build/remap-runtime/tests/build/remap_runtime_build_acquire_mutation_test.py
"""A fresh pinned checkout, and the source controls run on it.

Covers: Acquisition, Controls, ControlRefusals, Preflight.
"""

import json
import shutil
import unittest
from types import SimpleNamespace
from unittest.mock import patch

from remap_runtime_build_owned_mutation_support import BUILD, OwnedCase, Refusal, put, sha
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent / "signing"))
from remap_runtime_build_signing_mutation_support import HERE, REPOSITORY

GIT = "/opt/bin/git"
URL = "https://github.com/pqrs-org/Karabiner-Elements.git"
PINS = {"upstream": BUILD.BASE.UPSTREAM, "cpm": BUILD.BASE.CPM, "vhd": BUILD.BASE.VIRTUAL_HID}
POLICY = (HERE / "remap-runtime/remap_runtime_auth_policy.hpp").relative_to(REPOSITORY).as_posix()
SUMMARY = "." * 21 + "\n" + "-" * 70 + "\nRan 21 tests in 1.0s\n\nOK\n"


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
        self.control(name, command, owner)
        if name in self.hooks:
            self.hooks[name]()
        return {
            "schema": 1,
            "phase": name,
            "status": "passed",
            "exit_status": 0,
            "elapsed_seconds": 1.0,
        }

    def control(self, name, command, owner):
        pass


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


class ControlCase(Phases):
    def setUp(self):
        super().setUp()
        self.repository = self.base / "repository"
        # The reviewed companions are not tracked, so stand-ins are pinned here.
        self.inputs = []
        for relative, _ in BUILD.SOURCE_CONTROL_INPUTS:
            data = ("companion " + relative).encode()
            put(self.repository / relative, data, 0o644)
            self.inputs.append((relative, sha(data)))
        patcher = patch.object(BUILD, "SOURCE_CONTROL_INPUTS", tuple(self.inputs))
        patcher.start()
        self.addCleanup(patcher.stop)
        self.factory.DEPENDENCIES = [(POLICY, "p" * 64)]
        self.projection = SimpleNamespace(
            pins=dict(PINS), inventory=[0] * 4505, upstream=self.owner / "pristine"
        )
        self.factory.answers["prepare_owned_source"] = self.projection
        self.tool = self.base / "git"
        put(self.tool, b"", 0o755)
        self.found = str(self.tool)
        self.platform = "darwin"
        self.outputs = {}

    def control(self, name, command, owner):
        if name == "auth_transport21":
            out, err = "", SUMMARY
        elif name.startswith("auth_"):
            index = 1 if name == "auth_policy26" else 2
            record = self.policy_record(index, 26 if index == 1 else 22)
            text = json.dumps(record)
            folder = owner / command[-1].rsplit("/", 1)[1]
            folder.mkdir(mode=0o700, exist_ok=True)
            put(folder / "RESULT.json", text.encode(), 0o600)
            out, err = text, ""
        else:
            return
        out, err = self.outputs.get(name, (out, err))
        put(owner / (name + ".stdout"), out.encode(), 0o600)
        put(owner / (name + ".stderr"), err.encode(), 0o600)

    def policy_record(self, index, count):
        return {
            "qualification": "PORTABLE_LITERAL_POLICY_ONLY",
            "native_executed": 0,
            "oracle_sha256": BUILD.SOURCE_CONTROL_INPUTS[index + 2][1],
            "policy_sha256": "p" * 64,
            "adapter": {"ordinary_supported_request": "frontmost_application_changed"},
            "receipts": [
                {
                    "mode": mode,
                    "compile_exit": 0,
                    "run_exit": 0,
                    "literal_policy_cases": count,
                    "native_executed": 0,
                }
                for mode in ("unoptimized", "optimized")
            ],
        }

    def run_controls(self, seconds=300):
        with (
            patch.object(BUILD.sys, "platform", self.platform),
            patch.object(BUILD.shutil, "which", lambda name: self.found),
            patch.object(BUILD, "_source_factory", lambda: self.factory),
            patch.object(BUILD, "_observed_run_phase", self.phase),
        ):
            return BUILD.source_controls(str(self.repository), self.owner, seconds)

    @property
    def result(self):
        return self.owner / "owned-source-controls-result.json"


class Controls(ControlCase):
    def test_the_passing_run_is_retained_as_one_record(self):
        record = self.run_controls()
        self.assertEqual(json.loads(self.result.read_text()), record)
        pending = self.owner / ".owned-source-controls.pending.json"
        self.assertEqual(pending.read_bytes(), self.result.read_bytes())
        self.assertEqual(record["pins"], PINS)
        self.assertEqual(
            [row["phase"] for row in record["phases"]], [call[0] for call in self.calls]
        )
        self.assertEqual(len(record["phases"]), 10)

    def test_each_control_runs_its_companion_on_the_pristine_tree(self):
        self.run_controls()
        root = self.repository
        paths = [str(root / relative) for relative, _ in BUILD.SOURCE_CONTROL_INPUTS]
        policy = str(root / POLICY)
        python = BUILD.sys.executable
        self.assertEqual(
            [call[1] for call in self.calls[7:]],
            [
                [python, paths[0], "--source-root", str(self.owner / "pristine")],
                [python, paths[1], policy, paths[3], str(self.owner / "policy26")],
                [python, paths[2], policy, paths[4], str(self.owner / "hs27422")],
            ],
        )
        self.assertEqual(self.calls[0][1][0], str(self.tool.resolve()))
        self.near(self.calls[0][4], 300)

    def test_the_source_projection_is_revalidated_around_every_step(self):
        self.run_controls()
        names = self.factory.names()
        self.assertEqual(names[:2], ["capture_dependencies", "prepare_owned_source"])
        self.assertEqual(self.factory.calls[0][1], self.repository)
        self.assertEqual(self.factory.calls[1][2], self.owner / "pristine")
        self.assertEqual(names[2:], ["revalidate_owned_source"] * 13)


class ControlRefusals(ControlCase):
    def unretained(self, code, message=None):
        self.refused(code, self.run_controls, message)
        self.assertFalse(self.result.exists())

    def test_the_budget_owner_platform_and_tool_are_fixed(self):
        for seconds in (299, 3600, 300.0):
            self.refused("invalid_budget", lambda: self.run_controls(seconds))
        self.platform = "linux"
        self.unretained("tool_unavailable")
        self.platform, self.found = "darwin", None
        self.unretained("tool_unavailable", "The genuine Git source tool is unavailable")
        put(self.owner / "stale", b"x", 0o600)
        self.unretained("unsafe_path", "Source controls require a fresh empty owner")
        self.assertEqual(self.calls, [])

    def test_an_edited_companion_stops_before_any_acquisition(self):
        put(self.repository / BUILD.SOURCE_CONTROL_INPUTS[4][0], b"{}", 0o644)
        self.unretained("source_identity", "Fixed source preimage changed")
        self.assertEqual(self.calls, [])

    def test_a_companion_edited_during_a_control_stops_the_next_one(self):
        edited = self.repository / BUILD.SOURCE_CONTROL_INPUTS[1][0]
        self.hooks["auth_transport21"] = lambda: edited.write_bytes(b"edited")
        with patch("sys.stderr"):
            self.unretained("source_identity", "Retained source changed")
        self.assertEqual(self.calls[-1][0], "auth_transport21")

    def test_a_changed_owner_stops_the_controls(self):
        self.hooks["source_clean"] = lambda: self.owner.chmod(0o755)
        self.unretained("owner_mode")
        self.assertEqual(self.calls[-1][0], "source_clean")

    def test_a_refused_pristine_tree_keeps_the_factory_code(self):
        def refuse():
            raise Refusal("source_changed")

        self.factory.hooks["revalidate_owned_source"] = refuse
        self.unretained("source_changed")
        self.assertEqual(len(self.calls), 7)

    def test_a_control_without_its_exact_evidence_is_refused(self):
        record = self.policy_record(1, 26)
        record["native_executed"] = 1
        for name, output in (
            ("auth_transport21", ("", SUMMARY.replace("OK", "FAILED"))),
            ("auth_policy26", (json.dumps(record), "")),
            ("auth_hs27422", ("{}", "")),
        ):
            with self.subTest(name=name):
                self.setUp()
                self.outputs[name] = output
                self.unretained("source_controls_refused")
                self.assertEqual(self.calls[-1][0], name)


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
