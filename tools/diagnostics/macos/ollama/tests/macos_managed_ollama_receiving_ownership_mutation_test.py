#!/usr/bin/env python3
# tools/diagnostics/macos/ollama/tests/macos_managed_ollama_receiving_ownership_mutation_test.py
"""Pin what the receiver owns, retains and refuses between its native steps."""

import sys
from pathlib import Path
import hashlib
import json
import os
import unittest
from types import SimpleNamespace
from unittest import mock

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import macos_managed_ollama_receiving as owner
import macos_managed_ollama_receiving_start_mutation_test as start_fixture
from macos_managed_ollama_receiving_command_mutation_test import Group
from macos_managed_ollama_receiving_mutation_support import Response, Temporary
from macos_managed_ollama_receiving_registry_mutation_test import Request

sys.path.insert(0, str(Path(__file__).resolve().parents[4] / "lib" / "_generated"))
from repo_paths import PRODUCTS  # noqa: E402  (generated projection)

APP = PRODUCTS["app.file_stem"]


class Construction(Temporary):
    def options(self, repository):
        for name in ("archive", "catalogue", "launcher"):
            (self.root / name).write_bytes(b"x")
        return SimpleNamespace(
            repository=repository,
            output=self.root / "evidence",
            archive=self.root / "archive",
            catalogue=self.root / "catalogue",
            launcher=self.root / "launcher",
            profile="pac-url",
        )

    def test_it_starts_owning_nothing_in_a_private_folder_whatever_the_umask(self):
        options = self.options(self.root)
        previous = os.umask(0o277)
        try:
            value = owner.Receiver(options)
        finally:
            os.umask(previous)
        self.assertEqual(value.work.stat().st_mode & 0o777, 0o700)
        self.assertEqual(
            (value.fixture, value.daemon, value.alias_owner, value.session_owner),
            (None, None, None, None),
        )
        self.assertIsNone(value._source_close_debt)
        self.assertEqual(value.source_hashes, {})
        value.output.chmod(0o700)

    def test_a_missing_repository_is_refused_before_any_folder(self):
        with self.assertRaises(FileNotFoundError):
            owner.Receiver(self.options(self.root / "absent"))
        self.assertFalse((self.root / "evidence").exists())


class NativeCommand(Temporary):
    def run_command(self, group, output=b"", receiver=None, **fixture):
        def acquire(arguments, native, register, **options):
            options["stdout"].write(output)
            register(group)

        value = receiver or self.receiver()
        value.fixture = SimpleNamespace(
            groups=SimpleNamespace(acquire_owned=acquire), native_groups=None, **fixture
        )
        return value, lambda: value.own_command(["ollama", "pull"], {})

    def test_an_unsettled_command_is_refused_even_if_later_cleanup_succeeds(self):
        _, run = self.run_command(Group(0, b"", [False, True]))
        self.refuses("native_command_retirement", run)

    def test_every_nonzero_exit_keeps_its_bounded_tail(self):
        value, run = self.run_command(Group(1, b"", [True]), output=b"xF" + b"y" * 4095)
        self.refuses("actual_native_command", run)
        self.assertEqual(value.receipt["native_command_failure"]["output_tail"], ["F" + "y" * 239])

    def test_absent_private_values_redact_nothing(self):
        value, run = self.run_command(Group(2, b"", [True]), output=b"mutated 7\n", host=7)
        self.refuses("actual_native_command", run)
        self.assertEqual(value.receipt["native_command_failure"]["output_tail"], ["mutated 7"])

    def test_a_failed_acquisition_keeps_its_own_error(self):
        value = self.receiver()

        def acquire(*_, **__):
            raise LookupError("acquisition")

        value.fixture = SimpleNamespace(
            groups=SimpleNamespace(acquire_owned=acquire), native_groups=None
        )
        with self.assertRaisesRegex(LookupError, "acquisition"):
            value.own_command(["ollama"], {})


