"""Pin the sign-in relay decision: options, probe argv and environment, receipt and log bytes."""

import contextlib
import io
import os
from pathlib import Path
import subprocess
import sys
import tempfile
import types
import unittest
from unittest import mock

# ===============================
# ===== 1) Module loading ======
# ===============================

NAME = "managed_ollama_proxy_relay"
REPOSITORY = Path(__file__).resolve().parents[7]
APP = REPOSITORY / "apps/ergoptia/src/macos/ai/engine/ollama"
SOURCE = Path(
    os.environ.get(
        "ERGOPTI_MUT_SOURCE_DIR",
        REPOSITORY / "packages/services/ai/src/macos/engine/ollama",
    )
)


def load_source(module_name):
    """Run the package source as if it sat in the app mount, where its imports resolve."""
    installed = str(APP / (NAME + ".py"))
    module = types.ModuleType(module_name)
    module.__file__ = installed
    before, bytecode = set(sys.modules), sys.dont_write_bytecode
    sys.dont_write_bytecode = True
    try:
        code = compile((SOURCE / (NAME + ".py")).read_text("utf-8"), installed, "exec")
        exec(code, module.__dict__)
    finally:
        sys.dont_write_bytecode = bytecode
        for added in set(sys.modules) - before:
            if added.startswith("ergopti"):
                del sys.modules[added]
    return module


RELAY = load_source("mutation_proxy_relay")
PREFIX = "Managed Ollama proxy sign-in relay: "
ORDER = ("https_proxy", "HTTPS_PROXY", "all_proxy")
PROXY = "http://proxy.example:3128"
AUTHORITY = "registry.ollama.ai:443"


def line(status, rest=""):
    return ('{"schema":1,"status":"%s"%s}\n' % (status, rest)).encode("utf-8")


class Flushing(io.StringIO):
    flushes = 0

    def flush(self):
        self.flushes += 1


# ====================================
# ===== 2) Options and decisions =====
# ====================================


class OptionsTests(unittest.TestCase):
    def options(self, **changes):
        values = {
            "receipt": "/a/receipt",
            "authority": AUTHORITY,
            "dial_ms": 1,
            "handshake_ms": 2,
            "idle_ms": 3,
            "probe_ms": 4500,
        }
        values.update(changes)
        return RELAY.RelayOptions(**values)

    def test_keeps_the_values_and_converts_the_probe_budget(self):
        options = self.options()
        self.assertEqual((options.receipt, options.authority), ("/a/receipt", AUTHORITY))
        self.assertEqual(options.timings, {"dial_ms": 1, "handshake_ms": 2, "idle_ms": 3})
        self.assertEqual(options.probe_seconds, 4.5)
        self.assertEqual(self.options(probe_ms=1).probe_seconds, 0.001)

    def test_refuses_each_invalid_value(self):
        cases = [
            {"receipt": value}
            for value in (Path("/a"), "a/b", "ab/c", "/a\0", "/a/", "//a", "/a/./b", "/a/../b", "/")
        ]
        cases += [
            {"authority": value}
            for value in (
                None,
                "registry.ollama.ai",
                "registry.ollama.ai:80",
                "Registry.ollama.ai:443",
                "user@host:443",
                ":443",
            )
        ]
        cases += [
            {name: value}
            for name in ("dial_ms", "handshake_ms", "idle_ms", "probe_ms")
            for value in (0, -1, True, 1.5, "1")
        ]
        for changes in cases:
            with self.subTest(changes=changes):
                with self.assertRaises(ValueError) as caught:
                    self.options(**changes)
                self.assertEqual(str(caught.exception), "relay options")

    def test_only_a_required_decision_adds_request_fields(self):
        options = self.options()
        for outcome in ("keep", "refused"):
            self.assertEqual(RELAY.RelayDecision(outcome).request_fields(options), {})
        fields = {
            "relay_upstream": PROXY,
            "relay_dial_ms": 1,
            "relay_handshake_ms": 2,
            "relay_idle_ms": 3,
        }
        plain = RELAY.RelayDecision("required", upstream=PROXY)
        self.assertEqual(plain.request_fields(options), fields)
        sign_in = {"KRB5CCNAME": "cache"}
        signed = RELAY.RelayDecision("required", upstream=PROXY, sign_in=sign_in)
        sign_in["KRB5_CONFIG"] = "later"
        published = signed.request_fields(options)
        self.assertEqual(published, dict(fields, relay_environment={"KRB5CCNAME": "cache"}))
        published["relay_environment"].clear()
        self.assertEqual(signed.sign_in, {"KRB5CCNAME": "cache"})

    def test_log_lines_are_fixed_words_on_flushed_stderr(self):
        errors = Flushing()
        with contextlib.redirect_stderr(errors):
            RELAY.log("not_needed")
            RELAY.log("required", "negotiate")
        self.assertEqual(
            errors.getvalue(), PREFIX + "not_needed.\n" + PREFIX + "required negotiate.\n"
        )
        self.assertGreaterEqual(errors.flushes, 2)

    def test_selected_takes_the_first_non_empty_name_of_the_order(self):
        pairs = [["all_proxy", "c"], ["HTTPS_PROXY", "b"], ["https_proxy", ""]]
        self.assertEqual(RELAY.selected(pairs, ORDER), ("HTTPS_PROXY", "b"))
        self.assertEqual(RELAY.selected([["https_proxy", ""]], ORDER), (None, None))
        self.assertEqual(RELAY.selected([["ftp_proxy", "x"]], ORDER), (None, None))

    def test_route_is_the_loopback_of_the_relay_user(self):
        user = RELAY.POLICY.ProxyAuthRelay().relay_user
        self.assertEqual(RELAY.route(8123, "tok"), "http://%s:tok@127.0.0.1:8123" % user)
        custom = types.SimpleNamespace(relay_user="someone")
        self.assertEqual(RELAY.route(1, "t", custom), "http://someone:t@127.0.0.1:1")

    def test_listen_refusals_are_the_closed_pair(self):
        self.assertEqual(RELAY.LISTEN_REFUSALS, {"relay_listen_failed", "relay_unavailable"})


