# Mutation lot: tools-diagnostics-python

Mostly probes for a real Mac: first list those that no command, workflow or document uses any more (they can be deleted), then measure the living ones. Branch `mutation/tools-diagnostics-python`. Tests: python. Rules: [README.md](README.md).

## Work to do

Partly measured on Linux, in a shuffled order so that every file got a share, until the time
budget ended: 34,344 mutants, 5,430 killed, 26 timeouts, 646 survivors,
6,142 no test reaches and **22,100 not run**. A score counts the judged mutants only
(**44.56 %** here); a file with mutants not run is not measured in full. Survivors and
unreached mutants are in [tools-diagnostics-python.survivors.tsv](tools-diagnostics-python.survivors.tsv).
The writing session measures the rest first: `tools/mutation/modules/tools-diagnostics-python.mutation.json`.

| File                                                                             |   Score | Survivors | No test reaches | Not judged or run |
| -------------------------------------------------------------------------------- | ------: | --------: | --------------: | ----------------: |
| `tools/diagnostics/hs274_native_build.py`                                        |   0.0 % |         0 |            1769 |                 0 |
| `tools/diagnostics/number_row_current_test_causal.py`                            |   0.0 % |         0 |            1341 |                 0 |
| `tools/diagnostics/hs274-remap.py`                                               |   4.9 % |        25 |             726 |               194 |
| `tools/diagnostics/native_hs_program_providers/run_native.py`                    |  21.4 % |        57 |             377 |               567 |
| `tools/diagnostics/macos_brew_archive_acceptance.py`                             |  64.0 % |       115 |             286 |              2825 |
| `tools/diagnostics/native_global_switcher/run_native_probe.py`                   |   7.1 % |        26 |             277 |               141 |
| `tools/diagnostics/macos_cold_bootstrap.py`                                      |  20.3 % |         2 |             280 |               280 |
| `tools/diagnostics/macos_managed_ollama_receiving.py`                            |  55.1 % |        63 |             209 |              1319 |
| `tools/diagnostics/apple_shortcuts_probe/run_probe.py`                           |  44.7 % |        41 |             174 |               714 |
| `tools/diagnostics/native_notification_constructors/run_native.py`               |  12.3 % |        22 |             177 |               160 |
| `tools/diagnostics/macos_launch_gate.py`                                         |  65.4 % |        46 |             108 |              1122 |
| `tools/diagnostics/hs274_stream_patch.py`                                        |   0.0 % |         0 |              98 |                 3 |
| `tools/diagnostics/program_actions/run_signed_query_probe.py`                    |  37.4 % |        21 |              76 |               630 |
| `tools/diagnostics/windows_update_proof.py`                                      |  32.4 % |         2 |              71 |               275 |
| `tools/diagnostics/hs274_hammerspoon.py`                                         |  63.4 % |        36 |              28 |               503 |
| `tools/diagnostics/hs_native_bootstrap_probe.py`                                 |  62.8 % |        24 |              30 |               393 |
| `tools/diagnostics/macos_launch_reset.py`                                        |  41.6 % |         8 |              37 |               142 |
| `tools/diagnostics/hs_karabiner_config_probe.py`                                 |  72.4 % |        28 |              14 |               470 |
| `tools/diagnostics/number_row_current_network_causal.py`                         |  63.2 % |        16 |              19 |               470 |
| `tools/diagnostics/macos_metrics_apps_page.py`                                   |  76.2 % |        26 |               3 |               413 |
| `tools/diagnostics/hs274_raw_patch.py`                                           |  51.5 % |         5 |              11 |                88 |
| `tools/diagnostics/macos_tooltip_canvas.py`                                      |  87.5 % |         5 |              10 |               383 |
| `tools/diagnostics/macos_sparkle_archive_fixture.py`                             |  92.6 % |        12 |               2 |               601 |
| `tools/diagnostics/macos-release-launch.py`                                      |  86.9 % |         6 |               7 |               343 |
| `tools/diagnostics/macos_tooltip_canvas_observer.py`                             |  93.4 % |        12 |               0 |               581 |
| `tools/diagnostics/macos_owned_process.py`                                       |  89.9 % |         5 |               6 |               335 |
| `tools/diagnostics/hs274-provider.py`                                            |  86.2 % |         8 |               0 |               208 |
| `tools/diagnostics/macos_app_relocation.py`                                      |  83.3 % |         7 |               1 |               139 |
| `tools/diagnostics/number_row_native_causal.py`                                  |  95.9 % |         4 |               2 |               967 |
| `tools/diagnostics/apple_shortcuts_installed_target/collect_installed_target.py` |  95.4 % |         4 |               0 |               253 |
| `tools/diagnostics/linux_update_proof.py`                                        |  95.8 % |         3 |               1 |               264 |
| `tools/diagnostics/local_github.py`                                              |  96.9 % |         2 |               0 |               219 |
| `tools/diagnostics/macos_update_proof.py`                                        |  98.6 % |         1 |               1 |               475 |
| `tools/diagnostics/macos_webview_binding.py`                                     |  98.5 % |         2 |               0 |               440 |
| `tools/diagnostics/run_installed_sdk_software_controls.py`                       |  90.9 % |         1 |               1 |               211 |
| `tools/diagnostics/apple_shortcuts_installed_target/installed_target_reader.py`  |  98.0 % |         1 |               0 |               186 |
| `tools/diagnostics/apple_shortcuts_installed_target/run_controls.py`             |  95.2 % |         1 |               0 |                63 |
| `tools/diagnostics/hs274_accessibility.py`                                       |  97.2 % |         1 |               0 |               120 |
| `tools/diagnostics/hs274_capture.py`                                             |  98.4 % |         1 |               0 |               158 |
| `tools/diagnostics/hs274_hammerspoon_registration.py`                            |  90.0 % |         1 |               0 |                38 |
| `tools/diagnostics/hs274_modifiers.py`                                           |  98.2 % |         1 |               0 |               194 |
| `tools/diagnostics/macos_action_picker_pool.py`                                  |  98.6 % |         1 |               0 |               266 |
| `tools/diagnostics/macos_helper_registration.py`                                 |  98.0 % |         1 |               0 |               200 |
| `tools/diagnostics/macos_layout_manager_pool.py`                                 |  98.9 % |         1 |               0 |               272 |
| `tools/diagnostics/macos_qualified_outgoing_worker.py`                           |  97.4 % |         1 |               0 |               131 |
| `tools/diagnostics/prepare_number_row_native_causal.py`                          |  95.8 % |         1 |               0 |               210 |
| `tools/diagnostics/application_logs.py`                                          | 100.0 % |         0 |               0 |                 6 |
| `tools/diagnostics/generate_number_row_source_composition.py`                    | 100.0 % |         0 |               0 |                69 |
| `tools/diagnostics/hs274-core.py`                                                | 100.0 % |         0 |               0 |                76 |
| `tools/diagnostics/hs274_accessibility_auth.py`                                  | 100.0 % |         0 |               0 |                18 |
| `tools/diagnostics/hs274_accessibility_diagnostics.py`                           | 100.0 % |         0 |               0 |                82 |
| `tools/diagnostics/hs274_accessibility_picker.py`                                | 100.0 % |         0 |               0 |                33 |
| `tools/diagnostics/hs274_accounts.py`                                            | 100.0 % |         0 |               0 |                90 |
| `tools/diagnostics/hs274_baseline.py`                                            | 100.0 % |         0 |               0 |               305 |
| `tools/diagnostics/hs274_baseline_frames.py`                                     | 100.0 % |         0 |               0 |               250 |
| `tools/diagnostics/hs274_disconnect.py`                                          | 100.0 % |         0 |               0 |                27 |
| `tools/diagnostics/hs274_inventory.py`                                           | 100.0 % |         0 |               0 |                72 |
| `tools/diagnostics/hs274_registration.py`                                        | 100.0 % |         0 |               0 |                83 |
| `tools/diagnostics/hs274_repeat.py`                                              | 100.0 % |         0 |               0 |                40 |
| `tools/diagnostics/hs274_runtime.py`                                             | 100.0 % |         0 |               0 |                32 |
| `tools/diagnostics/hs274_services.py`                                            | 100.0 % |         0 |               0 |               103 |
| `tools/diagnostics/hs274_stream.py`                                              | 100.0 % |         0 |               0 |               285 |
| `tools/diagnostics/hs274_target.py`                                              | 100.0 % |         0 |               0 |                37 |
| `tools/diagnostics/hs_delayed_timer_probe.py`                                    | 100.0 % |         0 |               0 |               214 |
| `tools/diagnostics/hs_script_scope_probe.py`                                     | 100.0 % |         0 |               0 |               392 |
| `tools/diagnostics/input_source_xctest_isolation.py`                             | 100.0 % |         0 |               0 |               180 |
| `tools/diagnostics/journal_native_append_receipt.py`                             | 100.0 % |         0 |               0 |                51 |
| `tools/diagnostics/keyboard_geometry_xctest_receipt.py`                          | 100.0 % |         0 |               0 |               153 |
| `tools/diagnostics/macos_app_dirs.py`                                            | 100.0 % |         0 |               0 |                34 |
| `tools/diagnostics/macos_engine.py`                                              | 100.0 % |         0 |               0 |                15 |
| `tools/diagnostics/macos_permission_dialog_pool.py`                              | 100.0 % |         0 |               0 |               277 |
| `tools/diagnostics/macos_tsm_refusal.py`                                         | 100.0 % |         0 |               0 |               321 |
| `tools/diagnostics/native_global_switcher/native_controller_owner.py`            | 100.0 % |         0 |               0 |               106 |
| `tools/diagnostics/native_global_switcher/probe_receipts.py`                     | 100.0 % |         0 |               0 |               209 |
| `tools/diagnostics/native_global_switcher/run_ci_probe.py`                       | 100.0 % |         0 |               0 |                38 |
| `tools/diagnostics/native_global_switcher/run_owner_controls.py`                 | 100.0 % |         0 |               0 |                81 |
| `tools/diagnostics/native_notification_constructors/receipt.py`                  | 100.0 % |         0 |               0 |               137 |
| `tools/diagnostics/ollama_native_tiny_gguf.py`                                   | 100.0 % |         0 |               0 |               160 |
| `tools/diagnostics/program_actions/permission_observation.py`                    | 100.0 % |         0 |               0 |                97 |
| `tools/diagnostics/published_releases.py`                                        | 100.0 % |         0 |               0 |                61 |

