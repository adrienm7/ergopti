# tools/diagnostics/macos/ollama/tests/macos_managed_ollama_receiving_command_mutation_test.py
"""Pin receiver commands, source copies, construction and close."""

import unittest
import hashlib
import os
from pathlib import Path
import subprocess
import sys
from types import SimpleNamespace
from unittest import mock

sys.path.insert(0, str(Path(__file__).resolve().parents[2] / "launch"))
import macos_app_dirs as app_dirs

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import macos_managed_ollama_receiving as owner
from macos_managed_ollama_receiving_mutation_support import Temporary

sys.path.insert(0, str(Path(__file__).resolve().parents[4] / "lib" / "_generated"))
from repo_paths import rel  # noqa: E402  (the generated path projection)

SOURCES = rel("ergoptia.macos").rsplit("/", 1)[0]


class Group:
    """An owned native command that writes its output before it exits."""

    def __init__(self, status, output, settled):
        self.process = SimpleNamespace(returncode=status)
        self.output, self.settled, self.timeouts = output, list(settled), []

    def wait_for_exit(self, timeout):
        self.timeouts.append(timeout)

    def settle(self):
        return self.settled.pop(0) if len(self.settled) > 1 else self.settled[0]


class CommandTests(Temporary):
    def command(self, status=0, output=b"", settled=(True,), **options):
        group = Group(status, output, settled)
        calls = []

        def acquire(arguments, native, register, **kwargs):
            calls.append((arguments, native, kwargs))
            kwargs["stdout"].write(output)
            kwargs["stdout"].seek(0, os.SEEK_END)
            register(group)

        fixture = SimpleNamespace(
            groups=SimpleNamespace(acquire_owned=acquire), native_groups="native", host="peer.test"
        )
        receiver = self.receiver(fixture=fixture, home=Path("/priv/home"), work=Path("/priv/work"))
        return (
            receiver,
            group,
            calls,
            lambda: receiver.own_command(["ollama", "create"], {"E": "1"}, **options),
        )

    def test_successful_output_is_bounded(self):
        receiver, group, calls, run = self.command(output=b"a" * 70000)
        self.assertEqual(run(), b"a" * 65536)
        self.assertEqual(group.timeouts, [60])
        arguments, native, options = calls[0]
        self.assertEqual(
            (arguments, native, options["env"], options["stdin"]),
            (["ollama", "create"], "native", {"E": "1"}, subprocess.DEVNULL),
        )
        self.assertIs(options["stdout"], options["stderr"])
        self.assertNotIn("native_command_failure", receiver.receipt)

    def test_failure_keeps_a_redacted_tail(self):
        output = b"early /priv/home\n" + b"x" * 5000 + b"\nat /priv/home /priv/work peer.test\n"
        receiver, group, _, run = self.command(status=2, output=output, timeout=5)
        self.refuses("actual_native_command", run)
        self.assertEqual(group.timeouts, [5])
        failure = receiver.receipt["native_command_failure"]
        self.assertEqual((failure["command"], failure["exit"]), ("create", 2))
        self.assertEqual(failure["output_tail"], ["x" * 240, "at <private> <private> <private>"])

    def test_unretired_command_is_refused(self):
        for settled in ((False,), (True, False)):
            _, _, _, run = self.command(settled=settled)
            self.refuses("native_command_retirement", run)


