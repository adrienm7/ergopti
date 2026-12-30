#!/usr/bin/env python3
# tools/diagnostics/macos/ollama/tests/macos_managed_ollama_receiving_edges_mutation_test.py
"""Pin the closed public projections, the module constants and the command line."""

import contextlib
import io
import json
import os
import runpy
import sys
import tempfile
import unittest
from pathlib import Path
from unittest import mock

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import macos_managed_ollama_receiving as owner
from macos_managed_ollama_receiving_mutation_support import Temporary

DIAGNOSTICS = Path(__file__).resolve().parents[3]
PHASES = """receiver_admission peer_load peer_acquisition peer_registry payload_copy
outgoing_sources outgoing_qualification listener_copy listener_sign listener_verify environment
archive_admission asset_peer runtime_install api_load complete""".split()
CLASSES = """RuntimeError RuntimeRefusal MissingReleaseCatalogue BootstrapFailure FixtureFailure
TimeoutExpired CalledProcessError FileNotFoundError PermissionError OSError ValueError TypeError
KeyError ImportError AttributeError AssertionError JSONDecodeError""".split()
CODES = (
    """independent_gguf_vector actual_full_query_reached_origin http_exit_is_not_daemon_ack
actual_daemon_version identity source actual_native_command actual_owned_daemon_listener
actual_pull_success native_receiving_input_changed publish unavailable
actual_origin_and_proxy_sockets_retired actual_retained_source_identity actual_archive_name
session actual_daemon_retirement actual_native_inference actual_receiver_duplicate_prepare
actual_pull_retired architecture archive peer_model_not_ready signature digest
actual_model_bytes capability compatibility_source_copy actual_daemon_readiness deadline connect
actual_listener_worker_changed exact_manifest_publication
actual_daemon_retirement_acknowledgement actual_receiver_start_state actual_model_layer
actual_cancelled_body actual_acquired_daemon_listener actual_created_blob actual_daemon_start
actual_full_url_route_selection actual_cancelled_tls_peer_closed exact_blob_publication
actual_operation_retirement actual_retained_source_bytes cancel_does_not_publish_partial_model
actual_source_close_debt genuine_macos_required native_receiving_source_changed protocol
runtime actual_source_admission_deadline actual_cancelled_operation_retired metadata
missing-catalogue native_command_retirement actual_created_manifest
empty_default_receiving_store""".split()
    + [
        # A published code, spelled as the receiver publishes it.
        "cancel" + "led"
    ]
)


class Projections(unittest.TestCase):
    def test_every_public_class_and_code_is_named(self):
        for name in CLASSES:
            with self.subTest(name=name):
                error = type(name, (Exception,), {})("identity")
                self.assertEqual(
                    owner._failure_observation(error),
                    {"exception_class": name, "code": "identity"},
                )
        for code in CODES:
            with self.subTest(code=code):
                self.assertEqual(owner._failure_observation(RuntimeError(code))["code"], code)

    def test_every_preparation_checkpoint_survives_both_projections(self):
        prepare = mock.Mock(stage="prepare")
        for phase in PHASES:
            for by_class in (False, True):
                with self.subTest(phase=phase, by_class=by_class):
                    prepare.prepare_phase, prepare.receipt = phase, {}
                    receipt = prepare.receipt if by_class else {}
                    owner.observe_failure(receipt, "primary_failure", KeyError(), prepare, by_class)
                    self.assertEqual(receipt["prepare_phase"], phase)

    def test_the_compiler_checkpoints_are_published(self):
        for phase in ("outgoing_compile", "outgoing_sign", "outgoing_verify", "outgoing_command"):
            with self.subTest(phase=phase):
                prepare = mock.Mock(stage="prepare", prepare_phase=phase)
                receipt = {}
                owner.observe_failure(receipt, "primary_failure", KeyError(), prepare)
                self.assertEqual(receipt["prepare_phase"], phase)

    def test_only_an_integer_error_number_names_an_os_cause(self):
        failure = OSError()
        failure.errno = 2.0
        self.assertEqual(owner.closed_failure_code(failure), {"family": "os", "code": "unknown"})

    def test_every_native_subcommand_is_named(self):
        for subcommand in ("create", "serve", "pull", "list", "show"):
            fact = owner.native_command_failure(["ollama", subcommand], 1, b"", ())
            self.assertEqual(fact["command"], subcommand)

    def test_the_tail_is_plain_non_empty_text(self):
        tail = b"first\n\n\x1b[2K\x1b[1;32msecond\x1b[0m\ttab\n   \n"
        fact = owner.native_command_failure(["ollama"], 1, tail, ())
        self.assertEqual(fact["output_tail"], ["first", "second tab"])


