# ai/tests/macos/unit/python/test_suspended_image_protocol_mutation.py
"""The guardian's receipt grammar: which line is accepted, when, and its effect."""

import sys
import unittest
from pathlib import Path
from types import SimpleNamespace

sys.path.insert(0, str(Path(__file__).resolve().parent))
try:
    from suspended_image_host import GUARDIAN_PID, NONCE, SERVER_PID, Host
finally:
    sys.path.pop(0)

RELAY = {"relay_upstream": "http://proxy.example:8080"}
LISTENER = {"listener_event": True}
LOGS = {"log_directory": "/logs"}
TOKEN = "0123456789abcdef" * 4
BOUND = "LISTENER_BOUND " + NONCE
CLOSED = "OUTGOING_CLOSED 0"
RETIRED = "RETIRED 143 1 1 0 0 0 0"
INT32 = 2**31 - 1
UINT32 = 2**32 - 1
UINT64 = 2**64 - 1


class ProtocolCase(unittest.TestCase):
    def owner(self, *lines, bootstrap=False, user=None, **request):
        """An owner that already accepted the given lines."""
        self.host = Host(self)
        if user is not None:
            self.host.os.geteuid = lambda: user
        fake = SimpleNamespace(bind_operation=lambda operation: None) if bootstrap else None
        owner = self.host.build(bootstrap=fake, **request)
        owner.process = SimpleNamespace(pid=GUARDIAN_PID, returncode=None)
        for line in lines:
            self.feed(owner, line)
        return owner

    def feed(self, owner, line):
        line = self.host.ready() if line == "READY" else line
        owner._parse(b"V1 " + line.encode())

    def view(self, owner):
        """Everything the lines can change, apart from the refusal itself."""
        receipt = owner.public_receipt()
        del receipt["protocol_debt"]
        return receipt, owner.listener, owner.listener_bound, owner.relay

    def accepts(self, owner, line, **changes):
        before = owner.public_receipt()
        self.feed(owner, line)
        self.assertEqual(owner.public_receipt(), {**before, **changes})

    def refuses(self, owner, line, *, cause="protocol"):
        """A refused line changes no fact and leaves a permanent protocol debt."""
        before = self.view(owner)
        with self.assertRaises(self.host.module.ImageRefusal) as caught:
            if isinstance(line, bytes):
                owner._parse(line)
            else:
                self.feed(owner, line)
        self.assertEqual(str(caught.exception), "protocol")
        self.assertEqual(self.view(owner), before)
        self.assertTrue(owner.public_receipt()["protocol_debt"])
        self.assertIs(owner._failure, caught.exception)
        self.assertIsNotNone(caught.exception.__cause__)
        if isinstance(caught.exception.__cause__, self.host.module.ImageRefusal):
            self.assertEqual(str(caught.exception.__cause__), cause)

    def retiring(self, owner):
        """Retirement has begun exactly when a source recheck is refused for state."""
        try:
            owner.recheck_source()
        except self.host.module.ImageRefusal as error:
            self.assertEqual(str(error), "state")
            return True
        return False


# ===========================
# ===========================
# ======= 1/ Framing =======
# ===========================
# ===========================


