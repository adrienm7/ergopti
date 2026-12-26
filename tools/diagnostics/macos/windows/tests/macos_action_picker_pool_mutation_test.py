#!/usr/bin/env python3
# tools/diagnostics/macos/windows/tests/macos_action_picker_pool_mutation_test.py
"""Pin the whole ActionPicker pool receiver, from receipt schema to qualification.

PoolContract holds the rules shared by the native pool receivers; the layout
manager, permission dialog and metrics page mutation tests reuse it with their
own literal expectations. Hammerspoon is never run: the owned observation is a
fake, and only the generated startup script runs, in a plain Lua interpreter
against a fake hs.json and a fake probe module.
"""

import copy
import sys
import unittest
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[4] / "lib" / "_generated"))
from repo_paths import rel

DIAGNOSTICS = Path(__file__).resolve().parents[3]
sys.path.insert(0, str(DIAGNOSTICS))

from macos_action_picker_pool_contract_mutation_test import (
    DIAGNOSTICS as DIAGNOSTICS,
)
from macos_action_picker_pool_contract_mutation_test import (
    SRC,
    SupervisionContract,
    load,
)
from macos_action_picker_pool_contract_mutation_test import (
    Clock as Clock,
)
from macos_action_picker_pool_qualification_mutation_test import (
    QualificationContract,
)


class PoolContract(SupervisionContract, QualificationContract):
    """Every rule common to the private-observer receivers."""


class SchemaContract(PoolContract):
    """The receipt schema of the three controller-pool receivers."""

    def receipt(self, nonce="n" * 32, source_digest="b" * 64):
        value = {
            "schema_version": 1,
            "contract": self.contract,
            "observation": "private source-pinned observer; read-only Lua upvalue inspection",
            "nonce": nonce,
            "source_revision": "a" * 40,
            "source_manifest_digest": source_digest,
            "pid": 711,
            "version": "1.1.1",
            "arch": "arm64",
            "status": "ok",
            "errors": [],
            "native_input": "not attempted; no physical input, synthetic key or AppleEvent",
            "ucc_userdata_gc": "unmeasured; actual controller deliberately retained",
            "native_apis_unmodified": True,
            "a_retired_before_b_open": True,
            "same_ucc_exact": True,
            "distinct_views": True,
            "product_timer_baseline": 3,
            "product_timer_final": 3,
            **copy.deepcopy(self.fixed_extra),
        }
        value["a"] = {"window_id": 7, **copy.deepcopy(self.case)}
        value["b"] = {"window_id": 1, **copy.deepcopy(self.case)}
        return value

    def admit(self, value, architecture="arm64"):
        self.probe.validate(value, 711, "1.1.1", "n" * 32, "a" * 40, architecture, "b" * 64)

    def receipt_refused(self, message, value, architecture="arm64"):
        self.refused(f"{self.label} {message}", lambda: self.admit(value, architecture))

    def test_every_fixed_fact_is_exact(self):
        self.admit(self.receipt())
        intel = self.receipt()
        intel["arch"] = "x86_64"
        self.admit(intel, "x86_64")
        empty = self.receipt()
        empty["product_timer_baseline"] = empty["product_timer_final"] = 0
        self.admit(empty)
        self.receipt_refused("receipt is not an object", [])
        value = self.receipt()
        value.update(status="bad", errors=["why"])
        self.receipt_refused("observation failed: ['why']", value)
        skipped = ("status", "product_timer_baseline", "product_timer_final", "a", "b")
        for key in self.receipt():
            if key in skipped:
                continue
            value = self.receipt()
            value[key] = [value[key]]
            with self.subTest(key=key):
                self.receipt_refused("native identity or measurement differs: " + key, value)
        for change in (lambda v: v.pop("nonce"), lambda v: v.update(extra=1)):
            value = self.receipt()
            change(value)
            self.receipt_refused("receipt schema differs", value)
        value = self.receipt()
        value["arch"] = "mips"
        self.receipt_refused("architecture unsupported", value, "mips")

    def test_timer_and_case_facts_are_exact(self):
        for baseline in (-1, True, "3"):
            value = self.receipt()
            value["product_timer_baseline"] = value["product_timer_final"] = baseline
            self.receipt_refused("timer baseline missing", value)
        for final in (4, 3.0):
            value = self.receipt()
            value["product_timer_final"] = final
            self.receipt_refused("product timer cleanup debt remains", value)
        for name in ("a", "b"):
            for change in ([], {**self.receipt()[name], "extra": 1}):
                value = self.receipt()
                value[name] = change
                self.receipt_refused("case schema differs: " + name, value)
            for window in (0, True, "7"):
                value = self.receipt()
                value[name]["window_id"] = window
                self.receipt_refused("native window identity missing", value)
            for key in self.case:
                if key == "native_message":
                    continue
                value = self.receipt()
                value[name][key] = [value[name][key]]
                with self.subTest(key=key):
                    self.receipt_refused(f"case observation differs: {name}.{key}", value)
        if "native_message" in self.case:
            for key in self.case["native_message"]:
                value = self.receipt()
                value["b"]["native_message"][key] = None
                self.receipt_refused("actual native message observation differs: b", value)

    def message(self, kind):
        label = self.label
        return {
            "missing": f"{label} native log missing: ",
            "oversized": f"{label} native log exceeds its bound",
            "failure": f"{label} native runtime failure in ",
            "exited": f"{label} native owner exited before observation",
            "exited_after": f"{label} native owner exited after receipt",
            "redirected": f"{label} result redirected or oversized",
            "changed": f"{label} result changed after observation",
            "deadline": f"{label} native observation exceeded its deadline",
            "owner": f"{label} native owner retirement incomplete",
            "incomplete": f"{label} observation or cleanup incomplete",
            "unavailable": f"{label} source unavailable: ",
            "architecture": f"{label} native host architecture unavailable",
            "source_changed": f"{label} production source changed",
            "payload_changed": f"{label} diagnostic payload changed",
            "final": f"{label} final native logs refused",
        }[kind]

    deadline = 45
    result_bound = 32768

    def expected_configuration(self, repo, digest):
        return {
            "production_root": str(repo / rel("ergoptia.macos").removesuffix("/macos")),
            "expected_version": "1.1.1",
            "source_revision": "a" * 40,
            "source_manifest_digest": digest,
            "output_dir": str(self.destination),
        }

    def expected_annotations(self, sources, digest):
        return {
            "source_revision": "a" * 40,
            "architecture": "arm64",
            "source_manifest": sources,
            "source_manifest_digest": digest,
            "ucc_userdata_gc": "unmeasured; actual controller deliberately retained",
            "observation": "private source-pinned observer; read-only Lua upvalue inspection",
        }


