# tools/diagnostics/macos/update/tests/macos_brew_archive_acceptance_marker_mutation_test.py
"""Pin the parsers of the native AppleEvent failure lines."""

import unittest
import json

import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

import macos_brew_archive_acceptance as probe
from macos_brew_archive_acceptance_mutation_support import INT32, Temporary, sender


class MarkerTests(Temporary):
    def lines(self, packet=None, status=None):
        packet = packet or sender()
        status = packet["send_status"] if status is None else status
        return (
            f"Owned AppleEvent outcome admission failed: {status}\n"
            "Owned AppleEvent sender diagnostic: "
            + json.dumps(packet, separators=(",", ":"))
            + "\n"
        )

    def test_the_two_line_marker(self):
        self.assertEqual(probe._appleevent_sender_diagnostic(self.lines()), sender())
        parse = probe._appleevent_sender_diagnostic
        self.refuses("capture is unavailable", parse, None)
        self.refuses("capture is unavailable", parse, "x" * 4097)
        self.refuses("unclassified", parse, "x" * 4096)
        first, second = self.lines().splitlines(keepends=True)
        self.refuses("failure marker", parse, first)
        self.refuses("failure marker", parse, "noise\n" + second)
        self.refuses("reply marker", parse, first + "x" + second)
        self.refuses("reply marker", parse, first + second[:-1])
        long = second[:-1] + " " * (512 - len(second)) + "\n"
        self.assertEqual(len(long), 512)
        self.refuses("reply marker", parse, first + long)
        self.assertEqual(parse(first + second[:-1] + " " * (511 - len(second)) + "\n"), sender())
        self.refuses("markers differ", parse, self.lines(status=1))
        duplicated = second.replace("{", '{"schema":1,', 1)
        self.refuses("Duplicate", parse, first + duplicated)


