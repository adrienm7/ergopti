# Mutation lot ai-windows-engine: handover

Branch `mutation/ai-windows-engine-fin`. Scope: `packages/services/ai/src/windows`.
Lane `windows` (AutoHotkey v2 under Wine), configuration
`tools/mutation/modules/ai-windows-engine.mutation.json`.

## State

Finished on 2026-12-31: none of the 70 files with a mutant has a survivor or a mutant
without a verdict. The figures below come from three passes, not from one run:

- The mutants, over the whole lot in one run without a budget, on `a19b4fe374`: 100 %.
  The 47,108 kills already known were tried again, each against the test that gave it:
  71 fell, 69 of them to another test and 2 to the same one on a second try. No kill was
  lost.
- The 1,770 listed equivalents, with `--check-equivalents`, file by file on several
  containers: those a test killed were removed, all the others hold.
- `managed_bootstrap.ahk` again on the joined text (`mutation/integration-19`), where its
  `_Fail` changed: 100 % of 2,714, its 99 equivalents included. `webview.ahk` changed after that on
  `mutation/repairs_updater` (`e10c259542`), which judged it whole: 100 % of 656.

Every listed equivalent names one mutant and has a reason of its own, and
`broad-equivalents.cjs` lists nothing here. `ai-windows-engine.survivors.tsv` is empty.

A verdict belongs to the text it was given on. The comments of 44 files changed when the
branches were joined, so a run on the joined tree judges these files again.

## Command

    node tools/mutation/run.cjs tools/mutation/modules/ai-windows-engine.mutation.json --file=packages/services/ai/src/windows/engine/api/parser.ahk --report=report.json --mutant-budget=30

Run it file by file, or with `{a,b}` in the glob. A run with a budget, or one that
leaves the listed equivalents out, is not a score: the final run takes no budget
and `--check-equivalents`.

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
- Never give a fixture a short window number such as 102: it is accepted for the real
  window whose number ends with it. That made `test_agent_ai_off.ahk` and
  `test_bridge_apply_expansion.ahk` fail in some runs. `_LAG_UnrealFocus` gives numbers no
  window has. `test_corpus_llm_request_plan.ahk` and `test_char_admission.ahk`, of other
  lots, still use 102.
- Seen red once under load, then green alone, without a known cause: « a request carries
  its family's control » (`test_remote_thinking_state.ahk`), « an entry's listing is asked
  for that entry alone » (`test_remote_model_listing.ahk`) and « a refused final claim
  restores both old images » (`test_transactions_retained.ahk`).
- A stand-in with a `__Delete` that writes to a global holds its child open: when a case
  fails, the exit frees the global first, and the error has no one to close it. Every
  case then reads as a timeout. Guard the write with `IsSet`.
- Lines no test can run, each with its reason in the configuration:
  `nav_event_owner.ahk` 4019, `parser.ahk` 821 and 830, `engine.ahk` 307 and
  `off_variant.ahk` 143.
- The `ahk-suite` gate stops after 900 s and still answers « pass »: run the files
  it names with `node tools/test/run-ahk-wine-suite.cjs --files=<list> --budget=5400`.
- An equivalent matches every mutant of the same text on the same line: only
  `--check-equivalents` shows one that hides a mutant a test kills.
- A mutant nothing kills goes through every test in a batch, then again alone. For
  equivalents, leave the batches out: a file loaded with `node -r` that sets
  `AhkLane.prototype.settle = async () => {}`. The verdicts are kept as they come, so
  a run that is stopped goes on where it was.

## To try on a real machine

Never tried here, because Wine cannot show it:

- A proxy that asks for the Windows session (SSPI), and a PAC list, through WinHTTP.
- The agent's native connectors, with and without Outlook.
- Backspace on a character outside the basic plane in a native field.
- The managed Ollama install: digest, identity of the listener, PowerShell receipts, and
  the uninstall that refuses a linked folder.
- `curl` with a path that holds accents or brackets.
- A pause during a search for local servers, then the resume.

## Verdict cache

The `.mutation-cache` of this session is not pushed. Without it, all is judged again.
One changed table of a shared test file voids every kept kill: `--prove-kept` tries
each one against its own test instead, about 7,000 an hour here.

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

On `a19b4fe374`. « Killed » counts the timeouts. No file has a survivor, so each is at
100 %. A mutant that does not load judges nothing.

