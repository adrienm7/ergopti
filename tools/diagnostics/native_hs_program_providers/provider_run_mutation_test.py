# tools/diagnostics/native_hs_program_providers/provider_run_mutation_test.py
"""The private fixture tree, the packet reader and one owned case."""

import errno
import hashlib
import io
import json
import os
import stat
import sys
import tempfile
import unittest
from contextlib import redirect_stdout
from pathlib import Path
from types import SimpleNamespace
from unittest import mock

import run_native as subject
from test_receipt import DIAGNOSTIC_HASHES, HASHES, NONCE, SHA, facts, packet


class Refusing(unittest.TestCase):
    def refuses(self, reason, function, *arguments, **options):
        with self.assertRaises(ValueError) as caught:
            function(*arguments, **options)
        self.assertEqual(str(caught.exception), reason)

    def folder(self):
        directory = tempfile.TemporaryDirectory()
        self.addCleanup(directory.cleanup)
        return Path(directory.name).resolve()


class Fixtures(Refusing):
    def prepare(self, open_error=None):
        base = self.folder()
        real_open = os.open

        def opening(path, *arguments, **options):
            if open_error is not None and os.fsencode(path).endswith(b"\xff.sh"):
                raise OSError(open_error, "refused")
            return real_open(path, *arguments, **options)

        with mock.patch.object(os, "open", opening):
            value = subject.prepare(base, Path("/src"), SHA, NONCE, HASHES, "full")
        return base, value

    def test_builds_the_private_tree(self):
        base, value = self.prepare()
        config = base / "configuration 日本 e\u0301"
        scripts = config / "scripts"
        shell = "日本 e\u0301\n%PATH%.sh"
        self.assertEqual(
            {
                p.name: (p.read_bytes() if p.stat().st_mode & 0o400 else b"")
                for p in scripts.iterdir()
                if p.is_file() and not p.is_symlink()
            },
            {
                shell: b"#!/bin/sh\nexit 37\n",
                "literal.bash": b"exit 37\n",
                "literal.py": b"import sys\nsys.exit(37)\n",
                "literal-tool": b"#!/bin/sh\nexit 37\n",
                "no-read.sh": b"",
            },
        )
        modes = {p.name: stat.S_IMODE(p.lstat().st_mode) for p in scripts.iterdir()}
        self.assertEqual(
            [modes[n] for n in (shell, "literal.py", "literal-tool", "no-read.sh")],
            [0o600, 0o600, 0o700, 0],
        )
        self.assertEqual(os.readlink(scripts / "script-link.sh"), str(scripts / shell))
        self.assertTrue((scripts / "folder").is_dir())
        self.assertTrue(stat.S_ISFIFO((scripts / "pipe.sh").stat().st_mode))
        python = os.path.realpath(sys.executable)
        links = {p.name: os.readlink(p) for p in (base / "bin").iterdir()}
        self.assertEqual(links, {"sh": "/bin/sh", "bash": "/bin/bash", "python3": python})
        self.assertEqual((base / "replacement.sh").read_bytes(), b"#!/bin/sh\nexit 37\n")
        self.assertEqual(stat.S_IMODE((base / "replacement.sh").stat().st_mode), 0o600)
        self.assertEqual(stat.S_IMODE((base / "actual-python-copy").stat().st_mode), 0o700)
        self.assertEqual(os.readlink(base / "retarget-python"), str(base / "actual-python-copy"))
        self.assertEqual(os.readlink(base / "restore-python"), python)
        self.assertEqual(os.readlink(base / "root-link"), str(base / "hidden-scripts"))
        self.assertEqual(len(list((base / "bounded").iterdir())), 257)
        self.assertTrue((base / "bounded/entry-256").is_file())

    def test_names_every_input_of_the_fixture(self):
        base, value = self.prepare()
        self.assertEqual(
            value,
            {
                "scenario": "full",
                "source_root": "/src",
                "source_sha": SHA,
                "source_hashes": HASHES,
                "nonce": NONCE,
                "config": str(base / "configuration 日本 e\u0301"),
                "bin": str(base / "bin"),
                "shell_name": "日本 e\u0301\n%PATH%.sh",
                "expected_sh": os.path.realpath("/bin/sh"),
                "expected_python": os.path.realpath(sys.executable),
                "retarget_link": str(base / "retarget-python"),
                "restore_link": str(base / "restore-python"),
                "replacement_script": str(base / "replacement.sh"),
                "hidden_root": str(base / "hidden-scripts"),
                "root_link": str(base / "root-link"),
                "bounded": str(base / "bounded"),
                "invalid_config": str(base / "invalid-configuration"),
                "invalid_native_name_rejected": False,
                "other_config": str(base / "other-configuration"),
                "absent_root": str(base / "absent-scripts"),
                "nonexistent": str(base / "missing-directory"),
                "receipt": str(base / "receipt.json"),
            },
        )
        invalid = os.listdir(os.fsencode(base / "invalid-configuration/scripts"))
        self.assertEqual(invalid, [b"invalid-\xff.sh"])

    def test_only_a_native_name_rejection_is_tolerated(self):
        for code in (errno.EINVAL, errno.EILSEQ):
            self.assertIs(self.prepare(code)[1]["invalid_native_name_rejected"], True)
        with self.assertRaisesRegex(ValueError, "invalid_name_setup_refused"):
            self.prepare(errno.EACCES)


