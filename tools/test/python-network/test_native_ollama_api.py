# tools/test/python-network/test_native_ollama_api.py
"""The local Ollama ports of the native worker, against a scripted worker.

macos_native_ollama_api_test.py proves the exchanges. The tables here pin the
bounds: which listener identities, ports, durations and private headers are
accepted, what the worker is told, and what makes its answer inadmissible.
"""

import json
import os
import sys
import unittest
from pathlib import Path
from unittest import mock

sys.path.insert(0, str(Path(__file__).resolve().parent))

import native_wire  # noqa: E402
from native_wire import frame, head, terminal  # noqa: E402

api = native_wire.adapter("native_ollama_api")
EXECUTABLE = "/verified/ollama"
IDENTITY = {
    "pid": 42,
    "uid": os.geteuid(),
    "start_seconds": "18446744073709551615",
    "start_microseconds": "999999",
    "device": "4294967295",
    "inode": "0",
}
DEVICE, INODE = IDENTITY["device"], IDENTITY["inode"]
LONGEST = ((1 << 31) - 1) / 1000
PRIVATE = [
    ["X-Ergopti-Native-Session", "f" * 64],
    ["X-Ergopti-Native-Challenge", "e" * 64],
    ["X-Ergopti-Native-Body-SHA256", "0" * 64],
]
OPERATION = ["X-Ergopti-Native-Operation", "d" * 32]
ADMISSION = "/api/ergopti-native-http-admission"
PROOF = {
    "version": 1,
    "nonce": "0" * 32,
    "directory_device": "1",
    "directory_inode": "2",
    "ancestor_device": "3",
    "ancestor_inode": "4",
    "lease_device": "5",
    "lease_inode": "6",
    "binary_sha256": "e" * 64,
}


def but(**changes):
    return dict(IDENTITY, **changes)


