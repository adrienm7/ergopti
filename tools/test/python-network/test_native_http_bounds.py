# tools/test/python-network/test_native_http_bounds.py
"""The narrow bounds of the native HTTP receiver, against a scripted worker.

test_native_http.py proves the exchange as a whole. Each case here isolates one
condition: a frame valid but for its tag, a check that must come before an
effect, a byte count at its limit, one observation of a half-retired child.
"""

import io
import json
import os
import sys
import unittest
from pathlib import Path
from types import SimpleNamespace
from unittest import mock

sys.path.insert(0, str(Path(__file__).resolve().parent))

import native_wire  # noqa: E402
import test_native_http as whole  # noqa: E402
from checkout import shared  # noqa: E402
from native_wire import frame, head, terminal  # noqa: E402

native = whole.native
DECLARED = json.loads(
    shared("core/network/data/native_http_failure_stages.json").read_text(encoding="utf-8")
)
STAGES = {stage["code"]: stage["reasons"] for stage in DECLARED["stages"]}


class BoundsTestCase(whole.HTTPTestCase):
    def clock(self):
        time = SimpleNamespace(now=1000.0)
        time.monotonic = lambda: time.now
        self.replace(native, "time", time)
        return time

    def owner(self):
        response = object.__new__(native.NativeHTTPResponse)
        self.addCleanup(response.close)
        return response

    @staticmethod
    def wire(response, timeout=30, **options):
        return response._open_wire(b"{}", ("--role",), timeout, 30, **options)


# ======================
# ===== 1/ Worker =====
# ======================


class DeveloperCloneTests(whole.WorkerIdentityTests):
    """The clone the environment, the app and this file name is one clone."""

    def test_two_of_the_three_names_are_not_enough(self):
        clone, _ = self.clone()
        os.environ["ERGOPTI_DEV_SOURCE_ROOT"] = "/other"
        self.seal({"ErgoptiDevSourceRoot": "/other"})
        self.unavailable("the environment and the app agree on another clone")
        del os.environ["ERGOPTI_DEV_SOURCE_ROOT"]
        self.seal({})
        self.unavailable("neither names a clone")
        self.assertTrue(clone.is_dir())


# =======================
# ===== 2/ Refusals =====
# =======================


class RefusalStageTests(BoundsTestCase):
    def test_each_declared_stage_is_accepted_with_its_reasons_only(self):
        for stage, reasons in STAGES.items():
            for reason in sorted(native.REASONS - {"complete"}):
                if reason not in reasons and len(reasons) == 1 and reason != "offline":
                    continue  # One foreign reason a stage is enough.
                with self.subTest(stage=stage, reason=reason):
                    self.script(terminal(reason, native_refusal_stage=stage), status=74)
                    known = reason in reasons
                    error = self.refused(reason if known else "protocol", self.open)
                    self.assertEqual(
                        error.native_diagnostic["stage"], stage if known else "native_terminal"
                    )

    def test_values_no_table_can_hold(self):
        for value in (
            {"version": 1, "success": False, "reason": []},
            dict(version=1, success=False, reason="proxy", native_refusal_stage=[]),
        ):
            self.script(frame(b"C", value), status=74)
            self.refused("protocol", self.open)


# =====================
# ===== 3/ Frames =====
# =====================


