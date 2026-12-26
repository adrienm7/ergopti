# Mutation lot: tools-dev-bench

Developer, benchmark, locale and audit scripts. Branch `mutation/tools-dev-bench`. Tests: node + python. Rules: [README.md](README.md).

## Work to do

Not measured yet: the measuring session of this lot fills this section.

## Files and number of mutants

The number of possible changes the tool lists in each file; nothing says yet how
many the tests notice.

| File                                                        | Mutants |
| ----------------------------------------------------------- | ------: |
| `tools/dev/field-report/field-log-analyse.py`               |    2170 |
| `tools/dev/measure/verify-analyser-scores.cjs`              |    1923 |
| `tools/dev/site/gen-demo-metrics.cjs`                       |    1516 |
| `tools/dev/field-report/field-report-facts.py`              |     888 |
| `tools/ci/ubuntu_apt.py`                                    |     794 |
| `tools/bench/linux-session-bench.py`                        |     723 |
| `tools/locale/generate_flags.py`                            |     722 |
| `tools/dev/field-report/field-todo-summary.py`              |     649 |
| `tools/dev/field-report/field-guided.py`                    |     493 |
| `tools/bench/ai-keystroke/suite.cjs`                        |     488 |
| `tools/dev/field-report/field-report-redact.py`             |     382 |
| `tools/dev/ahk/bench-ahk-startup.cjs`                       |     379 |
| `tools/dev/run-app/stage-macos-dev-ollama-catalogue.py`     |     363 |
| `tools/bench/ai-keystroke/lib/mock-server.cjs`              |     349 |
| `tools/ci/prepare_windows_key_combination_cohort_inputs.py` |     331 |
| `tools/dev/ahk/bench-ahk-reload.cjs`                        |     311 |
| `tools/bench/linux-input-dispatch.lua`                      |     279 |
| `tools/bench/linux_full_catalogue.py`                       |     257 |
| `tools/bench/macos-metrics/run.py`                          |     254 |
| `tools/bench/linux-hot-path.lua`                            |     250 |
| `tools/dev/ahk/ahk-reload-report.cjs`                       |     243 |
| `tools/bench/linux-module-graph.lua`                        |     238 |
| `tools/dev/measure/rank-graded-costs.cjs`                   |     228 |
| `tools/audit/source-areas.py`                               |     223 |
| `tools/bench/ai-keystroke/bench.cjs`                        |     223 |
| `tools/bench/ai-keystroke/lib/report.cjs`                   |     220 |
| `tools/dev/field-report/field-ips-summary.py`               |     216 |
| `tools/dev/coordinator/backport-mount-edits.cjs`            |     215 |
| `tools/bench/ai-keystroke/lib/strategies.cjs`               |     213 |
| `tools/dev/field-report/field-log-scrub.py`                 |     211 |
| `tools/bench/ai-keystroke/lib/client.cjs`                   |     185 |
| `tools/bench/ai-keystroke/lib/phases.cjs`                   |     183 |
| `tools/bench/metrics-windows.cjs`                           |     173 |
| `tools/locale/fix_locale_control_chars.py`                  |     160 |
| `tools/dev/doctor.cjs`                                      |     156 |
| `tools/dev/ahk/bench-ahk-compare.cjs`                       |     149 |
| `tools/dev/run-app/macos_dev_go.py`                         |     147 |
| `tools/dev/ahk/bench-ahk-parse.cjs`                         |     146 |
| `tools/dev/ahk/bench-ahk-keystroke.cjs`                     |     141 |
| `tools/locale/check_locales.py`                             |     140 |
| `tools/bench/macos-metrics/init.lua`                        |     136 |
| `tools/dev/ahk/sync-private-ahk.js`                         |     122 |
| `tools/dev/ahk/ahk-reload-trace.cjs`                        |     120 |
| `tools/dev/field-report/field-report-paths.py`              |     118 |
| `tools/bench/linux-trigger-recognition.lua`                 |     114 |
| `tools/dev/ahk/try-ahk-exit-while-opening.cjs`              |     112 |
| `tools/dev/field-report/field-report-tidy.py`               |     110 |
| `tools/bench/linux-metrics-reader.py`                       |     109 |
| `tools/bench/linux-metrics-reader.lua`                      |     102 |
| `tools/dev/regen-staged.cjs`                                |      98 |
| `tools/dev/scrub-release-notes.py`                          |      97 |
| `tools/dev/lib/ahk-boot-profile.cjs`                        |      94 |
| `tools/bench/ai-keystroke/lib/app-request.cjs`              |      93 |
| `tools/dev/site/css-px-to-rem.cjs`                          |      89 |
| `tools/dev/ahk/install-ahk-watcher.js`                      |      86 |
| `tools/dev/site/site-context.cjs`                           |      81 |
| `tools/dev/measure/measure-issue-url-limits.cjs`            |      79 |
| `tools/dev/field-report/hotstring-collisions.py`            |      58 |
| `tools/lib/layout_export_host_step.lua`                     |      56 |
| `tools/dev/coordinator/renumber-suite-ordinals.cjs`         |      48 |
| `tools/lib/git_bash.py`                                     |      48 |
| `tools/dev/ahk/watch-ahk.js`                                |      44 |
| `tools/dev/lib/ahk-used-config.cjs`                         |      42 |
| `tools/lib/host_capabilities.py`                            |      35 |
| `tools/lib/layout_source_export.lua`                        |      31 |
| `tools/dev/ahk/place-baseline-scripts.cjs`                  |      26 |
| `tools/dev/ahk/remove_ahk_personal_configuration.js`        |      26 |
| `tools/dev/site/write-branch.js`                            |      20 |
| `tools/dev/ahk/ahk-reload-scripts.cjs`                      |      17 |
| `tools/dev/deprecated-script.cjs`                           |      16 |
| `tools/dev/ahk/uninstall-ahk-watcher.js`                    |      15 |
| `tools/lib/paths.py`                                        |      15 |
| `tools/dev/lib/demo-sequences.cjs`                          |      12 |
