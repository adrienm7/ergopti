# Resume: unstable tests and Windows lines run by a test

What is left on the branch `unstable-tests-causes`. Delete this file once each line is done.

1. Join: local branch `windows_coverage_join` from this one, merge `origin/dev`, then `origin/mutation/coverage_windows_end` (e94e620d57). The sources of dev win, the tests of both sides stay; dev's repair of the Lua lane (4f23e7feb8) stays.
2. After the join: the whole Wine suite, then `node tools/mutation/ahk-line-coverage.cjs --report=<json>`, then tests for the lines left and a lower `tools/lint/baselines/ahk-coverage-floor.json`. No full measure covers the present sources.
3. Wall-time limits that judge the machine, to end on lack of progress as `tools/build/while-progressing.cjs` does. In `tools/build`: `remap_runtime_idle_test.py`, `remap_runtime_queue_test.py`, `vhd_driver_resource_callback_test.py`, `stage-macos-managed-ollama-catalogue.py`, `compile-macos-applescripts.py`, `publish-linux-rpm.cjs`, `automation_query_ci_publisher.py`, `stage_linux_network_runtime_drain_mutation_test.py`, `stage_macos_managed_ollama_stage_mutation_test.py`.
4. The same in `tools/test`: `linux_uninstall_transaction_test.py`, `macos_managed_bootstrap_http_test.py`, `macos_native_http_receiving_facts_test.py`, `managed_ollama_signal_pid_publication_test.py`, `macos_bootstrap_tls_numeric_binding_test.py`, `fixtures/linux-native-bin-parents.py`, `ci_readers/stress_whole_rounds.test.cjs`, `lib/linux-launch-installation.cjs`, `lib/linux-startup-installation.cjs`, and `lua-hooks` and `node-hook` of the mutation lanes. The sift was made by a script, stopped before its end, and is not confirmed case by case.
5. `ahk-reload-prepared`: cause unknown; the test now keeps the evidence of its next red.
6. Causes unknown, rare: the hang of `process.test.js`, js-0563, js-ci-part-plan, the update from v1.2.0 that hangs, `test_clipboard_clear_receipt_owner.ahk`, `test_rival_owner.ahk`, and Wine answering status 0 for a broken script.
7. `DiagSnapshot_GitCommit` (`snapshot.ahk`) builds a wrong path in one case.
8. After the accessibility workflow: the faults of its new rows (hotstring palette, action picker, onboarding, model browser), then the two VoiceOver rows once Apple silicon agrees.
9. Not proven on a real Windows or a real Mac: every repair of this branch was proven with Wine, on Linux or by the shared Lua tests only.