class ActionPicker(SchemaContract, unittest.TestCase):
    probe = load("macos_action_picker_pool")
    label = "ActionPicker"
    contract = "native.action-picker-controller-pool"
    folder = "action-picker-pool"
    config_name = "action-picker-config.json"
    startup_name = "picker-start.lua"
    module_name = "macos_action_picker_pool.lua"
    payload_copies = ("macos_action_picker_pool.lua", "macos_action_picker_pool_observer.lua")
    fixed_extra = {
        "business_scope": "program and automation discovery controlled; no user assignment executed",
        "business_ports_restored": True,
        "a_confirmation_count_unchanged": True,
    }
    case = {
        "host_pid": 711,
        "visible_before": True,
        "native_policy_observed": True,
        "retained_before": True,
        "business_confirmations": 1,
        "expected_id_received": True,
        "javascript_completed": True,
        "ax_close_ack": True,
        "userdata_consumed": True,
        "callback_collected": True,
        "sentinel_collected": True,
        "product_timer_retired": True,
    }
    dependencies = (
        SRC + "macos/shortcuts/ui/action_picker/init.lua",
        SRC + "macos/core/ui/ui/webview_controller_pool.lua",
        SRC + "macos/core/ui/ui/builder.lua",
        SRC + "macos/core/ui/ui/webview_close_owner.lua",
        SRC + "macos/core/events/timer_scheduler.lua",
        SRC + "macos/core/timing/engine/deferred_work.lua",
        SRC + "_shared/apps/engine/program_provider_picker.lua",
        SRC + "_shared/ui/action_picker/index.html",
        SRC + "_shared/ui/action_picker/script.js",
        SRC + "_shared/ui/action_picker/style.css",
        SRC + "_shared/ui/host_bridge.js",
    )


if __name__ == "__main__":
    unittest.main()