class CopyAndPayloadTests(Temporary):
    def test_sources_are_hash_bound(self):
        receiver = self.receiver(root=self.root, source_hashes={})
        (self.root / "a").write_bytes(b"body")
        receiver.copy_source("a", self.root / "out/deep/a")
        receiver.copy_source("a", self.root / "out/deep/b")
        self.assertEqual((self.root / "out/deep/a").read_bytes(), b"body")
        self.assertEqual(receiver.source_hashes, {"a": hashlib.sha256(b"body").hexdigest()})

    def test_payload_copies_every_dependency_under_resources(self):
        receiver = self.receiver()
        copied = []
        receiver.copy_source = lambda relative, target: copied.append((relative, target))
        receiver.receiving_catalogue = mock.Mock()
        payload = receiver.payload(Path("/a.app"))
        self.assertEqual(payload, Path("/a.app/Contents/Resources/" + SOURCES))
        self.assertEqual(len(copied), 22)
        for relative, target in copied:
            self.assertEqual(Path("/a.app/Contents/Resources") / relative, target)
            self.assertTrue(relative.startswith(SOURCES + "/"))
        receiver.receiving_catalogue.assert_called_once_with(
            payload / "common/ai/data/managed_ollama_release.json", payload
        )

    def test_worker_environment_identifies_the_binary(self):
        binary = self.root / f"Contents/MacOS/{app_dirs.FOLDER_NAME}"
        binary.parent.mkdir(parents=True)
        binary.write_text("")
        info = binary.stat()
        self.assertEqual(
            owner.Receiver.worker_environment(self.root),
            {
                "ERGOPTI_LAUNCHER_EXECUTABLE": str(binary),
                "ERGOPTI_LAUNCHER_DEVICE": str(info.st_dev),
                "ERGOPTI_LAUNCHER_INODE": str(info.st_ino),
            },
        )

    def options(self, **changes):
        repository = self.root / "repo"
        repository.mkdir(exist_ok=True)
        files = {}
        for name in ("archive", "catalogue", "launcher"):
            files[name] = self.root / name
            files[name].write_text(name)
        return SimpleNamespace(
            repository=repository, output=self.root / "a/out", profile="pac-url", **files, **changes
        )

    def test_construction_separates_private_work_from_evidence(self):
        value = owner.Receiver(self.options())
        self.assertEqual(value.work.parent, value.output.parent)
        self.assertTrue(value.work.name.startswith(".native-ollama-private-"))
        self.assertEqual(value.work.stat().st_mode & 0o777, 0o700)
        self.assertEqual(value.mac, value.root / rel("ergoptia.macos"))
        self.assertEqual(value.input_hashes["launcher"], hashlib.sha256(b"launcher").hexdigest())
        self.assertEqual(
            value.receipt,
            {
                "version": 1,
                "profile": "pac-url",
                "success": False,
                "private_children_retired": False,
                "native_peers_retired": False,
            },
        )
        self.assertEqual(value.stage, "prepare")
        with self.assertRaises(FileExistsError):
            owner.Receiver(self.options())

    def test_close_verifies_inputs_then_removes_private_work(self):
        value = owner.Receiver(self.options())
        (value.root / "s").write_text("s")
        value.source_hashes = {"s": hashlib.sha256(b"s").hexdigest()}
        fixture, context = mock.Mock(), mock.Mock()
        value.fixture, value.outgoing_context = fixture, context
        value.close()
        fixture.close.assert_called_once_with()
        context.close.assert_called_once_with()
        self.assertIsNone(value.outgoing_context)
        self.assertFalse(value.work.exists())
        self.assertTrue(value.receipt["private_children_retired"])
        self.assertTrue(value.receipt["native_peers_retired"])
        self.assertEqual(value.receipt["input_hashes"], value.input_hashes)

    def test_changed_inputs_keep_the_private_work(self):
        for index, (target, code) in enumerate(
            (
                ("launcher", "native_receiving_input_changed"),
                ("source", "native_receiving_source_changed"),
            )
        ):
            options = self.options()
            options.output = self.root / str(index)
            value = owner.Receiver(options)
            (value.root / "source").write_text("s")
            value.source_hashes = {"source": hashlib.sha256(b"s").hexdigest()}
            ((value.root / "source") if target == "source" else options.launcher).write_text(
                "changed"
            )
            self.refuses(code, value.close)
            self.assertTrue(value.work.exists())
            self.assertFalse(value.receipt["native_peers_retired"])


if __name__ == "__main__":
    unittest.main()