class FrameTests(BoundsTestCase):
    def test_a_valid_content_under_another_tag(self):
        self.script(b"".join((head()[:4], b"X", head()[5:])), terminal())
        self.refused("protocol", self.open)
        disguised = terminal()[:4] + b"D" + terminal()[5:]
        self.script(head(), disguised)
        self.refused("protocol", self.open, method="HEAD")
        self.script(head(200, ("Content-Length", "1")), frame(b"D", b"a"), disguised)
        with self.open() as response:
            self.refused("protocol", response.read)

    def test_a_json_value_that_is_no_object(self):
        for value in (b"null", b"5", b"true", b'"a"'):
            self.script(frame(b"H", value), terminal())
            self.refused("protocol", self.open)

    def test_an_empty_frame_is_read_for_what_it_is(self):
        self.script(head(), frame(b"C"))
        with self.open() as response:
            self.diagnostic(self.refused("protocol", response.read), stage="native_terminal")

    def test_one_byte_after_the_terminal_is_already_too_much(self):
        self.script(head(), terminal(), b"x", waits=True)
        with self.open() as response:
            self.refused("protocol", response.read)

    def test_frames_that_arrive_in_pieces(self):
        real = os.read
        self.script(head(), frame(b"D", b"0123456789"), frame(b"D", b"ab"), terminal())
        with mock.patch.object(native.os, "read", lambda fd, count: real(fd, min(count, 3))):
            with self.open() as response:
                self.assertEqual([response.read() for _ in range(3)], [b"0123456789", b"ab", b""])

    def test_the_length_at_its_limits(self):
        most = str((1 << 63) - 1)
        self.script(head(200, ("Content-Length", "+" + most)), terminal())
        self.open(method="HEAD").close()
        self.script(head(200, ("Content-Length", "9" * 5000)), terminal())
        self.refused("protocol", self.open, method="HEAD")
        self.script(head(200, ("Content-Length", "2")), frame(b"D", b"abc"), terminal())
        with self.open() as response:
            self.refused("protocol", response.read)

    def test_the_smallest_request(self):
        self.script(terminal())
        self.role(b"x")
        self.assertEqual(self.received()[1], b"x")

    def test_a_direct_connection_is_asked_for_by_name(self):
        self.script(head(), terminal())
        native.NativeHTTPResponse(whole.URL, (), idle_timeout=30).close()
        self.assertIs(json.loads(self.received()[1])["direct"], False)

    def test_a_time_over_before_the_worker_starts_is_told_when_it_is_written_to(self):
        time = self.clock()
        worker = self.resolved.return_value

        def slowly():
            time.now += 1000
            return worker

        self.resolved.side_effect = slowly
        error = self.refused("deadline", self.open)
        self.diagnostic(error, stage="native_write")

    def test_an_invalid_duration_is_refused_although_the_worker_answers(self):
        self.script(terminal())
        for options in ({"timeout": 0}, {"timeout": "1"}, {"idle": 0}):
            self.refused("protocol", self.role, **options)
        self.assertEqual(self.children, [])


# ==========================
# ===== 4/ What is left =====
# ==========================


class DeliveryTests(BoundsTestCase):
    def test_what_was_received_is_delivered_in_time_only(self):
        time = self.clock()
        self.script(head(200, ("Content-Length", "3")), frame(b"D", b"abc"), terminal())
        with self.open() as response:
            self.assertEqual(response.read(1), b"a")
            self.assertEqual(response.read(1), b"b", "a complete answer keeps its last bytes")
            time.now += 1000
            self.refused("deadline", response.read)
        time.now = 1000.0
        with self.open() as response:
            self.assertEqual(response.read(), b"abc")
            time.now += 1000
            self.assertEqual(response.read(), b"", "a finished answer has no deadline")


# ==========================
# ===== 5/ Acquisition =====
# ==========================


