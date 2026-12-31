#!/usr/bin/env python3
# tools/diagnostics/macos/ollama/tests/macos_managed_ollama_receiving_run_flow_mutation_test.py
"""Pin the create, pull, inference and cancellation sequence and its refusals."""

import json
import sys
import unittest
from unittest import mock
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import macos_managed_ollama_receiving as owner
from macos_managed_ollama_receiving_run_mutation_support import (
    DIAGNOSTICS,
    LAYERS,
    MODEL_SHA256,
    MODEL_SOURCE,
    RunWorld,
    name_of,
)

MODEL = "owned.test:443/library/native-pulled:latest"


class Sequence(RunWorld):
    def test_the_stages_run_in_order_and_the_receipt_closes_them(self):
        value = self.run_receiver()
        api = {"API": "1"}
        self.assertEqual(
            [event[:2] for event in self.events],
            [
                ("prepare", "prepare"),
                ("start", "create"),
                ("stop", "create"),
                ("set_model", "create"),
                ("start", "pull"),
                ("owner", "pull"),
                ("retirement", "pull"),
                ("inference", "pull"),
                ("owner", "cancel"),
                ("owner", "cancel"),
                ("retirement", "cancel"),
            ],
        )
        self.assertEqual([e[2] for e in self.events if e[0] == "start"], [True, False])
        self.assertEqual([e[2] for e in self.events if e[0] == "owner"], [api] * 3)
        blobs = {name_of(data): data for data in LAYERS.values()}
        self.assertEqual(self.events[3][2:], (self.manifest(), blobs))
        self.assertEqual(self.events[7][2], MODEL)
        self.assertEqual(self.pulls, [(MODEL, None), (MODEL.replace("pulled", "cancel"), 30)])
        self.assertEqual(self.cancel_row, 3)
        self.assertEqual(
            value.receipt,
            {
                "pull_error_classes": ["connect"],
                "pull_statuses": ["pulling manifest"],
                "manifest_sha256": name_of(self.manifest())[7:],
                "model_sha256": MODEL_SHA256,
                "blob_sha256": {key: key[7:] for key in blobs},
                "progress_rows": 2,
                "inference_eval_count": 2,
                "native_pull_retired": True,
                "native_cancel_retired": True,
                "native_sockets": 0,
                "origin_requests": self.records[:2],
            },
        )

    def test_the_model_is_created_over_the_loopback_server_api(self):
        value = self.run_receiver()
        ((arguments, environment, modelfile),) = self.commands
        gguf = self.work / "native.gguf"
        self.assertEqual(
            arguments,
            ["/store/ollama", "create", "native-source", "-f", str(self.work / "Modelfile")],
        )
        self.assertEqual(
            environment,
            {"CLEAN": "1", "OLLAMA_HOST": "127.0.0.1:4321", "OLLAMA_CREATE_REMOTE": "1"},
        )
        self.assertEqual(
            modelfile,
            f"FROM {gguf}\nPARAMETER num_predict 2\nPARAMETER num_ctx 64\n"
            "PARAMETER num_gpu 0\nPARAMETER temperature 0\n",
        )
        self.assertEqual(
            value.source_hashes[MODEL_SOURCE],
            owner.digest(DIAGNOSTICS / "macos/ollama/ollama_native_tiny_gguf.py"),
        )
        self.assertEqual(
            json.loads(value.settings.read_bytes()),
            {"ProxyAutoConfigEnable": 1, "ProxyAutoConfigJavaScript": "PAC"},
        )
        self.assertEqual(value.fixture.pac, "PAC")

    def test_the_generator_is_loaded_under_a_name_of_its_own(self):
        with mock.patch.dict(sys.modules):
            sys.modules.pop("", None)
            self.run_receiver()
            self.assertNotIn("", sys.modules)


class PacUrl(RunWorld):
    profile = "pac-url"

    def test_the_settings_name_the_pac_location(self):
        self.assertEqual(
            json.loads(self.run_receiver().settings.read_bytes()),
            {"ProxyAutoConfigEnable": 1, "ProxyAutoConfigURLString": "http://pac"},
        )


class ExplicitProxy(RunWorld):
    profile = "explicit-proxy"

    def test_only_the_explicit_proxy_route_is_accepted(self):
        self.assertEqual(self.run_receiver().receipt["native_sockets"], 0)


