# Mutation lot ai-windows-engine: handover

Branch `mutation/ai-windows-engine`. Scope: `packages/services/ai/src/windows`.
Lane `windows` (AutoHotkey v2 under Wine), configuration
`tools/mutation/modules/ai-windows-engine.mutation.json`.

## State

**The lot is not at 100 %, and no complete run of the configuration ever ended.**
The table is built from the verdict cache, which held the last verdict of each
mutant on 2026-12-26.

- 72 files, 49,088 mutants; 23 files have every mutant killed or listed as
  equivalent on their present source.
- 582 open survivors. Nearly all come from runs of 2026-12-25. Tests were written
  for those groups afterward and tried by hand, never judged again by the tool:
  take the figure as an upper bound.
- 1971 mutants have no verdict on the last source measured. 969 are in
  `adapters/nav_event_owner.ahk`: the ten-second budget cut them, or they only
  fall to the slow tests.
- `engine/api/parser_overlap.ahk` is new and was never measured.
- « Source unchanged since: no » means the file changed after its verdicts, mostly
  when `dev` or a fix was merged: measure it again first.
- `ai-windows-engine.survivors.tsv` lists every survivor of each file's last
  verdicts. States: `equivalent-recorded` (listed in the configuration),
  `survived-later-tests-not-rerun` (open), `line-changed-since` (the line is no
  longer in the source), `reason-not-recorded` (its line was rewritten).

## Command

    node tools/mutation/run.cjs tools/mutation/modules/ai-windows-engine.mutation.json --file=packages/services/ai/src/windows/engine/api/parser.ahk --report=report.json --mutant-budget=30

Run it file by file, or with `{a,b}` in the glob. A run with a budget, or one that
leaves the listed equivalents out, is not a score: the final run takes no budget
and `--check-equivalents`.

Order that remains: the parser, prediction and agent files, `bridge` and
`managed_bootstrap`, `api_ollama/`, `ollama/`, `local_servers`, `data/`, then
`nav_event_owner`, then the whole configuration.

## Decisions taken

- No guard leaves the source because no test reaches it. Two guards of the managed
  Ollama runtime and one of the profile hotkey had been removed that way; they are
  back, each with a test or a gate that holds it.
- A shipped change gets its own `fix` or `refactor` commit.
- A reply is compared with the typed text without its blanks and punctuation
  (`parser_overlap`, one file per language). The shared corpus
  `process_prediction_vectors.json` holds the three systems to the same answers.
- The word limit cuts the added words only; `parser_limits.json` holds the number
  of words a reply may repeat.
- Both test folders are measured: the module's own, and the ten AI files that
  stayed in `apps/ergoptia/src/windows/tests/unit/ai`.

## Doubts left by the keyboard-windows lot

Read in its sources, not corrected; each needs a test that shows it first.

- `KeyCombinationChordTick` (`engine/keys/combinations.ahk`) reads the keyboard
  outside its critical section: a chord can be missed, its first key still goes out.
- `_ScriptAltGrChordDebounce` ignores a first press for 80 ms every 49.7 days.
- `engine/layers/loader.ahk`: a quoted key holding `\u001f` could be taken for a
  table path.
- macOS: a layer key released before a pair's second key that also holds the layer
  ends the layer at once; Windows and Linux keep it for the second key.
- Red now and then on a busy machine, green alone: `test_perf_counters.lua:133`
  (Linux) and `test_driver_pid_single_source.ahk`, which reads the test folder
  while another test deletes a scratch file there.

## Pitfalls

- `nav_event_owner`: `test_terminal_route_metadata.ahk` takes 141 s and
  `test_terminal_output_custody.ahk` 32 s; twenty of their tests start a copy of
  the whole suite, about six seconds each. The other tests take five seconds
  together. The small children under `tests/fixtures/ai/nav_owner` play the same
  owner without loading the suite: add cases there.
- Its last run used two repairs of the tool that this branch does not hold:
  `f534da20ba` and `a5b4968b31` on `mutation/tool-ahk`. Take them first, or nearly
  every process judges a single mutant.
- Do not run a gate beside a measurement: tests slow down and a budget cuts
  mutants that quick tests kill.
- Do not edit the tree while a measurement runs: the tool watches it.
- `packages/services/ai/src/windows` is mounted byte for byte into
  `apps/ergoptia/src/windows/ai`: edit the package, then run `npm run gen`.
- New tests of the module register themselves through `codegen-module-tests.cjs`.
- `npm run test:windows-terminal-output-custody-adapter` pins source forms of
  `nav_event_owner.ahk`: run it after each edit of that file.
- Some tests cannot pass under Wine: `tools/test/ahk-wine-ledger.json`.
- The `ahk-suite` gate stops after 900 s and still answers « pass »: run the files
  it names with `node tools/test/run-ahk-wine-suite.cjs --files=<list> --budget=5400`.
