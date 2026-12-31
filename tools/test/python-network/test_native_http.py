# tools/test/python-network/test_native_http.py
"""The receiver of the signed native HTTP worker, against a scripted worker.

native_wire.py plays the worker as a real child process. The tables pin what
the receiver accepts, the closed reason and the diagnostic of each refusal,
the bounds of every wait, and that no child or descriptor outlives a request.
"""

import json
import os
import plistlib
import subprocess
import sys
import unittest
from pathlib import Path
from types import SimpleNamespace
from unittest import mock

sys.path.insert(0, str(Path(__file__).resolve().parent))

import native_wire  # noqa: E402
from native_wire import frame, head, terminal  # noqa: E402
from checkout import ROOT, repo, shared  # noqa: E402

native = native_wire.adapter("native_http")
URL = "https://host.example/é?q=1"
IDENTIFIERS = native_wire.load("tested_identifiers", shared("core/text/_generated/identifiers.py"))
BUNDLE = IDENTIFIERS.APP["bundle"]
LAUNCHER = "Contents/MacOS/" + IDENTIFIERS.APP["name"]
DRIVER = repo("ergoptia.macos").relative_to(ROOT)
LONGEST = ((1 << 31) - 1) / 1000
FLAG = "--managed-http-worker"


class HTTPTestCase(native_wire.WireTestCase):
    def setUp(self):
        self.start_worker(native)

    def open(self, headers=(), method="GET", timeout=30, idle=30, direct=False, url=URL):
        return native.open_request(url, headers, method, timeout, idle, direct)

    def role(self, request=b"{}", arguments=("--role", "1"), timeout=30, idle=30, **options):
        """Opens a request of a derived role; returns the response and its first frame."""
        response = object.__new__(native.NativeHTTPResponse)
        self.addCleanup(response.close)
        return response, response._open_wire(request, arguments, timeout, idle, **options)

    def diagnostic(self, error, **expected):
        """Requires the fixed observations an error carries."""
        whole = {
            "stage": None,
            "exception_class": "NativeHTTPError",
            "native_child_pid": self.children[-1].pid if self.children else None,
            "native_child_status": self.children[-1].returncode if self.children else None,
            "native_receipt_reason": None,
            "cleanup": "confirmed",
        }
        whole.update(expected)
        self.assertEqual(error.native_diagnostic, whole)


# =======================
# ===== 1/ Failures =====
# =======================


class FailureTests(HTTPTestCase):
    def test_a_failure_shows_its_closed_reason_only(self):
        for reason in (
            "complete deadline cancelled offline certificate proxy connect unavailable protocol "
            "content_encoding"
        ).split():
            error = native.NativeHTTPError(reason)
            self.assertEqual(error.reason, reason)
            self.assertEqual(str(error), "Native HTTP request failed: " + reason)
        self.assertEqual(native.NativeHTTPError("https://user:secret@a").reason, "protocol")

    def test_a_timeout_is_a_positive_finite_number(self):
        for value, valid in (
            (1, True),
            (0.001, True),
            (0, False),
            (-1, False),
            (True, False),
            ("1", False),
            (None, False),
            (float("inf"), False),
            (float("nan"), False),
            (10**1000, False),
        ):
            with self.subTest(value=str(value)[:9]):
                self.assertIs(native._positive_timeout(value), valid)


# =========================
# ===== 2/ The worker =====
# =========================