class Framing(ProtocolCase):
    def test_malformed_lines_are_refused(self):
        lines = (
            b"",
            b"V1",
            b"V2 ACTIVE",
            b"ACTIVE",
            b"V1 ACTIVE ",
            b"V1  ACTIVE",
            b"V1 ACTIVE extra",
            b"V1 active",
            b"V1 UNKNOWN 0",
            "V1 ACTIVÉ".encode(),
            b"V1 \xff",
        )
        for line in lines:
            with self.subTest(line=line):
                self.refuses(self.owner("READY"), line)

    def test_every_role_has_one_exact_arity(self):
        options = {**RELAY, **LISTENER, **LOGS, "bootstrap": True}
        unproven = (
            "RELAY 1 " + TOKEN,
            "RELAY_REFUSED relay_unavailable",
            "REFUSED 0",
            "RELAY_CLOSED 0",
            "PENDING 0",
            CLOSED,
            "BOOTSTRAP_CLOSED 0",
            "LOGS_CLOSED 0",
        )
        for line in unproven:
            with self.subTest(line=line):
                self.refuses(self.owner(**options), line + " 0")
                self.refuses(self.owner(**options), line.rpartition(" ")[0])
                self.owner(line, **options)
        self.refuses(self.owner("READY", "ACTIVE", **LISTENER), BOUND + " 0")
        self.refuses(self.owner(), "READY 0")
        owner = self.owner()
        self.refuses(owner, self.host.ready() + " 0")
        self.refuses(self.owner(CLOSED), RETIRED + " 0")
        self.refuses(self.owner(CLOSED), RETIRED[:-2])

    def test_a_matching_arity_never_stands_in_for_the_role(self):
        owner = self.owner()
        self.refuses(owner, self.host.ready().replace("IMAGE_READY", "UNKNOWN"))
        self.refuses(self.owner(**RELAY), "UNKNOWN 1 " + TOKEN)
        self.refuses(self.owner(CLOSED), RETIRED.replace("RETIRED", "UNKNOWN"))

    def test_an_empty_field_never_matches_an_empty_nonce(self):
        owner = self.owner("READY", "ACTIVE", session_path="/s/daemon-.json", **LISTENER)
        self.refuses(owner, "LISTENER_BOUND ")

    def test_nothing_follows_a_final_line(self):
        self.refuses(self.owner(CLOSED, RETIRED), "PENDING 0")
        self.refuses(self.owner("REFUSED 5"), "PENDING 0")
        self.refuses(self.owner("REFUSED 5"), "REFUSED 5")
        self.refuses(self.owner(CLOSED, RETIRED), RETIRED)


# ==============================
# ==============================
# ======= 2/ Admission =======
# ==============================
# ==============================


class Admission(ProtocolCase):
    def test_image_proof_records_the_exact_child(self):
        owner = self.owner()
        user = self.host.os.geteuid()
        self.accepts(owner, "READY", image_ready=True)
        self.assertEqual(
            owner.listener,
            {
                "pid": SERVER_PID,
                "uid": user,
                "start_seconds": "123",
                "start_microseconds": "456",
                "device": "1",
                "inode": "77",
            },
        )
        self.assertFalse(self.retiring(owner))

    def test_image_proof_accepts_each_numeric_limit(self):
        limits = {
            "pid": INT32,
            "uid": UINT32,
            "seconds": UINT64,
            "microseconds": 999999,
            "device": UINT32,
            "inode": UINT64,
        }
        request = {"device": str(UINT32), "inode": str(UINT64)}
        owner = self.owner(user=UINT32, **request)
        self.feed(owner, self.host.ready(**limits))
        self.assertEqual(owner.listener["pid"], INT32)
        self.assertEqual(owner.listener["uid"], UINT32)
        for name, limit in limits.items():
            with self.subTest(name=name):
                request = {"device": str(UINT32), "inode": str(UINT64)}
                if name in request:
                    request[name] = str(limit + 1)
                owner = self.owner(user=UINT32 + (name == "uid"), **request)
                line = self.host.ready(**{**limits, name: limit + 1})
                self.refuses(owner, line)

    def test_only_process_and_inode_must_be_positive(self):
        zeros = {"uid": 0, "seconds": 0, "microseconds": 0, "device": 0}
        owner = self.owner(user=0, device="0")
        self.feed(owner, self.host.ready(**zeros))
        self.assertTrue(owner.image_ready)
        self.refuses(self.owner(), "IMAGE_READY 0 0 0 0 1 77")
        self.refuses(self.owner(user=0, inode="0"), "IMAGE_READY 5 0 0 0 1 0")

    def test_a_foreign_image_is_refused_for_its_source(self):
        for changes in ({"uid": 6}, {"device": 2}, {"inode": 78}, {"pid": GUARDIAN_PID}):
            with self.subTest(changes=changes):
                owner = self.owner(user=5)
                self.refuses(owner, self.host.ready(**changes), cause="source")

    def test_image_and_activation_happen_once_in_order(self):
        self.refuses(self.owner("READY"), "READY")
        self.refuses(self.owner("READY", "ACTIVE"), "READY")
        self.refuses(self.owner("PENDING 0"), "READY")
        self.refuses(self.owner(), "ACTIVE")
        self.refuses(self.owner("READY", "ACTIVE"), "ACTIVE")
        self.refuses(self.owner("READY", "PENDING 0"), "ACTIVE")
        owner = self.owner("READY")
        self.accepts(owner, "ACTIVE", active=True)
        self.assertFalse(self.retiring(owner))

    def test_refusal_is_final_and_only_precedes_the_image(self):
        owner = self.owner()
        self.accepts(owner, "REFUSED 116", refused=116)
        self.assertEqual(str(owner._failure), "admission")
        self.assertTrue(self.retiring(owner))
        owner._failure = None
        self.assertTrue(self.retiring(owner))
        self.refuses(self.owner("READY"), "REFUSED 116")


