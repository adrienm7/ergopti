# ai/tests/macos/unit/python/test_suspended_image_owner_mutation.py
"""The guardian owner: admission order, source rechecks and startup."""

import json
import os
import sys
import unittest
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
try:
    from suspended_image_cases import RELAY, ROUTE, OwnerCase
    from suspended_image_host import NONCE, OUTGOING, Host
finally:
    sys.path.pop(0)


# ================================
# ======= 1/ Construction =======
# ================================
# ================================


class Construction(OwnerCase):
    def test_registers_first_then_binds_every_resource(self):
        bootstrap = self.bootstrap()
        owner = self.host.build(bootstrap=bootstrap)
        self.assertEqual(
            self.host.events, ["register", "session.bind", "outgoing.bind", "bootstrap.bind"]
        )
        for resource in (self.host.session, self.host.outgoing, bootstrap):
            self.assertIs(resource.operation, owner)

    def test_a_new_owner_has_proven_nothing(self):
        owner = self.host.build()
        expected = {
            "image_ready": False,
            "active": False,
            "physically_retired": False,
            "native_retired": False,
            "refused": None,
            "outgoing_close_errno": None,
            "owned_close_errnos": None,
            "guardian_status": None,
            "protocol_debt": False,
        }
        self.assertEqual(owner.public_receipt(), expected)
        self.assertIs(owner.listener_bound, False)
        self.assertIsNone(owner.process)
        self.assertIsNone(owner.listener)
        self.assertIsNone(owner.relay)
        full = self.host.build(bootstrap=self.bootstrap(), log_directory="/logs", **RELAY)
        self.assertEqual(
            full.public_receipt(),
            {
                **expected,
                "log_write_errno": None,
                "bootstrap_close_errno": None,
                "relay_close_errno": None,
            },
        )

    def test_startup_deadline_is_the_requested_milliseconds(self):
        owner = self.host.build(remaining_ms=1500)
        self.host.now = 1001.4375
        owner.progress()
        self.host.now = 1001.5
        self.refuses("deadline", owner.progress)

    def test_default_guardian_is_acquired_from_the_sibling_module(self):
        owner = self.host.build(outgoing=False)
        guardian = owner._default_guardian
        self.assertEqual(guardian.launcher, "/launcher")
        self.assertEqual(guardian.progress, owner.progress)
        self.assertEqual(guardian.events, [("bind", owner)])
        self.assertIsNone(self.host.build()._default_guardian)

    def test_a_guardian_lost_during_acquisition_stays_registered(self):
        self.refuses("deadline", self.host.build, outgoing=False, remaining_ms=0)
        self.assertEqual(self.host.owner._default_guardian.launcher, "/launcher")

    def test_default_guardian_admits_no_outgoing_override(self):
        for name, value in OUTGOING.items():
            self.refuses("source", self.host.build, outgoing=False, **{name: value})
            self.assertIsNone(self.host.owner._default_guardian)


# ==================================
# ==================================
# ======= 2/ Source Recheck =======
# ==================================
# ==================================


class Recheck(OwnerCase):
    def test_checks_source_then_every_resource(self):
        owner = self.host.build(bootstrap=self.bootstrap(port="5"), port="5")
        self.host.events.clear()
        owner.recheck_source()
        self.assertEqual(self.host.events, ["source", "outgoing.fields", "bootstrap.fields"])
        self.assertEqual(self.host.outgoing.progress, owner.progress)
        owner = self.host.build(outgoing=False)
        owner._default_guardian.events.clear()
        owner.recheck_source()
        self.assertEqual(owner._default_guardian.events, [("validate",)])

    def test_changed_worker_or_bootstrap_is_refused(self):
        for name in OUTGOING:
            owner = self.host.build(**{name: "changed"})
            self.refuses("source", owner.recheck_source)
        owner = self.host.build(bootstrap=self.bootstrap(port="5"), port="6")
        self.refuses("source", owner.recheck_source)
        owner = self.host.build(bootstrap=self.bootstrap(port="5"))
        self.refuses("source", owner.recheck_source)

    def test_failure_debt_or_retirement_refuses_before_the_source(self):
        for name, value in (
            ("_retirement_started", True),
            ("_failure", RuntimeError()),
            ("_protocol_debt", True),
        ):
            owner = self.host.build()
            self.host.events.clear()
            setattr(owner, name, value)
            self.refuses("state", owner.recheck_source)
            self.assertEqual(self.host.events, [])

    def test_deadline_is_checked_on_both_sides(self):
        def expire():
            self.host.now = 1003.0

        owner = self.host.build()
        self.host.events.clear()
        expire()
        self.refuses("deadline", owner.recheck_source)
        self.assertEqual(self.host.events, [])
        self.host.now = 1000.0
        bootstrap = self.bootstrap()
        owner = self.host.build(bootstrap=bootstrap)
        bootstrap.fields = lambda: expire() or {}
        self.refuses("deadline", owner.recheck_source)