class WorkerIdentityTests(unittest.TestCase):
    """Which executable may be started, on a copied folder layout."""

    def setUp(self):
        owner = native_wire.tempfile.TemporaryDirectory()
        self.addCleanup(owner.cleanup)
        self.folder = Path(owner.name)
        for patcher in (
            mock.patch.dict(os.environ, {}, clear=True),
            mock.patch.object(native, "__file__", ""),
        ):
            patcher.start()
            self.addCleanup(patcher.stop)

    def launcher(self, app):
        path = self.folder / app / LAUNCHER
        path.parent.mkdir(parents=True)
        path.write_text("#!/bin/sh\n", encoding="utf-8")
        path.chmod(0o700)
        self.prove(path)
        return path

    @staticmethod
    def prove(path):
        found = os.stat(str(path))
        os.environ.update(
            ERGOPTI_LAUNCHER_EXECUTABLE=str(path),
            ERGOPTI_LAUNCHER_DEVICE=str(found.st_dev),
            ERGOPTI_LAUNCHER_INODE=str(found.st_ino),
        )

    def place(self, root):
        native.__file__ = str(root / "core/network/adapters/native_http.py")

    def unavailable(self, why=None):
        with self.subTest(why), self.assertRaises(native.NativeHTTPError) as caught:
            native._resolve_worker()
        self.assertEqual(caught.exception.reason, "unavailable")

    def test_a_bundled_driver_starts_the_launcher_of_its_own_bundle(self):
        launcher = self.launcher(BUNDLE)
        self.place(self.folder / BUNDLE / "Contents/Resources" / DRIVER)
        self.assertEqual(native._resolve_worker(), str(launcher))
        for name in list(os.environ):
            kept = os.environ.pop(name)
            self.unavailable("no " + name)
            os.environ[name] = kept + "0"
            self.unavailable("another " + name)
            os.environ[name] = kept
        launcher.chmod(0o600)
        self.unavailable("not executable")
        launcher.unlink()
        self.unavailable("absent")
        launcher.mkdir()
        self.prove(launcher)
        self.unavailable("a folder")
        launcher.rmdir()
        target = self.folder / "target"
        target.write_text("#!/bin/sh\n", encoding="utf-8")
        target.chmod(0o700)
        launcher.symlink_to(target)
        self.prove(launcher)
        self.unavailable("a link")
        found = os.lstat(str(launcher))
        os.environ.update(ERGOPTI_LAUNCHER_INODE=str(found.st_ino))
        self.unavailable("a link proven as itself")

    def clone(self):
        """A developer app sealed for a clone, and that clone."""
        clone = self.folder / "clone"
        root = clone / DRIVER
        root.mkdir(parents=True)
        (root.parent / "common").symlink_to(shared())
        self.place(root)
        self.app_launcher = self.launcher("Dev.app")
        os.environ["ERGOPTI_DEV_SOURCE_ROOT"] = str(clone)
        self.plist = self.folder / "Dev.app/Contents/Info.plist"
        self.seal({"ErgoptiDevSourceRoot": str(clone)})
        return clone, root

    def seal(self, value):
        self.plist.write_bytes(plistlib.dumps(value))

    def test_a_developer_app_runs_only_the_clone_it_names(self):
        clone, root = self.clone()
        self.assertEqual(native._resolve_worker(), str(self.app_launcher))
        for value in ({"ErgoptiDevSourceRoot": "/other"}, {}, ["ErgoptiDevSourceRoot"]):
            self.seal(value)
            self.unavailable(str(value))
        for content in (b"not a plist", b""):
            self.plist.write_bytes(content)
            self.unavailable(content)
        self.plist.unlink()
        self.unavailable("no Info.plist")
        self.seal({"ErgoptiDevSourceRoot": str(clone)})
        for value in ("", str(clone) + "/", str(self.folder)):
            os.environ["ERGOPTI_DEV_SOURCE_ROOT"] = value
            self.unavailable(value)
        del os.environ["ERGOPTI_DEV_SOURCE_ROOT"]
        self.unavailable("no clone named")
        os.environ["ERGOPTI_DEV_SOURCE_ROOT"] = str(clone)
        (root.parent / "common").unlink()
        self.unavailable("no identifiers")

    def test_a_developer_launcher_lives_in_a_bundle(self):
        clone, _ = self.clone()
        for app, launcher in (
            ("Dev", LAUNCHER),
            ("Dev.app", "Contents/MacOS/Other"),
        ):
            path = self.folder / app / launcher
            path.parent.mkdir(parents=True, exist_ok=True)
            path.write_text("#!/bin/sh\n", encoding="utf-8")
            path.chmod(0o700)
            self.prove(path)
            self.plist = self.folder / app / "Contents/Info.plist"
            self.seal({"ErgoptiDevSourceRoot": str(clone)})
            self.unavailable(app + launcher)
        del os.environ["ERGOPTI_LAUNCHER_EXECUTABLE"]
        self.unavailable("no launcher")

    def test_an_identifier_module_that_cannot_be_loaded(self):
        self.clone()
        for answer in (None, SimpleNamespace(loader=None)):
            with mock.patch.object(
                native.importlib.util, "spec_from_file_location", return_value=answer
            ):
                self.unavailable("no loader")


# ==========================
# ===== 3/ The request =====
# ==========================