class RetainedSource(Temporary):
    def retained(self, mode=0o700):
        binary = self.root / "bin"
        binary.write_bytes(b"z" * 70000)
        binary.chmod(mode)
        info = binary.stat()
        session = {
            "device": str(info.st_dev),
            "inode": str(info.st_ino),
            "binary_sha256": hashlib.sha256(b"z" * 70000).hexdigest(),
        }
        descriptor = os.open(binary, os.O_RDONLY)
        self.addCleanup(os.close, descriptor)
        return binary, descriptor, session

    def test_write_permission_for_others_does_not_make_it_executable(self):
        binary, descriptor, session = self.retained(0o602)
        self.refuses(
            "actual_retained_source_identity",
            owner.check_retained_source,
            binary,
            descriptor,
            session,
        )

    def test_it_is_read_back_in_64_kib_chunks(self):
        binary, descriptor, session = self.retained()
        sizes, real = [], os.pread

        def pread(handle, size, offset):
            sizes.append(size)
            return real(handle, size, offset)

        with mock.patch.object(owner.os, "pread", pread):
            owner.check_retained_source(binary, descriptor, session)
        self.assertEqual(set(sizes), {65536})

    def test_a_pathname_turned_into_a_link_is_refused(self):
        binary, descriptor, session = self.retained()
        link = self.root / "link"
        link.symlink_to(binary)
        self.refuses(
            "actual_retained_source_identity",
            owner.check_retained_source,
            link,
            descriptor,
            session,
        )

    def test_a_link_swapped_in_after_the_read_is_refused(self):
        binary, descriptor, session = self.retained()
        calls, real = [], os.fstat

        def fstat(handle):
            result = real(handle)
            calls.append(handle)
            if len(calls) == 2:
                binary.rename(self.root / "moved")
                binary.symlink_to(self.root / "moved")
            return result

        with mock.patch.object(owner.os, "fstat", fstat):
            self.refuses(
                "actual_retained_source_bytes",
                owner.check_retained_source,
                binary,
                descriptor,
                session,
            )


class Peer(unittest.TestCase):
    def registry(self):
        handler = type("Handler", (), {})
        fixture = SimpleNamespace(
            lock=mock.MagicMock(),
            records=[],
            routes={},
            host="h",
            origin_port=1,
            servers=[SimpleNamespace(RequestHandlerClass=handler)],
        )
        return owner.Registry(fixture)

    def test_a_manifest_asked_before_the_model_is_refused_by_name(self):
        for model in ("native-pulled", "native-cancel"):
            path = f"/v2/library/{model}/manifests/latest?native=manifest"
            with self.assertRaisesRegex(RuntimeError, "^peer_model_not_ready$"):
                self.registry().receive(Request(path), False)

    def test_the_held_layer_differs_from_the_model_in_its_last_byte_only(self):
        original = bytes(range(256)) * 199 + bytes(range(128))
        digest = "sha256:" + hashlib.sha256(original).hexdigest()
        layer = {"mediaType": "application/vnd.ollama.image.model", "digest": digest}
        registry = self.registry()
        with mock.patch.object(owner, "GGUF_SHA256", digest[7:]):
            registry.set_model(json.dumps({"layers": [layer]}).encode(), {digest: original})
        self.assertEqual(registry.blobs[registry.held_digest], original[:-1] + bytes([126]))

    def test_each_served_answer_is_flushed_and_closes_its_connection(self):
        registry = self.registry()
        registry.manifest, registry.blobs = b"m", {"sha256:" + "a" * 64: b"b"}
        for path in (
            "/v2/library/native-pulled/manifests/latest",
            "/v2/library/native-pulled/manifests/latest?native=manifest",
            "/v2/library/native-pulled/blobs/sha256:" + "a" * 64,
        ):
            with self.subTest(path=path):
                request = Request(path)
                request.wfile = mock.Mock()
                registry.receive(request, False)
                self.assertIs(request.close_connection, True)
                if request.wfile.write.called:
                    self.assertEqual(request.wfile.method_calls[-1][0], "flush")


