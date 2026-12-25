"""The AppImage network runtime stager: parsers, custody, closure and admission. Part: command."""

import contextlib
import io
import os
import signal
import stat
import time
import unittest
from pathlib import Path
from unittest import mock

from stage_linux_network_runtime_mutation_support import PYTHON, STAGER, Base


class Command(Base):
    """Real children under the real command owner."""

    def run_code(self, code, *arguments, **options):
        return STAGER.run([PYTHON, "-c", code, *arguments], **options)

    def assert_clean(self):
        self.assertEqual(STAGER.direct_children(), [])

    def test_output_environment_and_restoration(self):
        before = (signal.getsignal(signal.SIGINT), signal.getsignal(signal.SIGTERM))
        reaper = STAGER.subreaper()
        output = self.run_code(
            "import os,sys; sys.stdout.write(os.environ['K'] + 'é' * 40000); sys.stderr.write('n')",
            env={"K": "v"},
        )
        self.assertEqual(output, "v" + "é" * 40000)
        self.assertEqual(
            (signal.getsignal(signal.SIGINT), signal.getsignal(signal.SIGTERM)), before
        )
        self.assertEqual(STAGER.subreaper(), reaper)
        self.assert_clean()

    def test_inherited_descriptors(self):
        descriptor = os.open(self.tmp, os.O_RDONLY)
        self.addCleanup(os.close, descriptor)
        code = "import os,sys; print(os.fstat(int(sys.argv[1])).st_ino)"
        output = self.run_code(code, str(descriptor), pass_fds=(descriptor, descriptor))
        self.assertEqual(int(output), self.tmp.stat().st_ino)
        regular = os.open(self.file("f"), os.O_RDONLY)
        self.addCleanup(os.close, regular)
        self.refused(
            "Native directory capability refused.", self.run_code, "1", pass_fds=(regular,)
        )

    def test_failed_commands_name_the_program_and_relay_only_fixed_lines(self):
        fixed = "Native network packaging refused: Some reason."
        code = f"import sys; sys.stderr.write('private\\n{fixed}\\n'); sys.exit(3)"
        with self.assertRaises(STAGER.RuntimeRefused) as caught:
            self.run_code(code)
        # The label of an interpreter is its first argument; "-c" is not a name.
        self.assertEqual(str(caught.exception), "Native packaging command refused: unnamed.")
        self.assertEqual(caught.exception.relayed, fixed)
        for text in ("", fixed + "\\ntrailing /home/x"):
            with self.assertRaises(STAGER.RuntimeRefused) as caught:
                self.run_code(f"import sys; sys.stderr.write('{text}'); sys.exit(1)")
            self.assertFalse(hasattr(caught.exception, "relayed"))
        self.assert_clean()

    def test_signalled_command_is_refused(self):
        with self.assertRaises(STAGER.RuntimeRefused):
            self.run_code("import os,signal; os.kill(os.getpid(), signal.SIGKILL)")
        self.assert_clean()

    def test_output_bound(self):
        write = "import sys; sys.stdout.write('a' * {})"
        self.assertEqual(len(self.run_code(write.format(1048576))), 1048576)
        self.refused("Native command output bound exceeded.", self.run_code, write.format(1048577))
        self.assert_clean()

    def test_escaped_descendants_are_retired(self):
        marker = self.tmp / "pid"
        code = (
            "import os,sys,time\n"
            "if os.fork() == 0:\n"
            "    os.setsid()\n"
            f"    open({str(marker)!r}, 'w').write(str(os.getpid()))\n"
            "    time.sleep(60)\n"
            f"while not os.path.exists({str(marker)!r}) or not open({str(marker)!r}).read():\n"
            "    time.sleep(0.01)\n"
        )
        started = time.monotonic()
        with contextlib.suppress(STAGER.RuntimeRefused):
            self.run_code(code, budget_seconds=3)
        self.assertLess(time.monotonic() - started, 30)
        self.assertFalse(Path(f"/proc/{marker.read_text()}").exists())
        self.assert_clean()

    def test_deadlines(self):
        self.refused("Native packaging deadline refused.", self.run_code, "1", budget_seconds=0)
        started = time.monotonic()
        self.refused(
            "Native packaging command deadline or cancellation refused.",
            self.run_code,
            "import time; time.sleep(60)",
            budget_seconds=1,
        )
        self.patch("_STAGE_DEADLINE", time.monotonic() + 1)
        self.refused(
            "Native packaging command deadline or cancellation refused.",
            self.run_code,
            "import time; time.sleep(60)",
        )
        self.assertLess(time.monotonic() - started, 30)
        self.patch("_STAGE_DEADLINE", time.monotonic() - 1)
        self.refused("Native packaging deadline refused.", self.run_code, "1")
        self.assert_clean()

    def test_cancellation_signals(self):
        for sig in (signal.SIGINT, signal.SIGTERM):
            self.refused(
                "Native packaging command deadline or cancellation refused.",
                self.run_code,
                f"import os,signal,time; os.kill(os.getppid(), {int(sig)}); time.sleep(30)",
                budget_seconds=10,
            )
            self.assert_clean()

    def test_missing_program_leaves_no_child(self):
        with self.assertRaises(FileNotFoundError):
            STAGER.run([str(self.tmp / "absent")])
        self.assert_clean()

    def test_requires_exclusive_linux_ownership(self):
        reason = "Exclusive native command ownership unavailable."
        with mock.patch.object(STAGER.sys, "platform", "darwin"):
            self.refused(reason, self.run_code, "1")
        with mock.patch.object(STAGER, "direct_children", return_value=[5]):
            self.refused(reason, self.run_code, "1")