# ==========================
# ==========================
# ======= 3/ Startup =======
# ==========================
# ==========================


class Startup(OwnerCase):
    def test_secrets_follow_the_image_proof_and_precede_activation(self):
        owner = self.host.started(bootstrap=self.bootstrap())
        recheck = ["source", "outgoing.fields", "bootstrap.fields"]
        self.assertEqual(
            self.host.events[4:],
            recheck
            + ["session.validate", "spawn", 'line:{"remain']
            + recheck
            + [("session.release", True, False), ("bootstrap.release", True, False)]
            + ["line:ACTIVATE"],
        )
        self.assertTrue(owner.active)

    def test_guardian_is_spawned_with_a_fixed_command_and_private_pipes(self):
        self.host.started()
        pipe = self.host.module.subprocess.PIPE
        self.assertEqual(
            self.host.spawned,
            [
                (
                    ["/launcher", "--owned-suspended-image-guardian"],
                    {
                        "stdin": pipe,
                        "stdout": pipe,
                        "stderr": pipe,
                        "bufsize": 0,
                        "env": {"PATH": "/usr/bin:/bin:/usr/sbin:/sbin"},
                    },
                )
            ],
        )
        for stream in self.host.process.streams:
            self.assertFalse(os.get_blocking(stream.fileno()))

    def test_request_is_one_compact_line_with_the_time_left(self):
        def elapse():
            self.host.now += 0.75

        self.host.session.on_validate = elapse
        self.host.started()
        expected = {
            "remaining_ms": 2250,
            "device": "1",
            "inode": "77",
            "session_path": f"/sessions/daemon-{NONCE}.json",
            **OUTGOING,
        }
        wire = json.dumps(expected, separators=(",", ":")).encode() + b"\n"
        self.assertEqual(self.host.writes, [wire, b"ACTIVATE\n"])

    def test_time_left_never_falls_below_one_millisecond(self):
        for now, refused in ((1002.9995, False), (1010.0, True)):
            host = self.host = Host(self)

            def elapse(host=host, now=now):
                host.now = now

            host.session.on_validate = elapse
            if refused:
                self.refuses("deadline", host.started)
                self.assertEqual(host.spawned, [])
                self.assertEqual(host.owner.request["remaining_ms"], 1)
                self.assertTrue(host.owner.settle())
            else:
                host.started()
                self.assertEqual(json.loads(host.writes[0])["remaining_ms"], 1)

    def test_request_line_is_bounded_at_65537_bytes(self):
        for excess in (0, 1):
            host = self.host = Host(self)
            owner = host.build(padding="")
            size = len(json.dumps(owner.request, separators=(",", ":"))) + 1
            owner.request["padding"] = "x" * (65537 + excess - size)
            host.script()
            if excess:
                self.refuses("protocol", owner.start)
                self.assertEqual(host.spawned, [])
            else:
                owner.start()
                self.assertEqual(len(host.writes[0]), 65537)

    def test_partial_and_blocked_writes_resume_at_the_exact_byte(self):
        self.host.write_script = [5, BlockingIOError(), 1]
        self.host.started()
        whole = self.host.writes[0]
        self.assertEqual(self.host.writes, [whole, whole[5:], whole[5:], whole[6:], b"ACTIVATE\n"])
        # The refused write waited once; every later wait found an answer.
        self.assertEqual(self.host.now, 1000.05)

    def test_a_pipe_that_accepts_nothing_is_a_protocol_failure(self):
        self.host.write_script = [0]
        self.refuses("protocol", self.host.started)
        self.assertEqual(len(self.host.writes), 1)

    def test_no_byte_is_sent_at_the_deadline(self):
        owner = self.host.build()
        self.host.script()

        def late_spawn(descriptor, blocking):
            os.set_blocking(descriptor, blocking)
            self.host.now = 1003.0

        self.host.os.set_blocking = late_spawn
        self.refuses("deadline", owner.start)
        self.assertEqual(self.host.writes, [])

    def test_requested_relay_must_be_answered_before_any_secret(self):
        self.refuses("protocol", self.host.started, **RELAY)
        self.assertNotIn(("session.release", True, False), self.host.events)
        self.host = Host(self)
        owner = self.host.started(before=(ROUTE,), **RELAY)
        self.assertEqual(owner.relay[:2], ("route", 40123))

    def test_source_change_after_the_image_withholds_every_secret(self):
        checks = []

        def source():
            checks.append(None)
            if len(checks) == 2:
                raise LookupError("source changed")

        with self.assertRaises(LookupError):
            self.host.started(source_check=source)
        self.assertNotIn(("session.release", True, False), self.host.events)
        self.assertEqual(len(self.host.writes), 1)

    def test_refused_admission_surfaces_its_own_reason(self):
        owner = self.host.build()
        self.host.script()
        self.host.replies["request"] = lambda: self.host.say("REFUSED 116")
        self.refuses("admission", owner.start)

    def test_silence_ends_exactly_at_the_startup_deadline(self):
        owner = self.host.build(remaining_ms=125)
        self.refuses("deadline", owner.start)
        self.assertEqual(self.host.now, 1000.125)
        self.assertEqual(
            [round(value, 6) for value in self.host.select_timeouts], [0.05, 0.05, 0.025]
        )

    def test_closed_receipts_end_the_wait_but_closed_diagnostics_do_not(self):
        owner = self.host.build()
        self.host.replies["request"] = self.host.end
        self.refuses("protocol", owner.start)
        self.assertEqual(self.host.now, 1000.0)
        self.host = Host(self)
        owner = self.host.build()
        self.host.script()

        def close_diagnostics():
            self.host.descriptors.remove(self.host.stderr)
            os.close(self.host.stderr)

        self.host.replies["request"] = close_diagnostics
        self.refuses("deadline", owner.start)


