# tools/diagnostics/macos/ollama/tests/macos_managed_ollama_receiving_start_mutation_test.py
"""Pin daemon start, inference and command line of the managed receiver.

The daemon, alias and loopback API are fakes.
"""

import unittest
import contextlib
import io
import json
import os
from pathlib import Path
from types import SimpleNamespace
from unittest import mock
import sys

sys.path.insert(0, str(Path(__file__).resolve().parents[2] / "launch"))
import macos_app_dirs as app_dirs

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import macos_managed_ollama_receiving as owner
from macos_managed_ollama_receiving_mutation_support import Temporary, Response


class StartTests(Temporary):
    """start() wires the retained source, snapshot and daemon request."""

    def world(self, profile="pac-inline", version="0.40.6"):
        self.clock = [0.0]
        self.log = []
        events = self.log
        test = self

        class Daemon:
            def __init__(self, executable, request, session, verify, context, register, bootstrap):
                test.executable, test.request = executable, request
                self.process = SimpleNamespace(poll=lambda: test.exit_status)
                register(self)

            def start(self):
                events.append("start")

        def acquire_alias(folder, descriptor, identity, sha, register, progress):
            test.alias_arguments = (folder, descriptor, identity, sha)
            test.progress = progress
            alias = SimpleNamespace(
                executable=Path("/alias/ollama"), bind_operation=lambda d: events.append("bind")
            )
            return alias

        def acquire_bootstrap(session, snapshot, register):
            test.snapshot = snapshot
            return SimpleNamespace(fields=lambda: {"bootstrap": 1})

        def capture(milliseconds, inherited_trust):
            test.captured = (milliseconds, inherited_trust, dict(os.environ))
            return "snapshot"

        self.exit_status = None
        session = SimpleNamespace(
            path=self.root / "session", data={"device": "d", "inode": "i", "binary_sha256": "s"}
        )
        value = self.receiver(
            alias_owner=None,
            session_owner=None,
            _source_close_debt=None,
            options=SimpleNamespace(profile=profile),
            fixture=SimpleNamespace(ports={"first": 11}),
            api_environment={"A": "1"},
            home=self.root,
            binary=Path("/store/ollama"),
            api_app=Path("/api.app"),
            http_payload=Path("/payload"),
            outgoing_context=SimpleNamespace(fields=lambda progress: {"outgoing": 1}),
            alias_native=SimpleNamespace(AliasOwner=SimpleNamespace(acquire=acquire_alias)),
            image_native=SimpleNamespace(SuspendedImageOwner=Daemon),
            bootstrap_native=SimpleNamespace(
                EmptyNetworkBootstrap=SimpleNamespace(acquire=acquire_bootstrap)
            ),
            bootstrap_policy=SimpleNamespace(capture=capture),
        )
        value.make_empty_session = lambda deadline, port: (
            test.log.append(("session", deadline, port)) or session
        )
        value.owner = lambda: events.append(("owner", dict(os.environ)))
        value.verify_alias_source = lambda deadline: events.append(("verify", deadline))
        self.opened = []

        def open_url(url, timeout):
            self.opened.append((url, timeout))
            return Response(json.dumps({"version": version}).encode())

        self.opener = SimpleNamespace(open=open_url)
        return value

    def start(self, value, **options):
        def sleep(seconds):
            self.clock[0] += seconds

        def retained(binary, data):
            self.retained = (binary, data)
            return 99

        with (
            mock.patch.object(owner, "retained_source", retained),
            mock.patch.object(owner.time, "monotonic", lambda: self.clock[0]),
            mock.patch.object(owner.time, "sleep", sleep),
            mock.patch.object(owner.urllib.request, "build_opener", lambda handler: self.opener),
        ):
            value.start(**options)

    def test_the_daemon_request_is_exact(self):
        value = self.world()
        self.start(value)
        port = value.port
        self.assertEqual(self.log[0], ("session", 60.0, port))
        self.assertEqual(self.log[3], ("owner", {"A": "1"}))
        self.assertEqual(
            [e if isinstance(e, str) else e[0] for e in self.log],
            ["session", "bind", "start", "owner", "verify"],
        )
        self.assertEqual(self.log[-1], ("verify", 60.0))
        self.assertEqual(
            self.alias_arguments, (Path("/store"), 99, {"device": "d", "inode": "i"}, "s")
        )
        self.assertEqual(self.executable, Path(f"/api.app/Contents/MacOS/{app_dirs.FOLDER_NAME}"))
        self.assertEqual(
            self.request,
            {
                "version": 1,
                "executable": "/alias/ollama",
                "arguments": ["serve"],
                "device": "d",
                "inode": "i",
                "session_path": str(self.root / "session"),
                "remaining_ms": 30000,
                "home": str(self.root),
                "network_policy": "/payload/common/core/network/data/proxy_policy.json",
                "host": f"127.0.0.1:{port}",
                "bootstrap": 1,
                "outgoing": 1,
            },
        )
        self.assertEqual(self.captured[:2], (60000, True))
        self.assertNotIn("OLLAMA_MODELS", self.captured[2])
        self.assertNotIn("https_proxy", self.captured[2])
        self.assertEqual(self.captured[2]["A"], "1")
        self.assertEqual(self.opened, [(f"http://127.0.0.1:{port}/api/version", 1)])
        self.assertEqual(
            value.receipt["source_exec"],
            "same-vnode owned alias; native suspended mapped image before session bytes",
        )
        with mock.patch.object(owner.time, "monotonic", lambda: self.clock[0]):
            self.progress()
            self.clock[0] = 60.0
            self.refuses("actual_source_admission_deadline", self.progress)

    def test_profiles_select_the_snapshot(self):
        value = self.world()
        self.start(value, producer=True)
        self.assertEqual(self.captured[2]["OLLAMA_MODELS"], str(self.root / "producer-models"))
        value = self.world("explicit-proxy")
        self.start(value)
        self.assertEqual(self.captured[2]["https_proxy"], "http://127.0.0.1:11")

    def test_readiness_is_polled_until_the_deadline(self):
        value = self.world()

        def refused(url, timeout):
            raise OSError

        self.opener = SimpleNamespace(open=refused)
        self.refuses("actual_daemon_readiness", self.start, value)
        self.assertGreaterEqual(self.clock[0], 60)
        self.assertLess(self.clock[0], 60.2)

    def test_exit_and_version_are_refused(self):
        value = self.world(version="0.40.5")
        self.refuses("actual_daemon_version", self.start, value)
        value = self.world()
        self.exit_status = 0
        self.refuses("actual_daemon_start", self.start, value)

    def test_start_refuses_any_leftover_owner(self):
        for name in (
            "daemon",
            "alias_owner",
            "session_owner",
            "bootstrap_owner",
            "binary_descriptor",
            "_source_close_debt",
        ):
            value = self.world()
            setattr(value, name, object())
            self.refuses("actual_receiver_start_state", self.start, value)
            self.assertEqual(self.log, [])


