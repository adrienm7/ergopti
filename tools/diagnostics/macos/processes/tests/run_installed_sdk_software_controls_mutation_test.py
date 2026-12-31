#!/usr/bin/env python3
# tools/diagnostics/macos/processes/tests/run_installed_sdk_software_controls_mutation_test.py
"""Refusals and orchestration of run_installed_sdk_software_controls.py on fake sources.

The SDK factory and the actors are fakes written into a temporary repository; no
vendor header is compiled here.
"""

import contextlib
import hashlib
import io
import json
import os
import sys
import tempfile
import unittest
from pathlib import Path
from types import SimpleNamespace
from unittest import mock

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import run_installed_sdk_software_controls as subject

sys.path.insert(0, str(Path(__file__).resolve().parents[4] / "lib" / "_generated"))

from repo_paths import rel

CORE_SDK = rel("tools.build", "core_sdk")
DIAGNOSTICS = rel("tools", "diagnostics", "macos", "processes", "tests")
HELPER = f"{CORE_SDK}/operational_core_source.py"
FIXTURES = subject.FIXTURE_PREFIX
ACTORS = {
    "cli": "installed_cli_frontend_test.py",
    "hid-stop": "installed_hid_stop_test.py",
    "hid-startup": "installed_hid_startup_test.py",
}
FIXTURE_NAMES = (
    "legacy_cli_before.cpp.txt",
    "hid_stop_manager_before.hpp.txt",
    "hid_startup_manager_before.hpp.txt",
    "hid_startup_monitor_before.hpp.txt",
)


def sha(data):
    return hashlib.sha256(data).hexdigest()


def temporary(case):
    directory = tempfile.TemporaryDirectory()
    case.addCleanup(directory.cleanup)
    return Path(directory.name).resolve()


def publish(path, data):
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_bytes(data)
    path.chmod(0o644)


class Inputs(unittest.TestCase):
    """One frozen source file: ordinary, owned, 0644 and unchanged."""

    def setUp(self):
        self.root = temporary(self)
        self.path = self.root / "a"
        publish(self.path, b"data")

    def refused(self, path, message, expected=None):
        expected = expected or sha(b"data")
        with self.assertRaises(RuntimeError) as caught:
            subject.ordinary_input(path, expected)
        self.assertEqual(str(caught.exception), message)

    def test_the_bytes_of_the_exact_file_are_returned(self):
        self.assertEqual(subject.ordinary_input(self.path, sha(b"data")), b"data")

    def test_a_redirected_path_is_refused(self):
        (self.root / "link").symlink_to(self.path)
        self.refused(self.root / "link", "Software input redirects")

    def test_other_modes_links_kinds_or_owners_are_refused(self):
        message = "Software input is not one ordinary owned source file"
        for mode in (0o600, 0o755, 0o664):
            self.path.chmod(mode)
            self.refused(self.path, message)
        self.path.chmod(0o644)
        os.link(self.path, self.root / "second")
        self.refused(self.path, message)
        (self.root / "second").unlink()
        with mock.patch.object(subject.os, "getuid", return_value=os.getuid() + 1):
            self.refused(self.path, message)
        (self.root / "d").mkdir(mode=0o755)
        (self.root / "d").chmod(0o644)
        self.addCleanup((self.root / "d").chmod, 0o755)
        self.refused(self.root / "d", message)

    def test_other_bytes_or_a_change_while_reading_are_refused(self):
        self.refused(self.path, "Frozen software input changed", sha(b"other"))
        real = Path.read_bytes

        def touch(path):
            data = real(path)
            os.utime(path, ns=(1, 1))
            return data

        with mock.patch.object(Path, "read_bytes", touch):
            self.refused(self.path, "Frozen software input changed")

    def test_identity_covers_every_compared_field_and_no_access_time(self):
        names = ("dev", "ino", "uid", "mode", "nlink", "size", "mtime_ns", "ctime_ns")
        info = SimpleNamespace(**{"st_" + n: i for i, n in enumerate(names)})
        self.assertEqual(subject.identity(info), tuple(range(8)))

    def test_admitted_bytes_are_executed_under_their_path(self):
        module = subject.load(self.root / "m.py", b"VALUE = __file__\n", "py9_loaded_probe")
        self.addCleanup(sys.modules.pop, "py9_loaded_probe", None)
        self.assertEqual(module.VALUE, str(self.root / "m.py"))
        self.assertIs(sys.modules["py9_loaded_probe"], module)


