#!/usr/bin/env python3
# tools/diagnostics/macos/ollama/tests/macos_managed_ollama_receiving_catalogue_mutation_test.py
"""Pin the loopback projection of a release catalogue over a fake catalogue owner."""

import sys
import hashlib
import json
import unittest
from pathlib import Path
from types import SimpleNamespace
from unittest import mock

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import macos_managed_ollama_receiving as owner
from macos_managed_ollama_receiving_mutation_support import Temporary

sys.path.insert(0, str(Path(__file__).resolve().parents[4] / "lib" / "_generated"))
from repo_paths import rel  # noqa: E402  (generated projection)

STAGER = f"{rel('tools.build')}/macos/managed-ollama/stage-macos-managed-ollama-catalogue.py"
CONTRACT = "common/ai/data/managed_ollama_runtime.json"


class Catalogue(Temporary):
    def setUp(self):
        super().setUp()
        self.repository = self.root / "repository"
        self.policy_path = self.repository / owner.rel(
            "ai", "adapters/python/managed_ollama_runtime.py"
        )
        for path in (self.repository / STAGER, self.policy_path):
            path.parent.mkdir(parents=True, exist_ok=True)
            path.write_text(path.name)
        self.channels = self.put("channels.json", {"unreleased_build_channel": "dev"})
        self.payload = self.root / "payload"
        (self.payload / CONTRACT).parent.mkdir(parents=True)
        (self.payload / CONTRACT).write_bytes(b"contract")
        self.plan("unpublished-ci")
        self.admitted, self.selected, self.loads = [], [], []
        self.during_publication = None
        self.current_error = None
        self.destination = self.root / "destination.json"

    def put(self, name, value):
        path = self.root / name
        path.write_text(json.dumps(value))
        return path

    def plan(self, mode, url=None):
        self.publication = {"mode": mode, "tag": "v1", "repository": "o/r"}
        if url is None:
            planned = mode == "planned-release"
            url = "https://github.com/o/r/releases/download/v1/a.tgz" if planned else ""
        self.catalogue = self.put(
            "catalogue.json",
            {
                "publication": self.publication,
                "assets": {"macos-arm64": {"filename": "a.tgz", "url": url}},
            },
        )

    def publish(self, root, inputs, **request):
        if self.during_publication:
            self.during_publication()
        if request.get("tag") == "":
            return {"mode": "unpublished", "channel": request["channel"]}
        return dict(self.publication)

    def load(self, name, path):
        self.loads.append(name)
        if Path(path) == self.policy_path:
            return SimpleNamespace(select_asset=lambda *a: self.selected.append(a))
        world = self

        class Inputs:
            def __init__(self):
                self.files = {}

            def admit(self, admitted):
                world.admitted.append(admitted)
                self.files[admitted] = (b"", owner.digest(admitted))

            def read_json(self, source):
                self.admit(source)
                return json.loads(source.read_bytes())

            def current(self):
                if world.current_error:
                    raise world.current_error

        return SimpleNamespace(
            Inputs=Inputs,
            CHANNELS="channels",
            source_file=lambda root, name: self.channels,
            publication=self.publish,
        )

    def project(self):
        self.value = self.receiver(
            root=self.repository,
            source_hashes={},
            options=SimpleNamespace(catalogue=self.catalogue),
            input_hashes={"catalogue": owner.digest(self.catalogue)},
        )
        with mock.patch.object(owner, "load", self.load):
            self.value.receiving_catalogue(self.destination, self.payload)
        return self.value

    def test_only_publication_routing_is_removed(self):
        for mode in ("unpublished-ci", "planned-release"):
            with self.subTest(mode=mode):
                self.plan(mode)
                self.selected.clear()
                value = self.project()
                expected = {
                    "assets": {"macos-arm64": {"filename": "a.tgz", "url": ""}},
                    "publication": {"mode": "unpublished", "channel": "dev"},
                }
                encoded = (json.dumps(expected, indent="\t", sort_keys=True) + "\n").encode()
                self.assertEqual(self.destination.read_bytes(), encoded)
                original = self.catalogue.read_bytes()
                self.assertEqual(
                    self.selected,
                    [
                        (b"contract", original, "macos-arm64"),
                        (b"contract", encoded, "macos-arm64"),
                    ],
                )
                self.assertEqual(
                    value.receipt["receiving_catalogue"],
                    {
                        "purpose": "owned-loopback-fixture",
                        "original_sha256": hashlib.sha256(original).hexdigest(),
                        "original_publication": self.publication,
                        "projected_sha256": hashlib.sha256(encoded).hexdigest(),
                    },
                )

    def test_every_repository_input_is_bound_by_hash(self):
        value = self.project()
        self.assertEqual(
            value.source_hashes,
            {
                path.relative_to(self.repository).as_posix(): owner.digest(path)
                for path in (self.repository / STAGER, self.policy_path)
            },
        )
        self.assertTrue(all(self.loads))
        self.assertEqual(len(set(self.loads)), 2)

    def test_an_unknown_plan_or_a_foreign_url_is_refused(self):
        for mode, url in (
            ("nightly", None),
            ("unpublished-ci", "https://elsewhere/a.tgz"),
            ("planned-release", "https://elsewhere/a.tgz"),
        ):
            with self.subTest(mode=mode):
                self.plan(mode, url)
                self.refuses("receiving_catalogue_publication", self.project)
                self.assertFalse(self.destination.exists())

    def test_a_stager_changed_during_projection_is_refused(self):
        self.during_publication = lambda: (self.repository / STAGER).write_text("changed")
        self.refuses("receiving_catalogue_source", self.project)
        self.assertFalse(self.destination.exists())

    def test_stale_inputs_keep_their_own_refusal(self):
        self.current_error = LookupError("stale")
        with self.assertRaisesRegex(LookupError, "stale"):
            self.project()
        self.assertFalse(self.destination.exists())


if __name__ == "__main__":
    unittest.main()