class RequestTests(HTTPTestCase):
    def test_the_private_request_and_the_public_arguments(self):
        self.script(head(), terminal())
        for timeout, idle, direct, shown in (
            (2, 1.5, True, "2"),
            (None, 3, False, "none"),
            (LONGEST, LONGEST, False, str(LONGEST)),
        ):
            with self.open((("A", "é"), ["B", "c"]), "GET", timeout, idle, direct):
                pass
            arguments, request = self.received()
            self.assertEqual(arguments, [FLAG, str(idle), shown])
            self.assertEqual(
                request,
                (
                    '{"version":1,"url":"https://host.example/\\u00e9?q=1","method":"GET",'
                    '"headers":[["A","\\u00e9"],["B","c"]],"timeout":%s,"idle_timeout":%s,'
                    '"direct":%s}' % tuple(map(json.dumps, (timeout, idle, direct)))
                ).encode("ascii"),
            )
        self.script(head(), terminal())
        with native.open_request(URL, idle_timeout=5):
            pass
        request = json.loads(self.received()[1])
        self.assertEqual(
            (request["method"], request["headers"], request["timeout"], request["direct"]),
            ("GET", [], None, False),
        )
        with native.NativeHTTPResponse(URL, [], idle_timeout=5):
            pass
        self.assertEqual(json.loads(self.received()[1])["method"], "GET")

    def test_invalid_requests_start_nothing(self):
        over = LONGEST + 0.001
        for options in (
            {"timeout": 0},
            {"timeout": over},
            {"timeout": "1"},
            {"idle": None},
            {"idle": 0},
            {"idle": over},
            {"direct": 1},
            {"direct": None},
            {"method": "POST"},
            {"url": b"https://a"},
            {"url": None},
            {"headers": {"a": "b"}},
            {"headers": "ab"},
            {"headers": ["ab"]},
            {"headers": [("a",)]},
            {"headers": [("a", "b", "c")]},
            {"headers": [("a", 1)]},
            {"headers": [(1, "a")]},
            {"headers": [("a", "b"), ("c", None)]},
        ):
            with self.subTest(options):
                self.refused("protocol", self.open, **options)
        self.assertEqual(self.children, [])

    def test_the_size_of_a_request_is_bounded(self):
        self.script(terminal())
        for size, accepted in ((65536, True), (65537, False), (0, False)):
            if accepted:
                self.role(b"x" * size)
                self.assertEqual(len(self.received()[1]), size)
            else:
                self.refused("protocol", self.role, b"x" * size)
        for request in (None, "text", bytearray(b"x")):
            self.refused("protocol", self.role, request)
        self.assertEqual(len(self.children), 1)

    def test_the_public_arguments_are_a_flag_and_durations(self):
        self.script(terminal())
        for arguments in (("--a-0z",), ["--role", "none", "0.5"], ("--" + "a" * 62,)):
            self.role(arguments=arguments)
            self.assertEqual(self.received()[0], list(arguments))
        started = len(self.children)
        for arguments in (
            None,
            "--role",
            (),
            ("",),
            (5,),
            ("--role", 5),
            ("--role", ""),
            ("--" + "a" * 63,),
            ("-role",),
            ("role",),
            ("--Role",),
            ("--role_",),
            ("--role", "0"),
            ("--role", "-1"),
            ("--role", "1", "inf"),
        ):
            with self.subTest(arguments):
                self.refused("protocol", self.role, arguments=arguments)
        error = self.refused("unavailable", self.role, arguments=("--role", "secret"))
        self.assertIsNone(error.__cause__)
        self.assertTrue(error.__suppress_context__)
        self.diagnostic(
            error,
            stage="native_request",
            exception_class="ValueError",
            native_child_pid=None,
            native_child_status=None,
        )
        self.assertEqual(len(self.children), started)

    def test_the_durations_of_a_role(self):
        for options in ({"timeout": 0}, {"timeout": "1"}, {"idle": 0}, {"idle": None}):
            self.refused("protocol", self.role, **options)
        self.script(terminal())
        self.assertEqual(self.role(timeout=None)[1][0], b"C")

    def test_an_object_owns_one_request(self):
        self.script(terminal())
        response, _ = self.role()
        self.refused("protocol", response._open_wire, b"{}", ("--role",), 1, 1)

    def test_a_refused_worker_starts_nothing(self):
        files = native_wire.descriptors()
        self.resolved.side_effect = native.NativeHTTPError("unavailable")
        self.diagnostic(
            self.refused("unavailable", self.open),
            stage="native_identity",
            native_child_pid=None,
            native_child_status=None,
        )
        self.resolved.side_effect = None
        self.resolved.return_value = str(self.folder / "absent")
        error = self.refused("unavailable", self.open)
        self.assertEqual(error.native_diagnostic["stage"], "native_spawn")
        self.assertEqual(error.native_diagnostic["exception_class"], "OSError")
        self.assertEqual(native_wire.descriptors(), files, "nothing stays open")
        self.children.clear()

    def test_a_request_that_cannot_be_written(self):
        self.script(waits=True)
        with mock.patch.object(native.os, "write", side_effect=BrokenPipeError):
            error = self.refused("unavailable", self.role)
        self.diagnostic(error, stage="native_write", exception_class="OSError")
        with mock.patch.object(native.os, "write", return_value=0):
            self.diagnostic(self.refused("protocol", self.role), stage="native_write")

    def test_a_full_pipe_is_retried(self):
        self.script(terminal())
        real, refusals = os.write, [BlockingIOError(), BlockingIOError()]

        def write(descriptor, data):
            if refusals:
                raise refusals.pop()
            return real(descriptor, data[:3])

        with mock.patch.object(native.os, "write", write):
            self.role(b"0123456789")
        self.assertEqual(self.received()[1], b"0123456789")