Some tests are red on a Linux container without any mutant and were left out, at least in part, so their
mutants may show as unreached: `hs274_shutdown_test.py`, `installed_cli_frontend_test.py`, `installed_hid_startup_test.py`, `installed_hid_stop_test.py`, `linux_update_proof_mutation_test.py`, `macos_launch_gate_mutation_test.py`, `macos_launch_gate_test.py`, `macos_owned_process_native_test.py`, `macos_release_stage_route_test.py`, `macos_stream_payload_mode_test.py`, `test-ci-pipeline-wiring.cjs`, `test-i18n-product-placeholders.cjs`, `test-macos-native-selectors.cjs`, `test-macos-swift-launcher-ci.cjs`, `test-native-http-clock-evidence.cjs`, `test-verify-change-full-plan.cjs`, `test-windows-control-cli.cjs`, `test_collector_source_binding.py`, `test_number_row_current_network_companion.py`, `test_number_row_current_test_causal.py`, `test_number_row_native_causal.py`, `test_number_row_source_composition.py`, `vhd_daemon_report_xctest_receiver_test.py`, `windows_update_proof_run_mutation_test.py`.

Not measured, pending their verdict below: `apple_shortcuts_cold_cli_probe.py`,
`macos_native_helper.py`, `macos_pty_process_group_native.py`, `hs274_helper_environment.py`,
`vhd_daemon_report_xctest_receiver.py`, `hs274_baseline_contract.py`,
`apple_shortcuts_probe/chosen_id_backend.py`, `apple_shortcuts_probe/run_chosen_id_probe.py`.
Test support modules (`*mutation_support.py`) are test code and left out.

