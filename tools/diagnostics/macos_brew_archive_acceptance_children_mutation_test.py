# tools/diagnostics/macos_brew_archive_acceptance_children_mutation_test.py
"""Pin child ownership and the private TLS origin.

Process groups are fakes; the origin uses the local openssl on 127.0.0.1.
"""

import contextlib
import http.client
import os
from pathlib import Path
import ssl
import subprocess
from types import SimpleNamespace
import unittest
from unittest import mock

import macos_brew_archive_acceptance as probe
from macos_brew_archive_acceptance_mutation_support import Temporary


class FakeGroup:
    """A recording stand-in for an owned native process group."""

    def __init__(self, process, settles=True, wait=None):
        self.process, self.settles, self.wait = process, settles, wait
        self.reaped = False
        self.waited = []

    def wait_for_exit(self, timeout):
        self.waited.append(timeout)
        if self.wait:
            raise self.wait

    def settle(self):
        self.reaped = self.settles
        return self.settles


class Ownership(Temporary):
    def setUp(self):
        super().setUp()
        patch = mock.patch.object(probe, "NativeProcessGroups")
        patch.start()
        self.addCleanup(patch.stop)

    def owned(self, returncode=0, stdout=b"", stderr=b"", **group_options):
        """Children whose acquisition writes captures and returns a fake group."""
        children = probe.Children(self.root)
        self.launched = []

        def acquire(arguments, native, register, **options):
            self.launched.append((arguments, options))
            options["stdout"].write(stdout)
            options["stderr"].write(stderr)
            process = mock.Mock(pid=100 + len(self.launched), returncode=returncode)
            owned = FakeGroup(process, **group_options)
            register(owned)
            return owned

        patch = mock.patch.object(probe, "acquire_owned", acquire)
        patch.start()
        self.addCleanup(patch.stop)
        return children