# ===========================
# ===== 4/ The response =====
# ===========================


class ResponseTests(HTTPTestCase):
    def test_a_complete_body(self):
        files = native_wire.descriptors()
        self.script(
            head(206, ("X-A", "b"), ("Content-Encoding", "Identity")),
            frame(b"D", b"abc"),
            frame(b"D", b"de"),
            terminal(),
        )
        response = self.open()
        self.assertEqual((response.status, response.headers[0]), (206, ["X-A", "b"]))
        self.assertEqual(response.read(2), b"ab")
        self.assertEqual(response.read(2), b"c")
        self.assertEqual(response.read(65535), b"de")
        self.assertEqual(response.read(), b"")
        self.assertEqual(response.read(), b"")
        self.assertEqual(self.children[0].returncode, 0)
        response.close()
        response.close()
        self.refused("protocol", response.read)
        self.assertEqual(native_wire.descriptors(), files)

    def test_the_size_asked_is_bounded(self):
        for size in (0, -1, 65536, True, 1.0, None):
            self.script(head(), frame(b"D", b"abc"), terminal())
            with self.open() as response:
                self.refused("protocol", response.read, size)
                self.assertEqual(response.read(1), b"a", "the request goes on")

    def test_an_announced_length(self):
        def body(length, *parts):
            self.script(
                head(200, ("content-LENGTH", length)),
                *[frame(b"D", part) for part in parts],
                terminal(),
            )
            with self.open() as response:
                return [response.read() for _ in parts], response.read(), response._complete

        for length in ("5", "+5", "005", "+0005"):
            self.assertEqual(body(length, b"abc", b"de"), ([b"abc", b"de"], b"", True))
        for length in ("0", "00", "+0"):
            self.assertEqual(body(length), ([], b"", True))
        for length, parts in (
            ("5", [b"abc"]),
            ("2", [b"abc"]),
            ("3", [b"abc", b"d"]),
            ("0", [b"a"]),
        ):
            with self.subTest(length=length, parts=parts):
                self.refused("protocol", body, length, *parts)
        most = str((1 << 63) - 1)
        self.refused("protocol", body, most, b"abc")
        self.script(head(200, ("Content-Length", "0" * 9 + most)), terminal())
        with self.open(method="HEAD") as response:
            self.assertEqual(response.read(), b"")
        for value in (str(1 << 63), "9" * 20, "", "-1", "1.0", "x", " 1"):
            with self.subTest(value):
                self.script(head(200, ("Content-Length", value)), terminal())
                self.refused("protocol", self.open, method="HEAD")
        self.script(head(200, ("Content-Length", "1"), ("content-length", "1")), terminal())
        self.refused("protocol", self.open, method="HEAD")

    def test_a_last_part_is_delivered_only_with_its_terminal(self):
        part = frame(b"D", b"ab")
        length = head(200, ("Content-Length", "2"))
        for frames, options, reason in (
            ((length, part), {}, "protocol"),
            ((length, part, terminal()), {"status": 3}, "protocol"),
            ((length, part, terminal("offline")), {}, "offline"),
            ((length, part, terminal(), b"x"), {}, "protocol"),
        ):
            self.script(*frames, **options)
            with self.open() as response:
                self.refused(reason, response.read)

    def test_a_response_without_a_body(self):
        for method, status in (("HEAD", 200), ("GET", 304)):
            self.script(head(status, ("Content-Length", "9")), terminal())
            with self.open(method=method) as response:
                self.assertEqual(response.status, status)
                self.assertEqual(response.read(), b"")
            self.script(head(status), frame(b"D", b"a"), terminal())
            self.refused("protocol", self.open, method=method)
        self.script(head(303), frame(b"D", b"a"), terminal())
        with self.open() as response:
            self.assertEqual(response.read(), b"a")

    def test_invalid_heads(self):
        good = {"version": 1, "status": 200, "headers": []}
        for status in (100, 599):
            self.script(head(status), terminal())
            with self.open() as response:
                self.assertEqual(response.status, status)
        for value in (
            {"version": 1, "status": 200},
            dict(good, more=1),
            dict(good, version=2),
            dict(good, version=True),
            dict(good, version=1.0),
            dict(good, status=99),
            dict(good, status=600),
            dict(good, status="200"),
            dict(good, headers={}),
            dict(good, headers=["ab"]),
            dict(good, headers=[["a"]]),
            dict(good, headers=[["a", "b", "c"]]),
            dict(good, headers=[["a", 1]]),
            dict(good, headers=[["a", "b"], [1, "b"]]),
            dict(good, headers=[["a b", "c"]]),
            dict(good, headers=[["", "c"]]),
            dict(good, headers=[["a", "b\rc"]]),
            dict(good, headers=[["a", "b\nc"]]),
            dict(good, headers=[["a", "b\0c"]]),
            [],
            b"{",
            b"\xff",
            b'{"version":1,"version":1,"status":200,"headers":[]}',
        ):
            with self.subTest(value):
                self.script(frame(b"H", value), terminal())
                self.diagnostic(self.refused("protocol", self.open), stage="native_head")
        self.script(frame(b"D", b"a"), terminal())
        self.diagnostic(self.refused("protocol", self.open), stage="native_head")
        self.script(frame(b"H", dict(good, headers=[["!#$%&'*+.^_`|~0-9A-Za-z", "é"]])), terminal())
        self.open().close()
        self.script(head(200, ("Content-Encoding", "gzip")), terminal())
        self.refused("content_encoding", self.open)

    def test_invalid_bodies(self):
        for frames in (
            (frame(b"D"),),
            (frame(b"X", b"a"),),
            (frame(b"H", b"a"),),
            (b"\0\0\0\0",),
            (b"\0\1\0\1" + b"D" * 65537,),
            (b"\0\0\0\5Dab",),
            (b"\0\0",),
            (),
        ):
            with self.subTest(str(frames)[:30]):
                self.script(head(), *frames)
                with self.open() as response:
                    self.diagnostic(self.refused("protocol", response.read), stage="native_body")
                    self.refused("protocol", response.read)
        self.script(head(), frame(b"D", b"a" * 65535), terminal())
        with self.open() as response:
            self.assertEqual(len(response.read()), 65535)

    def test_the_terminal_of_a_response(self):
        for value in (
            {"version": 1, "success": True},
            dict(version=1, success=True, reason="complete", more=1),
            dict(version=2, success=True, reason="complete"),
            dict(version=True, success=True, reason="complete"),
            dict(version=1, success=1, reason="complete"),
            dict(version=1, success=True, reason="offline"),
            dict(version=1, success=False, reason="complete"),
            dict(version=1, success=False, reason="other"),
            dict(version=1, success=False, reason=5),
        ):
            with self.subTest(value):
                self.script(head(), frame(b"C", value))
                with self.open() as response:
                    error = self.refused("protocol", response.read)
                self.diagnostic(error, stage="native_terminal")

    def test_a_refusal_names_its_stage(self):
        def end(reason, stage=None, **options):
            more = {} if stage is None else {"native_refusal_stage": stage}
            self.script(terminal(reason, **more), status=74, **options)
            return self.refused(reason if reason in native.REASONS else "protocol", self.open)

        for reason in ("offline", "protocol"):
            self.diagnostic(end(reason), stage="native_terminal", native_receipt_reason=reason)
        self.diagnostic(
            end("proxy", "native_proxy_dictionary"),
            stage="native_proxy_dictionary",
            native_receipt_reason="proxy",
        )
        for reason, stage in (
            ("offline", "native_proxy_dictionary"),
            ("proxy", "unknown"),
            ("proxy", 5),
            ("complete", "native_proxy_dictionary"),
        ):
            self.script(terminal(reason, native_refusal_stage=stage))
            self.diagnostic(self.refused("protocol", self.open), stage="native_terminal")
        self.script(terminal())
        self.diagnostic(
            self.refused("protocol", self.open),
            stage="native_terminal",
            native_receipt_reason="complete",
        )

    def test_a_worker_that_does_not_end(self):
        """The time left is cut once the answer is there, so a slow start cannot matter."""
        real, late = native.time.monotonic, [0.0]
        clock = SimpleNamespace(monotonic=lambda: real() + late[0])
        self.replace(native, "time", clock)
        self.script(head(), terminal(), waits=True)
        worker = Path(self.resolved.return_value)
        text = worker.read_text(encoding="utf-8")
        for ending in ("exec sleep 60", "exec >&-; exec sleep 60"):
            worker.write_text(text.replace("exec sleep 60", ending), encoding="utf-8")
            late[0] = 0.0
            with self.open(timeout=250.5, idle=300) as response:
                late[0] = 250.0
                error = self.refused("deadline", response.read)
                self.assertIsNone(error.__cause__)