class PullFailures(RunWorld):
    def refused_pull(self, refusal):
        self.refusal = refusal
        with self.assertRaises(type(refusal)):
            self.run_receiver()
        return self.value.receipt

    def test_a_raised_pull_keeps_its_closed_reason_and_fixture_facts(self):
        refusal = RuntimeError("first", "second")
        refusal.reason = "r" * 32
        receipt = self.refused_pull(refusal)
        self.assertEqual(
            receipt["pull_refusal"], {"exception_class": "RuntimeError", "reason": "r" * 32}
        )
        self.assertEqual(receipt["pull_errors"], ["dial: connection refused"])
        self.assertEqual(
            receipt["origin_requests"],
            [{"event": "origin", "route": "r", "method": None, "path": "/p"}],
        )

    def test_a_reason_is_one_short_text_argument(self):
        for arguments, reason in (
            (("state",), "state"),
            (("r" * 33,), None),
            (("state", "extra"), None),
            ((7,), None),
        ):
            with self.subTest(arguments=arguments):
                self.doCleanups()
                self.setUp()
                receipt = self.refused_pull(RuntimeError(*arguments))
                self.assertEqual(receipt["pull_refusal"]["reason"], reason)

    def test_an_unsuccessful_pull_is_refused_with_its_errors(self):
        self.pull_answer = False
        self.refuses("actual_pull_success", self.run_receiver)
        self.assertIn("pull_errors", self.value.receipt)


class Refusals(RunWorld):
    def test_each_published_fact_is_required(self):
        def two_manifests():
            self.manifest_count = 2

        def short_layer():
            self.layer_fault = lambda data: data[:-1]

        def changed_layer():
            self.layer_fault = lambda data: data[::-1]

        def no_acknowledgement():
            self.pending_after_pull = False

        def pull_not_retired():
            self.still_pending = True

        def extra_manifest():
            self.received_manifests = ["native-pulled", "other"]

        def changed_manifest():
            self.received_fault = b"{}"

        def no_cancelled_body():
            self.cancel_rows = [{"digest": "held", "completed": 0}]

        def cancel_without_daemon_work():
            self.pending_after_cancel = False

        def partial_model():
            self.partial = True

        def open_socket():
            self.active = 1

        def no_query():
            self.records = [
                dict(row, path="/v2/m") if "path" in row else row for row in self.records
            ]

        def one_route():
            self.records = [row for row in self.records if row.get("route") != "second"]

        def peer_not_closed():
            self.records[-1] = {"event": "held_closed", "closed": False}

        def no_close_event():
            self.records[-1] = {"event": "other", "closed": True}

        for code, fault in (
            ("actual_created_manifest", two_manifests),
            ("actual_created_blob", short_layer),
            ("actual_created_blob", changed_layer),
            ("http_exit_is_not_daemon_ack", no_acknowledgement),
            ("actual_pull_retired", pull_not_retired),
            ("exact_manifest_publication", extra_manifest),
            ("exact_manifest_publication", changed_manifest),
            ("actual_cancelled_body", no_cancelled_body),
            ("actual_cancelled_body", cancel_without_daemon_work),
            ("cancel_does_not_publish_partial_model", partial_model),
            ("actual_origin_and_proxy_sockets_retired", open_socket),
            ("actual_full_query_reached_origin", no_query),
            ("actual_full_url_route_selection", one_route),
            ("actual_cancelled_tls_peer_closed", peer_not_closed),
            ("actual_cancelled_tls_peer_closed", no_close_event),
        ):
            with self.subTest(code=code, fault=fault.__name__):
                self.doCleanups()
                self.setUp()
                fault()
                self.refuses(code, self.run_receiver)

    def test_a_cancelled_operation_must_retire(self):
        def retirement(pulling):
            pulling.pending = self.value.stage == "cancel"

        self.retirement = retirement
        self.refuses("actual_cancelled_operation_retired", self.run_receiver)

    def test_received_blobs_must_be_the_created_bytes(self):
        publish = self.publish

        def corrupt():
            publish()
            blob = self.home / ".ollama/models/blobs" / name_of(b"weights").replace(":", "-")
            blob.write_bytes(b"other")

        self.publish = corrupt
        self.refuses("exact_blob_publication", self.run_receiver)

    def test_the_receiving_store_must_start_empty(self):
        (self.home / ".ollama/models").mkdir(parents=True)
        self.refuses("empty_default_receiving_store", self.run_receiver)

    def test_the_model_must_be_the_independent_vector(self):
        for data in (bytes(51072), b"short"):
            writer = mock.Mock(write=lambda path, data=data: path.write_bytes(data))
            with self.subTest(size=len(data)), mock.patch.object(owner, "load", lambda *a: writer):
                self.refuses("independent_gguf_vector", self.run_receiver)


if __name__ == "__main__":
    unittest.main()