- An equivalent matches every mutant of the same text on the same line: only
  `--check-equivalents` shows one that hides a mutant a test kills. The entries
  added on 2026-12-26 were never checked that way.

## Verdict cache

The `.mutation-cache` of this session (285 MB) is not pushed. Without it, all is
judged again. The move of the tests into the module may void it anyway: that
question to the tool's owner had no answer.

## Product work left

- `« ` typed with a plain space becomes a no-break one when a tagged reply repeats
  it, on the three systems, as `?`, `!` and `:` do. Kept on purpose.
- Nothing else known.

## Scores

« Killed » counts the timeouts, and leaves the listed equivalents out. It says
nothing of the mutants without a verdict.

| File                                       | Killed, of those with a verdict | Listed equivalents | Open survivors | No verdict | Source unchanged since |
| ------------------------------------------ | ------------------------------- | ------------------ | -------------- | ---------- | ---------------------- |
| `adapters/automation.ahk`                  | 100.00 % of 115                 | 7                  | 0              | 0          | yes                    |
| `adapters/nav_event_owner.ahk`             | 99.64 % of 6735                 | 117                | 24             | 969        | yes                    |
| `adapters/ollama_identity.ahk`             | 100.00 % of 246                 | 12                 | 0              | 0          | yes                    |
| `catalogue.ahk`                            | no mutant                       |                    |                | 0          |                        |
| `data/api_url_template.ahk`                | 100.00 % of 162                 | 5                  | 0              | 5          | yes                    |
| `data/display_policy.ahk`                  | 100.00 % of 319                 | 1                  | 0              | 0          | yes                    |
| `data/enable_admission.ahk`                | 100.00 % of 129                 | 12                 | 0              | 1          | yes                    |
| `data/local_model_policy.ahk`              | 100.00 % of 160                 | 10                 | 0              | 0          | yes                    |
| `data/local_server_auth.ahk`               | 99.72 % of 358                  | 20                 | 1              | 0          | no                     |
| `data/local_server_discovery.ahk`          | 98.77 % of 486                  | 30                 | 6              | 0          | no                     |
| `data/local_server_fingerprint.ahk`        | 100.00 % of 193                 | 15                 | 0              | 19         | no                     |
| `data/local_server_menu.ahk`               | 100.00 % of 217                 | 5                  | 0              | 0          | yes                    |
| `data/local_server_ports.ahk`              | 100.00 % of 706                 | 12                 | 0              | 0          | no                     |
| `data/model_capabilities.ahk`              | 100.00 % of 316                 | 17                 | 0              | 0          | yes                    |
| `data/thinking_off.ahk`                    | 100.00 % of 616                 | 29                 | 0              | 3          | yes                    |
| `data/trigger_policy.ahk`                  | 100.00 % of 84                  | 0                  | 0              | 0          | yes                    |
| `engine/action_gate.ahk`                   | 100.00 % of 8                   | 0                  | 0              | 0          | yes                    |
| `engine/agent/action.ahk`                  | 97.55 % of 1308                 | 34                 | 32             | 0          | no                     |
| `engine/agent/agent.ahk`                   | 97.94 % of 1212                 | 38                 | 25             | 0          | no                     |
| `engine/agent/connectors.ahk`              | 100.00 % of 290                 | 14                 | 0              | 5          | yes                    |
| `engine/api/common.ahk`                    | 100.00 % of 505                 | 17                 | 0              | 0          | yes                    |
| `engine/api/ollama.ahk`                    | no mutant                       |                    |                | 0          |                        |
| `engine/api/option_validation.ahk`         | 98.23 % of 623                  | 30                 | 11             | 0          | no                     |
| `engine/api/parser.ahk`                    | 100.00 % of 1801                | 0                  | 0              | 242        | no                     |
| `engine/api/parser_overlap.ahk`            | never measured                  |                    |                | 166        |                        |
| `engine/api/remote.ahk`                    | 99.97 % of 3997                 | 129                | 1              | 0          | yes                    |
| `engine/api/remote_backboard_exchange.ahk` | 100.00 % of 281                 | 21                 | 0              | 0          | yes                    |
| `engine/api/remote_formats.ahk`            | 100.00 % of 240                 | 15                 | 0              | 2          | yes                    |
| `engine/api/request_plan.ahk`              | 100.00 % of 401                 | 0                  | 0              | 35         | yes                    |
| `engine/api/rs256_signer.ahk`              | 99.63 % of 814                  | 12                 | 3              | 0          | yes                    |
| `engine/api/token_crypto.ahk`              | 100.00 % of 160                 | 7                  | 0              | 0          | yes                    |
| `engine/api/token_exchange.ahk`            | 98.83 % of 770                  | 26                 | 9              | 0          | no                     |
| `engine/api_ollama/curl_environment.ahk`   | 100.00 % of 1                   | 0                  | 0              | 0          | yes                    |
| `engine/api_ollama/curl_tree_owner.ahk`    | 100.00 % of 97                  | 6                  | 0              | 0          | yes                    |
| `engine/api_ollama/init.ahk`               | 98.25 % of 627                  | 29                 | 11             | 0          | no                     |
| `engine/api_ollama/ollama_http.ahk`        | 96.77 % of 1519                 | 73                 | 49             | 0          | no                     |
| `engine/api_ollama/ollama_payload.ahk`     | 99.71 % of 341                  | 3                  | 1              | 0          | no                     |
| `engine/api_ollama/ollama_streaming.ahk`   | 96.70 % of 1877                 | 36                 | 62             | 0          | no                     |
| `engine/api_ollama/ollama_warmup.ahk`      | 96.80 % of 344                  | 3                  | 11             | 0          | no                     |
| `engine/bridge.ahk`                        | 97.88 % of 2871                 | 56                 | 61             | 0          | no                     |
| `engine/defaults.ahk`                      | 100.00 % of 176                 | 3                  | 0              | 0          | yes                    |
| `engine/local_servers/local_servers.ahk`   | 99.61 % of 2065                 | 134                | 8              | 0          | no                     |
| `engine/local_servers/models.ahk`          | 99.81 % of 518                  | 18                 | 1              | 0          | yes                    |
| `engine/local_servers/port_scan.ahk`       | 100.00 % of 193                 | 7                  | 0              | 0          | yes                    |
| `engine/ollama/deps_checker.ahk`           | 91.61 % of 155                  | 5                  | 13             | 0          | no                     |
| `engine/ollama/install_errors.ahk`         | 98.71 % of 233                  | 12                 | 3              | 0          | yes                    |
| `engine/ollama/install_files_port.ahk`     | 99.69 % of 639                  | 18                 | 2              | 0          | no                     |
| `engine/ollama/local_model_offer.ahk`      | 100.00 % of 191                 | 3                  | 0              | 0          | yes                    |
| `engine/ollama/managed_bootstrap.ahk`      | 92.88 % of 2681                 | 99                 | 191            | 0          | no                     |
| `engine/ollama/runtime_owner.ahk`          | 96.13 % of 1033                 | 63                 | 40             | 0          | no                     |
| `engine/ollama/runtime_uninstall.ahk`      | 97.75 % of 311                  | 4                  | 7              | 2          | no                     |
| `engine/ollama/webview.ahk`                | 100.00 % of 606                 | 26                 | 0              | 0          | yes                    |
| `engine/prediction/engine.ahk`             | 100.00 % of 236                 | 0                  | 0              | 140        | yes                    |
| `engine/prediction/exec.ahk`               | 100.00 % of 2264                | 0                  | 0              | 168        | yes                    |
| `engine/prediction/keystats.ahk`           | 100.00 % of 290                 | 17                 | 0              | 0          | yes                    |
| `engine/prediction/live.ahk`               | 100.00 % of 205                 | 7                  | 0              | 3          | yes                    |
| `engine/prediction/ports.ahk`              | 100.00 % of 118                 | 0                  | 0              | 0          | yes                    |
| `engine/prediction/prompt_action.ahk`      | 100.00 % of 114                 | 0                  | 0              | 8          | yes                    |
| `engine/prediction/request_latency.ahk`    | 100.00 % of 60                  | 0                  | 0              | 0          | no                     |
| `engine/prediction/rewrite.ahk`            | 100.00 % of 117                 | 7                  | 0              | 0          | yes                    |
| `engine/prediction/tone.ahk`               | 100.00 % of 148                 | 5                  | 0              | 39         | no                     |
| `engine/prediction/tone_action.ahk`        | 100.00 % of 239                 | 0                  | 0              | 12         | yes                    |
| `engine/prediction/translate.ahk`          | 100.00 % of 233                 | 0                  | 0              | 85         | yes                    |
| `engine/prediction/translate_action.ahk`   | 100.00 % of 151                 | 0                  | 0              | 6          | yes                    |
| `engine/prediction/vision.ahk`             | 100.00 % of 342                 | 0                  | 0              | 40         | yes                    |
| `engine/prediction/vision_action.ahk`      | 98.82 % of 680                  | 21                 | 8              | 1          | yes                    |
| `engine/settings/models.ahk`               | 99.63 % of 534                  | 22                 | 2              | 7          | no                     |
| `engine/settings/profiles.ahk`             | 100.00 % of 206                 | 9                  | 0              | 0          | yes                    |
| `engine/settings/scope_reset.ahk`          | 100.00 % of 32                  | 0                  | 0              | 0          | yes                    |
| `graph.ahk`                                | 100.00 % of 4                   | 0                  | 0              | 0          | no                     |
| `graph_off.ahk`                            | 100.00 % of 162                 | 23                 | 0              | 0          | yes                    |
| `off_variant.ahk`                          | 100.00 % of 325                 | 2                  | 0              | 13         | no                     |