class AcquisitionTests(BoundsTestCase):
    def test_nothing_follows_a_registration_that_changed_the_owner(self):
        def closed(owner):
            owner._closed = True

        def selected(owner):
            owner._selector = SimpleNamespace(close=lambda: None)

        def occupied(owner):
            owner._process = SimpleNamespace(
                stdin=None, stdout=None, poll=lambda: 0, wait=lambda: 0, returncode=0, pid=1
            )

        for change in (closed, selected, occupied):
            progress = mock.Mock()
            self.refused(
                "protocol",
                self.wire,
                self.owner(),
                register=lambda owner, change=change: change(owner) is None,
                progress=progress,
            )
            progress.assert_not_called()

    def test_each_option_alone_guards_what_is_acquired(self):
        response = self.owner()
        with mock.patch.object(native.selectors, "DefaultSelector") as selector:
            self.refused("protocol", self.wire, response, progress=response.close)
            selector.assert_not_called()
        for name, value in (
            ("register", lambda owner: True),
            ("absolute_deadline", 1e12),
            ("progress", lambda: None),
            ("pre_acquire", lambda: None),
        ):
            with self.subTest(name):
                response = self.owner()
                self.resolved.side_effect = response.close
                self.refused("protocol", self.wire, response, **{name: value})
        self.assertEqual(self.children, [])

    def test_a_progress_that_closes_a_running_exchange(self):
        self.script(waits=True)
        response = self.owner()

        def progress():
            if response._process is not None:
                response.close()

        self.refused("protocol", self.wire, response, progress=progress)
        self.assertEqual(self.children[0].returncode, -9)

    def test_the_child_gets_no_other_descriptor(self):
        worker = Path(self.resolved.return_value)
        text = worker.read_text(encoding="utf-8")
        worker.write_text(text.replace("cat > request", "cat > request; ls /dev/fd > given"))
        self.script(terminal())
        spare = 77
        os.dup2(1, spare, inheritable=True)
        self.addCleanup(os.close, spare)
        for options in ({}, {"register": lambda owner: True}):
            self.wire(self.owner(), **options)
            given = (self.folder / "given").read_text(encoding="ascii").split()
            self.assertIn("0", given)
            self.assertNotIn(str(spare), given)

    def test_no_pipe_can_block_the_owner(self):
        self.script(head(), waits=True)
        real, seen = os.write, []

        def write(descriptor, data):
            seen.append(os.get_blocking(descriptor))
            return real(descriptor, data)

        with mock.patch.object(native.os, "write", write), self.open():
            seen.append(os.get_blocking(self.children[0].stdout.fileno()))
        self.assertEqual(seen, [False, False])
        with mock.patch.object(native.os, "write", side_effect=BlockingIOError):
            self.diagnostic(
                self.refused("deadline", self.role, timeout=0.2),
                stage="native_write",
                native_child_status=-9,
            )

    def test_pipes_that_cannot_be_prepared(self):
        self.script(waits=True)
        with mock.patch.object(native.os, "set_blocking", side_effect=OSError):
            error = self.refused("unavailable", self.open)
        self.diagnostic(
            error, stage="native_pipe_setup", exception_class="OSError", native_child_status=-9
        )

    def test_a_worker_that_never_started_is_no_child(self):
        self.resolved.return_value = str(self.folder / "absent")
        error = self.refused("unavailable", self.open)
        self.children.clear()
        self.diagnostic(error, stage="native_spawn", exception_class="OSError")


class PipeTests(BoundsTestCase):
    def test_a_request_without_any_wait_is_malformed_and_not_late(self):
        self.refused("protocol", self.role, idle=0)

    def test_the_shortest_request_is_sent(self):
        self.script(terminal())
        self.role(b"x")
        self.assertEqual(self.received()[1], b"x")

    def test_the_pipes_hold_nothing_back_and_only_the_answer_is_awaited(self):
        for options in ({}, {"register": lambda owner: True}):
            self.script(terminal())
            response, _ = self.role(**options)
            child = self.children[-1]
            self.assertIsInstance(child.stdin, io.FileIO)
            self.assertIsInstance(child.stdout, io.FileIO)
            awaited = [key.fileobj for key in response._selector.get_map().values()]
            self.assertEqual(awaited, [child.stdout])


# =========================
# ===== 6/ Retirement =====
# =========================