class ListenerBound(ProtocolCase):
    def test_the_named_session_is_bound_before_the_startup_deadline(self):
        owner = self.owner("READY", "ACTIVE", **LISTENER)
        self.host.now = 1002.9
        self.feed(owner, BOUND)
        self.assertTrue(owner.listener_bound)
        self.refuses(owner, BOUND)

    def test_a_late_event_is_consumed_without_granting_readiness(self):
        owner = self.owner("READY", "ACTIVE", **LISTENER)
        self.host.now = 1003.0
        self.feed(owner, BOUND)
        self.assertFalse(owner.listener_bound)
        self.assertFalse(owner.public_receipt()["protocol_debt"])
        self.refuses(owner, BOUND)

    def test_unrequested_early_late_or_foreign_events_are_refused(self):
        self.refuses(self.owner("READY", "ACTIVE"), BOUND)
        self.refuses(self.owner("READY", "ACTIVE", listener_event=1), BOUND)
        self.refuses(self.owner("READY", **LISTENER), BOUND)
        self.refuses(self.owner("READY", "ACTIVE", "PENDING 0", **LISTENER), BOUND)
        for nonce in ("f" * 32, "daemon-" + NONCE, NONCE + ".json"):
            self.refuses(self.owner("READY", "ACTIVE", **LISTENER), "LISTENER_BOUND " + nonce)


# ===========================
# ===========================
# ======= 3/ Relay =======
# ===========================
# ===========================


class Relay(ProtocolCase):
    def test_route_carries_a_bounded_port_and_token(self):
        for port in (1, 65535):
            owner = self.owner(**RELAY)
            self.feed(owner, f"RELAY {port} {TOKEN}")
            self.assertEqual(owner.relay, ("route", port, TOKEN))
            self.assertFalse(self.retiring(owner))
        for port in (0, 65536):
            self.refuses(self.owner(**RELAY), f"RELAY {port} {TOKEN}")
        for token in (TOKEN[1:], TOKEN + "0", TOKEN.upper(), "g" * 64):
            self.refuses(self.owner(**RELAY), "RELAY 1 " + token)

    def test_refusal_names_one_known_reason(self):
        for reason in ("relay_listen_failed", "relay_unavailable"):
            owner = self.owner(**RELAY)
            self.feed(owner, "RELAY_REFUSED " + reason)
            self.assertEqual(owner.relay, ("refused", reason))
            self.assertFalse(self.retiring(owner))
        self.refuses(self.owner(**RELAY), "RELAY_REFUSED other")

    def test_the_answer_is_requested_unique_and_before_the_image(self):
        for line in ("RELAY 1 " + TOKEN, "RELAY_REFUSED relay_unavailable"):
            self.refuses(self.owner(), line)
            self.refuses(self.owner("RELAY 2 " + TOKEN, **RELAY), line)
            self.refuses(self.owner("RELAY_REFUSED relay_listen_failed", **RELAY), line)
            self.refuses(self.owner("READY", **RELAY), line)