# ===================================
# ===== 5/ Deadlines and owners =====
# ===================================


class OwnerTests(HTTPTestCase):
    def clock(self, now=1000.0):
        time = SimpleNamespace(now=now)
        time.monotonic = lambda: time.now
        self.replace(native, "time", time)
        return time

    def test_each_wait_is_bounded(self):
        self.script(waits=True)
        for timeout, idle in ((0.2, 30), (30, 0.2), (None, 0.2)):
            started = native.time.monotonic()
            self.diagnostic(
                self.refused("deadline", self.open, timeout=timeout, idle=idle),
                stage="native_first_frame",
                native_child_status=-9,
            )
            spent = native.time.monotonic() - started
            self.assertTrue(0.2 <= spent < 15, spent)

    def test_received_bytes_renew_the_idle_time_only(self):
        time = self.clock()
        steps = []

        def progress():
            time.now += steps.pop(0) if steps else 0

        self.script(terminal())
        response, _ = self.role(timeout=100, idle=10, progress=progress)
        self.assertEqual(response._remaining(), 10)
        steps[:] = [9]
        self.assertEqual(response._remaining(), 1)
        steps[:] = [1]
        self.refused("deadline", response._remaining)
        self.script(head(), frame(b"D", b"a"), frame(b"D", b"b"), waits=True)
        time.now = 1000.0
        with self.open(timeout=15, idle=10) as response:
            for _ in range(2):
                time.now += 6
                response.read()
            time.now += 2.5
            self.assertEqual(response._remaining(), 0.5, "the whole request ends at 15")
            time.now += 0.5
            self.refused("deadline", response.read)

    def test_an_absolute_deadline_replaces_the_duration(self):
        self.clock()
        self.script(terminal())
        response, _ = self.role(timeout=1, idle=30, absolute_deadline=1020.0)
        self.assertEqual(response._remaining(), 20)
        started = len(self.children)
        for deadline, reason in ((1000.0, "deadline"), (0, "protocol"), ("1", "protocol")):
            self.refused(reason, self.role, absolute_deadline=deadline)
        self.assertEqual(len(self.children), started)

    def test_callbacks_of_a_role(self):
        calls = []
        self.script(terminal())

        def note(name, answer=None):
            def call(*arguments):
                calls.append((name, len(self.children)))
                self.assertEqual(len(arguments), 1 if name == "register" else 0)
                return answer

            return call

        response, _ = self.role(
            register=note("register", True),
            progress=note("progress"),
            pre_acquire=note("acquire"),
        )
        self.assertEqual(
            calls[:4],
            [("register", 0), ("progress", 0), ("acquire", 0), ("progress", 0)],
        )
        self.assertGreater(len(calls), 5, "progress goes on during the exchange")
        self.assertIs(response._process, self.children[0])
        started = len(self.children)
        for options in (
            {"register": 5},
            {"register": note("register", False)},
            {"register": note("register", 1)},
            {"progress": 5},
            {"pre_acquire": 5},
        ):
            self.refused("protocol", self.role, **options)
        self.assertEqual(len(self.children), started)

    def test_a_callback_that_closes_the_owner_stops_it(self):
        """Closed, or given another selector or child, an owner starts nothing."""

        def closed(owner):
            owner.close()

        def selected(owner):
            if owner._selector is not None:
                owner._selector.close()
            owner._selector = native.selectors.DefaultSelector()

        def unselected(owner):
            if owner._selector is not None:
                owner._selector.close()
            owner._selector = None

        def occupied(owner):
            owner._process = SimpleNamespace(
                stdin=None, stdout=None, poll=lambda: 0, wait=lambda: 0, returncode=0, pid=1
            )

        for change, moments in (
            (closed, ("register", "progress", "resolve", "acquire", "late")),
            (selected, ("register", "progress", "acquire", "late")),
            (unselected, ("resolve", "acquire", "late")),
            (occupied, ("register", "progress", "resolve", "acquire", "late")),
        ):
            for moment in moments:
                with self.subTest(change=change.__name__, moment=moment):
                    owners, turns = [], []

                    def act(at, change=change, moment=moment, owners=owners):
                        if at == moment:
                            change(owners[0])

                    def register(owner, owners=owners, act=act):
                        owners.append(owner)
                        act("register")
                        return True

                    def progress(turns=turns, act=act):
                        turns.append(1)
                        act("progress" if len(turns) == 1 else "late")

                    self.resolved.side_effect = lambda act=act: act("resolve") or self.fail
                    error = self.refused(
                        "protocol",
                        self.role,
                        register=register,
                        progress=progress,
                        pre_acquire=lambda act=act: act("acquire"),
                    )
                    self.assertEqual(self.children, [])
                    self.assertIs(owners[0]._closed, True)
                    self.assertIn(
                        error.native_diagnostic["stage"], ("native_request", "native_identity")
                    )

    def test_each_option_alone_guards_the_owner(self):
        """A deadline or a callback alone is checked before anything is started."""
        self.clock()
        late = {"absolute_deadline": 999.0}
        for options in (
            late,
            dict(late, register=lambda owner: True),
            dict(late, progress=lambda: None),
            dict(late, pre_acquire=lambda: self.fail("too late")),
        ):
            with mock.patch.object(native.selectors, "DefaultSelector") as selector:
                self.refused("deadline", self.role, **options)
                selector.assert_not_called()
        self.assertEqual(self.children, [])

    def test_a_cancellation_reaches_the_caller_unchanged(self):
        for moment in ("progress", "pre_acquire", "register"):
            with self.subTest(moment):
                cancelled = KeyboardInterrupt(moment)
                with self.assertRaises(KeyboardInterrupt) as caught:
                    self.role(**{moment: mock.Mock(side_effect=cancelled)})
                self.assertIs(caught.exception, cancelled)
                self.assertEqual(cancelled.native_diagnostic["exception_class"], "other")
                self.assertEqual(cancelled.native_diagnostic["cleanup"], "confirmed")
        self.assertEqual(self.children, [])
        self.script(head(), frame(b"D", b"a"), waits=True)
        cancelled = KeyboardInterrupt()
        with (
            mock.patch.object(
                native.NativeHTTPResponse, "_receive_http_head", side_effect=cancelled
            ),
            self.assertRaises(KeyboardInterrupt),
        ):
            self.open()
        self.diagnostic(
            cancelled, stage="native_head", exception_class="other", native_child_status=-9
        )
        with self.open() as response:
            response._role_progress = mock.Mock(side_effect=cancelled)
            with self.assertRaises(KeyboardInterrupt):
                response.read()
            self.assertIs(response._closed, True)

    def test_unexpected_errors_become_closed_failures(self):
        for error in (OSError("secret"), ValueError("secret"), TypeError("secret")):
            for name, action, reason in (
                ("_receive_http_head", lambda response: None, "unavailable"),
                ("_frame", lambda response: response.read(), "protocol"),
            ):
                self.script(head(), waits=True)

                def run(name=name, action=action, error=error):
                    if name == "_receive_http_head":
                        with mock.patch.object(native.NativeHTTPResponse, name, side_effect=error):
                            self.open()
                    with (
                        self.open() as response,
                        mock.patch.object(response, "_frame", side_effect=error),
                    ):
                        action(response)

                failure = self.refused(reason, run)
                self.assertTrue(failure.__suppress_context__)
                self.assertNotIn("secret", str(failure) + str(failure.native_diagnostic))
                self.assertEqual(failure.native_diagnostic["exception_class"], type(error).__name__)


