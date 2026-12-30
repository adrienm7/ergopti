# Mutation lot ai-windows-engine: handover

Branch `mutation/ai-windows-engine-fin`. Scope: `packages/services/ai/src/windows`.
Lane `windows` (AutoHotkey v2 under Wine), configuration
`tools/mutation/modules/ai-windows-engine.mutation.json`.

## State

Under way on 2026-12-30. The figures below join several runs over the list of the
repaired tool, without `--check-equivalents`: they are no final score.

- None of the 70 files with a mutant has a survivor or a mutant without a verdict.
  The last ones, 110 mutants of `adapters/nav_event_owner.ahk`, were judged by two
  containers: 109 killed, and one that does not load.
- The pass with `--check-equivalents` over the whole lot is under way in several
  containers, file by file. An entry a test kills is removed as soon as it is seen.
- Every listed equivalent names one mutant and has a reason of its own. 644 of them
  shared 124 copied reasons: each place was read again on 2026-12-30 by a reader told
  to refute it, and 53 of these mutants are now caught by a test.
  `broad-equivalents.cjs` lists nothing here.
- `ai-windows-engine.survivors.tsv` holds the mutants that remain, and only them.

## Command

    node tools/mutation/run.cjs tools/mutation/modules/ai-windows-engine.mutation.json --file=packages/services/ai/src/windows/engine/api/parser.ahk --report=report.json --mutant-budget=30

Run it file by file, or with `{a,b}` in the glob. A run with a budget, or one that
leaves the listed equivalents out, is not a score: the final run takes no budget
and `--check-equivalents`.

What remains: the end of the pass with `--check-equivalents`.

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

## Corrected on this branch

Corrected in shipped code, each with a test seen red:

- A prediction made only of no-break spaces was offered.
- The reason of a failed managed Ollama start could be lost when a poll fired while
  the failure was logged. This is what made `test_ollama_managed_origin.ahk`
  unstable; one of its tests also read an epoch of 0 as no epoch.
- An `inference.json` cut before its end was read as if it were whole. macOS and
  Linux read it with a whole JSON parser and refuse it.
- A `translate.json` without one of its fields was refused without naming the field.
- A pause during a search for local servers answered that something had failed,
  although the search was withdrawn. Linux reads its own table of requests and
  macOS keeps no such debt: neither is concerned.

Asked and answered: a provider's reply that comes twice is delivered once on
Windows. `test_remote_poll_outcomes.ahk` holds it for a plain request, and
`test_backboard_exchange_after.ahk` for Backboard.

## Pitfalls

- `nav_event_owner`: `test_terminal_route_metadata.ahk` takes 141 s and
  `test_terminal_output_custody.ahk` 32 s; twenty of their tests start a copy of
  the whole suite, about six seconds each. The other tests take five seconds
  together. The small children under `tests/fixtures/ai/nav_owner` play the same
  owner without loading the suite: add cases there.
- Do not run a gate beside a measurement: tests slow down and a budget cuts
  mutants that quick tests kill.
- Do not edit the tree while a measurement runs: the tool watches it.
- `packages/services/ai/src/windows` is mounted byte for byte into
  `apps/ergoptia/src/windows/ai`: edit the package, then run `npm run gen`.
- New tests of the module register themselves through `codegen-module-tests.cjs`.
- `npm run test:windows-terminal-output-custody-adapter` pins source forms of
  `nav_event_owner.ahk`: run it after each edit of that file.
- Some tests cannot pass under Wine: `tools/test/ahk-wine-ledger.json`. They judge
  nothing here, so an equivalent is proved against the other tests only.
- A pass over the equivalents proves that no test sees them, not that nobody can: read
  the place again before you trust a reason, above all a copied one.
- Seen red once under load, then green alone, without a known cause: « a typing pause
  is triaged and nothing predicts » (`test_agent_ai_off.ahk`), « LLM private context
  agent private=0 literal=1 » (`test_bridge_apply_expansion.ahk`) and « a request
  carries its family's control » (`test_remote_thinking_state.ahk`).
- The `ahk-suite` gate stops after 900 s and still answers « pass »: run the files
  it names with `node tools/test/run-ahk-wine-suite.cjs --files=<list> --budget=5400`.
- An equivalent matches every mutant of the same text on the same line: only
  `--check-equivalents` shows one that hides a mutant a test kills.
- A mutant nothing kills goes through every test in a batch, then again alone. For
  equivalents, leave the batches out: a file loaded with `node -r` that sets
  `AhkLane.prototype.settle = async () => {}`. The verdicts are kept as they come, so
  a run that is stopped goes on where it was.

## Verdict cache

The `.mutation-cache` of this session (285 MB) is not pushed. Without it, all is
judged again. The move of the tests into the module may void it anyway: that
question to the tool's owner had no answer.

## Product work left