### Unused-looking scripts (all in `tools/diagnostics/`)

| Script                                         | Verdict | Proof                                                                                                                                                                           |
| ---------------------------------------------- | ------- | ------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| `apple_shortcuts_cold_cli_probe.py`            | delete  | Its question (can `shortcuts list --show-identifiers` answer discovery) is settled: `apple_shortcuts_cli.lua` ships that route. Its `tools/test` check only runs its own tests. |
| `apple_shortcuts_probe/chosen_id_backend.py`   | delete  | A qualification backend, not the shipped transport; `apple_shortcuts_cli.lua` is, and the `apple_shortcuts` field check lists, revalidates and runs by identifier.              |
| `apple_shortcuts_probe/run_chosen_id_probe.py` | delete  | Only runs that backend; no workflow or document calls it.                                                                                                                       |
| `vhd_daemon_report_xctest_receiver.py`         | delete  | `run_daemon_report_native.sh`, run by `ci-macos.yml`, requires the same four XCTest classes by count. Its support module, tests and case catalogue go with it.                  |
| `macos_pty_process_group_native.py`            | connect | A `ci-macos.yml` step with `--source` on `ai/engine/bootstrap/pty_process_group.lua`: it is the only native check of that shipped wrapper.                                      |
| `hs274_helper_environment.py`                  | connect | A hosted macOS step after the native helper build: it checks the environment of production Hammerspoon tasks. Today only its artifact authentication runs.                      |
| `macos_native_helper.py`                       | connect | Imported by `hs274_helper_environment.py`; same step.                                                                                                                           |
| `hs274_baseline_contract.py`                   | connect | Its own header says a native run starts with it, and no workflow calls it; only `test-hs274-baseline-contract.cjs` does.                                                        |
| `journal_native_append_receipt.py`             | keep    | Already connected: `test-macos-journal-native-receipt.cjs` runs it as the Linux native control.                                                                                 |

