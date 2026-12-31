# Mutation lot ai-macos-models: handover

Branch `mutation/ai-macos-models-fin`. Scope: every equivalent of three lists,
each judged alone.

| Configuration       | Lane         | Sources                                                        |
| ------------------- | ------------ | -------------------------------------------------------------- |
| `ai-macos-models`   | macos        | `apps/ergoptia/src/macos/ai/ui/menu/models` (12 Lua files)     |
| `ai-common-policy`  | macos, linux | shared agent, policy, prediction, request plan, settings       |
| `ai-common-servers` | macos, linux | shared API, local servers, Ollama, bootstrap, runtimes sources |

## Command

```
node tools/mutation/run.cjs tools/mutation/modules/<configuration>.mutation.json --check-equivalents --workers=4 --report=<report.json>
```

## State

- No list holds a broad entry: `node tools/mutation/broad-equivalents.cjs
--entries` prints nothing for the three. Every split or new entry was read by
  two readers.
- Full runs with `--check-equivalents` on 2026-12-29, no survivor and no stale
  entry:

| Configuration       | Mutants | Killed | Timeout | Equivalent | Score |
| ------------------- | ------- | ------ | ------- | ---------- | ----- |
| `ai-macos-models`   | 18,230  | 17,018 | 6       | 1,206      | 100 % |
| `ai-common-policy`  | 5,970   | 5,860  | 9       | 101        | 100 % |
| `ai-common-servers` | 9,424   | 9,110  | 69      | 244        | 100 % |

- The runs read copies of the three lists kept outside the checkout, identical
  to the committed ones, in a tree with the same sources and the same Lua tests:
  a change to any JSON, TOML or TSV file of the tree throws its verdicts away.

## Last pass (30 December)

Until 29 December the tool did not list the statements that share a line in Lua. Only those
new mutants were judged here ([statement-hole.md](statement-hole.md)); every other verdict of
this page is kept. « Killed before » includes the few that ran out of time. No configuration below holds a broad equivalent.

| Configuration       | New | Killed before | Killed by a new test | Equivalent |
| ------------------- | --- | ------------- | -------------------- | ---------- |
| `ai-macos-models`   | 14  | 14            | 0                    | 0          |
| `ai-common-policy`  | 6   | 6             | 0                    | 0          |
| `ai-common-servers` | 64  | 62            | 2                    | 0          |

The new tests hold, in the archive installer: one refusal of the source just before a step ends
the installation instead of skipping that step; a cleanup refused at a withdrawal is tried again.

## Equivalents judged again on the macOS lane (31 December)

Until `d06cc7883d` the tool could leave a survivor without all its tests judged, so every listed
equivalent was judged again there, with the tests its configuration selects.

| Configuration       | Judged | Held  | Reached by no macOS test |
| ------------------- | ------ | ----- | ------------------------ |
| `ai-macos-models`   | 1,175  | 1,175 | 0                        |
| `ai-common-policy`  | 101    | 101   | 0                        |
| `ai-common-servers` | 244    | 123   | 121                      |

- The 121 are in code only Linux runs; the whole macOS suite does not reach them either.
- 32 entries of `manager_ollama.lua` had the wrong `occurrence`: `9bc5dd89a2` removed three `return`
  lines above the places they name. 20 then named a change a test kills, 12 another equivalent. Each
  was judged at the place its reason describes, holds there, and has its number corrected.
- **Trap:** a source edit that adds or removes a line of the same text moves the `occurrence` of every
  entry after it, and an entry that lands on another survivor still looks right.

## Scores of the models

| File                       | Killed | Timeout | Equivalent |
| -------------------------- | ------ | ------- | ---------- |
| `custom_models.lua`        | 174    | 0       | 6          |
| `manager.lua`              | 1,270  | 0       | 54         |
| `manager_mlx.lua`          | 760    | 0       | 58         |
| `manager_mlx_download.lua` | 4,185  | 0       | 331        |
| `manager_mlx_hf.lua`       | 1,503  | 4       | 178        |
| `manager_mlx_repo.lua`     | 38     | 0       | 5          |
| `manager_mlx_server.lua`   | 1,854  | 2       | 89         |
| `manager_ollama.lua`       | 3,592  | 0       | 327        |
| `mlx_repair_offer.lua`     | 536    | 0       | 15         |
| `ollama_enable_probe.lua`  | 88     | 0       | 7          |
| `selector_page.lua`        | 1,291  | 0       | 7          |
| `switcher.lua`             | 1,727  | 0       | 129        |

