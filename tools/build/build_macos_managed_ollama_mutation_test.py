"""The native Ollama producer on any host: Go, Xcode and signing are faked."""

import contextlib
import io
import json
import os
import runpy
import subprocess
import sys
import tarfile
import unittest
from pathlib import Path
from types import SimpleNamespace
from unittest import mock

from build_macos_managed_ollama_mutation_support import (
    GOOD,
    NAMES,
    PACKAGE,
    PRODUCER,
    TOOL,
    Base,
    event,
    sha,
)
from mutation_support import ROOT


class Helpers(Base):
    def test_hash_and_run(self):
        data = os.urandom(1024 * 1024 + 7)
        self.assertEqual(PRODUCER.sha256(self.put("f", data)), sha(data))
        out = PRODUCER.run(
            [sys.executable, "-c", "import os;print(' '+os.getcwd()+os.environ['K'])"],
            cwd=self.tmp,
            env={"K": "v"},
        )
        self.assertEqual(out, f"{self.tmp}v")
        with self.assertRaises(subprocess.CalledProcessError):
            PRODUCER.run([sys.executable, "-c", "raise SystemExit(3)"])

    def test_build_directory_is_removed_unless_retirement_is_unknown(self):
        with PRODUCER.native_build_directory(self.tmp) as work:
            self.assertEqual(work.parent, self.tmp)
            self.assertTrue(work.name.startswith("managed-ollama-"))
        self.assertFalse(work.exists())
        with self.assertRaises(KeyError), PRODUCER.native_build_directory(self.tmp) as work:
            raise KeyError()
        self.assertFalse(work.exists())
        with self.assertRaises(PRODUCER.NativeGoRetirementDebt):
            with PRODUCER.native_build_directory(self.tmp) as work:
                raise PRODUCER.NativeGoRetirementDebt()
        self.assertTrue(work.is_dir())

    def test_duplicate_fields(self):
        self.assertEqual(PRODUCER.unique_json_fields([("a", 1), ("b", 2)]), {"a": 1, "b": 2})
        self.refused(
            "A native Go event contains duplicate fields",
            PRODUCER.unique_json_fields,
            [("a", 1), ("a", 2)],
        )


class GoLog(Base):
    def admit(self, events, required=NAMES, maximum=10_000, text=None):
        if text is None:
            text = "".join(json.dumps(e) + "\n" for e in events)
        path = self.put("log", text)
        return PRODUCER.admit_go_test_log(path, "pkg", required, maximum), path

    def reason(self, reason, events=GOOD, **options):
        self.refused(reason, self.admit, events, **options)

    def test_census(self):
        fact, path = self.admit(GOOD)
        self.assertEqual(
            fact,
            {
                "passed": 2,
                "top_level_passed": 1,
                "subtests_passed": 1,
                "failed": 0,
                "skipped": 0,
                "package_completed": True,
                "transcript_sha256": sha(path.read_bytes()),
                "transcript_bytes": path.stat().st_size,
            },
        )
        self.admit(GOOD, maximum=path.stat().st_size)
        self.reason(
            "The native Go receiving policy or log size was refused",
            maximum=path.stat().st_size - 1,
        )

    def test_policy(self):
        reason = "The native Go receiving policy or log size was refused"
        for required in ([], ["TestA", "TestA"], [1], ["Bench"]):
            self.reason(reason, required=required)
        for maximum in (0, -1, True, 1.5):
            self.reason(reason, maximum=maximum)

    def test_transcript_shape(self):
        incomplete = "The native Go transcript is incomplete"
        self.reason(incomplete, text=json.dumps(event("start")))
        self.reason(incomplete, text="\n")
        order = "The native Go event package or terminal order was refused"
        for events in ([[1]], [{**event("start"), "Package": "other"}], GOOD + [event("start")]):
            self.reason(order, events)
        for action in ("fail", "skip"):
            self.reason("A native Go subject failed or was skipped", [event(action)])
        twice = "A native Go package started more than once"
        self.reason(twice, [event("start"), event("start")])
        self.reason(twice, [event("start", "TestA")])
        self.reason("A native Go event precedes package ownership", [event("run", "TestA")])
        self.reason("A native Go event action is unsupported", [event("start"), event("bench")])
        self.reason("The native Go package never completed", GOOD[:-1])

    def test_subjects(self):
        start, ran = event("start"), event("run", "TestA")
        foreign = "A native Go subject is foreign or duplicated"
        self.reason(foreign, [start, event("run", "TestB")])
        self.reason(foreign, [start, ran, ran])
        unrun = "A native Go subject passed without a unique run"
        self.reason(unrun, [start, event("pass", "TestA")])
        self.reason(unrun, [start, ran, event("pass", "TestA"), event("pass", "TestA")])
        census = "The native Go receiving census is incomplete"
        self.reason(census, [start, event("pass")])
        self.reason(census, [start, ran, event("pass", "TestA"), event("pass")])
        self.reason(
            census,
            [start, ran, event("run", "TestA/sub"), event("pass", "TestA"), event("pass")],
        )
        output = "A native Go output has no admitted subject"
        self.reason(output, [start, event("output")])
        self.reason(output, [start, event("output", "TestA", Output="x")])
        live = "A native Go continuation has no live subject"
        for action in ("pause", "cont"):
            self.reason(live, [start, event(action, "TestA")])
            self.reason(live, [start, ran, event("pass", "TestA"), event(action, "TestA")])


