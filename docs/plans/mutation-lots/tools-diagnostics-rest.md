# Mutation lot: tools-diagnostics-rest

Same first step as the Python probes. Branch `mutation/tools-diagnostics-rest`. Tests: node + lua + per file. Rules: [README.md](README.md).

## Progress (27 December, 06:30 UTC)

Branch `mutation/tools-diagnostics-rest-tests`.

- **Node files: done.** 100 % of 5,225 mutants, 130 equivalents read a second
  time and listed in the configuration; judged again in full on a fresh install.
- **Lua files: done by hand**, as the tool covers no file outside a driver. Every
  mutant was applied to a private copy and the survivors read a second time:
  36 equivalents (context and driver fixtures), 110 (pool observers, probes and
  fixtures), 32 (`global-switcher.lua`), none open in the action picker observer.
- **Not listable:** the equivalents of the files the `macos` lane does not name
  stay out of the configuration, since no run could match them.
- **Left for the tool:** a Lua lane that records lines of files outside a driver;
  until then these scores cannot be replayed by `run.cjs`.
- **Unused scripts:** connected by a note in
  `docs/memory/workflow-and-verification.md`; none is deleted.
- **Bugs fixed:** `run-windows-group7-send.ps1` named a native folder that had
  moved and stopped before any run; `global-switcher.lua` renamed a refused
  fixture activation to `observation_deadline`.
- **Resume:** measure the Node files alone (`--file="tools/diagnostics/**/*.{cjs,js}"`,
  Node then Lua lane in one run stops with `EISDIR`), with the lane files of
  `b2d562b1ef` in an uncommitted copy until they reach `dev`.

## Work to do

Measured on 11 files: **96.5 %** (3816 mutants judged, 130 survivors, 5 no test reaches). Survivors: [tools-diagnostics-rest.survivors.tsv](tools-diagnostics-rest.survivors.tsv).

### Read first: the node lane and tests that use `vm`

The mutation tool serves a mutant through a module hook. A test that reads a
script and evaluates it with `vm` (most loaders under `{tools.test}/mutation`)
never receives it, so the tool as it stands reports **false survivors**: one of
them fails two tests when applied by hand. These figures were measured with a
private copy of the tool that writes every mutant to the sandbox's disk
(`const disk = true` in `node-lane.cjs`, `attack`) and counts `vm` scripts in
the coverage (`node-coverage.cjs`, `scriptsOf`: keep absolute-path URLs). Apply
the same two lines before believing a run; they are not committed (the tool is
being changed elsewhere).

The runs left out the checks longer than the ceiling (8 to 30 s): the
repository-wide gates, which judge no behavior of these files.

### Files already done

3 files named by `tools-build.stryker.json` were dropped. `test_*.cjs` and `test_probe_owner.lua` are tests, not code to measure.

### Unused files, proposed for deletion