## What the broad entries hid

| Configuration       | Broad entries | Mutants they excused | Killed by existing tests | Equivalent in the end |
| ------------------- | ------------- | -------------------- | ------------------------ | --------------------- |
| `ai-macos-models`   | 383           | 1,838                | 1,008                    | about 590             |
| `ai-common-servers` | 46            | 118                  | 55                       | 51                    |
| `ai-common-policy`  | 12            | 26                   | 11                       | 12                    |

The rest is killed by new tests.

`ai-common-servers` had measured nothing of the package tests since they moved
into `packages/services/ai/tests` (`81fe9e72e9`): its `tests` patterns still named
the driver trees. They now name the package, and the 51 further survivors this
showed are settled (44 killed, 7 equivalent).

## Bugs fixed

All are macOS only: MLX has no other driver.

- `8cb00d4cb1`: a restart of the local server started while an older one was
  canceled was overwritten by it.
- `96fde5fa1c`: a download whose end could not be read was announced as canceled
  by the user.
- `06dbcd4bf5`: « Retry » pressed before the process was known was lost.
- `cf80630fe4`: a download canceled before its process was known went on out of
  reach when the launcher named that process in its last output only.

## Bugs seen, not fixed

- `manager_mlx.lua`: a deletion that fails is announced under the title
  `mlx.model_deleted` (« Deleted »). It needs a title of its own in 21 locales.
- `reattach_download` parked before its poll is armed: a later resume answers
  true with no timer and no tail, and the download slot stays busy (rare).
- `manager_mlx_server.lua`: a server that ends inside the cancellation of the
  previous stop has its next stop answered `cleanup_refused`
  (`test_stop_reentrancy.lua`).
- Only when a port calls back synchronously: `handle_download_done` revokes the
  shared owner when a retry replaces the attempt during the exit file read,
  `start_tail_monitor` can drop a buffered completion, `schedule_owner_timer`
  cancels whatever holds the slot after it refused a dead timer, and
  `server_lifecycle.lua` leaves its grace timer armed, loses the cancellation of
  its ready timer or indexes a missing handle.
- `open_hf_prompt`: `tostring(error)` escapes when the `__tostring` of the error
  raises; `ErrorDescription.describe` does not.
- `app_identity.lua`: `exclusion_contains` takes `tool.exe.exe` and `tool` for
  the same application, `matches` does not.

## To try on a real machine

Never tried: this host has no Mac.

- [ ] macOS, MLX: press « Retry » in the progress window as soon as it opens. The
      download starts again and one download process is left.
- [ ] macOS, MLX: press « Cancel » as soon as the window opens. After a few
      seconds no `hs_mlx_dl_*.py` process is left.
- [ ] macOS, MLX: reload during a download whose `.exit` file cannot be read. The
      notice says the download failed, not that it was canceled.
- [ ] macOS, MLX: change the server port several times in a row. The last port
      wins and the menu does not stay on « restarting ».

## Decisions taken

- No download, checksum or cancellation guard is removed because no test reaches
  it. A guard may leave only when an invariant inside the same function makes its
  state impossible.
- An entry whose mutant dies in a test is removed, even when only a synchronous
  port can tell the two apart.

## Traps

- The tool runs the test files whose coverage holds the mutated line. The `or` of
  a condition on two lines is only reached when the first operand is false: one
  test file must hold both sides (`reattached/test_edges.lua`, the shared slot).
- A `tests` pattern that matches nothing is silent: check it after a move.
- Timers are settled and armed in `pairs` order in places, which changes between
  processes. The sequence runner sorts timer cancel and observe lines only; run a
  new story many times before committing it.
- The download stories are data: operations, then a fault at a named effect
  (`tests/support/ai/models_mutation/downloads/mlx_download_sequences.lua`). A
  fault at an effect that happens twice needs its occurrence number.
- A `describe` over 80 lines or a test file over 500 lines fails the quality
  ratchet, and so does a line added to one of two mirrored tests only.
- After adding tests, run `npm run gen` and `npm run record:check-scans` and
  commit what changes, or the push is refused.

## What is left

Nothing in this lot.