- `« ` typed with a plain space becomes a no-break one when a tagged reply repeats
  it, on the three systems, as `?`, `!` and `:` do. Kept on purpose.
- Seen and left as they are, each to be decided on its own:
  - `parser_limits.json` bounds the whole context, not the part compared: above
    about 3,400 bytes a corrected tail is refused, above 4,096 bytes every answer
    is, while `context_length` allows 4,000 characters. The three systems share it.
  - A missing option or target key raises an unset-item error instead of a named one
    (`local_servers.ahk`, `models.ahk`, `runtime_owner.ahk`).
  - The reader of `engine/api/common.ahk` counts the braces inside quoted texts.
  - `token_crypto.ahk` never frees a pointer that comes with a size of 0.
  - `LLM_ParseProfilesJSON` and `_LLM_Engine_SplitBatchBlocks` have no caller in the
    driver.
  - A field that is missing reads 0, and AutoHotkey finds `"0"` equal to 0: a layout or
    a provider named `0` would pass as the missing one (`nav_event_owner`,
    `local_servers.ahk`). No caller leaves these fields out today.
  - An answer without its `ok`, `status` or `saved` field raises instead of being
    refused (`local_server_auth.ahk`, `local_servers.ahk`).
  - `LLM_GetModelRam` has no caller but its tests, and `_Error` of
    `managed_bootstrap.ahk` puts a second period after a message that has one.
  - `nav_event_owner`: a claimed receipt whose owner cannot be found is never
    retired, and a number row that changes during a retirement refuses the stop when
    the port is a custom one.

## Scores

« Killed » counts the timeouts, and leaves the listed equivalents out. It says
nothing of the mutants without a verdict.

