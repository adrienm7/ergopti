# packages/services/ai/tests/macos/unit/python/ollama_pull/test_managed_ollama_hint_mutation.py

"""Pin the asynchronous runtime-hint reader: every refusal, clock bound and output byte."""

import contextlib
import io
import json
import os
from pathlib import Path
import sys
import tempfile
import types
import unittest
from unittest import mock

from mounted_source import APP_NAME, load_source

# ===============================
# ===== 1) Module loading ======
# ===============================

NAME = "managed_ollama_hint"
HINT_OWNER = load_source(NAME, "mutation_hint")
REFUSAL = HINT_OWNER.POLICY.RuntimeRefusal
HOST = "macos-arm64"
BUDGETS = {"admission": 30, "idle": 60, "retirement": 600}
SCRIPT = "CURL_CONNECT_TIMEOUT_SEC=30\nCURL_STALL_SEC=60\nCURL_MAX_TIME_SEC=600\n"


def encode(value):
    return json.dumps(value).encode("utf-8")


class Clock:
    """Return the start on the first call, then `later`; `expire_on` overrides one call."""

    def __init__(self, later=100.0, *, expire_on=None):
        self.calls, self.later, self.expire_on = 0, later, expire_on

    def __call__(self):
        self.calls += 1
        if self.calls == 1:
            return 100.0
        if self.expire_on is not None and self.calls >= self.expire_on:
            return 10000.0
        return self.later


# ===========================
# ===== 2) Fixture tree =====
# ===========================


class Tree(unittest.TestCase):
    def setUp(self):
        temporary = tempfile.TemporaryDirectory()
        self.addCleanup(temporary.cleanup)
        root = Path(temporary.name).resolve()
        self.driver = root / "macos"
        self.home = root / "home"
        shared = root / "_shared"
        self.budget = shared / "core/network/data/bootstrap_retry.json"
        self.script = self.driver / "ai/engine/network-retry.sh"
        data = shared / "ai/data"
        self.bootstrap = data / "managed_ollama_bootstrap.json"
        self.contract = data / "managed_ollama_runtime.json"
        self.release = data / "managed_ollama_release.json"
        directory = self.home / f"Library/Application Support/{APP_NAME}/ollama-native-http"
        self.receipt = directory / ".ergopti-managed-runtime.json"
        self.binary = directory / "ollama"
        for path in (self.budget, self.script, self.bootstrap, self.receipt):
            path.parent.mkdir(parents=True, exist_ok=True)
        self.budget.write_bytes(
            encode(
                {
                    "schema_version": 1,
                    "admission_seconds": 30,
                    "idle_seconds": 60,
                    "retirement_seconds": 600,
                }
            )
        )
        self.script.write_text(SCRIPT, "utf-8")
        self.bootstrap.write_bytes(encode({"maximum_metadata_bytes": 1048576}))
        self.write_catalogue()
        self.binary.write_bytes(b"#!/bin/sh\n")
        self.binary.chmod(0o700)

    def write_catalogue(self, binary_path="ollama"):
        shared = {
            "version": "1.0",
            "source_commit": "a" * 40,
            "capability": "CAP",
            "native_http_capability": 1,
        }
        binding = {"os": "darwin", "architecture": "arm64", "filename": "o.tgz"}
        contract = encode(
            dict(
                shared,
                schema_version=1,
                binary_path=binary_path,
                license_path="LICENSE",
                source_fingerprint_paths=[],
                assets={HOST: binding},
            )
        )
        asset = dict(
            shared,
            **binding,
            url="",
            sha256="b" * 64,
            bytes=1,
            unpacked_bytes=1,
            binary_sha256="c" * 64,
            provenance_sha256="d" * 64,
            runtime_libraries_sha256={"lib.dylib": "e" * 64},
        )
        release = encode(
            dict(
                shared,
                schema_version=1,
                runtime_contract_sha256=HINT_OWNER.POLICY.sha256(contract),
                repository_commit="f" * 40,
                repository_source_sha256={},
                publication={"mode": "unpublished-ci"},
                assets={HOST: asset},
            )
        )
        self.contract.write_bytes(contract)
        self.release.write_bytes(release)
        self.receipt.write_bytes(encode(HINT_OWNER.POLICY.receipt(contract, release, HOST, asset)))

    def receive(self, home=None, **keywords):
        keywords.setdefault("clock", Clock())
        return HINT_OWNER.receive(
            self.driver, str(self.home) if home is None else home, HOST, **keywords
        )

    def refused(self, reason, **keywords):
        with self.assertRaises(REFUSAL) as caught:
            self.receive(**keywords)
        self.assertEqual(str(caught.exception), reason)


# ========================
# ===== 3) receive =======
# ========================