| File                                       | Killed | Listed equivalents | Do not load |
| ------------------------------------------ | ------ | ------------------ | ----------- |
| `adapters/automation.ahk`                  | 116    | 8                  | 0           |
| `adapters/nav_event_owner.ahk`             | 7528   | 320                | 0           |
| `adapters/ollama_identity.ahk`             | 247    | 12                 | 0           |
| `data/api_url_template.ahk`                | 164    | 8                  | 0           |
| `data/display_policy.ahk`                  | 318    | 2                  | 0           |
| `data/enable_admission.ahk`                | 130    | 12                 | 0           |
| `data/local_model_policy.ahk`              | 160    | 10                 | 0           |
| `data/local_server_auth.ahk`               | 357    | 24                 | 0           |
| `data/local_server_discovery.ahk`          | 491    | 28                 | 0           |
| `data/local_server_fingerprint.ahk`        | 206    | 23                 | 0           |
| `data/local_server_menu.ahk`               | 217    | 5                  | 0           |
| `data/local_server_ports.ahk`              | 708    | 13                 | 0           |
| `data/model_capabilities.ahk`              | 321    | 16                 | 0           |
| `data/thinking_off.ahk`                    | 620    | 33                 | 0           |
| `data/trigger_policy.ahk`                  | 84     | 0                  | 0           |
| `engine/action_gate.ahk`                   | 8      | 0                  | 0           |
| `engine/agent/action.ahk`                  | 1304   | 36                 | 1           |
| `engine/agent/agent.ahk`                   | 1192   | 38                 | 0           |
| `engine/agent/connectors.ahk`              | 296    | 21                 | 0           |
| `engine/api/common.ahk`                    | 527    | 15                 | 0           |
| `engine/api/option_validation.ahk`         | 598    | 31                 | 0           |
| `engine/api/parser.ahk`                    | 1886   | 59                 | 1           |
| `engine/api/parser_overlap.ahk`            | 163    | 3                  | 0           |
| `engine/api/remote.ahk`                    | 4041   | 124                | 2           |
| `engine/api/remote_backboard_exchange.ahk` | 287    | 21                 | 0           |
| `engine/api/remote_formats.ahk`            | 242    | 15                 | 0           |
| `engine/api/request_plan.ahk`              | 426    | 11                 | 0           |
| `engine/api/rs256_signer.ahk`              | 813    | 13                 | 0           |
| `engine/api/token_crypto.ahk`              | 161    | 7                  | 0           |
| `engine/api/token_exchange.ahk`            | 772    | 30                 | 2           |
| `engine/api_ollama/curl_environment.ahk`   | 1      | 0                  | 0           |
| `engine/api_ollama/curl_tree_owner.ahk`    | 97     | 6                  | 0           |
| `engine/api_ollama/init.ahk`               | 621    | 31                 | 1           |
| `engine/api_ollama/ollama_http.ahk`        | 1484   | 70                 | 0           |
| `engine/api_ollama/ollama_payload.ahk`     | 338    | 3                  | 0           |
| `engine/api_ollama/ollama_streaming.ahk`   | 1803   | 41                 | 0           |
| `engine/api_ollama/ollama_warmup.ahk`      | 328    | 4                  | 0           |
| `engine/bridge.ahk`                        | 2812   | 57                 | 2           |
| `engine/defaults.ahk`                      | 178    | 2                  | 0           |
| `engine/local_servers/local_servers.ahk`   | 2081   | 128                | 1           |
| `engine/local_servers/models.ahk`          | 522    | 18                 | 0           |
| `engine/local_servers/port_scan.ahk`       | 194    | 7                  | 0           |
| `engine/ollama/deps_checker.ahk`           | 150    | 5                  | 0           |
| `engine/ollama/install_errors.ahk`         | 233    | 12                 | 0           |
| `engine/ollama/install_files_port.ahk`     | 637    | 18                 | 0           |
| `engine/ollama/local_model_offer.ahk`      | 191    | 4                  | 0           |
| `engine/ollama/managed_bootstrap.ahk`      | 2615   | 99                 | 0           |
| `engine/ollama/runtime_owner.ahk`          | 1003   | 58                 | 0           |
| `engine/ollama/runtime_uninstall.ahk`      | 314    | 4                  | 0           |
| `engine/ollama/webview.ahk`                | 623    | 26                 | 0           |
| `engine/prediction/engine.ahk`             | 367    | 9                  | 0           |
| `engine/prediction/exec.ahk`               | 2383   | 72                 | 2           |
| `engine/prediction/keystats.ahk`           | 295    | 17                 | 0           |
| `engine/prediction/live.ahk`               | 210    | 7                  | 0           |
| `engine/prediction/ports.ahk`              | 118    | 0                  | 1           |
| `engine/prediction/prompt_action.ahk`      | 120    | 2                  | 0           |
| `engine/prediction/request_latency.ahk`    | 60     | 0                  | 0           |
| `engine/prediction/rewrite.ahk`            | 115    | 9                  | 0           |
| `engine/prediction/tone.ahk`               | 189    | 7                  | 0           |
| `engine/prediction/tone_action.ahk`        | 243    | 11                 | 0           |
| `engine/prediction/translate.ahk`          | 302    | 17                 | 0           |
| `engine/prediction/translate_action.ahk`   | 156    | 3                  | 0           |
| `engine/prediction/vision.ahk`             | 365    | 18                 | 0           |
| `engine/prediction/vision_action.ahk`      | 688    | 20                 | 0           |
| `engine/settings/models.ahk`               | 554    | 14                 | 1           |
| `engine/settings/profiles.ahk`             | 207    | 8                  | 0           |
| `engine/settings/scope_reset.ahk`          | 34     | 0                  | 0           |
| `graph.ahk`                                | 4      | 0                  | 0           |
| `graph_off.ahk`                            | 162    | 23                 | 0           |
| `off_variant.ahk`                          | 349    | 2                  | 0           |