class RetirementTests(BoundsTestCase):
    def test_a_finished_constructor_needs_no_other_proof(self):
        kind = native._ROLE_POPEN

        class Quiet(kind):
            def __init__(self, *arguments, **options):
                super().__init__(*arguments, **options)
                self._child_created = False

        self.script(terminal())
        with mock.patch.object(native, "_ROLE_POPEN", Quiet):
            response = self.owner()
            self.wire(response, register=lambda owner: True)
            response.close()
        self.assertIs(response._closed, True)

    def test_a_cancellation_survives_a_refused_retirement_of_a_registered_owner(self):
        self.script(waits=True)
        cancelled, refusal = KeyboardInterrupt(), PermissionError()
        for options, raised in (({"register": lambda owner: True}, cancelled), ({}, refusal)):
            response = self.owner()
            with mock.patch.object(response, "_frame", side_effect=cancelled, create=True):
                with mock.patch.object(native.subprocess.Popen, "wait", side_effect=refusal):
                    with self.assertRaises((KeyboardInterrupt, PermissionError)) as caught:
                        self.wire(response, **options)
            self.assertIs(caught.exception, raised)

    def test_a_closed_owner_retires_nothing_twice(self):
        self.script(terminal())
        response, _ = self.role()
        response.close()
        response._selector = mock.Mock()
        response.close()
        response._selector.close.assert_not_called()

    def test_an_owner_never_opened_proves_no_retirement(self):
        response = object.__new__(native.NativeHTTPResponse)
        error = native.NativeHTTPError("offline")
        response._observe_failure(error, "native_request")
        self.assertEqual(error.native_diagnostic["cleanup"], "unconfirmed")

    def test_a_child_that_cannot_say_it_was_created_stays_owed(self):
        response = object.__new__(native.NativeHTTPResponse)
        response._closed, response._selector = False, None
        response._process = SimpleNamespace()
        response._role_process_constructor, response._role_process_complete = True, False
        self.refused("unavailable", response.close)
        self.assertIs(response._closed, False)

    def observe(self, terminal_value=None, stage="native_terminal", **process):
        """What is recorded of a closed owner whose child looks like ``process``."""
        response = object.__new__(native.NativeHTTPResponse)
        whole_child = {"stdin": None, "stdout": None, "returncode": 0, "pid": 7}
        response._closed = True
        response._process = SimpleNamespace(**dict(whole_child, **process))
        response._terminal_value = terminal_value
        error = native.NativeHTTPError("offline")
        response._observe_failure(error, stage)
        return error.native_diagnostic

    def test_a_half_retired_child_proves_nothing(self):
        refusal = {"reason": "proxy", "native_refusal_stage": "native_proxy_dictionary"}
        self.assertEqual(
            self.observe(refusal),
            {
                "stage": "native_proxy_dictionary",
                "exception_class": "NativeHTTPError",
                "native_child_pid": 7,
                "native_child_status": 0,
                "native_receipt_reason": "proxy",
                "cleanup": "confirmed",
            },
        )
        still_open = SimpleNamespace(closed=False)
        for process in ({"returncode": None}, {"stdin": still_open}, {"stdout": still_open}):
            self.assertEqual(
                self.observe(refusal, **process),
                {
                    "stage": "native_terminal",
                    "exception_class": "NativeHTTPError",
                    "native_child_pid": None,
                    "native_child_status": None,
                    "native_receipt_reason": None,
                    "cleanup": "unconfirmed",
                },
            )

    def test_only_closed_values_are_recorded(self):
        for pid, shown in ((1, 1), (0, None), (-1, None), ("7", None), (True, None)):
            self.assertEqual(self.observe(pid=pid)["native_child_pid"], shown)
        for reason, shown in (("offline", "offline"), ("secret", None), (5, None), ([], None)):
            self.assertEqual(self.observe({"reason": reason})["native_receipt_reason"], shown)
        for stage in ("secret", [], None):
            seen = self.observe({"reason": "proxy", "native_refusal_stage": stage})
            self.assertEqual(seen["stage"], "native_terminal")


# ======================
# ===== 7/ Marks =====
# ======================


class MarkTests(whole.RouteTests):
    def test_the_marks_at_the_limit_of_what_is_read(self):
        fallback = (self.FALLBACK % "native_proxy_lookup").rstrip("\n")
        route = (self.ROUTE % ("http", "1/1")).rstrip("\n")
        self.assertEqual(self.marks(route), (None, "http"))
        for mark, seen in ((fallback, ("native_proxy_lookup", None)), (route, (None, "http"))):
            noise = "." * (4096 - len(mark) - 1) + "\n"
            self.assertEqual(self.marks(noise + mark), seen)
            self.assertEqual(self.marks("." + noise + mark), (None, None))

    def test_a_mark_among_bytes_that_are_no_text(self):
        noise = "\xe9\xff\n"
        self.assertEqual(
            self.marks(
                noise + self.FALLBACK % "native_proxy_lookup" + self.ROUTE % ("http", "1/1")
            ),
            ("native_proxy_lookup", "http"),
        )


def load_tests(loader, _tests, _pattern):
    """Only this file's cases: the inherited ones already run in their own file."""
    suite = unittest.TestSuite()
    for case in list(globals().values()):
        if isinstance(case, type) and case.__module__ == __name__:
            own = [name for name in vars(case) if name.startswith("test_")]
            suite.addTests(case(name) for name in sorted(own))
    return suite


if __name__ == "__main__":
    unittest.main()