class OllamaTests(native_wire.WireTestCase):
    def setUp(self):
        self.start_worker(api.ENGINE)
        self.script(terminal(listener=IDENTITY))

    def discover(self, port=11434, timeout=30, idle=30, **options):
        return api.discover(EXECUTABLE, DEVICE, INODE, port, timeout, idle, **options)

    def open(self, **options):
        given = dict(
            expected=IDENTITY,
            method="POST",
            path="/api/pull",
            headers=PRIVATE + [OPERATION],
            body="{}",
            timeout=30,
            idle_timeout=30,
        )
        given.update(options)
        return api.open_request(EXECUTABLE, DEVICE, INODE, 11434, **given)

    def test_a_failure_shows_its_closed_reason_only(self):
        for reason in "complete admission protocol deadline cancelled connect unavailable".split():
            error = api.NativeOllamaError(reason)
            self.assertEqual(error.reason, reason)
            self.assertEqual(str(error), "Native Ollama request failed: " + reason)
        for reason in ("offline", "secret"):
            self.assertEqual(api.NativeOllamaError(reason).reason, "protocol")

    def test_a_protocol_refusal_of_the_worker_is_its_receipt(self):
        self.script(head(), terminal("protocol", listener=None), status=74)
        error = self.refused("protocol", self.open().read)
        self.assertEqual(error.native_diagnostic["native_receipt_reason"], "protocol")

    def test_a_listener_identity(self):
        for changes in (
            {},
            {"pid": 1, "start_seconds": "0", "start_microseconds": "0", "device": "0"},
            {"pid": (1 << 31) - 1, "inode": "18446744073709551615"},
        ):
            self.assertEqual(api.listener(but(**changes)), but(**changes))
        cases = [None, [], but(more=1), {"pid": 1}]
        cases += [but(pid=value) for value in (0, -1, 1 << 31, True, "42", 42.0)]
        cases += [but(uid=value) for value in (os.geteuid() + 1, str(os.geteuid()), None)]
        for name in ("start_seconds", "start_microseconds", "device", "inode"):
            for value in (5, None, "", "-1", "01", "1 ", "١", "1.0", str(1 << 64), "1" * 21):
                cases.append(but(**{name: value}))
        cases += [but(start_microseconds="1000000"), but(device=str(1 << 32))]
        for value in cases:
            with self.subTest(value):
                self.refused("protocol", api.listener, value)
        with mock.patch.object(api.os, "geteuid", return_value=1):
            self.assertEqual(api.listener(but(uid=1))["uid"], 1)
            self.refused("protocol", api.listener, but(uid=True))

    def test_a_discovery(self):
        for port, timeout, idle, milliseconds in (
            (1024, 2, 1, 2000),
            (65535, 1.0001, 30, 1001),
            (11434, LONGEST, LONGEST, (1 << 31) - 1),
        ):
            self.assertEqual(self.discover(port, timeout, idle), IDENTITY)
            arguments, request = self.received()
            self.assertEqual(arguments, ["--managed-ollama-listener-probe", str(milliseconds)])
            self.assertEqual(
                request.decode("ascii"),
                '{"version":1,"executable":"/verified/ollama","device":"4294967295","inode":"0",'
                '"port":%d,"timeout_ms":%d}\n' % (port, milliseconds),
            )

    def test_a_discovery_has_no_http_response(self):
        with api.NativeOllamaResponse(EXECUTABLE, DEVICE, INODE, 11434, 30, 30) as response:
            self.assertEqual((response.status, response.headers), (None, []))
            self.assertEqual(response.listener, IDENTITY)

    def test_invalid_discoveries_start_nothing(self):
        over = LONGEST + 0.001
        for options in (
            {"port": 1023},
            {"port": 65536},
            {"port": "11434"},
            {"port": True},
            {"timeout": 0},
            {"timeout": None},
            {"timeout": over},
            {"idle": 0},
            {"idle": None},
            {"idle": over},
        ):
            with self.subTest(options):
                self.refused("protocol", self.discover, **options)
        for more in (
            {"method": "GET"},
            {"path": ADMISSION},
            {"headers": PRIVATE},
            {"body": "x"},
        ):
            with self.subTest(more):
                self.refused(
                    "protocol",
                    api.NativeOllamaResponse,
                    EXECUTABLE,
                    DEVICE,
                    INODE,
                    11434,
                    30,
                    30,
                    **more,
                )
        self.assertEqual(self.children, [])

    def test_a_request(self):
        self.script(head(200), frame(b"D", b"a"), terminal(listener=IDENTITY))
        listed = [["Accept-Encoding", "identity"], ("content-type", "application/json")]
        for method, path, headers, timeout, shown in (
            ("POST", "/api/pull", PRIVATE + [OPERATION], 2, "2000"),
            ("GET", ADMISSION, tuple(PRIVATE), None, "none"),
            ("GET", ADMISSION, PRIVATE + [OPERATION], 2.0001, "2001"),
        ):
            with self.open(
                method=method,
                path=path,
                headers=type(headers)(listed) + headers,
                timeout=timeout,
                idle_timeout=1.5,
                body="é",
            ) as response:
                self.assertEqual((response.status, response.read()), (200, b"a"))
                self.assertEqual(response.read(), b"")
                self.assertEqual(response.listener, IDENTITY)
            arguments, request = self.received()
            self.assertEqual(arguments, ["--managed-ollama-api-worker", "1500", shown])
            self.assertEqual(request.count(b"\n"), 1)
            self.assertEqual(
                json.loads(request),
                {
                    "version": 1,
                    "executable": EXECUTABLE,
                    "device": DEVICE,
                    "inode": INODE,
                    "port": 11434,
                    "timeout_ms": None if timeout is None else int(shown),
                    "pid": 42,
                    "start_seconds": IDENTITY["start_seconds"],
                    "start_microseconds": IDENTITY["start_microseconds"],
                    "method": method,
                    "path": path,
                    "headers": [list(pair) for pair in headers],
                    "body": "é",
                    "idle_ms": 1500,
                },
            )

    def test_invalid_requests_start_nothing(self):
        whole = PRIVATE + [OPERATION]
        cases = [
            {"expected": but(pid=0)},
            {"method": "GET"},
            {"path": ADMISSION},
            {"path": "/api/generate"},
            {"body": b"{}"},
            {"body": None},
            {"headers": {name: value for name, value in whole}},
            {"headers": "ab"},
            {"headers": iter(whole)},
            {"headers": whole + ["ab"]},
            {"headers": whole + [["Accept-Encoding"]]},
            {"headers": whole + [["Accept-Encoding", "identity", "x"]]},
            {"headers": whole + [["Accept-Encoding", 1]]},
            {"headers": whole + [[1, "identity"]]},
            {"headers": whole + [["Accept-Encoding", "gzip"]]},
            {"headers": whole + [["Content-Type", "text/plain"]]},
            {"headers": whole + [["Cookie", "a" * 64]]},
            {"headers": whole + [["x-ergopti-native-session", "f" * 64]]},
            {"headers": whole + [["Accept-Encoding", "identity"]] * 2},
            {"headers": PRIVATE},
        ]
        for index in range(len(whole)):
            cases.append({"headers": whole[:index] + whole[index + 1 :]})
            name, value = whole[index]
            for other in (value[1:], value + "0", "F" * len(value), "g" * len(value)):
                cases.append({"headers": whole[:index] + [[name, other]] + whole[index + 1 :]})
        for options in cases:
            with self.subTest(options):
                self.refused("protocol", self.open, **options)
        self.assertEqual(self.children, [])

    def test_the_alias_proof(self):
        self.discover(source_alias=PROOF)
        self.assertEqual(json.loads(self.received()[1])["source_alias"], PROOF)
        self.script(head(), terminal(listener=IDENTITY))
        self.open(source_alias=PROOF).close()
        self.assertEqual(json.loads(self.received()[1])["source_alias"], PROOF)
        started = len(self.children)
        for value in ({}, dict(PROOF, version=2), dict(PROOF, more=1)):
            error = self.refused("protocol", self.discover, source_alias=value)
            self.assertTrue(error.__suppress_context__)
        for error in (OSError(), ValueError(), TypeError()):
            with mock.patch.object(
                api.importlib.util, "spec_from_file_location", side_effect=error
            ):
                self.refused("unavailable", self.discover, source_alias=PROOF)
        self.assertEqual(len(self.children), started)

    def test_the_owner_callbacks_reach_the_worker_s_owner(self):
        for action, answer in (
            (self.discover, (terminal(listener=IDENTITY),)),
            (lambda **options: self.open(**options).close(), (head(), terminal(listener=IDENTITY))),
        ):
            self.script(*answer)
            owners = []
            progress, acquire = mock.Mock(), mock.Mock()
            action(
                register=lambda owner, owners=owners: owners.append(owner) is None,
                progress=progress,
                pre_acquire=acquire,
            )
            self.assertIsInstance(owners[0], api.NativeOllamaResponse)
            self.assertGreater(progress.call_count, 1)
            acquire.assert_called_once_with()
            started = len(self.children)
            self.refused("deadline", action, absolute_deadline=0.001)
            self.assertEqual(len(self.children), started)

    def test_what_proves_a_listener(self):
        def answer(**changes):
            value = {
                "version": 1,
                "success": True,
                "reason": "complete",
                "listener": IDENTITY,
            }
            value.update(changes)
            return frame(b"C", {name: part for name, part in value.items() if part is not ...})

        for wrong in (
            answer(listener=None),
            answer(listener=...),
            answer(more=1),
            answer(version=2),
            answer(success=1),
            answer(listener=but(pid=0)),
            answer(listener=but(device="1")),
            answer(listener=but(inode="1")),
            answer(success=False, reason="offline", listener=None),
            head(),
            frame(b"D", b"a"),
            b"H".join((answer()[:4], answer()[5:])),
        ):
            with self.subTest(wrong):
                self.script(wrong)
                self.refused("protocol", self.discover)
        for listener in (None, IDENTITY):
            self.script(answer(success=False, reason="admission", listener=listener), status=74)
            error = self.refused("admission", self.discover)
            self.assertIsInstance(error, api.NativeOllamaError)
        self.script(head(), answer(listener=but(pid=43)))
        with self.open() as response:
            self.assertIsInstance(self.refused("admission", response.read), api.NativeOllamaError)
            self.refused("protocol", lambda: response.listener)
        # A terminal of another version says nothing, whatever listener it names.
        self.script(head(), answer(version=2, listener=but(pid=43)))
        with self.open() as response:
            self.refused("protocol", response.read)
        self.script(answer())
        self.refused("protocol", self.open)

    def test_the_identity_is_a_copy(self):
        self.script(head(), terminal(listener=IDENTITY))
        with self.open() as response:
            self.refused("protocol", lambda: response.listener)
            response.read()
            response.listener["pid"] = 1
            self.assertEqual(response.listener, IDENTITY)

    def test_the_body_of_a_head_like_method_is_read(self):
        self.script(
            head(200, ("Content-Length", "1")), frame(b"D", b"a"), terminal(listener=IDENTITY)
        )
        with self.open(method="GET", path=ADMISSION, headers=PRIVATE) as response:
            self.assertEqual(response.read(), b"a")


if __name__ == "__main__":
    unittest.main()
