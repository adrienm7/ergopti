# Mutation lot: tools-diagnostics-python

Mostly probes for a real Mac: first list those that no command, workflow or document uses any more (they can be deleted), then measure the living ones. Branch `mutation/tools-diagnostics-python`. Tests: python. Rules: [README.md](README.md).

## Work to do

Not measured yet: the measuring session of this lot fills this section.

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
