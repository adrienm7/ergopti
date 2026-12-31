#!/usr/bin/env python3
# tools/diagnostics/macos/windows/tests/macos_action_picker_pool_qualification_mutation_test.py
"""Source pinning and qualification rules shared by the native pool receivers."""

import hashlib
import json
import shutil
import subprocess
from unittest import mock

from macos_action_picker_pool_contract_mutation_test import (
    DIAGNOSTICS,
    Clock,
)


class QualificationContract:
    """Source pinning and the whole qualification of one receiver."""

    # Source identity

    def repository(self):
        repo = self.root / "repo"
        for relative in self.dependencies:
            path = repo / relative
            path.parent.mkdir(parents=True, exist_ok=True)
            path.write_text("source of " + relative, encoding="utf-8")
        return repo

    def test_source_identity_hashes_the_declared_owners(self):
        self.assertEqual(self.probe.DEPENDENCIES, self.dependencies)
        repo = self.repository()
        sources, digest = self.probe.source_identity(repo)
        expected = {
            name: hashlib.sha256(("source of " + name).encode()).hexdigest()
            for name in self.dependencies
        }
        self.assertEqual(sources, expected)
        canonical = "{" + ",".join(f'"{k}":"{expected[k]}"' for k in sorted(expected)) + "}"
        self.assertEqual(digest, hashlib.sha256(canonical.encode()).hexdigest())
        path = repo / self.dependencies[0]
        path.rename(repo / "moved")
        message = self.message("unavailable") + self.dependencies[0]
        self.refused(message, lambda: self.probe.source_identity(repo))
        path.symlink_to(repo / "moved")
        self.refused(message, lambda: self.probe.source_identity(repo))

    # Qualification

    def qualify(self, observe=None, unchanged=None, machine="arm64", revision=None):
        repo = self.root / "repo"
        if not repo.exists():
            self.repository()
        self.scratch, self.output = self.root / "scratch", self.root / "output"
        for folder in (self.scratch, self.output):
            shutil.rmtree(folder, ignore_errors=True)
            folder.mkdir()
        self.destination = self.output / self.folder
        self.work = self.scratch / self.folder
        with (
            mock.patch.object(self.probe, "revision", revision or (lambda _: "a" * 40)),
            mock.patch.object(self.probe.platform, "machine", lambda: machine),
        ):
            return self.probe.qualify(
                repo,
                "/Applications/engine",
                self.scratch,
                self.output,
                "1.1.1",
                unchanged or (lambda: None),
                observe or self.observed,
                "native",
            )

    def observed(self, executable, startup, destination, operation, native, during=None):
        """A fake owned observation that runs the real supervision callback."""
        self.calls = (executable, startup, destination, native)
        config = json.loads((self.work / self.config_name).read_bytes())
        self.configuration = config
        self.logs(destination)
        if during:
            during()
        value = self.receipt(nonce=config["nonce"], source_digest=config["source_manifest_digest"])
        self.publish(destination, value)
        with mock.patch.object(self.probe, "time", Clock()):
            outcome = operation(self.group())
        return {**self.retirement(), **outcome}

    def supervisor_receipt(self):
        return json.loads((self.destination / "supervisor.json").read_bytes())

    def test_qualification_publishes_payload_config_and_receipt(self):
        receipt = self.qualify()
        repo = self.root / "repo"
        sources, digest = self.probe.source_identity(repo)
        self.assertEqual(
            self.calls,
            ("/Applications/engine", self.work / self.startup_name, self.destination, "native"),
        )
        nonce = self.configuration.pop("nonce")
        self.assertRegex(nonce, "^[0-9a-f]{32}$")
        self.assertEqual(self.configuration, self.expected_configuration(repo, digest))
        for folder in (self.work, self.destination):
            self.assertEqual(folder.stat().st_mode & 0o777, 0o700)
        for name in self.payload_copies:
            self.assertEqual(
                (self.work / name).read_bytes(), (DIAGNOSTICS / "macos/windows" / name).read_bytes()
            )
        self.assertEqual(receipt, self.supervisor_receipt())
        self.assertEqual(receipt["status"], "ok")
        self.assertEqual(receipt["result"]["nonce"], nonce)
        self.assertNotIn("qualification_error", receipt)
        self.assertNotIn("final_log_error", receipt)
        for key, value in self.expected_annotations(sources, digest).items():
            self.assertEqual(receipt[key], value, key)

    def test_qualification_admits_intel_and_refuses_other_hosts(self):
        with self.assertRaisesRegex(ValueError, self.message("architecture")):
            self.qualify(machine="ppc")
        self.assertFalse(self.work.exists())

        def intel(executable, startup, destination, operation, native):
            raise KeyError("reached")

        with self.assertRaises(KeyError):
            self.qualify(observe=intel, machine="x86_64")
        self.assertEqual(self.supervisor_receipt()["architecture"], "x86_64")

    def failed(self, message, **options):
        with self.assertRaises(BaseException) as caught:
            self.qualify(**options)
        self.assertEqual(str(caught.exception), message)
        receipt = self.supervisor_receipt()
        self.assertEqual(receipt["status"], "error")
        self.assertEqual(receipt["qualification_error"], message or type(caught.exception).__name__)
        return receipt

    def during(self, action):
        def observe(*arguments):
            return self.observed(*arguments, during=action)

        return observe

    def test_drift_during_observation_refuses(self):
        source = self.root / "repo" / self.dependencies[0]
        self.failed(
            self.message("source_changed"),
            observe=self.during(lambda: source.write_text("changed")),
        )
        source.write_text("source of " + self.dependencies[0])
        revisions = iter(["a" * 40] + ["c" * 40] * 9)
        self.failed(self.message("source_changed"), revision=lambda _: next(revisions))

        def rewrite():
            (self.work / self.startup_name).write_text("changed")

        def redirect():
            path = self.work / self.startup_name
            path.rename(self.work / "moved")
            path.symlink_to(self.work / "moved")

        for action in (rewrite, redirect):
            self.failed(self.message("payload_changed"), observe=self.during(action))

    def test_an_interruption_without_text_is_named_by_type(self):
        def interrupted(*_):
            raise KeyboardInterrupt

        receipt = self.failed("", observe=interrupted)
        self.assertEqual(receipt["final_log_error"], self.message("missing") + "launch.stdout")

    def test_receipt_of_another_child_is_refused_after_retirement(self):
        def observe(*arguments):
            result = self.observed(*arguments)
            result["native_owner"].update(worker_pid=712, group_id=712)
            return result

        with self.assertRaisesRegex(ValueError, ": pid$"):
            self.qualify(observe=observe)

    def test_logs_and_drift_are_checked_again_after_retirement(self):
        def late(*arguments):
            result = self.observed(*arguments)
            (self.destination / "console.txt").write_text("error")
            return result

        self.failed(self.message("failure") + "console.txt", observe=late)

        def drift(*arguments):
            result = self.observed(*arguments)
            (self.work / self.startup_name).write_text("changed")
            return result

        self.failed(self.message("payload_changed"), observe=drift)

    def test_a_log_error_appearing_at_the_very_end_refuses(self):
        calls = []

        def unchanged():
            calls.append(1)
            # Four calls: before launch, twice in supervision, once after it.
            if len(calls) == 4:
                (self.destination / "console.txt").write_text("error")

        with self.assertRaisesRegex(ValueError, self.message("final")):
            self.qualify(unchanged=unchanged)
        receipt = self.supervisor_receipt()
        self.assertEqual(receipt["status"], "error")
        self.assertEqual(receipt["final_log_error"], self.message("failure") + "console.txt")

    def test_startup_script_runs_the_probe_and_publishes_atomically(self):
        self.qualify()
        copy_dir = self.root / "lua"
        copy_dir.mkdir()
        produced = self.root / "produced"
        produced.mkdir()
        shutil.copy(self.work / self.startup_name, copy_dir)
        (copy_dir / self.config_name).write_text(
            json.dumps({"output_dir": str(produced)}), encoding="utf-8"
        )
        (copy_dir / self.module_name).write_text(self.FAKE_MODULE, encoding="utf-8")
        (copy_dir / "harness.lua").write_text(FAKE_HS, encoding="utf-8")
        outcome = subprocess.run(
            ["lua", str(copy_dir / "harness.lua"), str(copy_dir / self.startup_name)],
            capture_output=True,
            text=True,
            check=False,
            timeout=30,
        )
        self.assertEqual(outcome.returncode, 0, outcome.stderr)
        written = {path.name: path.read_text() for path in produced.iterdir()}
        self.assertEqual(written, self.startup_outputs(str(produced)))

    FAKE_MODULE = (
        "return {run=function(config,done)\n"
        ' done("RESULT:"..config.output_dir,"EVALUATIONS")\n'
        "end}\n"
    )

    def startup_outputs(self, produced):
        return {
            "console.txt": "CONSOLE",
            "evaluations.json": "EVALUATIONS|true|true",
            "result.json": "RESULT:" + produced + "|true|true",
        }


FAKE_HS = """
hs = {console = {getConsole = function() return "CONSOLE" end}}
package.preload["hs.json"] = function()
  return {
    read = function(path)
      local file = assert(io.open(path, "rb"))
      local text = file:read("a")
      file:close()
      return {output_dir = text:match('"output_dir": "([^"]*)"')}
    end,
    write = function(value, path, pretty, replace)
      local file = assert(io.open(path, "wb"))
      file:write(value, "|", tostring(pretty), "|", tostring(replace))
      file:close()
      return true
    end,
  }
end
dofile(arg[1])
"""
