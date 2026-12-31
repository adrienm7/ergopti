"""The AppImage network runtime stager: parsers, custody, closure and admission. Part: admission."""

import contextlib
import io
import json
import sys
import time
import unittest
from pathlib import Path
from types import SimpleNamespace
from unittest import mock

from stage_linux_network_runtime_mutation_support import ADMITTED, CURL, STAGER, TOOL, Base


class Admission(Base):
    def answer(self, receipt=ADMITTED, curl=CURL):
        self.calls = []

        def run(arguments):
            self.calls.append(arguments)
            return [json.dumps(receipt), "", curl][len(self.calls) - 1]

        self.patch("run", run)
        self.patch("bash_executable", lambda: "BASH")
        STAGER.inspect_installed(Path("/p"), Path("/d"))

    def test_probe_programs_and_curl_run_in_the_launch_environment(self):
        self.answer()
        tail = ["/d/network-runtime-env.sh", "/p", "/d"]
        for index, label in enumerate(
            ("ergopti-owned-runtime", "ergopti-owned-programs", "ergopti-owned-curl")
        ):
            call = self.calls[index]
            self.assertEqual(call[:2], ["BASH", "-c"])
            self.assertTrue(call[2].startswith('set -euo pipefail; source "$1" "$2" "$3"; '))
            self.assertEqual(call[3:], [label, *tail])
        self.assertIn("runtime_probe.lua", self.calls[0][2])
        for text in ('require("lfs")', "GI_TYPELIB_PATH", "sqlite3", "openssl", "zstd"):
            self.assertIn(text, self.calls[1][2])
        self.assertIn('"$2/bin/curl" --disable --version', self.calls[2][2])

    def test_receipt_must_be_exact(self):
        for receipt in ({**ADMITTED, "ok": False}, {**ADMITTED, "x": 1}, {}):
            self.refused("Installed native packaging admission refused.", self.answer, receipt)
            self.assertEqual(len(self.calls), 1)

    def test_curl_capabilities(self):
        for curl in (
            "",
            CURL.replace("curl ", "wget "),
            CURL.replace("Protocols: ", "P "),
            CURL.replace("Features: ", "F "),
            CURL + "Protocols: http https\n",
            CURL + "Features: SSL\n",
            CURL.replace(" https", ""),
            CURL.replace(" http ", " "),
            CURL.replace(" SSL", ""),
        ):
            with self.subTest(curl=curl):
                self.refused("Installed curl TLS capability refused.", self.answer, ADMITTED, curl)


class Stage(Base):
    def setUp(self):
        super().setUp()
        self.appdir = self.tmp / "app"
        self.probe = self.file("app/usr/lib/ergopti/core/network/adapters/runtime_probe.lua")
        self.catalogue = self.file(
            "catalogue.json",
            json.dumps(
                {
                    "network_runtime": {"portable": {}},
                    "archive_digest_runtime": {"soname": "libc3"},
                }
            ).encode(),
        )
        self.patch("_STAGE_DEADLINE", None)
        self.events = []
        note = lambda *item: self.events.append(item)
        self.copies = []

        def copy(source, destination, owners):
            self.copies.append((str(source), str(destination.relative_to(self.appdir / "usr"))))

        self.patch("copy_unique", copy)
        self.patch("stage_lua_modules", lambda jit, prefix, o: note("lua", jit) or ["lm"])
        self.patch("stage_lgi", lambda jit, prefix, o: note("lgi", jit) or ["gm"])
        self.patch("explicit_digest_sources", lambda c: ["/host/crypto"])
        self.patch(
            "copy_elf_closure",
            lambda seeds, library, o: note("closure", seeds, library),
        )
        self.patch("tray_sources", lambda: {"b": "/host/b", "a": "/host/a"})
        for name in ("set_private_runpaths", "refuse_recipient_stack", "write_build_identities"):
            self.patch(name, lambda prefix, o, name=name: note(name, prefix))
        self.patch("inspect_installed", lambda prefix, driver: note("inspect", prefix, driver))
        patcher = mock.patch.object(STAGER.shutil, "which", lambda name: "/host/" + name)
        patcher.start()
        self.addCleanup(patcher.stop)

    def stage(self):
        with contextlib.redirect_stdout(io.StringIO()) as out:
            STAGER.stage(self.appdir, self.catalogue, "/template")
        return out.getvalue()

    def test_the_whole_runtime_is_staged_in_order(self):
        started = time.monotonic()
        out = self.stage()
        self.assertEqual(
            out,
            "PASS AppImage staged native network runtime: ABI/backend/schema admitted;"
            " PAC/session unqualified.\n",
        )
        self.assertAlmostEqual(STAGER._STAGE_DEADLINE, started + 180, delta=0.9)
        names = ["luajit", "curl", "sqlite3", "openssl", "zstd"]
        self.assertEqual(
            self.copies,
            [(f"/host/{n}", f"bin/{n}") for n in names]
            + [
                ("/host/crypto", "lib/libc3"),
                ("/host/a", "lib/tray/a"),
                ("/host/b", "lib/tray/b"),
                ("/template", "lib/ergopti/network-runtime-env.sh"),
            ],
        )
        prefix = self.appdir / "usr"
        self.assertEqual(
            [e[0] for e in self.events],
            [
                "lua",
                "lgi",
                "closure",
                "set_private_runpaths",
                "refuse_recipient_stack",
                "write_build_identities",
                "inspect",
            ],
        )
        self.assertEqual(self.events[0][1], "/host/luajit")
        self.assertEqual(self.events[1][1], "/host/luajit")
        self.assertEqual(
            self.events[2][1:],
            ([f"/host/{n}" for n in names] + ["lm", "gm", "/host/crypto"], prefix / "lib"),
        )
        self.assertEqual([e[1] for e in self.events[3:6]], [prefix] * 3)
        inspected, driver = self.events[6][1:]
        self.assertRegex(str(inspected), r"^/proc/self/fd/\d+/usr$")
        self.assertEqual(driver, inspected / "lib/ergopti")
        self.assertIsNone(STAGER._DESTINATION_ROOT)

    def test_refusals(self):
        reason = "AppImage native build architecture refused."
        with mock.patch.object(STAGER.sys, "platform", "darwin"):
            self.refused(reason, self.stage)
        with mock.patch.object(STAGER.os, "uname", return_value=SimpleNamespace(machine="aarch64")):
            self.refused(reason, self.stage)
        with mock.patch.object(STAGER.shutil, "which", return_value=None):
            self.refused("Required native packaging executable absent.", self.stage)
        self.probe.unlink()
        self.refused("Installed runtime probe absent.", self.stage)