class Packets(Refusing):
    def test_reads_only_the_named_regular_file(self):
        base = self.folder()
        path = base / "p.json"
        path.write_text('{"a": 1}')
        self.assertEqual(subject.read_packet(path), {"a": 1})
        link = base / "link"
        link.symlink_to(path)
        with self.assertRaises(OSError):
            subject.read_packet(link)
        os.mkfifo(base / "fifo")
        self.refuses("receipt_identity_refused", subject.read_packet, base / "fifo")
        other = base / "other"
        other.write_text("{}")
        stale = other.lstat()
        with mock.patch.object(Path, "lstat", lambda name: stale):
            self.refuses("receipt_identity_refused", subject.read_packet, path)
        path.write_bytes(b" " * 32768 + b"1")
        self.refuses("receipt_size_refused", subject.read_packet, path)

    def test_waits_until_the_deadline_while_the_runtime_lives(self):
        clock = iter((10.0, 10.5, 54.9, 55.0))
        pauses = []
        group = SimpleNamespace(observe_exit=lambda: None)
        missing = self.folder() / "none"
        self.refuses(
            "native_receipt_timeout",
            subject.await_packet,
            missing,
            group,
            clock=lambda: next(clock),
            pause=pauses.append,
        )
        self.assertEqual(pauses, [0.05, 0.05])
        exited = SimpleNamespace(observe_exit=lambda: 0)
        self.refuses("native_runtime_exited_without_receipt", subject.await_packet, missing, exited)
        missing.write_text("x")
        self.assertIsNone(subject.await_packet(missing, exited))


class RuntimeOrigin(Refusing):
    SCRIPT = "Contents/Resources/extensions/hs/fs.lua"
    NATIVE = "Contents/Frameworks/hs/libfs.dylib"

    def app(self, data=b"pinned"):
        app = self.folder() / "H.app"
        for name in (self.SCRIPT, self.NATIVE):
            (app / name).parent.mkdir(parents=True, exist_ok=True)
            (app / name).write_bytes(data)
        return app

    def origin(self, app, admitted):
        """Judge the fixture bytes against digests standing for the official ones."""
        real = hashlib.sha256
        pins = [
            "7006e6d4917d1cd9d2eefdcdfe8de99ab6ee8242d5da3b2d656b0fdede959b45",
            "a1e0626a5ce6f013033fdc7fe0ff74dfc242d72e98b3620bf328c82af46775f6",
        ]
        digests = iter(pins)

        def sha256(raw):
            expected = next(digests)
            if raw == admitted:
                return SimpleNamespace(hexdigest=lambda: expected)
            return real(raw)

        with mock.patch.object(subject.hashlib, "sha256", sha256):
            return subject.runtime_origin(str(app / "Contents/MacOS/Hammerspoon")), pins

    def test_reports_each_pinned_library_identity(self):
        app = self.app(b"x" * 1048576)
        result, pins = self.origin(app, b"x" * 1048576)
        for name, relative, digest in (
            ("script", self.SCRIPT, pins[0]),
            ("native", self.NATIVE, pins[1]),
        ):
            info = (app / relative).stat()
            self.assertEqual(
                result[name],
                {
                    "path": str(app / relative),
                    "dev": info.st_dev,
                    "ino": info.st_ino,
                    "sha256": digest,
                },
            )
        self.assertEqual(sorted(result), ["native", "script"])

    def test_refuses_other_bytes_size_or_kind(self):
        reason = "runtime_origin_bytes_refused"
        self.refuses(reason, self.origin, self.app(b"other"), b"pinned")
        self.refuses(reason, self.origin, self.app(b"x" * 1048577), b"x" * 1048577)
        app = self.app()
        (app / self.SCRIPT).unlink()
        (app / self.SCRIPT).symlink_to(app / self.NATIVE)
        self.refuses("runtime_origin_file_refused", self.origin, app, b"pinned")
        (app / self.SCRIPT).unlink()
        os.mkfifo(app / self.SCRIPT)
        self.refuses("runtime_origin_file_refused", self.origin, app, b"pinned")

    def test_refuses_a_file_replaced_while_read(self):
        app = self.app()
        real = Path.stat
        seen = []

        def stat_once_then_other(path, *arguments, **options):
            current = real(path, *arguments, **options)
            if path.name != "fs.lua" or "follow_symlinks" in options:
                return current
            seen.append(current)
            if len(seen) == 1:
                return current
            fields = list(current)
            fields[self.field] += 1
            return os.stat_result(fields)

        for self.field in (1, 2):
            seen.clear()
            with mock.patch.object(Path, "stat", stat_once_then_other):
                self.refuses("runtime_origin_bytes_refused", self.origin, app, b"pinned")


