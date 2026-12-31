# tools/diagnostics/macos/number-row/tests/number_row_current_test_causal_command_mutation_test.py
"""The command line of the current-fixture causal owner."""

import contextlib
import io
import json
import os
import subprocess
import sys
import unittest
from pathlib import Path
from types import SimpleNamespace
from unittest import mock

from number_row_current_test_causal_support import (
    HEAD,
    REPOSITORY,
    TEST_PATH,
    Controlled,
    core,
    sha,
    subject,
)

SHAS = ("base-approval", "network-approval", "test-approval", "build-approval")
RECEIVE_PATHS = (
    "original-producer",
    "test-source",
    "log",
    "transport",
    "tis-root",
    "receipt",
    "tis-stdout",
    "tis-stderr",
    "node",
)
FAILED = {
    "schema": 1,
    "expected_red_received": False,
    "canonical_product_source_qualified": False,
    "physical_keyboard_qualified": False,
    "application_launch_qualified": False,
}


class Command(Controlled):
    """Admission and the stages are fakes; arguments and receipts are real."""

    def setUp(self):
        super().setUp()
        self.root = self.folder()
        previous = os.getcwd()
        os.chdir(REPOSITORY)
        self.addCleanup(os.chdir, previous)
        self.network = mock.Mock()
        self.load = self.patch(
            subject, "load_dependencies", return_value=(self.network, core, "retained")
        )
        self.frame = self.patch(subject, "verify_source_frame")
        self.contract = (
            Path("recipe"),
            Path("base-approval"),
            "base-approval-digest",
            Path("network-approval"),
            "network-approval-digest",
        )

    def argv(self, command, **changes):
        options = {"recipe": "recipe", **{name: name for name in SHAS}}
        options.update({name + "-sha256": name + "-digest" for name in SHAS})
        if command == "generate":
            options["output"] = str(self.root / "output.json")
        else:
            options.update(composition="composition", projection=str(self.root / "projection"))
            options.update({"composition-sha256": "composition-digest", "leg": "positive"})
        if command == "materialize":
            options["evidence"] = "evidence"
        if command == "receive":
            options.update({name: str(self.root / name) for name in RECEIVE_PATHS})
            options.update({"session": "session", "swift-exit": "1", "capture-exit": "0"})
        options.update(changes)
        argv = ["owner", "--head", HEAD, "--owner-sha256", "owner", command]
        for name, value in options.items():
            if value is not None:
                argv += ["--" + name, value]
        return argv

    def run_main(self, argv):
        output = io.StringIO()
        with mock.patch.object(sys, "argv", argv), contextlib.redirect_stdout(output):
            status = subject.main()
        return status, output.getvalue()

    def rejected(self, argv):
        errors = io.StringIO()
        with contextlib.redirect_stderr(errors), self.assertRaises(SystemExit) as caught:
            self.run_main(argv)
        self.assertEqual(caught.exception.code, 2)
        self.load.assert_not_called()

    def approvals(self):
        return (
            Path("test-approval"),
            "test-approval-digest",
            Path("build-approval"),
            "build-approval-digest",
        )


class Parsing(Command):
    def test_requires_every_option_of_every_command(self):
        for command in ("generate", "materialize", "receive"):
            argv = self.argv(command)
            for index in range(1, len(argv)):
                if argv[index].startswith("--"):
                    with self.subTest(command=command, option=argv[index]):
                        self.rejected(argv[:index] + argv[index + 2 :])
        self.rejected(["owner", "--head", HEAD, "--owner-sha256", "owner"])

    def test_refuses_other_values(self):
        self.rejected(self.argv("materialize", leg="other"))
        self.rejected(self.argv("receive", **{"swift-exit": "x"}))
        self.rejected(self.argv("receive", **{"capture-exit": "x"}))

    def test_refuses_an_owner_outside_its_committed_path(self):
        message = "exact committed current-test owner path required"
        argv = self.argv("generate")
        os.chdir(self.root)
        self.refused(message, self.run_main, argv)
        link = self.root / subject.OWNER_PATH
        link.parent.mkdir(parents=True)
        link.symlink_to(subject.__file__)
        with mock.patch.object(subject, "__file__", str(link)):
            self.refused(message, self.run_main, argv)
        self.load.assert_not_called()

    def test_describes_itself(self):
        script = str(REPOSITORY / subject.OWNER_PATH)
        answer = subprocess.run(
            [sys.executable, script, "--help"],
            capture_output=True,
            text=True,
            env={**os.environ, "COLUMNS": "200"},
        )
        self.assertEqual(answer.returncode, 0)
        self.assertIn(subject.__doc__, answer.stdout)
        self.assertIn("{generate,materialize,receive}", answer.stdout)