class World:
    """A temporary repository whose factory and actors record what they are asked."""

    def __init__(self, case):
        self.root = temporary(case)
        self.repository, self.pristine = self.root / "repo", self.root / "pristine"
        self.pristine.mkdir()
        self.compiler, self.blocks = self.root / "cc", self.root / "blocks.so"
        self.default = self.root / "cxx"
        for tool in (self.compiler, self.blocks, self.default):
            tool.write_bytes(b"tool")
        self.events, self.inputs = [], {}
        self.manifest = {"schema": 1, "fixtures": []}
        for name in FIXTURE_NAMES:
            data = name.encode()
            publish(self.repository / FIXTURES / name, data)
            self.manifest["fixtures"].append(
                {"path": name, "mode": "100644", "sha256": sha(data), "bytes": len(data)}
            )
        self.helper = (
            b"def _load_build(repository, deadline):\n    return HOOK(repository, deadline)\n"
        )
        publish(self.repository / HELPER, self.helper)
        self.inputs[HELPER] = sha(self.helper)
        other = f"{CORE_SDK}/installed_cli_frontend.py"
        publish(self.repository / other, b"# supplier\n")
        self.inputs[other] = sha(b"# supplier\n")
        for suite in ACTORS:
            self.actor(suite, subject.COUNTS[suite])
        self.replacements, self.dependencies = 101, 54
        self.legacy = FIXTURE_NAMES[0].encode()
        self.header = None
        self.missing_header = False

    def actor(self, suite, count, body="pass"):
        tests = "".join(f"    def test_{i}(self):\n        {body}\n" for i in range(count))
        data = (
            "import unittest\nOPTIONS = None\n"
            "class T(unittest.TestCase):\n"
            f"    def setUp(self):\n        EVENT('{suite}', OPTIONS)\n" + tests
        ).encode()
        path = f"{DIAGNOSTICS}/" + ACTORS[suite]
        publish(self.repository / path, data)
        self.inputs[path] = sha(data)

    def factory(self):
        world = self
        rows = [
            SimpleNamespace(path=subject.PREFIX + name)
            for name in ("iokit_hid_manager.hpp", "iokit_service_monitor.hpp")
        ]

        class Factory:
            def prepare_sdk_owned_source(self, repository, pristine, deadline):
                world.events.append(("sdk", repository, pristine))
                deps = [] if world.missing_header else list(rows)
                deps += [
                    SimpleNamespace(path=f"d{i}") for i in range(world.dependencies - len(deps))
                ]
                return SimpleNamespace(replacements=[0] * world.replacements, sdk_dependencies=deps)

            def prepare_owned_source(self, repository, pristine, deadline):
                return SimpleNamespace(
                    replacements=[
                        (Path("src", "bin", "cli", "src", "main.cpp").as_posix(), world.legacy)
                    ]
                )

            def read_input(self, repository, path, limit, deadline):
                world.events.append(("read", path, limit))
                return world.header or next(row for row in rows if row.path == path)

            def revalidate_owned_source(self, projection, deadline):
                world.events.append(("revalidate", deadline))

        return Factory()

    def run(self, *extra, manifest_digest=None, inputs=None, which="default", deadline_hook=None):
        data = json.dumps(self.manifest).encode()
        publish(self.repository / FIXTURES / "provenance.json", data)
        factory = self.factory()
        build = SimpleNamespace(
            check_deadline=lambda deadline: self.events.append(("deadline", deadline))
        )

        def hook(repository, deadline):
            self.events.append(("load", repository, deadline))
            return build, factory, None, None, None

        real_load = subject.load

        def load(path, source, name):
            module_globals = {"HOOK": hook, "EVENT": lambda *a: self.events.append(("test", *a))}
            self.events.append(("module", name))
            module = real_load(path, source, name)
            module.__dict__.update(module_globals)
            return module

        argv = [
            "x", "--repository", str(self.repository), "--pristine", str(self.pristine),
            "--compiler", str(self.compiler), "--blocks-library", str(self.blocks), *extra,
        ]  # fmt: skip
        output, errors = io.StringIO(), io.StringIO()
        with (
            mock.patch.object(subject, "INPUTS", self.inputs if inputs is None else inputs),
            mock.patch.object(subject, "PROVENANCE_SHA256", manifest_digest or sha(data)),
            mock.patch.object(subject, "load", load),
            mock.patch.object(
                subject.shutil,
                "which",
                return_value=str(self.default) if which == "default" else which,
            ),
            mock.patch.object(subject.time, "monotonic", return_value=1000.0),
            mock.patch.object(sys, "argv", argv),
            mock.patch.dict(sys.modules),
            mock.patch.object(sys, "stderr", errors),
            contextlib.redirect_stdout(output),
        ):
            status = subject.main()
        return status, output.getvalue()