class WaitListener(OwnerCase):
    def bound(self, *lines, **request):
        owner = self.host.started(**request)
        if lines:
            self.host.say(*lines)
        return owner

    def test_returns_once_the_listener_is_bound(self):
        owner = self.bound("LISTENER_BOUND " + NONCE, listener_event=True)
        self.host.events.clear()
        owner.wait_listener_bound()
        self.assertTrue(owner.listener_bound)
        self.assertEqual(self.host.events, ["source", "outgoing.fields"] * 2)

    def test_needs_a_requested_event_and_an_active_server(self):
        for options in ({}, {"listener_event": 1}):
            self.host = Host(self)
            owner = self.bound("PENDING 0", **options)
            self.refuses("state", owner.wait_listener_bound)
            self.assertEqual(owner._buffers["stdout"], b"")
            self.assertFalse(owner._retirement_started)
        self.host = Host(self)
        owner = self.host.build(listener_event=True)
        self.host.events.clear()
        self.refuses("state", owner.wait_listener_bound)
        self.assertEqual(self.host.events, [])

    def test_silence_or_retirement_is_never_readiness(self):
        self.refuses("deadline", self.bound(listener_event=True).wait_listener_bound)
        self.host = Host(self)
        owner = self.bound("LISTENER_BOUND " + NONCE, "PENDING 0", listener_event=True)
        self.refuses("state", owner.wait_listener_bound)

    def test_a_state_lost_during_the_last_recheck_is_refused(self):
        for name, value in (
            ("_retirement_started", True),
            ("active", False),
            ("physically_retired", True),
        ):
            self.host = Host(self)
            checks = []

            def source(name=name, value=value, checks=checks):
                checks.append(None)
                if len(checks) == 4:
                    setattr(self.host.owner, name, value)

            owner = self.bound("LISTENER_BOUND " + NONCE, listener_event=True, source_check=source)
            self.refuses("state", owner.wait_listener_bound)
            self.assertEqual(len(checks), 4)


# ========================


if __name__ == "__main__":
    unittest.main()