class SenderFactTests(Temporary):
    def fact(
        self,
        phase="consent-status",
        send="-600",
        read="unobserved",
        length="unobserved",
        match="unobserved",
        error_read="unobserved",
        error_length="unobserved",
        error_value="unobserved",
    ):
        return probe.appleevent_sender_fact(
            "Owned AppleEvent outcome admission failed: "
            f"phase={phase}, send={send}, read={read}, length={length}, match={match}, "
            f"error_read={error_read}, error_length={error_length}, error_value={error_value}\n"
        )

    REPLY = dict(send="0", read="0", length="36", match="1", error_read="-1", phase="reply-match")

    def test_admitted_facts_are_exact(self):
        self.assertEqual(
            self.fact(),
            {
                "phase": "consent-status",
                "send_osstatus": -600,
                "reply_read_osstatus": None,
                "reply_length": None,
                "reply_match": None,
                "error_read_osstatus": None,
                "error_length": None,
                "error_number": None,
            },
        )
        self.assertEqual(self.fact(**self.REPLY)["reply_match"], True)
        self.assertEqual(self.fact(**{**self.REPLY, "match": "0"})["reply_match"], False)
        reply = {**self.REPLY, "error_read": "0", "error_length": "4", "error_value": "-1708"}
        self.assertEqual(self.fact(**reply)["error_number"], -1708)
        self.assertTrue(
            self.fact(**{**reply, "error_length": "outside-bound", "error_value": "unobserved"})
        )
        self.assertTrue(self.fact(**{**reply, "error_length": "4096", "error_value": "unobserved"}))
        self.assertTrue(self.fact(**{**reply, "error_length": "0", "error_value": "unobserved"}))

    def test_integer_and_length_bounds(self):
        self.assertTrue(self.fact(send=str(-INT32)))
        self.assertTrue(self.fact(send=str(INT32 - 1)))
        for bad in (str(-INT32 - 1), str(INT32), "-0600", "+1", "x"):
            self.assertEqual(self.fact(send=bad), {}, bad)
        base = {**self.REPLY, "phase": "reply-length"}
        base.pop("match")
        self.assertEqual(self.fact(**{**base, "length": "4096"})["reply_length"], 4096)
        self.assertEqual(self.fact(**{**base, "length": "0"})["reply_length"], 0)
        self.assertEqual(
            self.fact(**{**base, "length": "outside-bound"})["reply_length"], "outside-bound"
        )
        for bad in ("-1", "4097", "036", "36", "unobserved"):
            self.assertEqual(self.fact(**{**base, "length": bad}), {}, bad)

    def test_error_parameter_rules(self):
        self.assertEqual(self.fact(error_read="0"), {})
        self.assertEqual(self.fact(error_length="4"), {})
        self.assertEqual(self.fact(error_value="1"), {})
        self.assertEqual(self.fact(**{**self.REPLY, "error_read": "unobserved"}), {})
        self.assertEqual(self.fact(**{**self.REPLY, "error_length": "4"}), {})
        self.assertEqual(self.fact(**{**self.REPLY, "error_value": "1"}), {})
        read = {**self.REPLY, "error_read": "0"}
        self.assertEqual(self.fact(**read), {})
        self.assertEqual(self.fact(**{**read, "error_length": "4"}), {})
        self.assertEqual(self.fact(**{**read, "error_length": "3", "error_value": "1"}), {})

    def test_phase_admission(self):
        for send in ("0", "-1744"):
            self.assertEqual(
                self.fact(send=send, **({"error_read": "-1"} if send == "0" else {})), {}
            )
        self.assertTrue(self.fact(send="-1743"))
        for send in ("-600", "-1742", "-1743"):
            self.assertEqual(self.fact(phase="denied-status", send=send), {})
        self.assertTrue(self.fact(phase="denied-status", send="-1744"))
        for observed in ({"read": "1"}, {"length": "1"}, {"match": "1"}):
            self.assertEqual(self.fact(**observed), {}, observed)
            self.assertEqual(self.fact(phase="denied-status", send="-1", **observed), {}, observed)
        reading = dict(phase="reply-read", send="0", read="-1", error_read="-1")
        self.assertTrue(self.fact(**reading))
        for changes in (
            {"read": "0"},
            {"read": "unobserved"},
            {"length": "1"},
            {"match": "1"},
            {"send": "-1", "error_read": "unobserved"},
        ):
            self.assertEqual(self.fact(**{**reading, **changes}), {}, changes)
        length = dict(phase="reply-length", send="0", read="0", length="35", error_read="-1")
        self.assertTrue(self.fact(**length))
        for changes in ({"read": "1"}, {"match": "1"}, {"send": "-1", "error_read": "unobserved"}):
            self.assertEqual(self.fact(**{**length, **changes}), {}, changes)
        for changes in (
            {"read": "1"},
            {"length": "35"},
            {"match": "unobserved"},
            {"send": "-1", "error_read": "unobserved"},
        ):
            self.assertEqual(self.fact(**{**self.REPLY, **changes}), {}, changes)
        self.assertEqual(self.fact(phase="other"), {})

    def test_line_framing(self):
        good = (
            "Owned AppleEvent outcome admission failed: phase=consent-status, send=-600, "
            "read=unobserved, length=unobserved, match=unobserved, error_read=unobserved, "
            "error_length=unobserved, error_value=unobserved\n"
        )
        self.assertTrue(probe.appleevent_sender_fact(good))
        for bad in (
            None,
            good[:-1],
            "x" + good,
            good.replace("read=unobserved", "raed=unobserved", 1),
            good.replace("\n", ", extra=1\n"),
            good.replace("consent-status", "consent-statusé"),
            good.replace("match=unobserved", "match=2"),
            good[:-1] + " " * 300 + "\n",
        ):
            self.assertEqual(probe.appleevent_sender_fact(bad), {}, bad)

    def test_marker_snapshot(self):
        line = (
            "Owned AppleEvent outcome admission failed: phase=reply-length, send=0, read=0, "
            "length=1, match=unobserved, error_read=-1, error_length=unobserved, error_value=unobserved"
        )
        for snapshot in ("absent", "conforming", "invalid", "unavailable"):
            facts = probe.appleevent_sender_marker_fact(f"{line}, marker1={snapshot}\n")
            self.assertEqual((facts["marker1_snapshot"], facts["reply_length"]), (snapshot, 1))
        self.assertTrue(probe.appleevent_sender_marker_fact(line + "\n"))
        for bad in (
            None,
            line + ", marker1=other\n",
            line + ", marker1=absent",
            line + ", marker1=absent, marker1=absent\n",
            line + ", marker1=absent" + " " * 100 + "\n",
            line.replace(
                "phase=reply-length, send=0, read=0, length=1",
                "phase=consent-status, send=-1, read=unobserved, length=unobserved",
            ).replace("error_read=-1", "error_read=unobserved")
            + ", marker1=absent\n",
        ):
            self.assertEqual(probe.appleevent_sender_marker_fact(bad), {}, bad)

    def test_permission_query(self):
        head = "OWNED_APPLEEVENT_PERMISSION/1 osstatus="
        for status in (-INT32, -1744, 0, INT32 - 1):
            self.assertEqual(
                probe.appleevent_permission_query_fact(f"{head}{status}\n"), {"osstatus": status}
            )
        for bad in (
            None,
            head + "01\n",
            head + str(INT32) + "\n",
            head + str(-INT32 - 1) + "\n",
            head + "1",
            "x" + head + "1\n",
        ):
            self.assertEqual(probe.appleevent_permission_query_fact(bad), {}, bad)


if __name__ == "__main__":
    unittest.main()
