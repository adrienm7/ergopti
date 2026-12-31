#!/usr/bin/env python3
# tools/diagnostics/macos/ollama/tests/macos_managed_ollama_receiving_run_mutation_support.py
"""Drive the whole receiving run over a fake daemon, registry and pull owner.

The tiny model, the producer store and the receiving store are real temporary
files; no daemon, command or socket starts.
"""

import sys
import contextlib
import hashlib
import json
import os
import shutil
import unittest
from pathlib import Path
from types import SimpleNamespace
from unittest import mock

from macos_managed_ollama_receiving_mutation_support import Temporary

sys.path.insert(0, str(Path(__file__).resolve().parents[4] / "lib" / "_generated"))
from repo_paths import rel  # noqa: E402  (generated projection)

DIAGNOSTICS = Path(__file__).resolve().parents[3]
MODEL_SOURCE = f"{rel('tools', 'diagnostics')}/macos/ollama/ollama_native_tiny_gguf.py"
MODEL_SHA256 = "a85aba87b0e9e724d0b499d12d4dcb9fd2ede378c96ffad75a70a919f2c00c0a"
LAYERS = {"config": b"{}", "model": b"weights"}


def name_of(data):
    return "sha256:" + hashlib.sha256(data).hexdigest()


class Owner:
    """One scripted pull owner, live until the run retires it."""

    def __init__(self, world):
        self.world, self.pending = world, False

    def pull(self, model, callback, timeout=None):
        self.world.pulls.append((model, timeout))
        if "native-cancel" in model:
            return self.cancel(callback)
        rows = [{"status": "pulling manifest"}, {"error": "dial: connection refused"}]
        for row in rows:
            callback(row)
        if self.world.refusal is not None:
            raise self.world.refusal
        self.world.publish()
        self.pending = self.world.pending_after_pull
        return self.world.pull_answer

    def cancel(self, callback):
        self.pending = self.world.pending_after_cancel
        for index, row in enumerate(self.world.cancel_rows):
            self.world.cancel_row = index
            callback(row)


class RunWorld(Temporary):
    profile = "pac-inline"

    def setUp(self):
        super().setUp()
        self.repository = self.root / "repository"
        source = self.repository / MODEL_SOURCE
        source.parent.mkdir(parents=True)
        shutil.copy(DIAGNOSTICS / "macos/ollama/ollama_native_tiny_gguf.py", source)
        self.work, self.home = self.root / "work", self.root / "home"
        self.work.mkdir()
        self.home.mkdir()
        self.events, self.pulls, self.commands = [], [], []
        self.refusal, self.pull_answer = None, True
        self.pending_after_pull = self.pending_after_cancel = True
        self.cancel_rows = [
            {"digest": "held", "completed": 0},
            {"digest": "other", "completed": 5},
            {"digest": "held"},
            {"digest": "held", "completed": 1},
            {"digest": "held", "completed": 2},
        ]
        self.cancel_row = None
        routes = ["first", "second"] if self.profile != "explicit-proxy" else ["first"]
        origins = [
            {"event": "origin", "route": route, "path": "/v2/m?native=manifest"} for route in routes
        ]
        self.records = [*origins, {"event": "held_closed", "closed": True}]
        self.active = 0
        self.manifest_count, self.layer_fault = 1, None
        self.received_manifests, self.received_fault = ["native-pulled"], None
        self.partial = self.still_pending = False

    def manifest(self):
        layers = {key: {"digest": name_of(data), "size": len(data)} for key, data in LAYERS.items()}
        return json.dumps({"config": layers["config"], "layers": [layers["model"]]}).encode()

    def command(self, arguments, environment, timeout=60):
        self.commands.append((arguments, environment, (self.work / "Modelfile").read_text()))
        store = self.home / "producer-models"
        for index in range(self.manifest_count):
            path = store / "manifests-v2/h/library" / str(index) / "latest"
            path.parent.mkdir(parents=True)
            path.write_bytes(self.manifest())
        (store / "blobs").mkdir(parents=True)
        for data in LAYERS.values():
            stored = self.layer_fault(data) if self.layer_fault else data
            (store / "blobs" / name_of(data).replace(":", "-")).write_bytes(stored)

    def publish(self):
        receiving = self.home / ".ollama/models"
        for model in self.received_manifests:
            path = receiving / "manifests-v2/h/library" / model / "latest"
            path.parent.mkdir(parents=True, exist_ok=True)
            path.write_bytes(self.received_fault or self.manifest())
        (receiving / "blobs").mkdir(exist_ok=True)
        for data in LAYERS.values():
            (receiving / "blobs" / name_of(data).replace(":", "-")).write_bytes(data)

    def note(self, event, *detail):
        self.events.append((event, self.value.stage, *detail))

    def retirement(self, pulling):
        self.note("retirement")
        pulling.pending = self.still_pending
        if self.partial and self.value.stage == "cancel":
            path = self.home / ".ollama/models/manifests-v2/h/library/native-cancel/latest"
            path.parent.mkdir(parents=True)
            path.write_bytes(b"{}")

    def make_owner(self):
        self.note("owner", dict(os.environ))
        return Owner(self)

    def subject(self):
        value = self.value = self.receiver(
            root=self.repository,
            work=self.work,
            home=self.home,
            source_hashes={},
            stage="prepare",
            port=4321,
            clean={"CLEAN": "1"},
            binary=Path("/store/ollama"),
            api_environment={"API": "1"},
            options=SimpleNamespace(profile=self.profile),
            settings=self.root / "settings.json",
            registry=SimpleNamespace(
                held_digest="held",
                set_model=lambda *a: self.note("set_model", *a),
                pac=lambda: "PAC",
            ),
            fixture=SimpleNamespace(
                host="owned.test",
                origin_port=443,
                pac_url="http://pac",
                lock=contextlib.nullcontext(),
                records=[{"event": "origin", "route": "r", "path": "/p"}],
                stats=lambda: {"active": self.active, "records": self.records},
            ),
        )
        value.prepare = lambda: self.note("prepare")
        value.start = lambda producer=False: self.note("start", producer)
        value.stop = lambda: self.note("stop")
        value.own_command = self.command
        value.owner = self.make_owner
        value.retirement = self.retirement
        value.receive_inference = lambda model: self.note("inference", model) or 2
        return value

    def run_receiver(self):
        value = self.subject()
        with mock.patch.dict(os.environ, {"OUTSIDE": "1"}):
            value.run()
        return value


if __name__ == "__main__":
    unittest.main()