class Copy(Base):
    def test_exact_copy_with_mode(self):
        source = self.file("src", b"data" * 600000, 0o750)
        owners = {}
        destination = self.tmp / "out/lib/x"
        STAGER.copy_unique(source, destination, owners)
        self.assertEqual(destination.read_bytes(), source.read_bytes())
        self.assertEqual(stat.S_IMODE(destination.stat().st_mode), 0o750)
        entry = owners[destination]
        self.assertEqual((entry["source"], entry["complete"]), (source, True))
        self.assertEqual(entry["identity"], (destination.stat().st_dev, destination.stat().st_ino))
        self.assertEqual(entry["output_signature"], STAGER.copy_signature(destination.stat()))
        self.assertEqual(entry["source_signature"], STAGER.copy_signature(source.stat()))
        # The same request again is accepted without writing.
        STAGER.copy_unique(source, destination, owners)

    def test_signature_fields(self):
        fact = self.file("f").stat()
        self.assertEqual(
            STAGER.copy_signature(fact),
            (
                fact.st_dev,
                fact.st_ino,
                fact.st_mode,
                fact.st_uid,
                fact.st_gid,
                fact.st_size,
                fact.st_mtime_ns,
                fact.st_ctime_ns,
            ),
        )

    def test_conflicts(self):
        reason = "Conflicting native packaging identity."
        source, other = self.file("a", b"a"), self.file("b", b"b")
        destination = self.tmp / "out/x"
        owners = {}
        STAGER.copy_unique(source, destination, owners)
        self.refused(reason, STAGER.copy_unique, other, destination, owners)
        os.utime(source, ns=(1, 1))
        self.refused(reason, STAGER.copy_unique, source, destination, owners)
        owners = {}
        destination = self.tmp / "out/y"
        STAGER.copy_unique(source, destination, owners)
        destination.write_bytes(b"changed")
        self.refused(reason, STAGER.copy_unique, source, destination, owners)
        owners[destination]["output_signature"] = STAGER.copy_signature(destination.stat())
        owners[destination]["complete"] = False
        self.refused(reason, STAGER.copy_unique, source, destination, owners)

    def test_setid_sources_and_existing_destinations(self):
        admission = "Native packaging source admission refused."
        for name, mode in (("u", 0o4755), ("g", 0o2755)):
            source = self.file(name, mode=mode)
            self.refused(admission, STAGER.copy_unique, source, self.tmp / "o" / name, {})
        source = self.file("s")
        destination = self.file("o/taken")
        self.refused(
            "Exclusive native packaging copy refused.",
            STAGER.copy_unique,
            source,
            destination,
            {},
        )
        link = self.tmp / "o/link"
        link.symlink_to(self.tmp / "elsewhere")
        self.refused(
            "Exclusive native packaging copy refused.", STAGER.copy_unique, source, link, {}
        )
        self.assertFalse((self.tmp / "elsewhere").exists())

    def test_partial_writes_are_completed_and_stalls_refused(self):
        source = self.file("s", b"abcdefgh")
        real = os.write
        with mock.patch.object(STAGER.os, "write", lambda fd, data: real(fd, data[:3])):
            STAGER.copy_unique(source, self.tmp / "o/a", {})
        self.assertEqual((self.tmp / "o/a").read_bytes(), b"abcdefgh")
        owners = {}
        with mock.patch.object(STAGER.os, "write", lambda fd, data: 0):
            self.refused(
                "Native packaging write refused.",
                STAGER.copy_unique,
                source,
                self.tmp / "o/b",
                owners,
            )
        self.assertFalse(owners[self.tmp / "o/b"]["complete"])

    def test_source_and_destination_changes(self):
        source = self.file("s", b"abc")
        real = os.fsync
        real_read = os.read

        def touch(fd, size):
            data = real_read(fd, size)
            if not data:
                os.utime(source, ns=(5, 5))
            return data

        with mock.patch.object(STAGER.os, "read", touch):
            self.refused(
                "Native packaging source changed during acquisition.",
                STAGER.copy_unique,
                source,
                self.tmp / "o/c",
                {},
            )
        destination = self.tmp / "o/d"

        def replace(fd):
            real(fd)
            destination.unlink()
            destination.write_bytes(b"abc")

        moved = "Native packaging destination changed during acquisition."
        with mock.patch.object(STAGER.os, "fsync", replace):
            self.refused(moved, STAGER.copy_unique, source, destination, {})
        destination = self.tmp / "p/e"

        def reparent(fd):
            real(fd)
            destination.parent.rename(self.tmp / "p-old")
            destination.parent.mkdir()

        with mock.patch.object(STAGER.os, "fsync", reparent):
            self.refused(moved, STAGER.copy_unique, source, destination, {})

    def test_close_refusal_invalidates_the_copy(self):
        source = self.file("s")
        real = os.close
        owners = {}
        destination = self.tmp / "o/f"

        def close(fd):
            link = os.readlink(f"/proc/self/fd/{fd}")
            real(fd)
            if link == str(destination):
                raise OSError("close")

        with mock.patch.object(STAGER.os, "close", close):
            with contextlib.redirect_stderr(io.StringIO()) as err:
                self.refused(
                    "Native packaging descriptor retirement refused.",
                    STAGER.copy_unique,
                    source,
                    destination,
                    owners,
                )
        self.assertFalse(owners[destination]["complete"])
        self.assertEqual(
            err.getvalue(),
            "Native packaging descriptor retirement refused; owned inputs retained.\n",
        )


if __name__ == "__main__":
    unittest.main()