- `{tools}/diagnostics/windows/ahk-line-sampler.ahk`: only the path-literal baseline names it.
- `{tools}/diagnostics/windows/run-windows-group7-window.ps1` and `run-windows-group7-send.ps1` (not in the table): no command, workflow, document or test names them.
- `{tools}/diagnostics/hs274/target/hs274-helper-environment.lua`: run only by `hs274_helper_environment.py`, which only its own tests use (maintainer's call, with that file).
- `{tools}/diagnostics/windows/notepad-callers.ahk` with its `.ps1` and `.md`: a manual Windows proof that no command or workflow runs (maintainer's call).

The other files are run by `ci-macos.yml`, `package.json`, a Python supervisor or a driver.

### No test runs them (list of behaviors)

The Hammerspoon fixtures (`global-switcher.lua`, `macos_tooltip_canvas.lua`, the three `*_pool.lua`, `hs274-hammerspoon.lua`, `hs274-target.lua`, `hs_native_bootstrap.lua`, `hs_script_scope_native.lua`, `hs_delayed_timer_native.lua`, `macos_metrics_apps_page.lua`, `macos_webview_raw_delete.lua`, `macos_cold_bootstrap.lua`, `linux_update_proof.lua`, the notification and shim fixtures) need a real Mac, or a published installation. What a wrong one would break is a proof, never a user's machine: it must refuse rather than report success, write only in its private directory, and leave no process or timer behind. `apple_shortcuts_probe/discover.js`: lists shortcuts and never runs one.

### Tasks (six agents)

New Node tests go in `{tools.test}/mutation/tools/diagnostics/` (imitate `swift-verdict.test.js`), Lua tests in new files under the macOS unit tests (imitate `test_native_context_probe.lua`).

1. **XCTest evidence, loggers** — `native_logger_*`, `native_daemon_log_*`, `lease_silence_*`: a missing, extra, skipped or failed case is never a pass.
2. **XCTest evidence, the rest** — `item36_*`, `swift_xctest_evidence.cjs`, `sdk_permission_*`, `owned_program_*`, `native_pac_source_*`: same, and a foreign architecture or commit is refused.
3. **Transports and receiving** — `tis_evidence_transport.cjs`, `macos_release_stage_native_receiving.cjs`, `managed_http_pac_*`, `windows_group7_*`: a truncated or altered payload is refused.
4. **Lua with tests, not measured** — `hs_karabiner_config_native.lua`, `hs274-context*.lua`. The Lua lane recorded no execution of them (its coverage does not see files outside the driver), so these have no score: write from the behaviors and check by hand.
5. **Lua observers, not measured** (same reason) — the pool observers, `macos_webview_binding.lua`, `native_hs_program_providers/fixture.lua`.
6. **Shortcuts probe, not measured** — `apple_shortcuts_probe/discover.js`: `test_probe.cjs` loads it but the tool does not select a `test_` name.

### Suspected bugs

None in these files. In the mutation tool: a configuration with a `node` lane and then a `macos` lane crashes (`EISDIR`): both name a `coverage-<worker>` path, the first as a folder. Renaming the Lua one (`lua-lane.cjs`, `cover`) fixes it.

### Per file

| File                                                                            | Mutants |        Score | Survivors | Unreached | Not judged |
| ------------------------------------------------------------------------------- | ------: | -----------: | --------: | --------: | ---------: |
| `{tools}/diagnostics/macos/xctest/native_logger_regression_xctest_evidence.cjs` |     393 |       92.1 % |        30 |         1 |            |
| `{tools}/diagnostics/macos/xctest/swift_xctest_evidence.cjs`                    |     409 |       95.1 % |        20 |         0 |            |
| `{tools}/diagnostics/macos/xctest/lease_silence_xctest_evidence.cjs`            |     431 |       95.6 % |        17 |         2 |            |
| `{tools}/diagnostics/macos/xctest/tis_evidence_transport.cjs`                   |     419 |       96.4 % |        14 |         1 |            |
| `{tools}/diagnostics/macos/xctest/native_logger_numeric_xctest_evidence.cjs`    |     252 |       94.8 % |        12 |         1 |            |
| `{tools}/diagnostics/macos/xctest/native_daemon_log_xctest_evidence.cjs`        |     274 |       96.0 % |        11 |         0 |            |
| `{tools}/diagnostics/macos/xctest/item36_xctest_evidence.cjs`                   |     470 |       98.1 % |         9 |         0 |            |
| `{tools}/diagnostics/macos/xctest/sdk_permission_xctest_evidence.cjs`           |     355 |       97.7 % |         8 |         0 |            |
| `{tools}/diagnostics/macos/xctest/native_pac_source_evidence.cjs`               |     434 |       98.6 % |         6 |         0 |            |
| `{tools}/diagnostics/macos/xctest/owned_program_xctest_notice.cjs`              |     262 |       99.2 % |         2 |         0 |            |
| `{tools}/diagnostics/windows/windows_group7_receipt.cjs`                        |     117 |       99.1 % |         1 |         0 |            |
| `{tools}/diagnostics/native_global_switcher/test_probe_owner.lua`               |    1165 | not measured |           |           |            |
| `{tools}/diagnostics/apple_shortcuts_probe/test_probe.cjs`                      |     937 | not measured |           |           |            |
| `{tools}/diagnostics/native_global_switcher/global-switcher.lua`                |     900 | not measured |           |           |            |
| `{tools}/diagnostics/native_hs_program_providers/fixture.lua`                   |     694 | not measured |           |           |            |
| `{tools}/diagnostics/windows/notepad-callers.ahk`                               |     625 | not measured |           |           |            |
| `{tools}/diagnostics/macos/windows/macos_metrics_apps_page.lua`                 |     502 | not measured |           |           |            |
| `{tools}/diagnostics/macos/windows/macos_webview_binding.lua`                   |     480 | not measured |           |           |            |
| `{tools}/diagnostics/macos/windows/macos_tooltip_canvas.lua`                    |     460 | not measured |           |           |            |
| `{tools}/diagnostics/macos/hammerspoon/hs_script_scope_native.lua`              |     446 | not measured |           |           |            |
| `{tools}/diagnostics/windows/test_windows_group7_trace.cjs`                     |     393 | not measured |           |           |            |
| `{tools}/diagnostics/macos/windows/macos_permission_dialog_pool.lua`            |     362 | not measured |           |           |            |
| `{tools}/diagnostics/macos/windows/macos_layout_manager_pool.lua`               |     348 | not measured |           |           |            |
| `{tools}/diagnostics/macos/windows/macos_action_picker_pool.lua`                |     343 | not measured |           |           |            |
| `{tools}/diagnostics/hs274/target/hs274-hammerspoon.lua`                        |     332 | not measured |           |           |            |
| `{tools}/diagnostics/native_notification_constructors/fixture.lua`              |     321 | not measured |           |           |            |
| `{tools}/diagnostics/apple_shortcuts_probe/discover.js`                         |     310 | not measured |           |           |            |
| `{tools}/diagnostics/native_hs_program_providers/fixture_shim.lua`              |     240 | not measured |           |           |            |
| `{tools}/diagnostics/macos/hammerspoon/hs_native_bootstrap.lua`                 |     201 | not measured |           |           |            |
| `{tools}/diagnostics/macos/windows/macos_permission_dialog_pool_observer.lua`   |     197 | not measured |           |           |            |
| `{tools}/diagnostics/macos/windows/macos_layout_manager_pool_observer.lua`      |     191 | not measured |           |           |            |
| `{tools}/diagnostics/macos/hammerspoon/hs_delayed_timer_native.lua`             |     172 | not measured |           |           |            |
| `{tools}/diagnostics/apple_shortcuts_probe/test_chosen_id.cjs`                  |     153 | not measured |           |           |            |
| `{tools}/diagnostics/macos/windows/macos_webview_raw_delete.lua`                |     141 | not measured |           |           |            |
| `{tools}/diagnostics/macos/hammerspoon/hs_karabiner_config_native.lua`          |     135 | not measured |           |           |            |
| `{tools}/diagnostics/hs274/target/hs274-context.lua`                            |     130 | not measured |           |           |            |
| `{tools}/diagnostics/macos/launch/macos_cold_bootstrap.lua`                     |     129 | not measured |           |           |            |
| `{tools}/diagnostics/windows/ahk-line-sampler.ahk`                              |     115 | not measured |           |           |            |
| `{tools}/diagnostics/updates/linux_update_proof.lua`                            |     112 | not measured |           |           |            |
| `{tools}/diagnostics/hs274/target/hs274-target.lua`                             |     102 | not measured |           |           |            |
| `{tools}/diagnostics/windows/test_windows_group7_receipt.cjs`                   |      91 | not measured |           |           |            |
| `{tools}/diagnostics/hs274/target/hs274-helper-environment.lua`                 |      84 | not measured |           |           |            |
| `{tools}/diagnostics/hs274/target/hs274-context-probe.lua`                      |      83 | not measured |           |           |            |
| `{tools}/diagnostics/macos/windows/macos_action_picker_pool_observer.lua`       |      82 | not measured |           |           |            |

## Files and number of mutants

The number of possible changes the tool lists in each file; nothing says yet how
many the tests notice.

| File                                                                          | Mutants |
| ----------------------------------------------------------------------------- | ------: |
| `tools/diagnostics/native_global_switcher/test_probe_owner.lua`               |    1165 |
| `tools/diagnostics/apple_shortcuts_probe/test_probe.cjs`                      |     937 |
| `tools/diagnostics/native_global_switcher/global-switcher.lua`                |     900 |
| `tools/diagnostics/native_hs_program_providers/fixture.lua`                   |     694 |
| `tools/diagnostics/windows/notepad-callers.ahk`                               |     625 |
| `tools/diagnostics/macos/windows/macos_metrics_apps_page.lua`                 |     502 |
| `tools/diagnostics/macos/windows/macos_webview_binding.lua`                   |     480 |
| `tools/diagnostics/macos/xctest/item36_xctest_evidence.cjs`                   |     470 |
| `tools/diagnostics/macos/windows/macos_tooltip_canvas.lua`                    |     460 |
| `tools/diagnostics/macos/hammerspoon/hs_script_scope_native.lua`              |     446 |
| `tools/diagnostics/macos/xctest/native_pac_source_evidence.cjs`               |     434 |
| `tools/diagnostics/macos/xctest/lease_silence_xctest_evidence.cjs`            |     431 |
| `tools/diagnostics/windows/windows_group7_trace.cjs`                          |     422 |
| `tools/diagnostics/macos/xctest/tis_evidence_transport.cjs`                   |     419 |
| `tools/diagnostics/macos/xctest/swift_xctest_evidence.cjs`                    |     409 |
| `tools/diagnostics/macos/xctest/native_logger_regression_xctest_evidence.cjs` |     393 |
| `tools/diagnostics/windows/test_windows_group7_trace.cjs`                     |     393 |
| `tools/diagnostics/macos/windows/macos_permission_dialog_pool.lua`            |     362 |
| `tools/diagnostics/macos/xctest/sdk_permission_xctest_evidence.cjs`           |     355 |
| `tools/diagnostics/macos/windows/macos_layout_manager_pool.lua`               |     348 |
| `tools/diagnostics/macos/launch/macos_release_stage_native_receiving.cjs`     |     347 |
| `tools/diagnostics/macos/windows/macos_action_picker_pool.lua`                |     343 |
| `tools/diagnostics/hs274/target/hs274-hammerspoon.lua`                        |     332 |
| `tools/diagnostics/macos/xctest/managed_http_pac_xctest_evidence.cjs`         |     329 |
| `tools/diagnostics/native_notification_constructors/fixture.lua`              |     321 |
| `tools/diagnostics/apple_shortcuts_probe/discover.js`                         |     310 |
| `tools/diagnostics/macos/xctest/native_daemon_log_xctest_evidence.cjs`        |     274 |
| `tools/diagnostics/macos/xctest/owned_program_xctest_notice.cjs`              |     262 |
| `tools/diagnostics/macos/xctest/native_logger_numeric_xctest_evidence.cjs`    |     252 |
| `tools/diagnostics/native_hs_program_providers/fixture_shim.lua`              |     240 |
| `tools/diagnostics/macos/hammerspoon/hs_native_bootstrap.lua`                 |     201 |
| `tools/diagnostics/macos/windows/macos_permission_dialog_pool_observer.lua`   |     197 |
| `tools/diagnostics/macos/windows/macos_layout_manager_pool_observer.lua`      |     191 |
| `tools/diagnostics/macos/hammerspoon/hs_delayed_timer_native.lua`             |     172 |
| `tools/diagnostics/apple_shortcuts_probe/test_chosen_id.cjs`                  |     153 |
| `tools/diagnostics/macos/windows/macos_webview_raw_delete.lua`                |     141 |
| `tools/diagnostics/macos/hammerspoon/hs_karabiner_config_native.lua`          |     135 |
| `tools/diagnostics/hs274/target/hs274-context.lua`                            |     130 |
| `tools/diagnostics/macos/launch/macos_cold_bootstrap.lua`                     |     129 |
| `tools/diagnostics/windows/windows_group7_receipt.cjs`                        |     117 |
| `tools/diagnostics/windows/ahk-line-sampler.ahk`                              |     115 |
| `tools/diagnostics/updates/linux_update_proof.lua`                            |     112 |
| `tools/diagnostics/hs274/target/hs274-target.lua`                             |     102 |
| `tools/diagnostics/windows/test_windows_group7_receipt.cjs`                   |      91 |
| `tools/diagnostics/hs274/target/hs274-helper-environment.lua`                 |      84 |
| `tools/diagnostics/hs274/target/hs274-context-probe.lua`                      |      83 |
| `tools/diagnostics/macos/windows/macos_action_picker_pool_observer.lua`       |      82 |

## Last pass (30 December)

**Lua:** the tool lists 30 mutants more ([statement-hole.md](statement-hole.md)): all killed. One
survived the tests that existed: the web view probe reads the native console twice, and nothing said
that an error seen only the first time fails the run. No entry of the list is broad.

**AutoHotkey:** `ahk-line-sampler.ahk` and `notepad-callers.ahk` have a configuration of their own,
`tools-diagnostics-windows`. Under Wine, the last run with `--check-equivalents`, which keeps the kills of the runs before it:

| File                   | Mutants | Killed | Timeout | Equivalent |
| ---------------------- | ------: | -----: | ------: | ---------: |
| `ahk-line-sampler.ahk` |     115 |     91 |      18 |          6 |
| `notepad-callers.ahk`  |     628 |    602 |       4 |         22 |

- 71 survived the tests that existed; a second reader refuted 15 of the entries first written.
- No fault was found in either tool. What the tests say now: the sampler takes no script nobody
  named and no ordinary window with the same title; the Notepad diagnostic refuses a document
  switched between two looks, an editor that announces a text and writes none, and a worker never
  asked while an earlier case left its success behind; it may only wait on the process it watches.
- Command: `node tools/mutation/run.cjs tools/mutation/modules/tools-diagnostics-windows.mutation.json
--check-equivalents --report=<report.json>`, about three hours from an empty cache on four cores:
  the tests wait for real windows and timers.

**A false green in the reader of the Wine suite, not fixed here** (`tools/test/lib/wine-batch-results.cjs`,
another lot): `joinResults()` takes for a result any line that reads `ok 4 - …`, the ones a failure
message quotes too, and never compares the name. A red test whose message holds such lines, as the
transcripts of `notepad-callers.ahk` do, was counted as passed. The tests written here indent what they
quote. Repair: accept a line only when its text starts with the name of the test of that number. The
figures above were measured with that repair in a private copy.

**To try on a real machine:** on Windows, `notepad-callers.ps1 -Interactive` against the real Notepad and
the real native worker, and the sampler in front of a running test suite. Nobody tried either.
