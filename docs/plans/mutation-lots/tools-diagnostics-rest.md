# Mutation lot: tools-diagnostics-rest

Same first step as the Python probes. Branch `mutation/tools-diagnostics-rest`. Tests: node + lua + per file. Rules: [README.md](README.md).

## Work to do

Not measured yet: the measuring session of this lot fills this section.

## Files and number of mutants

The number of possible changes the tool lists in each file; nothing says yet how
many the tests notice.

| File                                                             | Mutants |
| ---------------------------------------------------------------- | ------: |
| `tools/diagnostics/native_global_switcher/test_probe_owner.lua`  |    1165 |
| `tools/diagnostics/apple_shortcuts_probe/test_probe.cjs`         |     937 |
| `tools/diagnostics/native_global_switcher/global-switcher.lua`   |     900 |
| `tools/diagnostics/native_hs_program_providers/fixture.lua`      |     694 |
| `tools/diagnostics/notepad-callers.ahk`                          |     625 |
| `tools/diagnostics/macos_metrics_apps_page.lua`                  |     502 |
| `tools/diagnostics/macos_webview_binding.lua`                    |     480 |
| `tools/diagnostics/item36_xctest_evidence.cjs`                   |     470 |
| `tools/diagnostics/macos_tooltip_canvas.lua`                     |     460 |
| `tools/diagnostics/hs_script_scope_native.lua`                   |     446 |
| `tools/diagnostics/native_pac_source_evidence.cjs`               |     434 |
| `tools/diagnostics/lease_silence_xctest_evidence.cjs`            |     431 |
| `tools/diagnostics/windows_group7_trace.cjs`                     |     422 |
| `tools/diagnostics/tis_evidence_transport.cjs`                   |     419 |
| `tools/diagnostics/swift_xctest_evidence.cjs`                    |     409 |
| `tools/diagnostics/native_logger_regression_xctest_evidence.cjs` |     393 |
| `tools/diagnostics/test_windows_group7_trace.cjs`                |     393 |
| `tools/diagnostics/macos_permission_dialog_pool.lua`             |     362 |
| `tools/diagnostics/sdk_permission_xctest_evidence.cjs`           |     355 |
| `tools/diagnostics/macos_layout_manager_pool.lua`                |     348 |
| `tools/diagnostics/macos_release_stage_native_receiving.cjs`     |     347 |
| `tools/diagnostics/macos_action_picker_pool.lua`                 |     343 |
| `tools/diagnostics/hs274-hammerspoon.lua`                        |     332 |
| `tools/diagnostics/managed_http_pac_xctest_evidence.cjs`         |     329 |
| `tools/diagnostics/native_notification_constructors/fixture.lua` |     321 |
| `tools/diagnostics/apple_shortcuts_probe/discover.js`            |     310 |
| `tools/diagnostics/native_daemon_log_xctest_evidence.cjs`        |     274 |
| `tools/diagnostics/owned_program_xctest_notice.cjs`              |     262 |
| `tools/diagnostics/native_logger_numeric_xctest_evidence.cjs`    |     252 |
| `tools/diagnostics/native_hs_program_providers/fixture_shim.lua` |     240 |
| `tools/diagnostics/hs_native_bootstrap.lua`                      |     201 |
| `tools/diagnostics/macos_permission_dialog_pool_observer.lua`    |     197 |
| `tools/diagnostics/macos_layout_manager_pool_observer.lua`       |     191 |
| `tools/diagnostics/hs_delayed_timer_native.lua`                  |     172 |
| `tools/diagnostics/apple_shortcuts_probe/test_chosen_id.cjs`     |     153 |
| `tools/diagnostics/macos_webview_raw_delete.lua`                 |     141 |
| `tools/diagnostics/hs_karabiner_config_native.lua`               |     135 |
| `tools/diagnostics/hs274-context.lua`                            |     130 |
| `tools/diagnostics/macos_cold_bootstrap.lua`                     |     129 |
| `tools/diagnostics/windows_group7_receipt.cjs`                   |     117 |
| `tools/diagnostics/ahk-line-sampler.ahk`                         |     115 |
| `tools/diagnostics/linux_update_proof.lua`                       |     112 |
| `tools/diagnostics/hs274-target.lua`                             |     102 |
| `tools/diagnostics/test_windows_group7_receipt.cjs`              |      91 |
| `tools/diagnostics/hs274-helper-environment.lua`                 |      84 |
| `tools/diagnostics/hs274-context-probe.lua`                      |      83 |
| `tools/diagnostics/macos_action_picker_pool_observer.lua`        |      82 |
