# tools/diagnostics/macos/ollama/tests/macos_managed_ollama_receiving_lifecycle_mutation_test.py
"""Pin the owner ordering of stop, retirement and alias admission.

Native owners are fakes; signing and PAC receiving need macOS.
"""

import unittest
import hashlib
import os
from pathlib import Path
import tempfile
from types import SimpleNamespace
from unittest import mock
import sys

sys.path.insert(0, str(Path(__file__).resolve().parents[2] / "launch"))
import macos_app_dirs as app_dirs

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import macos_managed_ollama_receiving as owner
from macos_managed_ollama_receiving_mutation_support import Temporary


class LifecycleTests(Temporary):
    def owners(self, order, acknowledged=True, refused=None, physical=True):
        def owned(name):
            return SimpleNamespace(retire=lambda: order.append(name))

        daemon = SimpleNamespace(
            settle=lambda timeout: order.append(("daemon", timeout)) or acknowledged,
            public_receipt=lambda: "receipt",
            physically_retired=physical,
            _refused=refused,
        )
        descriptor = os.open(self.root, os.O_RDONLY)
        value = self.receiver(
            daemon=daemon,
            alias_owner=owned("alias"),
            bootstrap_owner=owned("bootstrap"),
            session_owner=owned("session"),
            binary_descriptor=descriptor,
            _source_close_debt=None,
        )
        return value, descriptor

    def test_stop_retires_in_dependency_order(self):
        order = []
        value, descriptor = self.owners(order)
        value.stop()
        self.assertEqual(order, [("daemon", 15), "alias", "bootstrap", "session"])
        self.assertEqual(value.receipt["suspended_image_retirement"], "receipt")
        for name in (
            "daemon",
            "alias_owner",
            "bootstrap_owner",
            "session_owner",
            "binary_descriptor",
        ):
            self.assertIsNone(getattr(value, name), name)
        with self.assertRaises(OSError):
            os.fstat(descriptor)
        value.stop()

    def test_stop_refusals(self):
        value, _ = self.owners([], physical=False)
        self.refuses("actual_daemon_retirement", value.stop)
        value, _ = self.owners([], acknowledged=False)
        self.refuses("actual_daemon_retirement_acknowledgement", value.stop)
        self.assertIsNone(value.daemon)
        value, _ = self.owners([], acknowledged=False, refused="yes")
        value.stop()

    def test_descriptor_close_failure_keeps_the_first_debt(self):
        value, descriptor = self.owners([])
        self.addCleanup(os.close, descriptor)
        with mock.patch.object(owner.os, "close", side_effect=OSError("first")):
            self.refuses("actual_source_close_debt", value.stop)
        self.assertEqual(str(value._source_close_debt), "first")

    def test_retirement_polls_until_its_thirty_second_deadline(self):
        value = self.receiver()
        clock, waits = [0.0], []

        def sleep(seconds):
            waits.append(seconds)
            clock[0] += seconds

        with (
            mock.patch.object(owner.time, "monotonic", lambda: clock[0]),
            mock.patch.object(owner.time, "sleep", sleep),
        ):
            answers = [False, True]
            budgets = []
            value.retirement(
                SimpleNamespace(retirement=lambda budget: budgets.append(budget) or answers.pop(0))
            )
            self.assertEqual((waits, budgets), ([0.05], [5, 5]))
            clock[0] = 0
            budgets.clear()

            def never(budget):
                budgets.append(budget)
                clock[0] += 27 if len(budgets) == 1 else 1
                return False

            self.refuses(
                "actual_operation_retirement", value.retirement, SimpleNamespace(retirement=never)
            )
            self.assertEqual(budgets[0], 5)
            self.assertAlmostEqual(budgets[1], 2.95)

    def test_owner_binds_the_listener(self):
        session_path = self.root / "s"
        session_path.write_bytes(b"raw")
        built = []

        class PullOwner:
            def __init__(self, *arguments):
                built.append(arguments)
                self.listener = None

            def admit(self, seconds):
                built.append(seconds)
                self.listener = found

        policy = SimpleNamespace(
            metadata_bytes=lambda data: data + b"!", private_session=lambda data: ("session", data)
        )
        value = self.receiver(
            runtime=SimpleNamespace(POLICY=policy),
            session_path=session_path,
            api="api",
            alias_owner=SimpleNamespace(proof={"p": 1}),
            daemon=SimpleNamespace(listener={"l": 1}),
            pull=SimpleNamespace(PullOwner=PullOwner),
            binary=Path("/b"),
        )
        found = {"l": 1}
        value.owner()
        session, binary, ports, first, second = built[0]
        self.assertEqual(
            (session, binary, first, second, built[1]), (("session", b"raw!"), "/b", 60, 65536, 10)
        )
        self.assertEqual((ports.api, ports.proof, ports.expected), ("api", {"p": 1}, {"l": 1}))
        found = {"l": 2}
        self.refuses("actual_owned_daemon_listener", value.owner)

    def test_bound_ports_refuse_a_foreign_listener(self):
        api = mock.Mock()
        api.discover.return_value = "mine"
        ports = owner.BoundAliasPorts(api, {"a": 1}, {"k": 1})
        ports.expected = "mine"
        self.assertEqual(ports.discover(1, 2), "mine")
        api.discover.assert_called_once_with(1, 2, source_alias={"a": 1})
        api.open_request.return_value = "opened"
        self.assertEqual(ports.open_request(0, 1, 2, 3, "mine"), "opened")
        with self.assertRaisesRegex(RuntimeError, "actual_acquired_daemon_listener"):
            ports.open_request(0, 1, 2, 3, "other")
        api.discover.return_value = "other"
        with self.assertRaisesRegex(RuntimeError, "actual_acquired_daemon_listener"):
            ports.discover()

    def alias_world(self):
        app = self.root / "api.app"
        binary = app / f"Contents/MacOS/{app_dirs.FOLDER_NAME}"
        binary.parent.mkdir(parents=True)
        binary.write_bytes(b"listener")
        info = binary.stat()
        calls = []
        runtime = SimpleNamespace(
            inputs=lambda: (b"c", b"k", "host", "contract", "asset"),
            POLICY=SimpleNamespace(receipt=lambda *a: ("receipt", a)),
            native_verify=lambda *a, **k: calls.append((a, k, dict(os.environ))) or "verified",
        )
        value = self.receiver(
            api_app=app,
            runtime=runtime,
            http_environment={"HTTP": "1"},
            api_environment={
                "ERGOPTI_LAUNCHER_DEVICE": str(info.st_dev),
                "ERGOPTI_LAUNCHER_INODE": str(info.st_ino),
            },
            binary=Path("/store/ollama"),
            alias_owner=SimpleNamespace(proof="proof"),
            session_owner=SimpleNamespace(data={"device": "d", "inode": "i", "extra": 1}),
        )
        value.receipt["listener_worker_sha256"] = hashlib.sha256(b"listener").hexdigest()
        return value, binary, calls

    def test_alias_source_is_verified_in_the_http_environment(self):
        value, _, calls = self.alias_world()
        self.assertEqual(value.verify_alias_source(77), "verified")
        arguments, options, environment = calls[0]
        self.assertEqual(
            arguments,
            (Path("/store"), "contract", "asset", ("receipt", (b"c", b"k", "host", "asset")), 77),
        )
        self.assertEqual(
            options, {"source_alias": "proof", "source_identity": {"device": "d", "inode": "i"}}
        )
        self.assertEqual(environment.get("HTTP"), "1")
        self.assertEqual(set(environment) - {"HTTP", "LC_CTYPE"}, set())

    def test_a_changed_listener_worker_is_refused(self):
        for change in ("device", "inode", "bytes", "uid"):
            with self.subTest(change=change):
                self.root = Path(tempfile.mkdtemp(dir=self.root))
                value, binary, calls = self.alias_world()
                if change in ("device", "inode"):
                    value.api_environment["ERGOPTI_LAUNCHER_" + change.upper()] = "0"
                if change == "bytes":
                    value.receipt["listener_worker_sha256"] = "0"
                uid = os.geteuid() + (change == "uid")
                with mock.patch.object(owner.os, "geteuid", return_value=uid):
                    self.refuses("actual_listener_worker_changed", value.verify_alias_source, 1)
                self.assertEqual(calls, [])

    def test_empty_session_is_built_from_the_verified_asset(self):
        binary = self.root / "ollama"
        binary.write_text("")
        info = binary.stat()
        seen = {}
        asset = {"source_commit": "c", "sha256": "a", "binary_sha256": "b"}
        runtime = SimpleNamespace(
            inputs=lambda: (b"c", b"k", "host", "contract", asset),
            owned_directory=lambda: self.root / "store/target",
            POLICY=SimpleNamespace(receipt=lambda *a: "receipt", private_session=lambda d: dict(d)),
            native_verify=lambda *a: seen.setdefault("verify", a),
        )

        def acquire(path, data, register):
            register("registered")
            return path, data

        value = self.receiver(
            runtime=runtime,
            http_environment={},
            binary=binary,
            image_native=SimpleNamespace(EmptySession=SimpleNamespace(acquire=acquire)),
        )
        path, data = value.make_empty_session(5, 4321)
        self.assertEqual(path, self.root / "store/ollama-native-sessions")
        self.assertEqual(
            seen["verify"], (self.root / "store/target", "contract", asset, "receipt", 5)
        )
        self.assertEqual(len(data.pop("token")), 64)
        self.assertEqual(
            data,
            {
                "version": 1,
                "port": "4321",
                "source_commit": "c",
                "asset_sha256": "a",
                "binary_sha256": "b",
                "device": str(info.st_dev),
                "inode": str(info.st_ino),
            },
        )
        self.assertEqual(value.session_owner, "registered")


if __name__ == "__main__":
    unittest.main()