class Main(unittest.TestCase):
    def setUp(self):
        self.world = World(self)

    def refused(self, message, *extra, **options):
        with self.assertRaises(RuntimeError) as caught:
            self.world.run(*extra, **options)
        self.assertEqual(str(caught.exception), message)

    def test_all_suites_run_with_their_own_inputs(self):
        status, output = self.world.run()
        self.assertEqual(status, 0)
        self.assertEqual(
            output, "PASS installed SDK finite software controls: 22; native/shipping unqualified\n"
        )
        events = self.world.events
        tests = [e for e in events if e[0] == "test"]
        self.assertEqual(
            [e[1] for e in tests], ["cli"] * 8 + ["hid-stop"] * 6 + ["hid-startup"] * 8
        )
        repository, vendor = self.world.repository, self.world.pristine / "vendor/vendor/include"
        fixtures = repository / FIXTURES
        manager = repository / (subject.PREFIX + "iokit_hid_manager.hpp")
        self.assertEqual(
            vars(tests[0][2]),
            {
                "supplier": repository / f"{CORE_SDK}/installed_cli_frontend.py",
                "legacy": fixtures / "legacy_cli_before.cpp.txt",
                "parser_include": vendor,
            },
        )
        self.assertEqual(
            vars(tests[8][2]),
            {
                "before": fixtures / "hid_stop_manager_before.hpp.txt",
                "current": manager,
                "vendor_include": vendor,
            },
        )
        self.assertEqual(
            vars(tests[-1][2]),
            {
                "before_manager": fixtures / "hid_startup_manager_before.hpp.txt",
                "before_monitor": fixtures / "hid_startup_monitor_before.hpp.txt",
                "current_manager": manager,
                "current_monitor": repository / (subject.PREFIX + "iokit_service_monitor.hpp"),
                "vendor_include": vendor,
                "compiler": self.world.compiler,
                "blocks_library": self.world.blocks,
            },
        )
        self.assertIn(("load", repository, 1300.0), events)
        self.assertEqual(events.count(("revalidate", 1300.0)), 6)
        self.assertEqual(events.count(("deadline", 1300.0)), 3)
        self.assertEqual([e[2] for e in events if e[0] == "read"], [8 * 1024 * 1024] * 2)
        self.assertEqual(
            [e[1] for e in events if e[0] == "module"],
            [
                "installed_sdk_software_source",
                "installed_sdk_software_cli",
                "installed_sdk_software_hid-stop",
                "installed_sdk_software_hid-startup",
            ],
        )

    def test_one_suite_alone_counts_only_itself(self):
        status, output = self.world.run("--suite", "hid-stop")
        self.assertEqual(status, 0)
        self.assertIn(": 6; ", output)
        self.assertEqual({e[1] for e in self.world.events if e[0] == "test"}, {"hid-stop"})

    def test_an_unknown_suite_or_a_missing_option_is_refused(self):
        with self.assertRaises(SystemExit):
            self.world.run("--suite", "other")
        full = [
            "--repository", "r", "--pristine", "p", "--compiler", "c", "--blocks-library", "b",
        ]  # fmt: skip
        for at in range(0, 8, 2):
            with (
                mock.patch.object(sys, "argv", ["x", *full[:at], *full[at + 2 :]]),
                contextlib.redirect_stderr(io.StringIO()),
                self.assertRaises(SystemExit) as caught,
            ):
                subject.main()
            self.assertEqual(caught.exception.code, 2)

    def test_roots_and_tools_must_be_of_the_right_kind(self):
        self.world.pristine = self.world.blocks
        self.refused("Actual source roots are required")
        self.world = World(self)
        self.world.compiler = self.world.pristine
        self.refused("Blocks compiler/runtime are unavailable")
        self.world = World(self)
        self.world.blocks = self.world.pristine
        self.refused("Blocks compiler/runtime are unavailable")
        self.world = World(self)
        self.refused("Original CLI and stop compiler is unavailable", which=None)

    def test_an_incomplete_provenance_is_refused(self):
        for change in (
            lambda m: m.update(schema=2),
            lambda m: m["fixtures"].pop(),
        ):
            self.world = World(self)
            change(self.world.manifest)
            self.refused("Frozen fixture provenance is incomplete")

    def test_fixture_rows_may_not_escape_repeat_or_change_size(self):
        for change, message in (
            ({"path": "sub/x"}, "Fixture path escapes"),
            ({"mode": "100755"}, "Fixture roster repeats"),
            (
                {"path": FIXTURE_NAMES[1], "sha256": sha(FIXTURE_NAMES[1].encode())},
                "Fixture roster repeats",
            ),
            ({"bytes": 1}, "Frozen fixture size changed"),
        ):
            self.world = World(self)
            self.world.manifest["fixtures"][-1].update(change)
            if "path" in change and change["path"] == FIXTURE_NAMES[1]:
                self.world.manifest["fixtures"][-1]["bytes"] = len(FIXTURE_NAMES[1])
            self.refused(message)

    def test_the_factory_roster_must_be_complete_and_current(self):
        for change, message in (
            ({"replacements": 100}, "Original authenticated SDK source roster changed"),
            ({"dependencies": 55}, "Original authenticated SDK source roster changed"),
            (
                {"legacy": b"x"},
                "Frozen original CLI differs from the authentic legacy factory output",
            ),
            ({"missing_header": True}, "Original SDK manager or monitor is absent"),
            ({"header": object()}, "Original factory SDK header incarnation changed"),
        ):
            self.world = World(self)
            for name, value in change.items():
                setattr(self.world, name, value)
            self.refused(message)

    def test_a_suite_of_another_size_is_refused(self):
        self.world.actor("cli", 7)
        self.refused("Original software control count changed")

    def test_failed_skipped_or_expected_failures_are_refused(self):
        message = "Installed SDK software controls failed or were incomplete"
        for body in ("self.fail('x')", "self.skipTest('x')"):
            self.world = World(self)
            self.world.actor("cli", 8, body)
            self.refused(message)
        for decorator, body in (("expectedFailure", "self.fail('x')"), ("expectedFailure", "pass")):
            self.world = World(self)
            self.world.actor("cli", 8)
            path = self.world.repository / DIAGNOSTICS / ACTORS["cli"]
            data = path.read_bytes().replace(
                b"    def test_0(self):\n        pass\n",
                f"    @unittest.{decorator}\n    def test_0(self):\n        {body}\n".encode(),
            )
            path.write_bytes(data)
            self.world.inputs[f"{DIAGNOSTICS}/" + ACTORS["cli"]] = sha(data)
            self.refused(message)

    def test_a_source_or_tool_changed_by_a_suite_is_refused(self):
        fixture = self.world.repository / FIXTURES / FIXTURE_NAMES[1]
        self.world.actor("cli", 8, f"open({str(fixture)!r}, 'w').write('x')")
        self.refused("Frozen software input changed")
        self.world = World(self)
        self.world.actor("cli", 8, f"open({str(self.world.blocks)!r}, 'ab').write(b'x')")
        self.refused("Compiler or Blocks runtime changed while controls executed")


if __name__ == "__main__":
    unittest.main()