class Summary(unittest.TestCase):
    def lines(self, events, errors=b"", **options):
        transcript = "\n".join(e if isinstance(e, str) else json.dumps(e) for e in events).encode()
        return PRODUCER.native_go_failure_summary(transcript, errors, **options).split("\n")

    def test_failed_tests_with_their_last_output(self):
        events = [
            "not json",
            "[1]",
            event("output", "TestA", Output="1\n"),
            event("output", "TestA", Output="2\n"),
            event("output", "TestB", Output="other\n"),
            event("output", Output="package\n"),
            event("output", "TestA", Output=5),
            {"Action": "fail", "Test": 5},
            event("fail", "TestA"),
            event("fail", "TestC"),
            event("fail", "TestA"),
            event("fail"),
        ]
        self.assertEqual(
            self.lines(events, b"e1\ne2\n\xff", limit=2),
            ["FAIL TestA", "    1", "    2", "FAIL TestC", "e2", "\ufffd"],
        )

    def test_without_a_failed_test_the_package_output_is_shown(self):
        events = [event("output", Output=f"{i}\n") for i in range(41)]
        errors = "".join(f"e{i}\n" for i in range(41)).encode()
        self.assertEqual(
            self.lines(events, errors),
            [str(i) for i in range(1, 41)] + [f"e{i}" for i in range(1, 41)],
        )


class Extraction(Base):
    def test_unsafe_members_are_refused(self):
        archive = self.tmp / "a.tar"
        with tarfile.open(archive, "w") as stream:
            info = tarfile.TarInfo("../escape")
            stream.addfile(info)
        with self.assertRaises(tarfile.FilterError):
            PRODUCER.extract_archive(archive, self.tmp / "d")