class ReceiveTests(Tree):
    def test_publishes_the_candidate_and_budgets_only(self):
        self.assertEqual(
            self.receive(),
            {"version": 1, "candidate": str(self.binary), "budgets": BUDGETS},
        )

    def test_remaining_must_be_a_positive_finite_number(self):
        for value in (True, "5", 0, -1, 0.0, float("inf"), float("nan")):
            with self.subTest(value=value):
                self.refused("deadline", remaining=value)
        for value in (5, 0.5):
            with self.subTest(value=value):
                self.assertEqual(self.receive(remaining=value)["budgets"], BUDGETS)

    def test_admission_budget_bounds_the_clock_from_the_start(self):
        self.assertEqual(self.receive(clock=Clock(129.999))["version"], 1)
        self.refused("deadline", clock=Clock(130.0))

    def test_shorter_remaining_bounds_the_clock(self):
        self.assertEqual(self.receive(clock=Clock(109.999), remaining=10)["version"], 1)
        self.refused("deadline", clock=Clock(110.0), remaining=10)

    def test_longer_remaining_never_extends_the_admission_budget(self):
        self.assertEqual(self.receive(clock=Clock(129.999), remaining=500)["version"], 1)
        self.refused("deadline", clock=Clock(130.0), remaining=500)

    def test_remaining_bounds_the_very_first_read(self):
        self.budget.unlink()
        self.refused("deadline", clock=Clock(110.0), remaining=10)

    def test_clock_is_checked_once_more_after_the_executable(self):
        probe = Clock()
        self.receive(clock=probe)
        self.refused("deadline", clock=Clock(expire_on=probe.calls))

    def test_clock_expiring_while_the_executable_is_observed_refuses(self):
        probe = Clock()
        real = os.stat

        def stat_then_expire(path, **keywords):
            observed = real(path, **keywords)
            if Path(path) == self.binary:
                probe.later = 10000.0
            return observed

        fake = types.SimpleNamespace(stat=stat_then_expire, path=os.path, environ=os.environ)
        with mock.patch.object(HINT_OWNER, "os", fake):
            self.refused("deadline", clock=probe)

    def test_remaining_keeps_bounding_the_clock_after_the_budgets_are_read(self):
        now = [100.0]
        real = HINT_OWNER.NATIVE.read_regular

        def read_then_advance(path, maximum, *, progress):
            content = real(path, maximum, progress=progress)
            if path == self.budget:
                now[0] = 115.0
            return content

        with mock.patch.object(HINT_OWNER.NATIVE, "read_regular", read_then_advance):
            self.refused("deadline", clock=lambda: now[0], remaining=10)

    def test_policy_digest_is_enforced_when_supplied(self):
        expected = HINT_OWNER.POLICY.sha256(self.budget.read_bytes())
        self.assertEqual(self.receive(expected_policy_sha256=expected)["version"], 1)
        self.refused("metadata", expected_policy_sha256="0" * 64)

    def test_script_budgets_must_match_the_registry(self):
        self.script.write_text(SCRIPT.replace("=60", "=61"), "utf-8")
        self.refused("metadata")

    def test_bootstrap_metadata_bound_must_be_the_exact_integer(self):
        for value in ({}, 1048575, 1048576.0, "1048576"):
            with self.subTest(value=value):
                content = {} if value == {} else {"maximum_metadata_bytes": value}
                self.bootstrap.write_bytes(encode(content))
                self.refused("metadata")

    def test_reads_are_bounded_by_the_policy_maximum(self):
        self.script.write_text(SCRIPT + "#" * 1048576, "utf-8")
        with self.assertRaises(HINT_OWNER.NATIVE.MetadataRefusal):
            self.receive()

    def test_home_must_be_an_absolute_string_without_nul(self):
        for value in (Path(self.home), "home", str(self.home) + "\0", ""):
            with self.subTest(value=value):
                self.refused("metadata", home=value)

    def test_executable_must_be_a_regular_file_with_an_execute_bit(self):
        for mode in (0o100, 0o010, 0o001):
            with self.subTest(mode=mode):
                self.binary.chmod(mode)
                self.assertEqual(self.receive()["candidate"], str(self.binary))
        self.binary.chmod(0o666)
        self.refused("metadata")

    def test_symlinked_executable_is_refused(self):
        target = self.binary.with_name("real")
        self.binary.rename(target)
        self.binary.symlink_to(target)
        self.refused("metadata")

    def test_directory_executable_is_refused(self):
        self.binary.unlink()
        self.binary.mkdir(0o700)
        self.refused("metadata")

    def test_installed_receipt_must_match_the_catalogue(self):
        content = json.loads(self.receipt.read_bytes())
        content["binary_sha256"] = "0" * 64
        self.receipt.write_bytes(encode(content))
        self.refused("metadata")


# =====================
# ===== 4) main =======
# =====================

ARGUMENTS = ["--timeout-seconds", "7.5", "--policy-sha256", "abc", "--architecture"]


