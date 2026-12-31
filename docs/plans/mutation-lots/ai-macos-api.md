# Mutation lots ai-macos-api, ai-macos-engine and ai-macos-menu: broad equivalents

Branch `mutation/ai-macos-api-fin`, lane `macos`. Three finished lots taken up again
for one question: their « equivalent » entries without `occurrence` covered every
change that looks alike, so a change no test noticed could hide behind the reason
written for another one.

## Result

| Lot               | Broad entries | Changes behind them | Already killed by a test | Killed by a new test | Equivalent, one reason each |
| ----------------- | ------------: | ------------------: | -----------------------: | -------------------: | --------------------------: |
| `ai-macos-api`    |           233 |                 903 |                      516 |                  100 |                         287 |
| `ai-macos-engine` |            28 |                  62 |                       14 |                   13 |                          35 |
| `ai-macos-menu`   |            16 |                  98 |                       62 |                    4 |                          32 |

The API entries were counted as 1,231 places: 328 of them were the same change named
by two to five entries. Every entry of the three configurations now names one change.
A second reader, told to refute, read each new entry; what was refuted got a test.

## Final run

Every change judged, the listed equivalents included (command below): no survivor, no
stale entry, no broad entry.

| Lot               | Score | Changes | Killed | Out of time | Equivalent | Does not load | Commit       |
| ----------------- | ----: | ------: | -----: | ----------: | ---------: | ------------: | ------------ |
| `ai-macos-api`    | 100 % |  18,037 | 17,318 |          15 |        702 |             2 | `26239c83a4` |
| `ai-macos-engine` | 100 % |  17,370 | 17,194 |           7 |        168 |             1 | `2a35d5bb3c` |
| `ai-macos-menu`   | 100 % |  14,274 | 14,163 |           2 |        104 |             5 | `26239c83a4` |

A first full run had left five changes alive, none of them behind a broad entry. Three
in the API would have shown the caller the network library's own error as the
provider's message: `test_remote_transport_error_unshown.lua` holds them. Two in the
menu are equivalent and were never listed. It also disproved 23 older entries with a
single place, which a test now kills, and found one that named nothing and 21 that
named a change already listed: the 45 are gone. The engine was not run again after
that, since neither its sources nor its configuration changed.

## Last pass (30 December)

Until 29 December the tool did not list the statements that share a line in Lua. Only those
new mutants were judged here ([statement-hole.md](statement-hole.md)); every other verdict of
this page is kept. « Killed before » includes the few that ran out of time. No configuration below holds a broad equivalent.

| Configuration     | New | Killed before | Killed by a new test | Equivalent |
| ----------------- | --- | ------------- | -------------------- | ---------- |
| `ai-macos-api`    | 31  | 27            | 1                    | 3          |
| `ai-macos-engine` | 36  | 35            | 1                    | 0          |
| `ai-macos-menu`   | 25  | 24            | 0                    | 1          |

The new tests hold: a stream stopped for its silence reports its failure from its own completion
when its exit could not be observed; the file of the shared defaults is closed once read. A
second reader told to refute them read the four equivalents.

## What the shared reasons had hidden

- A generation counter that goes down at one of its steps gives an older callback its
  authority back: agent runs, menu health probes, availability checks and warmups.
- « Nothing runs between the two checks » was false where the check reads the focused
  field or the engine's own availability, which can start a recovery.
- « Nobody reads this answer » was written for one local function and covered public
  ones, whose callers do read it.
- A stage or a reader left in its slot shows when its callback comes late.
- Arming a timer first retries the cleanups the system refused, which can run the
  observer of an older timer on the spot: 20 of the MLX reasons forgot it.

## Questions settled

- **A reply that comes twice** (`a02a2915c1`, Linux): macOS is not concerned. Its HTTP
  client hands each native completion over once, and drops the late one of a request
  that was sent again. `test_remote_repeated_reply.lua` holds it.
- **The AI key chords while the AI is off**: a real fault on macOS, a chord bound to
  an AI action was taken from the application. The repair exists, `4d2c02c976` on
  `mutation/shortcuts-macos-end`; it is not on `dev` yet, and nothing was done here.

## Seen, not repaired

No path of the application leads to these; they were read or shown with a faked port.

- `ollama.lua`, `fetch_parallel`: if the reader of the request number raised while the
  last candidate is handled, the caller would hear nothing.
- `remote.lua`, `settle_token_resolutions`: a stored key edited in place, with two
  readings pending, can leave a caller of the second one without an answer.
- `remote.lua`: a valid answer to a warmup that is already ready is logged as an
  « invalid models response (reason=ok) »; a pause inside the resumed warmup's own
  dispatch loses the intent to resume.
- `mlx.lua`: `warmup()` during a pause on a ready backend spends the pause's snapshot,
  and `resume_warmup()` can lose its stage to an older recovery.
- `mlx.lua`: neither the retry nor the warmup tests its generation again after it armed
  its timer. A reset or a pause that lands inside that arming (a timer the system had
  refused to stop) leaves a warmup marked as wanted, or a request marked as in flight,
  which holds back the next warmups until a reset.
- `token_crypto.lua`: a task that ends while its input is written leaves its deadline
  timer armed until it fires, without effect.
- Code that cannot run or repeats itself: `mlx.lua` 229-232;
  `mlx_discovery.lua` 934, 937, 971 and 985; `managed_ollama_pull.lua` 144-148; `remote.lua` 821-823;
  `ollama.lua`, the refused-credential branches of both fetches.

## Command

```
node tools/mutation/run.cjs tools/mutation/modules/<lot>.mutation.json --check-equivalents --report=<file outside the checkout>
```

A test that loads its module under another chunk name is not credited by the coverage
hook (`test_network_env_bundled_data.lua`): its kills need a test of the module as
loaded by the application.