### Tasks, one agent each

Take the survivors and unreached mutants of the files listed, releases and installs first.
New test files only, beside the sources; imitate the `*_mutation_test.py` of the same file.

1. **Update and release proofs**: `macos-release-launch.py`, `macos_update_proof.py`,
   `windows_update_proof.py`, `linux_update_proof.py`, `published_releases.py`, `local_github.py`,
   `macos_sparkle_archive_fixture.py`.
   - A proof passes only when the new version really started; a failed, partial or stale update fails it.
   - The fake release server serves only the listed assets, and nothing reaches the real GitHub.
2. **Install and launch acceptance**: `macos_brew_archive_acceptance.py`, `macos_launch_gate.py`,
   `macos_cold_bootstrap.py`, `macos_launch_reset.py`, `macos_app_relocation.py`, `macos_helper_registration.py`.
   - A wrong signature, archive, bundle or host is refused before anything is installed or removed.
   - A reset or relocation never touches a path it does not own; a child that survives fails the run.
3. **Owned processes and managed Ollama**: `macos_owned_process.py`, `macos_managed_ollama_receiving.py`,
   `macos_engine.py`, `ollama_native_tiny_gguf.py`.
   - Only the owned process group is signaled, and it is always reaped, also after a refusal.
4. **Hammerspoon and WebView probes**: `hs_*_probe.py`, `macos_tooltip_canvas*.py`, `macos_webview_binding.py`,
   `macos_*_pool.py`, `macos_metrics_apps_page.py`, `macos_tsm_refusal.py`.
   - A missing, repeated or extra observation in a receipt is never reported as passed.
5. **Karabiner replacement diagnostics**: every `hs274*.py`.
   - A truncated, reordered or foreign record of the stream or the baseline is refused.
   - Registration, services and accessibility steps report their refusal and undo what they started.
6. **Native receipts**: `native_*/`, `program_actions/`, `apple_shortcuts_installed_target/`,
   `apple_shortcuts_probe/run_probe.py`, `number_row_*`, the XCTest receipt scripts.
   - A skipped, renamed or missing case fails the receipt; a source that changed during the run is refused.