| File                                       | Killed, of those with a verdict | Listed equivalents | Open survivors | No verdict |
| ------------------------------------------ | ------------------------------- | ------------------ | -------------- | ---------- |
| `adapters/automation.ahk`                  | 100.00 % of 116                 | 8                  | 0              | 0          |
| `adapters/nav_event_owner.ahk`             | 100.00 % of 7424                | 246                | 0              | 178        |
| `adapters/ollama_identity.ahk`             | 100.00 % of 246                 | 13                 | 0              | 0          |
| `data/api_url_template.ahk`                | 100.00 % of 164                 | 8                  | 0              | 0          |
| `data/display_policy.ahk`                  | 100.00 % of 318                 | 2                  | 0              | 0          |
| `data/enable_admission.ahk`                | 100.00 % of 130                 | 12                 | 0              | 0          |
| `data/local_model_policy.ahk`              | 100.00 % of 160                 | 10                 | 0              | 0          |
| `data/local_server_auth.ahk`               | 100.00 % of 357                 | 24                 | 0              | 0          |
| `data/local_server_discovery.ahk`          | 100.00 % of 491                 | 28                 | 0              | 0          |
| `data/local_server_fingerprint.ahk`        | 100.00 % of 206                 | 23                 | 0              | 0          |
| `data/local_server_menu.ahk`               | 100.00 % of 217                 | 5                  | 0              | 0          |
| `data/local_server_ports.ahk`              | 100.00 % of 708                 | 13                 | 0              | 0          |
| `data/model_capabilities.ahk`              | 100.00 % of 320                 | 17                 | 0              | 0          |
| `data/thinking_off.ahk`                    | 100.00 % of 620                 | 33                 | 0              | 0          |
| `data/trigger_policy.ahk`                  | 100.00 % of 84                  | 0                  | 0              | 0          |
| `engine/action_gate.ahk`                   | 100.00 % of 8                   | 0                  | 0              | 0          |
| `engine/agent/action.ahk`                  | 100.00 % of 1304                | 36                 | 0              | 0          |
| `engine/agent/agent.ahk`                   | 100.00 % of 1192                | 38                 | 0              | 0          |
| `engine/agent/connectors.ahk`              | 100.00 % of 296                 | 21                 | 0              | 0          |
| `engine/api/common.ahk`                    | 100.00 % of 525                 | 17                 | 0              | 0          |
| `engine/api/option_validation.ahk`         | 100.00 % of 596                 | 33                 | 0              | 0          |
| `engine/api/parser.ahk`                    | 100.00 % of 1886                | 59                 | 0              | 0          |
| `engine/api/parser_overlap.ahk`            | 100.00 % of 163                 | 3                  | 0              | 0          |
| `engine/api/remote.ahk`                    | 100.00 % of 4026                | 136                | 0              | 2          |
| `engine/api/remote_backboard_exchange.ahk` | 100.00 % of 287                 | 21                 | 0              | 0          |
| `engine/api/remote_formats.ahk`            | 100.00 % of 242                 | 15                 | 0              | 0          |
| `engine/api/request_plan.ahk`              | 100.00 % of 426                 | 11                 | 0              | 0          |
| `engine/api/rs256_signer.ahk`              | 100.00 % of 813                 | 13                 | 0              | 0          |
| `engine/api/token_crypto.ahk`              | 100.00 % of 161                 | 7                  | 0              | 0          |
| `engine/api/token_exchange.ahk`            | 100.00 % of 772                 | 30                 | 0              | 0          |
| `engine/api_ollama/curl_environment.ahk`   | 100.00 % of 1                   | 0                  | 0              | 0          |
| `engine/api_ollama/curl_tree_owner.ahk`    | 100.00 % of 97                  | 6                  | 0              | 0          |
| `engine/api_ollama/init.ahk`               | 100.00 % of 621                 | 31                 | 0              | 0          |
| `engine/api_ollama/ollama_http.ahk`        | 100.00 % of 1484                | 70                 | 0              | 0          |
| `engine/api_ollama/ollama_payload.ahk`     | 100.00 % of 338                 | 3                  | 0              | 0          |
| `engine/api_ollama/ollama_streaming.ahk`   | 100.00 % of 1794                | 50                 | 0              | 0          |
| `engine/api_ollama/ollama_warmup.ahk`      | 100.00 % of 328                 | 4                  | 0              | 0          |
| `engine/bridge.ahk`                        | 100.00 % of 2810                | 59                 | 0              | 0          |
| `engine/defaults.ahk`                      | 100.00 % of 177                 | 3                  | 0              | 0          |
| `engine/local_servers/local_servers.ahk`   | 99.95 % of 2079                 | 128                | 1              | 0          |
| `engine/local_servers/models.ahk`          | 100.00 % of 522                 | 18                 | 0              | 0          |
| `engine/local_servers/port_scan.ahk`       | 100.00 % of 194                 | 7                  | 0              | 0          |
| `engine/ollama/deps_checker.ahk`           | 100.00 % of 150                 | 5                  | 0              | 0          |
| `engine/ollama/install_errors.ahk`         | 100.00 % of 233                 | 12                 | 0              | 0          |
| `engine/ollama/install_files_port.ahk`     | 100.00 % of 636                 | 19                 | 0              | 0          |
| `engine/ollama/local_model_offer.ahk`      | 100.00 % of 191                 | 4                  | 0              | 0          |
| `engine/ollama/managed_bootstrap.ahk`      | 100.00 % of 2601                | 113                | 0              | 0          |
| `engine/ollama/runtime_owner.ahk`          | 100.00 % of 998                 | 63                 | 0              | 0          |
| `engine/ollama/runtime_uninstall.ahk`      | 100.00 % of 314                 | 4                  | 0              | 0          |
| `engine/ollama/webview.ahk`                | 100.00 % of 623                 | 26                 | 0              | 0          |
| `engine/prediction/engine.ahk`             | 100.00 % of 363                 | 9                  | 0              | 4          |
| `engine/prediction/exec.ahk`               | 100.00 % of 2383                | 72                 | 0              | 0          |
| `engine/prediction/keystats.ahk`           | 100.00 % of 295                 | 17                 | 0              | 0          |
| `engine/prediction/live.ahk`               | 100.00 % of 210                 | 7                  | 0              | 0          |
| `engine/prediction/ports.ahk`              | 100.00 % of 118                 | 0                  | 0              | 0          |
| `engine/prediction/prompt_action.ahk`      | 100.00 % of 120                 | 2                  | 0              | 0          |
| `engine/prediction/request_latency.ahk`    | 100.00 % of 60                  | 0                  | 0              | 0          |
| `engine/prediction/rewrite.ahk`            | 100.00 % of 115                 | 9                  | 0              | 0          |
| `engine/prediction/tone.ahk`               | 100.00 % of 189                 | 7                  | 0              | 0          |
| `engine/prediction/tone_action.ahk`        | 100.00 % of 243                 | 11                 | 0              | 0          |
| `engine/prediction/translate.ahk`          | 100.00 % of 302                 | 17                 | 0              | 0          |
| `engine/prediction/translate_action.ahk`   | 100.00 % of 156                 | 3                  | 0              | 0          |
| `engine/prediction/vision.ahk`             | 100.00 % of 365                 | 18                 | 0              | 0          |
| `engine/prediction/vision_action.ahk`      | 100.00 % of 686                 | 22                 | 0              | 0          |
| `engine/settings/models.ahk`               | 100.00 % of 546                 | 22                 | 0              | 0          |
| `engine/settings/profiles.ahk`             | 100.00 % of 205                 | 10                 | 0              | 0          |
| `engine/settings/scope_reset.ahk`          | 100.00 % of 34                  | 0                  | 0              | 0          |
| `graph.ahk`                                | 100.00 % of 4                   | 0                  | 0              | 0          |
| `graph_off.ahk`                            | 100.00 % of 162                 | 23                 | 0              | 0          |
| `off_variant.ahk`                          | 100.00 % of 349                 | 2                  | 0              | 0          |