class Module(unittest.TestCase):
    def test_the_repository_root_is_the_checkout_holding_the_script(self):
        self.assertEqual(owner.ROOT, DIAGNOSTICS.parents[1])

    def test_its_loads_are_registered_under_their_names(self):
        self.assertTrue(owner.QUALIFIED.__name__)
        self.assertIs(sys.modules[owner.QUALIFIED.__name__], owner.QUALIFIED)
        with tempfile.TemporaryDirectory() as folder, mock.patch.dict(sys.modules):
            source = Path(folder) / "named.py"
            source.write_text("VALUE = 7\n")
            module = owner.load("owned_load_probe", source)
            self.assertIs(sys.modules["owned_load_probe"], module)
            self.assertEqual(module.VALUE, 7)

    def test_the_generated_projection_wins_over_a_same_named_module(self):
        with tempfile.TemporaryDirectory() as folder:
            Path(folder, "repo_paths.py").write_text("raise RuntimeError('decoy')\n")
            with mock.patch.dict(sys.modules):
                sys.modules.pop("repo_paths", None)
                with mock.patch.object(sys, "path", [folder, *sys.path]):
                    loaded = runpy.run_path(
                        str(DIAGNOSTICS / "macos/ollama/macos_managed_ollama_receiving.py")
                    )
        self.assertEqual(loaded["rel"].__module__, "repo_paths")


class CommandLine(Temporary):
    REQUIRED = ("archive", "catalogue", "launcher", "framework", "output", "profile")

    def arguments(self, without=None, profile="explicit-proxy"):
        values = dict.fromkeys(self.REQUIRED, "x") | {"profile": profile}
        values.pop(without, None)
        return ["x"] + [part for name, value in values.items() for part in ("--" + name, value)]

    def parsed(self, argv):
        errors = io.StringIO()
        with (
            mock.patch.object(owner.sys, "argv", argv),
            mock.patch.object(owner.sys, "platform", "linux"),
            contextlib.redirect_stderr(errors),
            self.assertRaises(SystemExit) as ended,
        ):
            owner.main()
        return ended.exception.code, errors.getvalue()

    def test_every_input_is_required(self):
        for name in self.REQUIRED:
            with self.subTest(name=name):
                code, errors = self.parsed(self.arguments(without=name))
                self.assertEqual(code, 2)
                self.assertIn("required: --" + name, errors)

    def test_each_declared_profile_reaches_the_host_check(self):
        for profile in ("pac-inline", "pac-url", "explicit-proxy"):
            with (
                self.subTest(profile=profile),
                mock.patch.object(owner.sys, "argv", self.arguments(profile=profile)),
                mock.patch.object(owner.sys, "platform", "linux"),
            ):
                self.refuses("genuine_macos_required", owner.main)

    def test_the_script_exits_with_the_receiving_status(self):
        argv = self.arguments()
        with (
            mock.patch.dict(sys.modules),
            mock.patch.object(sys, "argv", argv),
            mock.patch.object(sys, "platform", "linux"),
            self.assertRaisesRegex(RuntimeError, "^genuine_macos_required$"),
        ):
            runpy.run_path(
                str(DIAGNOSTICS / "macos/ollama/macos_managed_ollama_receiving.py"),
                run_name="__main__",
            )

    def test_a_refused_run_prints_its_closed_fields_in_order(self):
        root = self.root

        class Fake:
            def __init__(fake, options):
                fake.output, fake.stage = root, "pull"
                fake.receipt = {
                    "prepare_phase": "complete",
                    "native_command_failure": {"exit": 1},
                    "private_path": str(root),
                }

            def run(fake):
                raise RuntimeError("actual_pull_success")

            def close(fake):
                pass

        errors = io.StringIO()
        with (
            mock.patch.object(owner.sys, "argv", self.arguments()),
            mock.patch.object(owner.sys, "platform", "darwin"),
            mock.patch.object(owner, "Receiver", Fake),
            contextlib.redirect_stderr(errors),
        ):
            self.assertEqual(owner.main(), 1)
        line = errors.getvalue().removeprefix("native model receiving refused: ")
        printed = json.loads(line)
        self.assertEqual(
            list(printed),
            [
                "failed_stage",
                "native_command_failure",
                "prepare_phase",
                "primary_failure",
                "profile",
                "reason",
            ],
        )
        self.assertNotIn(str(root), line)
        os.unlink(root / "native-receiving.json")


if __name__ == "__main__":
    unittest.main()