class Sources(Temporary):
    def linked_binary(self, folder):
        target = self.root / "target"
        target.write_bytes(b"x")
        folder.mkdir(parents=True, exist_ok=True)
        link = folder / "ollama"
        link.symlink_to(target)
        return link

    def test_the_worker_identity_is_that_of_the_entry_itself(self):
        app = self.root / "Any.app"
        app_binary = self.linked_binary(app / "Contents/MacOS").with_name(APP)
        app_binary.symlink_to(self.root / "target")
        identity = owner.Receiver.worker_environment(app)
        self.assertEqual(identity["ERGOPTI_LAUNCHER_INODE"], str(app_binary.lstat().st_ino))

    def test_a_session_records_the_entry_and_hides_the_callers_environment(self):
        seen = []
        asset = {"source_commit": "c", "sha256": "a", "binary_sha256": "b"}
        runtime = SimpleNamespace(
            inputs=lambda: seen.append(dict(os.environ)) or (b"", b"", "h", "c", asset),
            owned_directory=lambda: self.root / "store/target",
            POLICY=SimpleNamespace(receipt=lambda *a: "r", private_session=dict),
            native_verify=lambda *a: None,
        )
        binary = self.linked_binary(self.root / "store")
        value = self.receiver(
            runtime=runtime,
            http_environment={},
            binary=binary,
            image_native=SimpleNamespace(
                EmptySession=SimpleNamespace(acquire=lambda path, data, register: data)
            ),
        )
        with mock.patch.dict(os.environ, {"CALLER": "1"}):
            data = value.make_empty_session(5, 1)
        self.assertNotIn("CALLER", seen[0])
        self.assertEqual(data["inode"], str(binary.lstat().st_ino))

    def test_a_linked_listener_worker_is_refused(self):
        app = self.root / "Api.app"
        binary = app / f"Contents/MacOS/{APP}"
        binary.parent.mkdir(parents=True)
        (self.root / "target").write_bytes(b"x")
        binary.symlink_to(self.root / "target")
        identity = binary.stat()
        value = self.receiver(
            api_app=app,
            api_environment={
                "ERGOPTI_LAUNCHER_DEVICE": str(identity.st_dev),
                "ERGOPTI_LAUNCHER_INODE": str(identity.st_ino),
            },
            receipt={"listener_worker_sha256": owner.digest(binary)},
        )
        self.refuses("actual_listener_worker_changed", value.verify_alias_source, 1)


class DaemonStart(Temporary):
    world = start_fixture.StartTests.world
    start = start_fixture.StartTests.start

    def test_every_owner_is_kept_the_moment_it_registers(self):
        for name in ("alias", "bootstrap", "daemon"):
            value = self.world()
            registered = object()

            def interrupted(*_, registered=registered, **options):
                options["register"](registered)
                raise LookupError("after registration")

            if name == "alias":
                value.alias_native.AliasOwner.acquire = interrupted
            elif name == "bootstrap":
                value.bootstrap_native.EmptyNetworkBootstrap.acquire = interrupted
            else:
                value.image_native.SuspendedImageOwner = interrupted
            with self.subTest(owner=name), self.assertRaises(LookupError):
                self.start(value)
            attribute = {"alias": "alias_owner", "bootstrap": "bootstrap_owner"}.get(name, name)
            self.assertIs(getattr(value, attribute), registered)

    def test_the_port_is_reserved_on_the_loopback_address(self):
        value, bound = self.world(), []

        class Reservation:
            def __enter__(self):
                return self

            def __exit__(self, *_):
                return False

            def bind(self, address):
                bound.append(address)

            def getsockname(self):
                return ("127.0.0.1", 5000 if bound else 0)

        with mock.patch.object(owner.socket, "socket", Reservation):
            self.start(value)
        self.assertEqual((bound, value.port), ([("127.0.0.1", 0)], 5000))

    def test_the_daemon_gets_only_the_time_that_remains(self):
        value = self.world()
        capture = value.bootstrap_policy.capture

        def slow(*arguments, **options):
            self.clock[0] = 45.5
            return capture(*arguments, **options)

        value.bootstrap_policy = SimpleNamespace(capture=slow)
        self.start(value)
        self.assertEqual(self.request["remaining_ms"], 14500)

    def test_a_missing_home_stops_before_the_daemon(self):
        value = self.world()
        value.home = self.root / "absent"
        with self.assertRaises(FileNotFoundError):
            self.start(value)
        self.assertEqual(self.log, [("session", 60.0, value.port)])

    def test_no_daemon_is_created_after_the_deadline(self):
        value = self.world()

        def late(*arguments, **options):
            self.clock[0] = 61.0
            return "snapshot"

        value.bootstrap_policy = SimpleNamespace(capture=late)
        self.refuses("actual_source_admission_deadline", self.start, value)
        self.assertIsNone(value.daemon)

    def test_no_probe_is_made_at_the_deadline_itself(self):
        value = self.world()

        def expire(*_):
            self.clock[0] = 60.0

        daemon = SimpleNamespace(start=expire)
        value.image_native.SuspendedImageOwner = lambda *a, **k: daemon
        value.alias_native = SimpleNamespace(
            AliasOwner=SimpleNamespace(
                acquire=lambda *a, **k: SimpleNamespace(
                    executable="x", bind_operation=lambda daemon: None
                )
            )
        )
        self.refuses("actual_daemon_readiness", self.start, value)
        self.assertEqual(self.opened, [])