class Stages(Command):
    def test_generates_and_publishes_the_composition(self):
        create = self.patch(subject, "create_composition", return_value={"b": 1, "a": 2})
        status, printed = self.run_main(self.argv("generate"))
        data = (self.root / "output.json").read_bytes()
        self.assertEqual(data, b'{\n  "a": 2,\n  "b": 1\n}\n')
        self.assertEqual(status, 0)
        self.assertEqual(
            json.loads(printed),
            {"actual_commit": HEAD, "composition_sha256": sha(data), "native_execution": "UNRUN"},
        )
        self.load.assert_called_once_with(REPOSITORY, HEAD, "owner")
        self.network.new_outside_file.assert_called_once_with(REPOSITORY, self.root / "output.json")
        create.assert_called_once_with(
            core, self.network, REPOSITORY, HEAD, self.contract, *self.approvals()
        )
        self.frame.assert_called_once_with(
            self.network, core, REPOSITORY, HEAD, "owner", "retained"
        )

    def test_materializes_the_requested_leg(self):
        materialize = self.patch(subject, "materialize", return_value={"actual_commit": "x"})
        status, printed = self.run_main(self.argv("materialize"))
        self.assertEqual(status, 0)
        self.assertEqual(json.loads(printed), {"actual_commit": "x", "native_execution": "UNRUN"})
        materialize.assert_called_once_with(
            core,
            self.network,
            REPOSITORY,
            HEAD,
            self.contract,
            *self.approvals(),
            Path("composition"),
            "composition-digest",
            self.root / "projection",
            Path("evidence"),
            "positive",
        )
        self.frame.assert_called_once()


class Receiving(Command):
    def setUp(self):
        super().setUp()
        for name, data in (
            ("test-source", b"tests"),
            ("log", "é log".encode()),
            ("transport", b"transport"),
            ("original-producer", b"original"),
        ):
            (self.root / name).write_bytes(data)
        projected = self.root / "projection" / TEST_PATH
        projected.parent.mkdir(parents=True)
        projected.write_bytes(b"tests")
        self.patch(core, "TRANSPORT_SHA", sha(b"transport"))
        self.proofs = [{"n": 1}, {"n": 2}]
        self.verify = self.patch(subject, "verify_projection", side_effect=self.proofs)
        self.answer = SimpleNamespace(returncode=0, stdout=b'{"t": 1}', stderr=b"noise")
        self.node = self.patch(subject.subprocess, "run", return_value=self.answer)
        self.positive = self.patch(subject, "evaluate_positive", return_value={"ok": "positive"})
        self.negative = self.patch(subject, "evaluate", return_value={"ok": "red"})

    def receive(self, **changes):
        status, printed = self.run_main(self.argv("receive", **changes))
        self.assertEqual(printed, "")
        data = (self.root / "receipt").read_bytes()
        self.assertTrue(data.endswith(b"}\n"))
        self.assertEqual(data, (json.dumps(json.loads(data), sort_keys=True) + "\n").encode())
        return status, json.loads(data)

    def reason(self, message):
        status, result = self.receive()
        self.assertEqual((status, result), (1, {**FAILED, "reason": message}))

    def test_receives_the_positive_leg(self):
        status, result = self.receive()
        self.assertEqual(status, 0)
        self.assertEqual(result, {"ok": "positive", "projection_proof": {"n": 2}})
        self.assertEqual((self.root / "tis-stdout").read_bytes(), b'{"t": 1}')
        self.assertEqual((self.root / "tis-stderr").read_bytes(), b"noise")
        self.positive.assert_called_once_with(core, b"tests", "é log", 1, 0, {"t": 1}, 0)
        self.negative.assert_not_called()
        self.node.assert_called_once_with(
            [
                str(self.root / "node"),
                "-e",
                core.TIS_SCRIPT,
                str(self.root / "transport"),
                str(self.root / "tis-root"),
                "session",
            ],
            capture_output=True,
            timeout=15,
            check=False,
        )
        expected = mock.call(
            core,
            self.network,
            REPOSITORY,
            HEAD,
            self.contract,
            *self.approvals(),
            Path("composition"),
            "composition-digest",
            self.root / "projection",
            b"original",
            "positive",
        )
        self.assertEqual(self.verify.call_args_list, [expected, expected])
        self.assertEqual(self.frame.call_count, 2)
        self.assertEqual(
            self.network.new_outside_file.call_args_list,
            [
                mock.call(REPOSITORY, self.root / name)
                for name in ("receipt", "tis-stdout", "tis-stderr")
            ],
        )

    def test_receives_the_counterfactual_leg(self):
        status, result = self.receive(leg="counterfactual")
        self.assertEqual((status, result["ok"]), (0, "red"))
        self.positive.assert_not_called()

    def test_passes_no_closures_from_a_failed_decoder(self):
        self.answer.returncode = 3
        self.receive()
        self.positive.assert_called_once_with(core, b"tests", "é log", 1, 0, None, 3)

    def test_records_a_detached_test_source(self):
        (self.root / "test-source").write_bytes(b"other")
        self.reason("current test source detached from projection")

    def test_records_a_changed_transport(self):
        (self.root / "transport").write_bytes(b"other")
        self.reason("unchanged TIS transport required")
        self.node.assert_not_called()

    def test_records_each_expected_kind_of_failure(self):
        for number, error in enumerate(
            (
                OSError("os"),
                UnicodeError("unicode"),
                ValueError("value"),
                subprocess.TimeoutExpired("node", 15),
            )
        ):
            self.verify.side_effect = error
            with self.subTest(error=error):
                self.reason(str(error))
                (self.root / "receipt").unlink()
        self.assertEqual(number, 3)


if __name__ == "__main__":
    unittest.main()
