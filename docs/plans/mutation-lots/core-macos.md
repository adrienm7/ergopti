# Mutation lot core-macos: handover

Closed on `mutation/core-shared-fin`, which took this lot over from
`mutation/core-macos` (`1df87c4b99`). Lane `macos`, configuration
`tools/mutation/modules/core-macos.mutation.json` (14 targets:
`{ergoptia.macos}/core`, `clipboard` and `metrics/adapters/clipboard_telemetry.lua`).

    node tools/mutation/run.cjs tools/mutation/modules/core-macos.mutation.json --workers=4 --check-equivalents --report=core-macos.json

## State

- Last complete run, listed equivalents judged too, 2026-12-29: 29,749 mutants,
  29,456 killed, 53 timeouts, 6 invalid, 233 equivalent and one alive. That one,
  in `toml_cache.lua`, is equivalent and is listed since; its file was then run
  again: 100 %.
- Every equivalent names one mutant and has its own reason. Those split from a broad
  entry or added on this branch were read by a second reader told to refute them.
- No survivor is left, so there is no survivor list.

## Doubtful kills judged again (31 December, branch `mutation/doubtful_kills_macos`)

The mutants reached by a test that could fail beside others were judged again without any kept verdict, each kill confirmed by
a second run: 1,044 mutants, 1,031 killed, 1 out of time, 12 listed equivalents alive again. No kill fell. One kill rests on
such a test alone, `test_toml_cache.lua`: by hand, red five times out of five with the mutant, green five out of five without.

On the repaired tool, the 235 listed equivalents were judged again against every test that reaches them: all alive, and no
numbered entry moved. The 9 mutants on lines changed since the last pass (`3f9a3d627a`) are killed.

## Last pass (30 December)

Until 29 December the tool did not list the statements that share a line in Lua. Only those
new mutants were judged here ([statement-hole.md](statement-hole.md)); every other verdict of
this page is kept. « Killed before » includes the few that ran out of time. No configuration below holds a broad equivalent.

| Configuration | New | Killed before | Killed by a new test | Equivalent |
| ------------- | --- | ------------- | -------------------- | ---------- |
| `core-macos`  | 117 | 115           | 1                    | 1          |

The new test holds that a locale file is closed once it was found. The equivalent is in
`owned_program_runner.lua`: its second reader first refuted it, by a log handler that asks for a
stop, which showed a wrong order (repaired in `a1402aabc9`: a refused protocol was logged
before it was marked refused, so that handler found a finished program). No shipped handler
does that. After the repair the whole file was judged again.

## Pitfall

One of the two complete runs reported a kill for the equivalent of `toml_cache.lua` that no
test can give. Before removing an entry a run calls stale, apply its mutant by hand
and see the test that kills it.

## To try on a real Mac

Nothing here was tried on one. Each is covered by a test over doubles:

- Settings: undo a change of a setting right after an undo that had nothing to
  restore. The former values must come back (`d859f5a30e`).
- Statistics: purge a word with and without
  `data.sql.append-journal.json` beside the ledger. The purge must finish both times
  (`b7501bfe09`).
- A window whose page loads slowly: it must fill in as soon as its page is ready.

## Repairs, each with a test seen red

`d024e59c9e`, `c740b00259`, `3a808f78aa`, `58b44fc150`, `9cfdfc42db`, `b39a7eb953`,
`b72e2b501a`, `634c69ad77`, `8f63566e97`, `671d2cb0f1`, `e456b01ab2`, `cab42f9e3c`,
`34ccd8f2da`, `d859f5a30e`, `b7501bfe09`.

## Worth knowing

`clipboard/` is a generated copy of `packages/services/clipboard/src/macos`: edit
both.

## Not pushed, and not needed

The local drafts branch `mutation/core-macos-drafts` (old working notes, refused by
the hook). Its Swift test package lives on in `mutation/swift`.
