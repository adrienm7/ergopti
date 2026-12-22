# Hammerspoon performance pass: per key, at rest and boot 2026-12-22

Branch `perf-macos`, from `origin/dev`. No Mac was available: every figure is
Lua work measured under Lua 5.4.6 (the Hammerspoon runtime's language version)
on a shared 4-core Linux container, native calls replaced by doubles. Times vary
by about 30 % between runs; bytes per key, wake-ups and programs started do not.

## Method

`tests/bench/bench_booted_driver.lua` (new) boots the real `init.lua` of a staged
`Ergoptia.app` with the recommended preset through the installed-application
harness, then runs one probe on the live driver:

- `--probe=keystrokes`: French text and magic-key expansions through every started
  event tap, over the whole registered catalogue. Allocation is counted with the
  collector stopped, time with it running.
- `--probe=idle`: ten virtual minutes without input, each wake-up charged to the
  code that armed its timer.

The harness first distorted its own figures: its clock kept every fired timer and
its tap list every closed tap. Both were fixed before the figures below.

## Results

| Measure                                           | Before         | After          | Mechanism                               |
| ------------------------------------------------- | -------------- | -------------- | --------------------------------------- |
| Allocated per key-down, all taps                  | 446 KB         | 14 KB          | suffix index, wrap pairs, claim order   |
| Key-down p50 / p95                                | 1.20 / 8.60 ms | 0.40 / 0.75 ms | suffix index alone                      |
| Slowest key-down of a collection cycle            | 42 ms          | 4 to 5 ms      | collector pacing                        |
| `defaults` programs per idle minute               | 12             | under 1        | gesture recheck follows System Settings |
| Wake-ups per idle minute                          | 672            | 284            | three polls slowed to what they watch   |
| Boot, all stages (second boot, median CPU)        | 1933 ms        | 1619 ms        | transaction journal                     |
| Magic-key pack off then on, Lua instructions      | 10.09 M        | 7.18 M         | transaction journal, one sort           |
| Shared engine per key, LuaJIT (Linux), mean / p99 | 29.4 / 165 us  | 6.2 / 45 us    | suffix index                            |

## Changes

1. **Suffix index** (`hotstrings/engine/matcher/suffix_index.lua`). A key met every
   trigger sharing its last character and copied the typed buffer for each. The
   index walks the typed text backwards by case-folded character and returns a
   superset of the matches in collision order. It belongs to one bucket table,
   which the registry replaces on every change and never edits.
2. **Wrap pairs** (`active_wrap_pairs_for`): the whole active table was rebuilt on
   every key; it is built only for a character that can wrap.
3. **Programmable claim**: the preview resolved the magic key once more per key to
   answer a question that only matters after a user suffix.
4. **Collector pacing** (`core/lifecycle/engine/collector_pacing.lua`).
5. **Gesture preferences**, **three polls**, **transaction journal**: see the table
   and each commit.

## Measured, not changed

- **Module compilation**: 837 modules, 491 ms of a 1.6 s boot, the largest single
  share left. Linux loads bytecode compiled on the target; the recorded decision
  forbids bytecode built on a CI runner, and a signed app bundle cannot compile
  into itself. Needs the maintainer.
- **Native calls per key**: 43, none blocking: 19 clock reads, 7 event properties,
  4 flag reads, 4 key codes. Five taps classify the same event.
- **Preview taps**: each preview shown opens two native event taps and closes them
  when it hides, on 18 % of the keys. The cost is native, so it is not claimed here.
- **AI context**: 4 KB of the 14 KB left per key, two copies of the bounded window.
  Trimming it in larger steps would keep text past the configured limit.
- **Lua heap over a session**: 2 100 more keys on the booted driver leave one
  growing table, the ledger of synthetic events, which `RECORD_LIMIT` bounds. No
  leak on the typing path; native objects and hours of use were not measured.
- **HIToolbox poll**: one `defaults` program every 2 s while typing, 30 s at rest.

## What only a Mac can prove

Native latency of a key, of a preview's two taps and of the first tooltip; menu
opening; WKWebView creation; energy impact; the heap over hours. In the field log:
`hotpath:keydown` and `preview.*` phases, `Boot summary`, `Memory snapshot`.
