#!/usr/bin/env python3
# tools/diagnostics/macos/windows/tests/macos_layout_manager_pool_mutation_test.py
"""Pin the whole LayoutManager pool receiver, from receipt schema to qualification.

The shared receiver rules come from the ActionPicker mutation test; every
LayoutManager literal is spelled here.
"""

import sys
import unittest
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import macos_action_picker_pool_mutation_test as pool

sys.path.insert(0, str(Path(__file__).resolve().parents[4] / "lib" / "_generated"))
from repo_paths import rel

SRC = rel("ergoptia.macos").removesuffix("macos")


class LayoutManager(pool.SchemaContract, unittest.TestCase):
    probe = pool.load("macos_layout_manager_pool")
    label = "LayoutManager"
    contract = "native.layout-manager-controller-pool"
    folder = "layout-manager-pool"
    config_name = "layout-manager-config.json"
    startup_name = "layout-start.lua"
    module_name = "macos_layout_manager_pool.lua"
    payload_copies = ("macos_layout_manager_pool.lua", "macos_layout_manager_pool_observer.lua")
    fixed_extra = {
        "native_identity": (
            "private read-only dispatch stack; raw native name and exact webView observed"
        ),
        "weak_scope": "per-window lease receiver and domain; pooled dispatcher retained",
        "business_scope": (
            "registry snapshot and refresh controlled; no TIS, install, select or network"
        ),
        "business_ports_restored": True,
        "a_refresh_count_unchanged": True,
    }
    case = {
        "host_pid": 711,
        "visible_before": True,
        "native_policy_observed": True,
        "retained_before": True,
        "business_refreshes": 2,
        "javascript_completed": True,
        "ax_close_ack": True,
        "userdata_consumed": True,
        "receiver_collected": True,
        "domain_collected": True,
        "product_timer_retired": True,
        "native_message": {
            "name": "layout_manager_bridge",
            "webview_type": "userdata",
            "webview_exact": True,
            "dispatcher_exact": True,
            "message_parameter_observed": True,
        },
    }
    dependencies = (
        SRC + "macos/layouts/ui/layout_manager/init.lua",
        SRC + "macos/core/ui/ui/webview_controller_pool.lua",
        SRC + "macos/core/ui/ui/builder.lua",
        SRC + "macos/core/ui/ui/webview_close_owner.lua",
        SRC + "macos/core/events/timer_scheduler.lua",
        SRC + "macos/core/timing/engine/deferred_work.lua",
        SRC + "_shared/layouts/engine/manager_bridge.lua",
        SRC + "macos/layouts/engine/registry/registry.lua",
        SRC + "_shared/ui/layout_manager/strings.json",
        SRC + "_shared/ui/layout_manager/index.html",
        SRC + "_shared/ui/layout_manager/script.js",
        SRC + "_shared/ui/layout_manager/style.css",
        SRC + "_shared/ui/host_bridge.js",
    )


if __name__ == "__main__":
    unittest.main()