# =========================
# ===== 3) Decision =======
# =========================


class DecideTests(unittest.TestCase):
    def setUp(self):
        temporary = tempfile.TemporaryDirectory()
        self.addCleanup(temporary.cleanup)
        root = Path(temporary.name).resolve()
        self.receipt = root / "state/deep/receipt"
        self.launcher = root / "bin/launcher"
        self.launcher.parent.mkdir()
        self.relay = self.launcher.parent / "ergopti-proxy-relay"
        self.relay.write_bytes(b"x")
        self.relay.chmod(0o700)
        self.options = RELAY.RelayOptions(str(self.receipt), AUTHORITY, 11, 12, 13, 4000)
        self.calls = []
        environment = mock.patch.dict(os.environ, {"HOME": "/fake/home"}, clear=True)
        environment.start()
        self.addCleanup(environment.stop)

    def decide(self, code=0, stdout=line("not_needed"), *, proxy=PROXY, error=None, **kw):
        def run(arguments, **keywords):
            self.calls.append((arguments, keywords))
            if error is not None:
                raise error
            return types.SimpleNamespace(returncode=code, stdout=stdout)

        self.errors = io.StringIO()
        with contextlib.redirect_stderr(self.errors):
            return RELAY.decide(
                self.options, [["https_proxy", proxy]], ORDER, str(self.launcher), run=run, **kw
            )

    def test_probe_argv_environment_and_bounds(self):
        os.environ["KRB5CCNAME"] = "cache"
        os.environ["UNRELATED"] = "no"
        self.decide()
        self.assertEqual(
            self.calls,
            [
                (
                    [
                        str(self.relay),
                        "probe",
                        "--upstream",
                        PROXY,
                        "--authority",
                        AUTHORITY,
                        "--dial-timeout-ms",
                        "11",
                        "--handshake-timeout-ms",
                        "12",
                    ],
                    {
                        "stdin": subprocess.DEVNULL,
                        "stdout": subprocess.PIPE,
                        "stderr": subprocess.DEVNULL,
                        "timeout": 4.0,
                        "env": {
                            "PATH": "/usr/bin:/bin:/usr/sbin:/sbin",
                            "HOME": "/fake/home",
                            "KRB5CCNAME": "cache",
                        },
                    },
                )
            ],
        )

    def test_home_defaults_to_the_root(self):
        del os.environ["HOME"]
        self.decide()
        self.assertEqual(self.calls[0][1]["env"]["HOME"], "/")

    def test_startup_clock_shortens_but_never_lengthens_the_probe(self):
        for remaining, expected in ((1.5, 1.5), (9.0, 4.0)):
            self.calls.clear()
            self.decide(remaining=remaining)
            self.assertEqual(self.calls[0][1]["timeout"], expected)

    def test_not_needed_keeps_the_snapshot(self):
        decision = self.decide()
        self.assertEqual((decision.outcome, decision.name, decision.reason), ("keep", None, None))
        self.assertIsNone(decision.upstream)
        self.assertEqual(self.errors.getvalue(), PREFIX + "not_needed.\n")
        self.assertFalse(self.receipt.exists())

    def test_required_replaces_the_selected_variable(self):
        os.environ["KRB5_CONFIG"] = "conf"
        decision = self.decide(
            0, line("required", ',"scheme":"negotiate"'), proxy="http://PROXY.example:3128/"
        )
        self.assertEqual(
            (decision.outcome, decision.name, decision.upstream, decision.reason),
            ("required", "https_proxy", PROXY, None),
        )
        self.assertEqual(decision.sign_in, {"KRB5_CONFIG": "conf"})
        self.assertEqual(self.errors.getvalue(), PREFIX + "required negotiate.\n")
        self.assertFalse(self.receipt.exists())

    def assert_refused(self, decision, reason):
        self.assertEqual((decision.outcome, decision.reason), ("refused", reason))
        self.assertEqual(self.receipt.read_bytes(), (reason + "\n").encode("utf-8"))
        self.assertEqual(self.errors.getvalue(), PREFIX + "refused " + reason + ".\n")

    def test_refusal_of_the_relay_writes_its_reason(self):
        policy = RELAY.POLICY.ProxyAuthRelay()
        reason = sorted(policy.refusals - {"relay_unavailable"})[0]
        decision = self.decide(policy.exits["refused"], line("refused", ',"reason":"%s"' % reason))
        self.assert_refused(decision, reason)

    def test_unrunnable_or_off_contract_probe_is_unavailable(self):
        for keywords in (
            {"error": OSError()},
            {"error": subprocess.TimeoutExpired("relay", 1)},
            {"stdout": b"\xff\xfe"},
            {"code": 9},
        ):
            with self.subTest(keywords=keywords):
                self.assert_refused(self.decide(**keywords), "relay_unavailable")

    def test_invalid_sign_in_environment_refuses_without_a_probe(self):
        os.environ["KRB5CCNAME"] = "two\nlines"
        self.assert_refused(self.decide(), "invalid_arguments")
        self.assertEqual(self.calls, [])

    def test_stale_receipt_is_removed_at_each_start(self):
        self.receipt.parent.mkdir(parents=True)
        for proxy in ("", PROXY):
            self.receipt.write_text("old\n", "utf-8")
            self.decide(proxy=proxy)
            self.assertFalse(self.receipt.exists())

    def test_receipt_that_cannot_be_removed_is_not_hidden(self):
        self.receipt.mkdir(parents=True)
        with self.assertRaises(OSError):
            self.decide()
        self.assertEqual(self.calls, [])

    def test_route_that_is_not_a_plain_proxy_keeps_the_snapshot_silently(self):
        for proxy in ("", "https://proxy.example:3128", "http://u:p@proxy.example:3128"):
            with self.subTest(proxy=proxy):
                self.assertEqual(self.decide(proxy=proxy).outcome, "keep")
                self.assertEqual((self.calls, self.errors.getvalue()), ([], ""))

    def assert_not_installed(self):
        decision = self.decide()
        self.assertEqual(decision.outcome, "keep")
        self.assertEqual(self.calls, [])
        self.assertEqual(self.errors.getvalue(), PREFIX + "not_installed.\n")

    def test_missing_relay_is_not_installed(self):
        self.relay.unlink()
        self.assert_not_installed()

    def test_non_executable_relay_is_not_installed(self):
        self.relay.chmod(0o600)
        self.assert_not_installed()

    def test_symlinked_relay_is_not_installed(self):
        target = self.relay.with_name("real")
        self.relay.rename(target)
        self.relay.symlink_to(target)
        self.assert_not_installed()

    def test_directory_relay_is_not_installed(self):
        self.relay.unlink()
        self.relay.mkdir(0o700)
        self.assert_not_installed()

    def test_injected_policy_is_the_one_consulted(self):
        policy = mock.Mock()
        policy.upstream.return_value = None
        self.assertEqual(self.decide(policy=policy).outcome, "keep")
        policy.upstream.assert_called_once_with(PROXY)
        self.assertEqual(self.calls, [])

    def test_failed_receipt_write_is_logged_by_reason(self):
        blocker = self.receipt.parent.parent
        blocker.write_text("file", "utf-8")
        errors = io.StringIO()
        with contextlib.redirect_stderr(errors):
            decision = RELAY.refuse(self.options, "relay_unavailable")
        self.assertEqual(decision.outcome, "refused")
        self.assertEqual(
            errors.getvalue(),
            PREFIX
            + "receipt_failed relay_unavailable.\n"
            + PREFIX
            + "refused relay_unavailable.\n",
        )

    def test_receipt_is_rewritten_in_an_existing_directory(self):
        self.receipt.parent.mkdir(parents=True)
        RELAY.write_receipt(self.options, "first")
        RELAY.write_receipt(self.options, "second")
        self.assertEqual(self.receipt.read_text("utf-8"), "second\n")


if __name__ == "__main__":
    unittest.main()