class Retirement(Temporary):
    def test_a_recorded_close_debt_keeps_stop_refused(self):
        value = self.receiver(_source_close_debt=OSError("close"))
        self.refuses("actual_source_close_debt", value.stop)

    def test_a_later_close_failure_keeps_the_first_debt(self):
        first = OSError("first")
        descriptor = os.open(os.devnull, os.O_RDONLY)
        os.close(descriptor)
        value = self.receiver(_source_close_debt=first, binary_descriptor=descriptor)
        self.refuses("actual_source_close_debt", value.stop)
        self.assertIs(value._source_close_debt, first)

    def test_close_stops_the_daemon_first(self):
        order = []
        value = self.receiver(
            outgoing_context=None,
            fixture=None,
            input_hashes={},
            source_hashes={},
            work=self.root / "work",
        )
        value.work.mkdir()
        value.stop = lambda: order.append("stop")
        value.close()
        self.assertEqual(order, ["stop"])

    def test_the_admitted_owner_is_returned(self):
        class Owner:
            def __init__(self, session, binary, ports, *limits):
                self.listener = {"pid": 1}

            def admit(self, timeout):
                pass

        session = self.root / "session"
        session.write_bytes(b"{}")
        value = self.receiver(
            runtime=SimpleNamespace(
                POLICY=SimpleNamespace(private_session=dict, metadata_bytes=json.loads)
            ),
            session_path=session,
            api=None,
            alias_owner=SimpleNamespace(proof={}),
            daemon=SimpleNamespace(listener={"pid": 1}),
            pull=SimpleNamespace(PullOwner=Owner),
            binary="bin",
        )
        self.assertIsInstance(value.owner(), Owner)

    def test_retirement_stops_asking_at_its_deadline(self):
        clock, asked = [0.0], []

        def retirement(timeout):
            asked.append(timeout)
            clock[0] = 30.0
            return False

        with (
            mock.patch.object(owner.time, "monotonic", lambda: clock[0]),
            mock.patch.object(owner.time, "sleep", lambda seconds: None),
        ):
            self.refuses(
                "actual_operation_retirement",
                self.receiver().retirement,
                SimpleNamespace(retirement=retirement),
            )
        self.assertEqual(asked, [5])


class Inference(Temporary):
    def inference(self, answer):
        """A receiver whose loopback generation answers as scripted."""
        self.seen = []
        value = self.receiver(api_environment={"API": "1"}, port=7)
        value.owner = lambda: self.seen.append(dict(os.environ))
        opener = SimpleNamespace(open=lambda *a, **k: Response(json.dumps(answer).encode()))
        patched = mock.patch.object(owner.urllib.request, "build_opener", lambda handler: opener)
        patched.start()
        self.addCleanup(patched.stop)
        return value

    def test_only_integer_metrics_are_retained(self):
        value = self.inference({"done": True, "eval_count": 2.0, "eval_duration": 1.5})
        self.refuses("actual_native_inference", value.receive_inference, "m")
        self.assertEqual(
            value.receipt["inference"],
            {"done": True, "eval_count": None, "eval_duration_ns": None},
        )

    def test_the_listener_is_admitted_in_the_api_environment_alone(self):
        value = self.inference({"done": True, "eval_count": 2, "eval_duration": 1})
        with mock.patch.dict(os.environ, {"CALLER": "1"}):
            value.receive_inference("m")
        self.assertNotIn("CALLER", self.seen[0])
        self.assertEqual(self.seen[0]["API"], "1")


if __name__ == "__main__":
    unittest.main()