class Command(unittest.TestCase):
    ARGUMENTS = ["--source", "/s", "--official-archive", "/a", "--output", "/o", "--go", "/go"]

    def test_options(self):
        seen = []
        with (
            mock.patch.object(sys, "argv", ["p", *self.ARGUMENTS]),
            mock.patch.object(PRODUCER, "build", lambda o: seen.append(o) or "asset"),
            contextlib.redirect_stdout(io.StringIO()) as out,
        ):
            PRODUCER.main()
        self.assertEqual(out.getvalue(), "asset\n")
        (options,) = seen
        self.assertEqual(
            (options.source, options.official_archive, options.output, options.repository),
            (Path("/s"), Path("/a"), Path("/o"), ROOT),
        )
        self.assertEqual((options.go, options.signing_identity), ("/go", "-"))
        for index in range(0, 8, 2):
            arguments = self.ARGUMENTS[:index] + self.ARGUMENTS[index + 2 :]
            with (
                mock.patch.object(sys, "argv", ["p", *arguments]),
                mock.patch.object(PRODUCER, "build", lambda o: ""),
                contextlib.redirect_stderr(io.StringIO()),
                self.assertRaises(SystemExit),
            ):
                PRODUCER.main()

    def test_script_runs_main(self):
        with (
            mock.patch.object(sys, "argv", ["p"]),
            mock.patch.object(sys, "path", list(sys.path)),
            contextlib.redirect_stderr(io.StringIO()),
            self.assertRaises(SystemExit) as stop,
        ):
            runpy.run_path(str(TOOL), run_name="__main__")
        self.assertEqual(stop.exception.code, 2)


class Compile(Base):
    def compile(self, output=b"bin", architecture="arm64", reported="arm64", link=False):
        cli = self.put("cli", b"old")
        self.calls = []

        def run(argv, **options):
            self.calls.append((argv, options))
            target = self.tmp / "compiled-ollama"
            if argv[1] == "build":
                if link:
                    target.symlink_to(cli)
                elif output is not None:
                    target.write_bytes(output)
            return reported

        options = SimpleNamespace(go="/go")
        contract = {"version": "1.2.3", "source_commit": "abc"}
        with mock.patch.object(PRODUCER, "run", run):
            PRODUCER.compile_native_cli(
                options, self.tmp / "src", self.tmp, cli, {"E": "1"}, contract, architecture
            )
        return cli

    def test_replaces_the_cli_after_verification(self):
        cli = self.compile()
        self.assertEqual(cli.read_bytes(), b"bin")
        target = str(self.tmp / "compiled-ollama")
        self.assertEqual(
            self.calls,
            [
                (
                    [
                        "/go",
                        "build",
                        "-mod=readonly",
                        "-modcacherw",
                        "-trimpath",
                        "-buildvcs=false",
                        "-ldflags",
                        "-w -s -X=github.com/ollama/ollama/version.Version=1.2.3"
                        f" -X={PACKAGE}.BuiltSourceCommit=abc"
                        " -X=github.com/ollama/ollama/server.mode=release",
                        "-o",
                        target,
                        ".",
                    ],
                    {"cwd": self.tmp / "src", "env": {"E": "1"}},
                ),
                (["lipo", "-archs", target], {}),
            ],
        )
        self.assertEqual(self.compile(architecture="amd64", reported="x86_64").read_bytes(), b"bin")

    def test_refusals_keep_the_old_cli(self):
        regular = "The native compiler output is not a regular file"
        for options, reason in (
            ({"output": None}, regular),
            ({"output": b""}, regular),
            ({"link": True}, regular),
            ({"reported": "x86_64"}, "The fresh native binary architecture changed"),
        ):
            (self.tmp / "compiled-ollama").unlink(missing_ok=True)
            self.refused(reason, self.compile, **options)
            self.assertEqual((self.tmp / "cli").read_bytes(), b"old")
        for make in (lambda p: p.write_bytes(b"x"), lambda p: p.symlink_to("/nowhere")):
            (self.tmp / "compiled-ollama").unlink(missing_ok=True)
            make(self.tmp / "compiled-ollama")
            self.refused("The native compiler output is already owned", self.compile)
            self.assertEqual(self.calls, [])


class MissingSdk(Base):
    def test_an_sdk_path_that_does_not_exist_is_refused(self):
        with mock.patch.object(PRODUCER, "run", lambda argv: str(self.tmp / "absent")):
            with self.assertRaises(FileNotFoundError):
                PRODUCER.native_build_env({}, {}, "arm64", self.tmp)


if __name__ == "__main__":
    unittest.main()
