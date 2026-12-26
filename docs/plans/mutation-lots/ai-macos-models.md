# Mutation lot ai-macos-models: handover

Branch `mutation/ai-macos-models`. Scope: `apps/ergoptia/src/macos/ai/ui/menu/models`
(12 Lua files). Lane `macos`, configuration
`tools/mutation/modules/ai-macos-models.mutation.json`.

## Command

```
node tools/mutation/run.cjs tools/mutation/modules/ai-macos-models.mutation.json --workers=3 --report=<report.json>
```

Add `--file=apps/ergoptia/src/macos/ai/ui/menu/models/<name>.lua` for one file. A
`--file` run is partial: it does not report stale equivalences.

## State

- 11 of 12 files at 100 % on the full-lot run at `e167276ae`. Since then only
  download tests and download equivalences were added.
- `manager_mlx_download.lua`: 99.98 % on a `--file` run at `ac71a3b7f`, one
  mutant reported alive. It is not a gap in the tests (see Traps).
- No file was left unmeasured. Stale equivalences were last checked by a full
  run at `e167276ae`; run the whole lot once to check the entries added after it.
- `dev` was last merged at `94b0bf23e`.

## Scores

| File                       | Mutants | Killed | Timeout | Equivalent | Survivors | Measured at         |
| -------------------------- | ------- | ------ | ------- | ---------- | --------- | ------------------- |
| `custom_models.lua`        | 180     | 174    | 0       | 6          | 0         | e167276ae           |
| `manager.lua`              | 1324    | 1257   | 0       | 67         | 0         | e167276ae           |
| `manager_mlx.lua`          | 818     | 759    | 0       | 59         | 0         | e167276ae           |
| `manager_mlx_download.lua` | 4512    | 4065   | 0       | 446        | 1         | ac71a3b7f, `--file` |
| `manager_mlx_hf.lua`       | 1685    | 1461   | 4       | 220        | 0         | e167276ae           |
| `manager_mlx_repo.lua`     | 43      | 38     | 0       | 5          | 0         | e167276ae           |
| `manager_mlx_server.lua`   | 1945    | 1842   | 2       | 101        | 0         | e167276ae           |
| `manager_ollama.lua`       | 3919    | 3543   | 0       | 376        | 0         | e167276ae           |
| `mlx_repair_offer.lua`     | 551     | 536    | 0       | 15         | 0         | e167276ae           |
| `ollama_enable_probe.lua`  | 95      | 87     | 0       | 8          | 0         | e167276ae           |
| `selector_page.lua`        | 1298    | 1291   | 0       | 7          | 0         | e167276ae           |
| `switcher.lua`             | 1846    | 1703   | 0       | 143        | 0         | e167276ae           |

## The one survivor

`manager_mlx_download.lua` line 2337, the `or` of the two-line condition in
`owner.on_release` (`or` to `and`). Applied by hand, the download tests fail (31
cases). The tool only runs the tests whose coverage executed the mutated line,
and the second operand is evaluated only when the first is false, where the two
forms agree. `test_releases_reattached.lua` has a case that reaches the second
operand, and the tool still reports the mutant. To settle it: join the condition
on one line in a `refactor` commit, then measure again.

## Decisions taken

- No download, checksum or cancellation guard is removed because no test reaches
  it. A guard may leave only when an invariant inside the same function makes its
  state impossible (parent's rule). Guards removed against that rule were
  restored in `bfc54fe89`.
- What did leave: the unused return value of `cancel_owner_timers`, and two
  unused selector-page locals (`ui_sizes`, `m_table`).
- Shipped fix found outside the scope, on the parent's request: `c20fa71da`, the
  AI switch ran the disarming function when the arming one was missing
  (`ai/ui/menu/init.lua`), and the reverse.

## Traps

- Coverage selects the tests: a mutant that only differs where the line is not
  executed is reported alive although tests kill it.
- Timers are settled and armed in `pairs` order in places, which changes between
  processes. The sequence runner sorts timer cancel and observe lines only; run a
  new story many times before committing it.
- The download stories are data: operations, then a fault at a named effect
  (`tests/support/ai/models_mutation/downloads/mlx_download_sequences.lua`). Most late
  kills came from this, with faults found by a random search kept outside the
  repository.
- A fault at an effect that happens twice needs its occurrence number.
- A throwaway test file left in the tree fails the header lint at commit and
  changes the generated test counts.
- After adding tests, run `npm run gen` and `npm run record:check-scans` and
  commit what changes, or the push is refused.
- A push runs about 45 minutes of gates on this host; native macOS checks stay
  deferred.

## Product work left

None proven. No bug is open from this lot.
