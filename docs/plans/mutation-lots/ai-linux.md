# Mutation lot ai-linux

Branch `mutation/ai-linux-fin`. Lane `linux`. Scope: `packages/services/ai/src/linux` and
`apps/ergoptia/src/linux/ai/ui`, in two configurations of `tools/mutation/modules/`:
`ai-linux.mutation.json`, and `ai-linux-servers.mutation.json` for `engine/local_servers` and
`engine/ollama`.

## State (29 December, 18:30 Paris)

| Configuration                    | Files | Mutants | Score | Killed | Equivalent | Timeout | Invalid |
| -------------------------------- | ----- | ------- | ----- | ------ | ---------- | ------- | ------- |
| `ai-linux.mutation.json`         | 36    | 20,913  | 100 % | 20,515 | 380        | 16      | 2       |
| `ai-linux-servers.mutation.json` | 27    | 8,601   | 100 % | 8,412  | 182        | 6       | 1       |

No survivor is left. Most of the verdicts were kept from the per-file runs of the same day: the
source and the tests that gave them are the same, other code they run through may have changed since.

Every equivalent names one mutant by its occurrence and carries its own reason, and
`broad-equivalents.cjs` lists none in either configuration. Every equivalent that was new or came
out of a broad entry was read a second time by an agent told to refute it; the refuted ones are
killed by a test.

## Last pass (30 December)

Until 29 December the tool did not list the statements that share a line in Lua. Only those
new mutants were judged here ([statement-hole.md](statement-hole.md)); every other verdict of
this page is kept. « Killed before » includes the few that ran out of time. No configuration below holds a broad equivalent.

| Configuration      | New | Killed before | Killed by a new test | Equivalent |
| ------------------ | --- | ------------- | -------------------- | ---------- |
| `ai-linux`         | 69  | 66            | 3                    | 0          |
| `ai-linux-servers` | 69  | 66            | 3                    | 0          |

The list gives `ai-linux` 138 rows: 69 of them are files `ai-linux-servers` judges.

The new tests hold: a server added since the last reading is seen at the first question asked;
a port scan withdrawn as it starts is canceled; a probe canceled while its transport starts is
stopped; a timer that came back unarmed is stopped by the scheduler that gave it; the staging
file of the agent's learning is closed when nothing could be encoded.

## Measuring

One configuration at a time, from a worktree of its own, never beside a push:

```sh
node tools/mutation/run.cjs tools/mutation/modules/ai-linux.mutation.json --workers=4 --check-equivalents
```

- Every test runs through the runner's manifests, so registering one test makes the recorded
  coverage of all the others stale. These runs used a preload, not committed, that leaves out of
  the coverage key the test manifests, `tools/`, `docs/`, `apps/site/` and `package.json`. Without it the
  scores are the same and the run is longer.
- The verdict cache lets a stopped run carry on. A full run of the first configuration takes hours.
- Probe one mutant by hand in a spare worktree while writing tests, never in the worktree that
  measures: its files are part of the cache key.

## Bugs fixed

- A screen reading that failed or ended erased the offer of a prediction asked for meanwhile: the
  text was drawn, and accepting it typed nothing (a7ed040574). Linux only.
- A screenshot was still sent when withdrawing the prediction delivered Escape, a key, a pause or
  the AI switched off (bdf81d4746). Linux only.
- Canceling the keyring question stopped the wrong child when its first start was refused at once
  (e2812ba143). Linux only.
- A key a provider repeats in its refusal reached the log and the messages, on the three systems
  (63ffbb4ca3, 3d2283cc1c, 9b44035f9b).
- A shortcut or a typed trigger waited for the interval meant for typing (e6848e69b7).
- A list of excluded applications this build cannot read was replaced (5a25b84409).
- A reply that comes twice was delivered twice (a02a2915c1). The HTTP client in use calls back once.
- Deleting a prompt erased one this build cannot read (108b43f3fd).
- An excluded application that was not saved said nothing (94076e2d05).
- macOS: a web search replaced the timer another one still owed, and one that ended early made the
  next gesture cancel the search under way (97c7433bf2, a5044ddfc9). Seen with test doubles only.

## Seen, not repaired

- `model_download`: `M.retry` clears `terminal` before `dispatch` checks the settlement again. A
  transport that stops confirming its closure between the two reads would leave the download open
  and `shutdown()` false until it is replaced. Found by reading, not reproduced.
- `prediction/engine`: `drop_vision` clears the offer without checking whose it is; `clear_offer`
  calls `on_dismiss` before revoking, so an observer that starts a request there would lose its
  offer; a backend that streams after its final callback draws an offer nobody can accept. No
  shipped caller does any of the three.
- `prediction/engine`: with `on_dismiss` and no `on_output`, an accepted translation counts as
  dismissed. The daemon passes both.
- With the AI off, the grayed rows for the trigger, the display, the navigation, Ollama and the
  number of suggestions give no reason.
- The prompt per application and the applications excluded from the agent say nothing when they
  are not saved.
- A provider reply that comes twice was not checked on macOS and Windows.
- Dead code: `add_model` and `actions` set twice in `model_browser/bridge`, `rows` of
  `llm_display_trailing` in `menu/llm`, `constructing` in `agent/connectors`.
- `test_inventory_proof_mutation.lua`, "is never followed, from whichever proof…", counts the
  proofs on the changed code itself, so it proves little.

## To try on a real machine

Nothing here was tried on a real machine.

- On each system: an API key the provider refuses must not show in the log or in the message.
- On Linux: read the screen, ask for a prediction meanwhile, let the reading fail, accept the
  prediction: its text is typed.
- On a Mac: two web searches in a row by gesture.

## Decisions kept

- A check that protects what the user saved (API entries, keys, settings, history) never leaves
  the code because no test reaches it.
- An invalid saved AI value is not refused by a scope reset: it is reported, dropped from the
  candidate, and the file stays in the backup (`test_scope_source_validation.lua`).
- `engine/` is mounted byte for byte into `apps/ergoptia/src/linux/ai/engine`: edit both.
