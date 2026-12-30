# tools/build/linux/network-runtime/tests/stage_linux_network_runtime_surface_mutation_test.py
"""What the stager answers on odd host output: labels, listings, probes and help.

Covers: Output, Host.
"""

import contextlib
import io
import subprocess
import unittest
from pathlib import Path
from unittest import mock

from stage_linux_network_runtime_mutation_support import (
    LDD,
    PYTHON,
    STAGER,
    TOOL,
    Base,
    stat_line,
)


class Output(Base):
    def test_a_fact_of_a_longer_pid_is_not_accepted(self):
        self.refused(
            "Native process observation refused.",
            STAGER.parse_process_fact,
            7,
            stat_line(pid=71),
        )

    def test_a_shell_step_is_named_by_its_label(self):
        self.assertEqual(STAGER.command_label(["bash", "-c", "script", "owned-step"]), "owned-step")

    def test_undecodable_error_output_still_relays_the_fixed_line(self):
        line = "Native network packaging refused: Inner reason."
        code = f"import sys; sys.stderr.buffer.write(b'\\xff\\n{line}\\n'); sys.exit(1)"
        with self.assertRaises(STAGER.RuntimeRefused) as caught:
            STAGER.run([PYTHON, "-c", code])
        self.assertEqual(caught.exception.relayed, line)

    def test_only_the_last_line_of_the_error_output_is_relayed(self):
        line = "Native network packaging refused: Inner reason."
        code = f"import sys; sys.stderr.write('first\\nsecond\\n{line}\\n'); sys.exit(1)"
        with self.assertRaises(STAGER.RuntimeRefused) as caught:
            STAGER.run([PYTHON, "-c", code])
        self.assertEqual(caught.exception.relayed, line)

    def test_an_interpreter_with_only_its_script_is_named_by_the_script(self):
        self.assertEqual(STAGER.command_label(["python3", "tool.py"]), "tool.py")

    def test_the_file_run_as_a_program_reads_its_command_line(self):
        answer = subprocess.run(
            [PYTHON, "-B", str(TOOL), "--help"], capture_output=True, text=True, check=True
        )
        self.assertIn("--appdir", answer.stdout)

    def test_undecodable_standard_output_is_not_accepted(self):
        with self.assertRaises(UnicodeDecodeError):
            STAGER.run([PYTHON, "-c", "import sys; sys.stdout.buffer.write(b'\\xff')"])

    def test_the_probe_option_is_documented_as_read_only(self):
        with (
            mock.patch.object(STAGER.sys, "argv", ["stager", "--help"]),
            contextlib.redirect_stdout(io.StringIO()) as out,
            self.assertRaises(SystemExit),
        ):
            STAGER.main()
        self.assertIn("Read-only", out.getvalue())


class Host(Base):
    ROOT_LINE = "libayatana-appindicator3.so.1 (libc6,x86-64) => "

    def test_only_the_exact_tray_soname_is_taken_from_the_linker_cache(self):
        library = self.file("lib/tray.so")
        listing = f"\tfake-{self.ROOT_LINE}{library}\n"
        self.patch("run", lambda arguments, **options: listing)
        self.refused("Tray library absent from the build host.", STAGER.tray_sources)

    def test_every_dependency_listing_is_asked_of_ldd(self):
        calls = []

        def run(arguments, **options):
            calls.append(arguments[0])
            return LDD if arguments[1].endswith("seed") else ""

        self.patch("run", run)
        self.patch("regular_source", Path)
        self.patch("recipient_base", lambda name: name == "libfoo.so.1")
        STAGER.recipient_dependencies([self.tmp / "seed"])
        self.assertEqual(calls, ["ldd", "ldd"])

    def test_the_closure_walk_lists_each_seed_with_ldd(self):
        seed = self.file("seed")
        calls = []
        self.patch("run", lambda arguments, **options: calls.append(arguments) or "")
        self.patch("recipient_stack_policy", lambda: ((), set(), (), []))
        STAGER.copy_elf_closure([seed], self.tmp / "lib", {})
        # Once to learn the recipient's libraries, once to walk the closure.
        self.assertEqual(calls, [["ldd", str(seed)]] * 2)

    def test_every_lua_probe_runs_as_an_inline_script(self):
        calls = []
        found = self.file("lua/module.so")
        self.file("lua/lgi/a.lua")
        for name in STAGER.FALLBACK_TYPELIBS:
            self.file(name)

        def run(arguments, **options):
            calls.append(arguments)
            if arguments[0] == "pkg-config":
                return str(self.tmp)
            return str(found) if "searchpath" in arguments[-1] else ""

        self.patch("run", run)
        self.patch("copy_unique", lambda *arguments: None)
        STAGER.stage_lua_modules("jit", self.tmp / "usr", {})
        STAGER.stage_lgi("jit", self.tmp / "usr", {})
        probes = [call for call in calls if call[0] == "jit"]
        self.assertTrue(probes)
        self.assertEqual({(len(call), call[1]) for call in probes}, {(3, "-e")})

    def test_a_package_database_with_foreign_bytes_is_still_read(self):
        self.file("info/bash.list", b"/bin/bash\n/usr/share/\xff\n")
        status = self.file("status", b"Package: bash\nMaintainer: \xe9\nVersion: 5\n")
        places = {"/var/lib/dpkg/info": self.tmp / "info", "/var/lib/dpkg/status": status}
        self.patch("Path", lambda path: places.get(path) or Path(path))
        self.assertEqual(STAGER.dpkg_owners()["/bin/bash"], ("bash", "5"))

    def test_the_identity_record_is_written_through_a_recognisable_scratch_folder(self):
        prefix = self.tmp / "usr"
        luajit = self.file("usr/bin/luajit", b"\x7fELF", 0o755)
        self.patch("dpkg_owners", dict)
        self.patch("gnu_build_id", lambda path: "ab" * 8)
        owners = {luajit: {"source": luajit}}
        STAGER.write_build_identities(prefix, owners)
        source = owners[prefix / STAGER.BUILD_IDENTITY_FILE]["source"]
        self.assertTrue(source.parent.name.startswith("ergopti-build-ids-"), source)
        self.assertFalse(source.parent.exists())


if __name__ == "__main__":
    unittest.main()