class ChildrenTests(Ownership):
    def test_run_confines_and_returns_exact_output(self):
        children = self.owned(stdout="é".encode(), stderr=b"w")
        result = children.run(["/bin/tool", "a"], confined=True, timeout=7)
        self.assertEqual((result.returncode, result.stdout, result.stderr), (0, "é", "w"))
        arguments, options = self.launched[0]
        self.assertEqual(
            arguments,
            ["/usr/bin/sandbox-exec", "-f", str(self.root / "sandbox.sb"), "/bin/tool", "a"],
        )
        self.assertEqual(options["cwd"], self.root)
        self.assertEqual(options["env"], probe.private_environment(self.root))
        self.assertEqual(list(children.groups.values())[0].waited, [7])
        self.assertEqual((children.active, children.debt), ([], []))
        children.run(["/bin/tool"])
        self.assertEqual(self.launched[1][0], ["/bin/tool"])
        self.assertEqual(Path(self.launched[1][1]["stdout"].name).name, "child-2.stdout")
        self.assertEqual(list(children.groups.values())[1].waited, [180])
        children.run(["/bin/tool"], confined=True, policy="sandbox-brew.sb")
        self.assertEqual(self.launched[2][0][2], str(self.root / "sandbox-brew.sb"))
        self.refuses("sandbox policy", children.start, ["x"], policy="other.sb")

    def test_nonzero_exit_is_refused_with_bounded_stderr(self):
        children = self.owned(returncode=3, stderr=b"e" * 3000)
        self.refuses(
            "Owned tool failed with exit 3: \x27e{2048}\x27$", children.run, ["/bin/tool", "last"]
        )
        self.refuses(
            "Owned last failed with exit 3", children.run, ["/bin/tool", "/x/last"], confined=True
        )
        self.assertEqual(children.run(["/bin/tool"], check=False).returncode, 3)

    def test_output_bound(self):
        limit = 1024 * 1024
        children = self.owned(stdout=b"a" * limit, stderr=b"b" * limit)
        self.assertEqual(len(children.run(["t"]).stdout), limit)
        for streams in ({"stdout": b"a" * (limit + 1)}, {"stderr": b"a" * (limit + 1)}):
            children = self.owned(**streams)
            self.refuses("evidence bound", children.run, ["t"])

    def test_unsettled_group_leaves_debt(self):
        children = self.owned(settles=False)
        self.refuses("retirement debt", children.run, ["t"])
        self.assertEqual(children.debt, [{"kind": "process-group", "pid": 101}])
        self.assertEqual(len(children.active), 1)
        process = children.active[0]
        children.settle(process)
        self.assertEqual(len(children.debt), 1)
        children.groups[process].settles = True
        children.settle(process)
        self.assertEqual(children.debt, [])
        self.refuses("Unacquired", children.settle, mock.Mock())

    def test_absence_clears_only_this_process_debt(self):
        children = self.owned()
        kept = [
            {"kind": "process-group", "pid": 2},
            {"kind": "external-canary", "pid": 1},
        ]
        children.debt = [
            {"kind": "process-group", "pid": 1},
            {"kind": "process-retirement-error", "pid": 1},
            *kept,
        ]
        children.acknowledge_group_absence(SimpleNamespace(pid=1))
        self.assertEqual(children.debt, kept)

    def test_command_evidence_reports_status(self):
        for returncode, wait, status in (
            (0, None, "accepted"),
            (1, None, "refused"),
            (0, OSError("x"), "refused"),
        ):
            children = self.owned(returncode=returncode, wait=wait)
            children.evidence = mock.Mock(descriptor=None)
            with contextlib.suppress(OSError):
                children.run(["/bin/tool"], check=False)
            self.assertEqual(
                [
                    (c.args[0], c.kwargs.get("status"), c.kwargs.get("command"))
                    for c in children.evidence.record.call_args_list
                ],
                [("command.begin", None, "tool"), ("command.end", status, "tool")],
            )
            children.evidence.retain_timeout.assert_not_called()

    def test_deadline_is_timed_and_reported(self):
        children = self.owned(wait=subprocess.TimeoutExpired("t", 7))
        children.evidence = mock.Mock(descriptor=3)
        with mock.patch.object(probe.time, "monotonic_ns", side_effect=[10, 25]):
            self.refuses("exceeded deadline", children.run, ["t"], timeout=7)
        fact = children.evidence.retain_timeout.call_args.args[0]
        self.assertEqual(
            fact,
            {"schema": 1, "budget_seconds": 7, "started_ns": 10, "expired_ns": 25, "spent_ns": 15},
        )

    def test_a_clock_that_fails_leaves_the_command_as_it_is(self):
        children = self.owned(wait=subprocess.TimeoutExpired("t", 7))
        children.evidence = mock.Mock(descriptor=3)
        with mock.patch.object(probe.time, "monotonic_ns", side_effect=OSError("clock")):
            self.refuses("exceeded deadline", children.run, ["t"], timeout=7)
        self.assertEqual(len(self.launched), 1)
        children.evidence.retain_timeout.assert_not_called()

    def test_a_cancellation_before_the_command_starts_no_child(self):
        children = self.owned()
        children.evidence = mock.Mock(descriptor=3)
        cancelled = probe.OwnedProcessInterrupted("cancelled")
        with (
            mock.patch.object(probe.time, "monotonic_ns", side_effect=cancelled),
            self.assertRaises(probe.OwnedProcessInterrupted) as caught,
        ):
            children.run(["t"])
        self.assertIs(caught.exception, cancelled)
        self.assertEqual(self.launched, [])

    def test_retire_closes_servers_and_canaries(self):
        children = self.owned()
        closed, stuck, broken = mock.Mock(), mock.Mock(), mock.Mock()
        closed.close.return_value = True
        stuck.close.return_value = False
        broken.close.side_effect = OSError
        children.servers = [closed, stuck, broken]
        children.debt = [
            {"kind": "server-thread", "server": id(closed)},
            {"kind": "server-retirement-error", "server": id(closed)},
        ]
        canary, full, gone = self.root / "canary", self.root / "full", self.root / "gone"
        canary.mkdir()
        full.mkdir()
        (full / "f").write_text("")
        children.external_owned = [canary, full, gone]
        self.assertFalse(children.retire())
        self.assertEqual(children.servers, [stuck, broken])
        self.assertEqual(
            children.debt,
            [
                {"kind": "server-thread", "server": id(stuck)},
                {"kind": "server-retirement-error", "server": id(broken)},
            ],
        )
        self.assertTrue(canary.exists(), "canaries wait for server retirement")
        children.servers, children.debt = [], []
        self.assertFalse(children.retire())
        self.assertFalse(canary.exists())
        self.assertEqual(children.external_owned, [full])
        self.assertEqual(children.debt, [{"kind": "external-canary", "path": str(full)}])
        (full / "f").unlink()
        self.assertTrue(children.retire())
        self.assertEqual((children.external_owned, children.debt), ([], []))

    def test_retire_retries_active_processes(self):
        children = self.owned(settles=False)
        self.refuses("debt", children.run, ["t"])
        canary = self.root / "c"
        canary.mkdir()
        children.external_owned = [canary]
        self.assertFalse(children.retire())
        self.assertTrue(canary.exists())
        owned = list(children.groups.values())[0]
        owned.settles = True
        self.assertTrue(children.retire())
        self.assertFalse(canary.exists())