class Main(Base):
    PASS = (
        "PASS AppImage staged native network runtime: ABI/backend/schema admitted;"
        " PAC/session unqualified.\n"
    )
    PROBE = "PASS installed package native network runtime admitted.\n"
    BASE = ["--appdir", "A", "--catalogue", "C", "--template", "T"]

    def setUp(self):
        super().setUp()
        self.patch("_STAGE_DEADLINE", None)
        self.calls = []

    def run_main(self, *extra, arguments=None):
        with (
            mock.patch.object(
                sys, "argv", ["s", *(self.BASE if arguments is None else arguments), *extra]
            ),
            contextlib.redirect_stdout(io.StringIO()) as out,
        ):
            STAGER.main()
        return out.getvalue()

    def supervise(self, result, *extra):
        def run(arguments, **options):
            self.calls.append((arguments, options, STAGER._STAGE_DEADLINE - time.monotonic()))
            if isinstance(result, BaseException):
                raise result
            return result

        self.patch("run", run)
        return self.run_main(*extra)

    def test_supervisor_runs_one_owned_worker(self):
        for extra, budget, expected in (((), 180, self.PASS), (("--probe-only",), 60, self.PROBE)):
            self.calls.clear()
            self.assertEqual(self.supervise(expected, *extra), expected)
            ((arguments, options, remaining),) = self.calls
            self.assertEqual(
                arguments, [sys.executable, str(TOOL), *self.BASE, *extra, "--owned-execution"]
            )
            self.assertEqual(options, {"budget_seconds": budget})
            self.assertAlmostEqual(remaining, budget, delta=0.9)
        for wrong, extra in ((self.PROBE, ()), (self.PASS, ("--probe-only",))):
            with self.assertRaises(SystemExit) as stop:
                self.supervise(wrong, *extra)
            self.assertEqual(
                stop.exception.code,
                "Native network packaging refused: Native packaging worker acknowledgement"
                " refused.",
            )

    def test_refusals_publish_fixed_lines_only(self):
        relayed = STAGER.RuntimeRefused("Outer.")
        relayed.relayed = "Native network packaging refused: Inner."
        for error, line in (
            (relayed, "Native network packaging refused: Inner."),
            (STAGER.RuntimeRefused("Outer."), "Native network packaging refused: Outer."),
            (OSError("/private"), "Native network packaging refused."),
            (ValueError("x"), "Native network packaging refused."),
            (KeyError("x"), "Native network packaging refused."),
        ):
            with self.assertRaises(SystemExit) as stop:
                self.supervise(error)
            self.assertEqual(stop.exception.code, line)

    def test_worker_stages(self):
        self.patch("stage", lambda *a: self.calls.append(a))
        self.run_main("--owned-execution")
        self.assertEqual(self.calls, [("A", "C", "T")])

    def test_worker_probe_only_reads(self):
        root = self.tmp / "app"
        root.mkdir()
        self.patch(
            "inspect_installed",
            lambda prefix, driver: self.calls.append(
                (
                    str(prefix),
                    driver == prefix / "lib/ergopti",
                    STAGER._STAGE_DEADLINE - time.monotonic(),
                )
            ),
        )
        arguments = ["--appdir", str(root), "--catalogue", "C", "--template", "T"]
        out = self.run_main("--probe-only", "--owned-execution", arguments=arguments)
        self.assertEqual(out, self.PROBE)
        ((prefix, driver, remaining),) = self.calls
        self.assertTrue(prefix.startswith("/proc/self/fd/") and prefix.endswith("/usr"))
        self.assertTrue(driver)
        self.assertAlmostEqual(remaining, 60, delta=0.9)

    def test_required_options(self):
        for index in range(0, 6, 2):
            with contextlib.redirect_stderr(io.StringIO()), self.assertRaises(SystemExit) as stop:
                self.run_main(arguments=self.BASE[:index] + self.BASE[index + 2 :])
            self.assertEqual(stop.exception.code, 2)


if __name__ == "__main__":
    unittest.main()