class InferenceRequestTests(Temporary):
    def test_generation_request_is_bounded_and_deterministic(self):
        requests = []

        def open_request(request, timeout):
            requests.append((request, timeout))
            return Response(b'{"done": true, "eval_count": 2, "eval_duration": 1}')

        value = self.receiver(api_environment={}, port=7)
        value.owner = mock.Mock()
        with mock.patch.object(
            owner.urllib.request, "build_opener", lambda handler: SimpleNamespace(open=open_request)
        ):
            self.assertEqual(value.receive_inference("m"), 2)
        request, timeout = requests[0]
        self.assertEqual(
            (request.full_url, request.method, timeout),
            ("http://127.0.0.1:7/api/generate", "POST", 60),
        )
        self.assertEqual(request.get_header("Content-type"), "application/json")
        self.assertEqual(
            json.loads(request.data),
            {
                "model": "m",
                "prompt": "x",
                "stream": False,
                "options": {"num_predict": 2, "num_ctx": 64, "num_gpu": 0, "temperature": 0},
            },
        )
        value.owner.assert_called_once_with()
        self.assertEqual(value.stage, "inference")


class MainTests(Temporary):
    ARGUMENTS = [
        "x",
        "--archive",
        "a",
        "--catalogue",
        "c",
        "--launcher",
        "l",
        "--framework",
        "f",
        "--output",
        "o",
    ]

    def main(self, receiver, profile="pac-url", platform="darwin"):
        errors = io.StringIO()
        with (
            mock.patch.object(owner.sys, "argv", self.ARGUMENTS + ["--profile", profile]),
            mock.patch.object(owner.sys, "platform", platform),
            mock.patch.object(owner, "Receiver", receiver),
            contextlib.redirect_stderr(errors),
        ):
            return owner.main(), errors.getvalue()

    def test_success_writes_one_sorted_receipt(self):
        seen = []

        class Fake:
            def __init__(fake, options):
                seen.append(options)
                fake.output, fake.receipt, fake.stage = self.root, {"z": 1}, "prepare"

            def run(fake):
                pass

            def close(fake):
                pass

        self.assertEqual(self.main(Fake), (0, ""))
        self.assertEqual(seen[0].repository, owner.ROOT)
        text = (self.root / "native-receiving.json").read_text()
        self.assertEqual(text, '{\n  "reason": "complete",\n  "success": true,\n  "z": 1\n}\n')
        with self.assertRaises(FileExistsError):
            self.main(Fake)

    def test_non_macos_is_refused_before_construction(self):
        constructed = mock.Mock()
        with self.assertRaisesRegex(RuntimeError, "genuine_macos_required"):
            self.main(constructed, platform="linux")
        constructed.assert_not_called()


if __name__ == "__main__":
    unittest.main()