# =============================
# =============================
# ======= 4/ Retirement =======
# =============================
# =============================


class Retirement(ProtocolCase):
    def test_closures_record_a_bounded_errno_once_and_start_retirement(self):
        cases = (
            (CLOSED, "outgoing_close_errno", {}),
            ("RELAY_CLOSED 0", "relay_close_errno", RELAY),
            ("LOGS_CLOSED 0", "log_write_errno", LOGS),
            ("BOOTSTRAP_CLOSED 0", "bootstrap_close_errno", {"bootstrap": True}),
        )
        for line, name, options in cases:
            role = line.partition(" ")[0]
            with self.subTest(role=role):
                for value in (0, INT32):
                    owner = self.owner(**options)
                    self.accepts(owner, f"{role} {value}", **{name: value})
                    self.assertTrue(self.retiring(owner))
                    self.refuses(owner, line)
                self.refuses(self.owner(**options), f"{role} {INT32 + 1}")
                if options:
                    self.refuses(self.owner(), line)

    def test_log_result_is_readable_on_its_own(self):
        owner = self.owner(**LOGS)
        self.assertIsNone(owner.log_write_errno)
        self.feed(owner, "LOGS_CLOSED 28")
        self.assertEqual(owner.log_write_errno, 28)

    def test_pending_only_starts_retirement(self):
        for value in (0, INT32):
            owner = self.owner()
            self.accepts(owner, f"PENDING {value}")
            self.assertTrue(self.retiring(owner))
            self.accepts(owner, "PENDING 1")
        self.refuses(self.owner(), f"PENDING {INT32 + 1}")
        self.refuses(self.owner(), "REFUSED " + str(INT32 + 1))
        self.assertEqual(self.owner(f"REFUSED {INT32}")._refused, INT32)

    def test_retired_records_status_and_every_close(self):
        owner = self.owner(CLOSED)
        self.accepts(
            owner,
            f"RETIRED 255 1 1 0 0 7 {INT32}",
            native_retired=True,
            owned_close_errnos=[0, 7, INT32],
        )
        self.assertEqual(owner._retired, (255, (0, 7, INT32)))

    def test_retired_starts_retirement_by_itself(self):
        owner = self.owner(CLOSED)
        owner._retirement_started = False
        self.feed(owner, RETIRED)
        self.assertTrue(self.retiring(owner))

    def test_incomplete_or_out_of_range_retirement_is_refused(self):
        for line in (
            "RETIRED 256 1 1 0 0 0 0",
            "RETIRED 0 0 1 0 0 0 0",
            "RETIRED 0 1 0 0 0 0 0",
            "RETIRED 0 1 1 1 0 0 0",
            f"RETIRED 0 1 1 0 {INT32 + 1} 0 0",
            f"RETIRED 0 1 1 0 0 0 {INT32 + 1}",
        ):
            with self.subTest(line=line):
                self.refuses(self.owner(CLOSED), line)

    def test_retired_requires_every_requested_closure(self):
        self.refuses(self.owner(), RETIRED)
        cases = (
            ("BOOTSTRAP_CLOSED 0", {"bootstrap": True}),
            ("LOGS_CLOSED 0", LOGS),
            ("RELAY_CLOSED 0", RELAY),
        )
        for line, options in cases:
            with self.subTest(line=line):
                self.refuses(self.owner(CLOSED, **options), RETIRED)
                self.refuses(self.owner(line, **options), RETIRED)
                owner = self.owner(CLOSED, line, **options)
                self.feed(owner, RETIRED)
                self.assertTrue(owner.public_receipt()["native_retired"])


if __name__ == "__main__":
    unittest.main()