class OwnedCase(Refusing):
    origin = None

    def run_case(self, scenario="full", code=0, change=lambda value: None, facts_of=None):
        output = self.folder()
        record = {"settled": 0}

        def settle():
            record["settled"] += 1
            return True

        def acquire(arguments, native, register, env, stdout, stderr):
            record.update(arguments=arguments, env=env, streams=(stdout, stderr), native=native)
            group = SimpleNamespace(
                process=SimpleNamespace(pid=123, returncode=code),
                settle=settle,
                receipt=lambda: {"pgid": 123},
                observe_exit=lambda: None,
                wait_for_exit=lambda timeout: record.update(waited=timeout),
            )
            register(group)
            text = Path(arguments[2]).read_text()
            escaped = text.split("<<")[1].strip('"')
            raw = bytes(int(n) for n in escaped.split("\\")[1:])
            value = json.loads(raw.decode())
            record["value"] = value
            record["startup"] = text
            receipt = packet()
            receipt["nonce"] = value["nonce"]
            receipt["scenario"] = scenario
            names = subject.FULL if scenario == "full" else subject.SHIM
            receipt["cases"] = [{"id": n, "status": "passed"} for n in names]
            receipt["counts"] = {"passed": len(names), "failed": 0, "skipped": 0}
            change(receipt)
            Path(value["receipt"]).write_text(json.dumps(receipt))
            detail = facts()
            detail.update(nonce=value["nonce"], scenario=scenario)
            detail["case_facts"] = [{"case": n, "kind": "none", "ordinal": 0} for n in names]
            if facts_of is not None:
                facts_of(detail)
            Path(value["diagnostic_facts"]).write_text(json.dumps(detail))
            return group

        printed = io.StringIO()
        owner = SimpleNamespace(acquire_owned=acquire)
        environment = {"__CFBundleIdentifier": "x", "__CFBundlePath": "y", "KEPT": "z"}
        template = mock.patch.object(Path, "read_text", self.template(Path.read_text))
        self.record, self.printed, self.output = record, printed, output
        with (
            mock.patch.object(
                subject, "runtime_origin", side_effect=self.origin, return_value={"pin": 1}
            ) as origin,
            mock.patch.dict(os.environ, environment),
            template,
            redirect_stdout(printed),
        ):
            result = subject.run_case(
                scenario,
                "/a/bin",
                Path("/root"),
                SHA,
                output,
                HASHES,
                "native",
                owner,
                dict(DIAGNOSTIC_HASHES),
            )
        record["origin"] = origin.call_args.args
        return result

    def template(self, real):
        def read_text(path, *arguments, **options):
            if path.suffix == ".lua" and path.name != "init.lua":
                self.template_name = path.name
                return "<<__INPUT_JSON__"
            return real(path, *arguments, **options)

        return read_text

    def test_runs_the_owned_full_case(self):
        result = self.run_case()
        base = next(self.output.iterdir())
        self.assertTrue(base.name.startswith("full-"))
        self.assertEqual(stat.S_IMODE(base.stat().st_mode), 0o700)
        self.assertEqual(
            result,
            {
                "scenario": "full",
                "passed": 16,
                "physical_group": {"pgid": 123},
                "receipt": base.name + "/receipt.json",
            },
        )
        record = self.record
        self.assertEqual(self.template_name, "fixture.lua")
        self.assertEqual(
            record["arguments"],
            [
                "/a/bin",
                "-MJConfigFile",
                str(base / "init.lua"),
                "-SUEnableAutomaticChecks",
                "NO",
                "-SUHasLaunchedBefore",
                "YES",
            ],
        )
        self.assertEqual(record["env"]["PATH"], str(base / "bin") + ":/bin:/usr/bin")
        self.assertEqual(record["env"]["KEPT"], "z")
        self.assertNotIn("__CFBundleIdentifier", record["env"])
        self.assertNotIn("__CFBundlePath", record["env"])
        self.assertEqual(record["streams"], (-3, -3))
        self.assertEqual((record["settled"], record["waited"]), (1, 5))
        self.assertEqual(record["origin"], ("/a/bin",))
        value = record["value"]
        self.assertEqual(value["runtime_origin"], {"pin": 1})
        self.assertEqual(value["expected_path"], record["env"]["PATH"])
        self.assertEqual(value["diagnostic_source_hashes"], DIAGNOSTIC_HASHES)
        self.assertEqual(value["diagnostic_facts"], str(base / "diagnostic-facts.json"))
        self.assertEqual(len(value["nonce"]), 32)
        self.assertNotIn("日", record["startup"])
        link, target = base / "bin/python3", Path(os.path.realpath(sys.executable))
        self.assertEqual(
            value["runtime_link_witness"],
            {
                "link": str(link),
                "target": str(target),
                "link_identity": {"dev": link.lstat().st_dev, "ino": link.lstat().st_ino},
                "target_identity": {"dev": target.stat().st_dev, "ino": target.stat().st_ino},
            },
        )
        self.assertEqual(json.loads((base / "physical-group.json").read_text()), {"pgid": 123})
        lines = [json.loads(line) for line in self.printed.getvalue().splitlines()]
        self.assertEqual(
            lines[:16],
            [
                {"contract": subject.CONTRACT, "scenario": "full", "case": n, "status": "passed"}
                for n in subject.FULL
            ],
        )
        self.assertEqual(len(lines), 17)

    def test_shim_case_keeps_the_system_path(self):
        result = self.run_case("shim")
        self.assertEqual(result["passed"], 5)
        self.assertEqual(self.template_name, "fixture_shim.lua")
        self.assertEqual(self.record["env"]["PATH"], "/usr/bin:/bin")
        self.assertNotIn("runtime_link_witness", self.record["value"])

    def test_progress_names_only_cases_in_their_places(self):
        def change(receipt):
            cases = receipt["cases"]
            cases[0] = "not an object"
            cases[1]["id"] = "renamed"
            cases[2]["status"] = "skipped"
            cases[3]["status"] = "failed"

        with self.assertRaises(ValueError):
            self.run_case(change=change)
        printed = [json.loads(line) for line in self.printed.getvalue().splitlines()]
        self.assertEqual(printed[0]["case"], subject.FULL[3])
        self.assertEqual(printed[0]["status"], "failed")
        self.assertEqual(self.record["settled"], 1)

    def test_a_failing_runtime_status_is_refused_after_retirement(self):
        self.refuses("native_runtime_status_refused", self.run_case, code=1)
        self.assertEqual(self.record["settled"], 1)

    def test_a_link_witness_needs_a_link_and_a_regular_target(self):
        real = subject.prepare

        def prepare(base, *arguments):
            value = real(base, *arguments)
            link = base / "bin/python3"
            link.unlink()
            link.write_bytes(b"")
            return value

        with mock.patch.object(subject, "prepare", prepare):
            self.refuses("runtime_link_witness_refused", self.run_case)

        def origin_then_redirect(binary):
            patcher = mock.patch.object(subject.os.path, "realpath", lambda path: "/tmp")
            patcher.start()
            self.addCleanup(patcher.stop)
            return {}

        self.origin = origin_then_redirect
        with self.assertRaisesRegex(ValueError, "runtime_link_witness_refused"):
            self.run_case()


if __name__ == "__main__":
    unittest.main()