# ============================
# ===== 6/ Retirement =====
# ============================


class RetirementTests(HTTPTestCase):
    def test_an_unfinished_request_is_killed(self):
        files = native_wire.descriptors()
        self.script(head(), frame(b"D", b"a"), waits=True)
        with self.open() as response:
            self.assertIs(response._closed, False)
        self.assertIs(response._closed, True)
        self.assertEqual(self.children[0].returncode, -9)
        self.assertEqual(native_wire.descriptors(), files)

    def test_a_refused_retirement_is_told_and_can_be_retried(self):
        self.script(head(), frame(b"X", b"a"), waits=True)
        response = self.open()
        child = self.children[0]
        refusal = PermissionError("kill")
        with mock.patch.object(child, "kill", side_effect=refusal):
            with self.assertRaises(PermissionError):
                response.read()
        self.diagnostic(
            refusal,
            stage="native_cleanup",
            exception_class="OSError",
            native_child_pid=None,
            native_child_status=None,
            cleanup="unconfirmed",
        )
        self.assertIs(response._closed, False)
        response.close()
        self.assertEqual(child.returncode, -9)

    def test_a_registered_owner_keeps_the_first_failure(self):
        owners = []
        self.script(frame(b"X", b"a")[:3], waits=False)
        refusal = PermissionError("wait")

        def register(owner):
            owners.append(owner)
            return True

        with mock.patch.object(native.subprocess.Popen, "wait", side_effect=refusal):
            error = self.refused("protocol", self.role, register=register)
        self.assertEqual(refusal.native_diagnostic["stage"], "native_cleanup")
        self.assertEqual(error.native_diagnostic["cleanup"], "unconfirmed")
        self.assertEqual(error.native_diagnostic["stage"], "native_first_frame")
        owners[0].close()
        with mock.patch.object(native.subprocess.Popen, "wait", side_effect=refusal):
            with self.assertRaises(PermissionError):
                self.role()
        self.children[-1].wait()

    def test_a_partial_child_stays_owed(self):
        """A constructor that failed proves nothing about its descriptors."""
        owners = []

        def register(owner):
            owners.append(owner)
            return True

        for created, retired in ((False, False), (None, False), (True, True)):

            class Partial(subprocess.Popen):
                def __init__(self, *arguments, created=created, **options):
                    super().__init__(*arguments, **options)
                    self._child_created = created
                    raise OSError("after the child")

            with mock.patch.object(native, "_ROLE_POPEN", Partial):
                error = self.refused("unavailable", self.role, register=register)
            owner = owners[-1]
            self.assertIs(owner._closed, retired)
            self.assertEqual(
                error.native_diagnostic["cleanup"], "confirmed" if retired else "unconfirmed"
            )
            self.assertEqual(error.native_diagnostic["stage"], "native_spawn")
            if not retired:
                self.refused("unavailable", owner.close)
                owner._role_process_complete = True
                owner.close()
            self.assertIsNotNone(owner._process.returncode)

    def test_the_first_observation_of_a_failure_is_kept(self):
        self.script(head(), waits=True)
        with self.open() as response:
            error = native.NativeHTTPError("offline")
            response._observe_failure(error, "first")
            self.assertEqual(error.native_diagnostic["cleanup"], "unconfirmed")
            self.assertIsNone(error.native_diagnostic["native_child_pid"])
            response._observe_failure(error, "second")
            self.assertEqual(error.native_diagnostic["stage"], "first")
            other = native.NativeHTTPError("offline")
            response._observe_failure(other, "third", error)
            self.assertEqual(other.native_diagnostic, error.native_diagnostic)
            self.assertIsNot(other.native_diagnostic, error.native_diagnostic)
            for source, kind in (
                (subprocess.TimeoutExpired("x", 1), "TimeoutExpired"),
                (AttributeError(), "AttributeError"),
                (KeyError(), "other"),
            ):
                failure = native.NativeHTTPError("offline")
                response._observe_failure(failure, "s", source)
                self.assertEqual(failure.native_diagnostic["exception_class"], kind)