No bug was found while measuring.

## Files and number of mutants

The number of possible changes the tool lists in each file; nothing says yet how
many the tests notice.

| File                                                                             | Mutants |
| -------------------------------------------------------------------------------- | ------: |
| `tools/diagnostics/macos_brew_archive_acceptance.py`                             |    3939 |
| `tools/diagnostics/macos_managed_ollama_receiving.py`                            |    1925 |
| `tools/diagnostics/hs274_native_build.py`                                        |    1769 |
| `tools/diagnostics/macos_launch_gate.py`                                         |    1567 |
| `tools/diagnostics/number_row_current_test_causal.py`                            |    1341 |
| `tools/diagnostics/native_hs_program_providers/run_native.py`                    |    1119 |
| `tools/diagnostics/number_row_native_causal.py`                                  |    1113 |
| `tools/diagnostics/apple_shortcuts_probe/run_probe.py`                           |    1103 |
| `tools/diagnostics/hs274-remap.py`                                               |     984 |
| `tools/diagnostics/macos_sparkle_archive_fixture.py`                             |     791 |
| `tools/diagnostics/program_actions/run_signed_query_probe.py`                    |     785 |
| `tools/diagnostics/macos_tooltip_canvas_observer.py`                             |     762 |
| `tools/diagnostics/vhd_daemon_report_xctest_receiver.py`                         |     729 |
| `tools/diagnostics/hs274_hammerspoon.py`                                         |     678 |
| `tools/diagnostics/macos_cold_bootstrap.py`                                      |     634 |
| `tools/diagnostics/hs_karabiner_config_probe.py`                                 |     622 |
| `tools/diagnostics/macos_update_proof.py`                                        |     615 |
| `tools/diagnostics/macos_webview_binding.py`                                     |     570 |
| `tools/diagnostics/number_row_current_network_causal.py`                         |     565 |
| `tools/diagnostics/hs_native_bootstrap_probe.py`                                 |     538 |
| `tools/diagnostics/macos_metrics_apps_page.py`                                   |     535 |
| `tools/diagnostics/hs_script_scope_probe.py`                                     |     516 |
| `tools/diagnostics/macos_tooltip_canvas.py`                                      |     503 |
| `tools/diagnostics/native_global_switcher/run_native_probe.py`                   |     467 |
| `tools/diagnostics/macos_owned_process.py`                                       |     444 |
| `tools/diagnostics/macos-release-launch.py`                                      |     442 |
| `tools/diagnostics/apple_shortcuts_cold_cli_probe.py`                            |     423 |
| `tools/diagnostics/macos_tsm_refusal.py`                                         |     418 |
| `tools/diagnostics/hs274_baseline.py`                                            |     406 |
| `tools/diagnostics/apple_shortcuts_probe/chosen_id_backend.py`                   |     399 |
| `tools/diagnostics/native_notification_constructors/run_native.py`               |     387 |
| `tools/diagnostics/windows_update_proof.py`                                      |     383 |
| `tools/diagnostics/macos_pty_process_group_native.py`                            |     381 |
| `tools/diagnostics/hs274_stream.py`                                              |     361 |
| `tools/diagnostics/macos_layout_manager_pool.py`                                 |     360 |
| `tools/diagnostics/linux_update_proof.py`                                        |     359 |
| `tools/diagnostics/macos_permission_dialog_pool.py`                              |     347 |
| `tools/diagnostics/apple_shortcuts_installed_target/collect_installed_target.py` |     340 |
| `tools/diagnostics/macos_action_picker_pool.py`                                  |     340 |
| `tools/diagnostics/hs274_baseline_frames.py`                                     |     322 |
| `tools/diagnostics/local_github.py`                                              |     284 |
| `tools/diagnostics/hs_delayed_timer_probe.py`                                    |     282 |
| `tools/diagnostics/hs274-provider.py`                                            |     266 |
| `tools/diagnostics/native_global_switcher/probe_receipts.py`                     |     264 |
| `tools/diagnostics/hs274_modifiers.py`                                           |     250 |
| `tools/diagnostics/macos_helper_registration.py`                                 |     250 |
| `tools/diagnostics/apple_shortcuts_installed_target/installed_target_reader.py`  |     236 |
| `tools/diagnostics/input_source_xctest_isolation.py`                             |     236 |
| `tools/diagnostics/prepare_number_row_native_causal.py`                          |     234 |
| `tools/diagnostics/run_installed_sdk_software_controls.py`                       |     233 |
| `tools/diagnostics/number_row_causal_mutation_support.py`                        |     221 |
| `tools/diagnostics/hs274_capture.py`                                             |     219 |
| `tools/diagnostics/macos_launch_reset.py`                                        |     219 |
| `tools/diagnostics/hs274_helper_environment.py`                                  |     195 |
| `tools/diagnostics/keyboard_geometry_xctest_receipt.py`                          |     192 |
| `tools/diagnostics/macos_app_relocation.py`                                      |     187 |
| `tools/diagnostics/ollama_native_tiny_gguf.py`                                   |     187 |
| `tools/diagnostics/native_notification_constructors/receipt.py`                  |     183 |
| `tools/diagnostics/apple_shortcuts_probe/run_chosen_id_probe.py`                 |     179 |
| `tools/diagnostics/macos_qualified_outgoing_worker.py`                           |     170 |
| `tools/diagnostics/hs274_accessibility.py`                                       |     156 |
| `tools/diagnostics/native_global_switcher/native_controller_owner.py`            |     142 |
| `tools/diagnostics/macos_native_helper.py`                                       |     139 |
| `tools/diagnostics/hs274_services.py`                                            |     131 |
| `tools/diagnostics/hs274_accounts.py`                                            |     123 |
| `tools/diagnostics/hs274_raw_patch.py`                                           |     121 |
| `tools/diagnostics/program_actions/permission_observation.py`                    |     112 |
| `tools/diagnostics/hs274_accessibility_diagnostics.py`                           |     108 |
| `tools/diagnostics/hs274_registration.py`                                        |     104 |
| `tools/diagnostics/native_global_switcher/run_owner_controls.py`                 |     102 |
| `tools/diagnostics/hs274_stream_patch.py`                                        |     101 |
| `tools/diagnostics/hs274-core.py`                                                |      95 |
| `tools/diagnostics/generate_number_row_source_composition.py`                    |      93 |
| `tools/diagnostics/hs274_inventory.py`                                           |      89 |
| `tools/diagnostics/macos_brew_archive_acceptance_mutation_support.py`            |      87 |
| `tools/diagnostics/apple_shortcuts_installed_target/run_controls.py`             |      84 |
| `tools/diagnostics/vhd_daemon_report_mutation_support.py`                        |      74 |
| `tools/diagnostics/published_releases.py`                                        |      69 |
| `tools/diagnostics/journal_native_append_receipt.py`                             |      64 |
| `tools/diagnostics/hs274_baseline_contract.py`                                   |      58 |
| `tools/diagnostics/hs274_repeat.py`                                              |      53 |
| `tools/diagnostics/hs274_hammerspoon_registration.py`                            |      48 |
| `tools/diagnostics/hs274_target.py`                                              |      47 |
| `tools/diagnostics/native_global_switcher/run_ci_probe.py`                       |      47 |
| `tools/diagnostics/macos_app_dirs.py`                                            |      44 |
| `tools/diagnostics/hs274_accessibility_picker.py`                                |      40 |
| `tools/diagnostics/hs274_runtime.py`                                             |      40 |
| `tools/diagnostics/hs274_disconnect.py`                                          |      37 |
| `tools/diagnostics/hs274_accessibility_auth.py`                                  |      23 |
| `tools/diagnostics/macos_engine.py`                                              |      22 |
| `tools/diagnostics/macos_launch_gate_mutation_support.py`                        |      15 |
| `tools/diagnostics/macos_managed_ollama_receiving_mutation_support.py`           |      15 |
| `tools/diagnostics/application_logs.py`                                          |       7 |