def fail_with(error):
    def failing_check(*unused, **ignored):
        raise error

    return failing_check


class MainTests(unittest.TestCase):
    def run_main(self, arguments, *, system="Darwin", machine="arm64", receive=None):
        output, errors = io.StringIO(), io.StringIO()
        host = types.SimpleNamespace(system=lambda: system, machine=lambda: machine)
        self.calls = []

        def recording(*positional, **keywords):
            self.calls.append((positional, keywords))
            return {"version": 1, "candidate": "/c", "budgets": {"idle": 2}}

        with (
            mock.patch.object(HINT_OWNER, "platform", host),
            mock.patch.object(HINT_OWNER, "receive", receive or recording),
            mock.patch.object(sys, "argv", ["hint", *arguments]),
            mock.patch.dict(os.environ, {"HOME": "/fake/home"}),
            contextlib.redirect_stdout(output),
            contextlib.redirect_stderr(errors),
        ):
            code = HINT_OWNER.main()
        return code, output.getvalue(), errors.getvalue()

    def test_each_architecture_maps_to_its_host_and_prints_one_compact_line(self):
        for machine, host in (("arm64", "macos-arm64"), ("x86_64", "macos-amd64")):
            with self.subTest(machine=machine):
                code, output, errors = self.run_main([*ARGUMENTS, machine], machine=machine)
                self.assertEqual((code, errors), (0, ""))
                self.assertEqual(output, '{"version":1,"candidate":"/c","budgets":{"idle":2}}\n')
                self.assertEqual(
                    self.calls,
                    [
                        (
                            (HINT_OWNER.DRIVER, "/fake/home", host),
                            {"remaining": 7.5, "expected_policy_sha256": "abc"},
                        )
                    ],
                )

    def test_refuses_another_system_before_reading_arguments(self):
        code, output, errors = self.run_main([], system="Linux")
        self.assertEqual((code, output, self.calls), (78, "", []))
        self.assertRegex(
            errors, r"\Arefused: RuntimeRefusal at managed_ollama_hint\.py:\d+ main\n\Z"
        )

    def test_refuses_an_architecture_other_than_the_machine(self):
        code, output, errors = self.run_main([*ARGUMENTS, "x86_64"], machine="arm64")
        self.assertEqual((code, output, self.calls), (78, "", []))
        self.assertIn("RuntimeRefusal", errors)

    def test_every_argument_is_required_and_help_is_not_offered(self):
        complete = [*ARGUMENTS, "arm64"]
        cases = [complete[:index] + complete[index + 2 :] for index in (0, 2, 4)]
        cases += [["--help"], [*ARGUMENTS, "ppc"]]
        for arguments in cases:
            with self.subTest(arguments=arguments):
                with self.assertRaises(SystemExit) as caught:
                    self.run_main(arguments)
                self.assertEqual(caught.exception.code, 2)

    def test_closed_failures_name_the_innermost_check_without_values(self):
        for error in (
            REFUSAL("secret"),
            HINT_OWNER.NATIVE.MetadataRefusal("secret"),
            OSError("secret"),
            ValueError("secret"),
            KeyError("secret"),
            TypeError("secret"),
        ):
            with self.subTest(error=type(error).__name__):
                failing = fail_with(error)
                line = failing.__code__.co_firstlineno
                code, output, errors = self.run_main([*ARGUMENTS, "arm64"], receive=failing)
                self.assertEqual((code, output), (78, ""))
                self.assertEqual(
                    errors,
                    "refused: %s at %s:%d failing_check\n"
                    % (type(error).__name__, Path(__file__).name, line + 1),
                )

    def test_a_spent_timeout_is_refused_as_an_argument_before_any_read(self):
        real = HINT_OWNER.receive
        code, output, errors = self.run_main(
            ["--timeout-seconds", "0", "--policy-sha256", "abc", "--architecture", "arm64"],
            receive=real,
        )
        self.assertEqual((code, output), (78, ""))
        # The line support reads: the argument check refused, not a clock during a read.
        self.assertRegex(
            errors, r"\Arefused: RuntimeRefusal at managed_ollama_hint\.py:\d+ receive\n\Z"
        )

    def test_unexpected_failures_propagate(self):
        with self.assertRaises(ZeroDivisionError):
            self.run_main([*ARGUMENTS, "arm64"], receive=fail_with(ZeroDivisionError()))

    def test_script_entry_exits_with_the_result_of_main(self):
        with (
            contextlib.redirect_stderr(io.StringIO()),
            mock.patch.object(sys, "argv", ["hint"]),
            mock.patch("platform.system", return_value="Linux"),
        ):
            with self.assertRaises(SystemExit) as caught:
                load_source(NAME, "__main__")
        self.assertEqual(caught.exception.code, 78)


if __name__ == "__main__":
    unittest.main()
