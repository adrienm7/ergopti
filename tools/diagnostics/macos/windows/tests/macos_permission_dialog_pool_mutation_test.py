#!/usr/bin/env python3
# tools/diagnostics/macos/windows/tests/macos_permission_dialog_pool_mutation_test.py
"""Pin the whole PermissionDialog pool receiver, from receipt schema to qualification.

The shared receiver rules come from the ActionPicker mutation test; every
PermissionDialog literal is spelled here.
"""

import sys
import unittest
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[3]))
import macos_action_picker_pool_mutation_test as pool

sys.path.insert(0, str(Path(__file__).resolve().parents[4] / "lib" / "_generated"))
from repo_paths import rel

SRC = rel("ergoptia.macos").removesuffix("macos")


class PermissionDialog(pool.SchemaContract, unittest.TestCase):
    probe = pool.load("macos_permission_dialog_pool")
    label = "PermissionDialog"
    contract = "native.permission-dialog-controller-pool"
    folder = "permission-dialog-pool"
    config_name = "permission-dialog-config.json"
    startup_name = "permission-start.lua"
    module_name = "macos_permission_dialog_pool.lua"
    payload_copies = (
        "macos_permission_dialog_pool.lua",
        "macos_permission_dialog_pool_observer.lua",
    )
    fixed_extra = {
        "native_identity": (
            "private read-only dispatch stack; raw native name and exact webView observed"
        ),
        "weak_scope": (
            "per-window lease receiver, settings callback and sentinel; pooled dispatcher retained"
        ),
        "business_scope": (
            "open_settings callback recorded; no System Settings opened or permission granted"
        ),
        "settings_callbacks_collected": True,
        "a_settings_count_unchanged": True,
    }
    case = {
        "host_pid": 711,
        "visible_before": True,
        "native_policy_observed": True,
        "retained_before": True,
        "business_settings": 1,
        "javascript_completed": True,
        "ax_close_ack": True,
        "userdata_consumed": True,
        "receiver_collected": True,
        "callback_collected": True,
        "sentinel_collected": True,
        "owner_closed_once": True,
        "product_timer_retired": True,
        "native_message": {
            "name": "permission_dialog_bridge",
            "webview_type": "userdata",
            "webview_exact": True,
            "dispatcher_exact": True,
            "message_parameter_observed": True,
        },
    }
    dependencies = (
        SRC + "macos/onboarding/ui/permission_dialog/init.lua",
        SRC + "macos/core/ui/ui/webview_controller_pool.lua",
        SRC + "macos/core/ui/ui/builder.lua",
        SRC + "macos/core/ui/ui/webview_close_owner.lua",
        SRC + "macos/core/events/timer_scheduler.lua",
        SRC + "macos/core/timing/engine/deferred_work.lua",
        SRC + "macos/core/i18n/engine/i18n.lua",
        SRC + "macos/core/ui/adapters/webview_result.lua",
    )


if __name__ == "__main__":
    unittest.main()