@unittest.skipUnless(os.access("/usr/bin/openssl", os.X_OK), "needs the local openssl")
class TlsOriginTests(Temporary):
    def test_only_declared_github_paths_are_served_over_tls(self):
        def run(arguments):
            subprocess.run(arguments, check=True, capture_output=True)

        children = SimpleNamespace(run=run, servers=[], debt=[])
        server = probe.Assets(self.root, children)
        self.addCleanup(server.close)
        self.assertEqual(children.servers, [server])
        self.assertEqual((self.root / "tls.key").stat().st_mode & 0o777, 0o600)
        port = server.server.server_address[1]
        self.assertEqual(
            (self.root / "curlrc").read_text(),
            f'connect-to = "github.com:443:127.0.0.1:{port}"\ncacert = "{self.root}/tls.pem"\n'
            'proxy = ""\nnoproxy = "*"\n',
        )
        archive = self.root / "a.zip"
        archive.write_bytes(b"archive")
        path = server.add("1.2", archive)
        self.assertEqual(path, "/adrienm7/ergopti/releases/download/v1.2/a.zip")
        self.refuses("already acquired", server.add, "1.2", archive)
        context = ssl.create_default_context(cafile=str(self.root / "tls.pem"))
        context.check_hostname = False

        def fetch(method, target, host="github.com"):
            connection = http.client.HTTPSConnection("127.0.0.1", port, timeout=10, context=context)
            connection.request(method, target, headers={"Host": host})
            response = connection.getresponse()
            result = response.status, response.getheader("Content-Length"), response.read()
            connection.close()
            return result

        self.assertEqual(fetch("HEAD", path), (200, "7", b""))
        self.assertEqual(server.requests, [])
        self.assertEqual(fetch("GET", path + "?q=1"), (200, "7", b"archive"))
        self.assertEqual((server.requests, server.failures), ([path], []))
        self.assertEqual(fetch("GET", path, host="evil")[0], 404)
        self.assertEqual(fetch("GET", "/other")[0], 404)
        self.assertEqual(server.failures, ["unknown-origin", "unknown-origin"])
        children.debt = [
            {"kind": "server-thread", "server": id(server)},
            {"kind": "server-retirement-error", "server": id(server)},
            {"kind": "server-thread", "server": 1},
        ]
        self.assertTrue(server.close())
        self.assertFalse(server.thread.is_alive())
        self.assertEqual(children.servers, [])
        self.assertEqual(children.debt, [{"kind": "server-thread", "server": 1}])
        self.assertTrue(server.close())


if __name__ == "__main__":
    unittest.main()