# ==========================
# ===== 7/ Route marks =====
# ==========================


class RouteTests(HTTPTestCase):
    FALLBACK = "# native_http_proxy_fallback route=direct reason=%s\n"
    ROUTE = "# native_http_route kind=%s attempt=%s\n"

    def marks(self, errors):
        self.script(head(), terminal(), errors=errors)
        with self.open() as response:
            response.read()
            seen = (response.route_fallback, response.route_kind)
        self.assertEqual((response.route_fallback, response.route_kind), seen)
        return seen

    def test_only_the_markers_of_the_contract_are_read(self):
        lookup = "native_proxy_lookup"
        for errors, seen in (
            ("", (None, None)),
            (self.FALLBACK % lookup, (lookup, None)),
            ("noise\n" + self.FALLBACK % lookup + "more\n", (lookup, None)),
            (self.FALLBACK % "native_secret", (None, None)),
            ("x" + self.FALLBACK % lookup, (None, None)),
            (self.FALLBACK % (lookup + " https://a"), (None, None)),
            (self.ROUTE % ("direct", "1/2") + self.ROUTE % ("socks", "2/2"), (None, "socks")),
            (self.ROUTE % ("ftp", "1/1"), (None, None)),
            (self.FALLBACK % lookup + self.ROUTE % ("http", "1/1"), (lookup, "http")),
            ("." * 4040 + "\n" + self.ROUTE % ("http", "1/1"), (None, "http")),
            ("." * 4096 + "\n" + self.ROUTE % ("http", "1/1"), (None, None)),
        ):
            with self.subTest(errors[-90:]):
                self.assertEqual(self.marks(errors), seen)

    def test_marks_survive_the_retirement(self):
        self.script(
            head(),
            errors=self.FALLBACK % "native_pac_download" + self.ROUTE % ("https", "1/1"),
            waits=True,
        )
        response = self.open()
        response.close()
        self.assertEqual(
            (response.route_fallback, response.route_kind), ("native_pac_download", "https")
        )

    def test_a_failure_names_the_lookup_that_gave_up(self):
        self.script(terminal("connect"), status=74, errors=self.FALLBACK % "native_wpad_discovery")
        error = self.refused("connect", self.open)
        self.assertEqual(error.native_route_fallback, "native_wpad_discovery")
        self.script(terminal("connect"), status=74)
        self.assertFalse(hasattr(self.refused("connect", self.open), "native_route_fallback"))

    def test_an_unreadable_mark_is_no_mark(self):
        self.script(head(), errors=self.ROUTE % ("http", "1/1"), waits=True)
        with self.open() as response:
            for error in (OSError("closed"), ValueError("closed")):
                with mock.patch.object(native.os, "pread", side_effect=error):
                    self.assertIsNone(response.route_fallback)
                    self.assertIsNone(response.route_kind)


if __name__ == "__main__":
    unittest.main()
