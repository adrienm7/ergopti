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

- `--probe=startup`: one fresh process per sample, `init.lua` until its first key is
  handled. A reload adds the controlled quit. About 155 ms of each figure is the
  harness decoding JSON in Lua, which a Mac does natively.
- `--probe=journey`: shipped triggers, from each key to the canvas that shows the
  tooltip and to the events carrying the replacement. Waits asked of the clock are
  exact and included.
- `tests/bench/bench_recognition.lua`: which hotstring does this character complete,
  alone, over 1,000 to 20,000 triggers.

An instruction count (`debug.sethook`) is exact at a step of 1, or of 100 and more:
between 3 and 10, Lua 5.4.6 counts up to two thirds too many.

## The five numbers

Median / p99 / maximum, two alternating rounds, `origin/dev` a2e897af5 before.
Boots: 20 a round. Keys: 640 plain, 160 completing. The higher of the two rounds.

| Measure                                | Before               | After              |
| -------------------------------------- | -------------------- | ------------------ |
| `startup_first_key_ms`                 | 1249 / 1541 / 1541   | 785 / 835 / 835    |
| `reload_first_key_ms`                  | 1249 / 1541 / 1541   | 785 / 836 / 836    |
| `expansion_trigger_to_last_char_ms`    | 1.38 / 12.0 / 14.3   | 0.62 / 3.4 / 3.7   |
| `detection_per_key_us`, plain key      | 878 / 11312 / 17117  | 245 / 1109 / 2472  |
| `detection_per_key_us`, completing key | 1376 / 11960 / 14300 | 614 / 3370 / 3667  |
| `tooltip_trigger_to_visible_ms`        | 30.9 / 41.3 / 41.8   | 0.32 / 0.83 / 0.99 |

The first and the last character of an expansion leave in the same callback, so
the trigger to its first character is the expansion row too.

Recognition alone, microseconds per key that completes nothing, median / p99:

| Triggers | macOS before | macOS after | Shared engine before | Shared engine after |
| -------- | ------------ | ----------- | -------------------- | ------------------- |
| 1,000    | 63 / 167     | 4.1 / 9.3   | 62 / 122             | 5.9 / 12            |
| 5,000    | 542 / 780    | 3.9 / 11    | 203 / 333            | 6.1 / 16            |
| 20,000   | 1460 / 2651  | 5.5 / 20    | 1182 / 1912          | 6.7 / 23            |

## Results of the first pass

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
4. **Collector pacing** (`core/lifecycle/engine/collector_pacing.lua`). A key pays for
   what it allocates, and an expansion allocates 107 KB: this was its whole tail.
5. **Boot**: the collector waits for its end (`boot_guard.lua`), the collision report
   and the statistics index left it, `config.toml` is decoded once.
6. **Tooltip**: the first preview is drawn at once (maintainer decision 2026-12-22).
7. **Windows**: the interface strings are encoded once (47 -> 1 ms an opening) and the
   security policy is written tag by tag (25 -> 2 to 7 ms for 1.6 MB).
8. **Gesture preferences**, **three polls**, **transaction journal**: see the table
   and each commit.

## Measured, not changed

- **Module compilation**: about 780 modules, some 220 ms of the 785, the largest
  single share left. A cache compiled on the user's own Mac and compared with the
  sources byte for byte would save 105 to 140 ms, 185 ms with a check of size, date
  and inode. Lua does not verify bytecode, so a file any program of the user can
  write would run with the driver's rights, and comparing the sources does not
  detect it. The maintainer waits for a Mac measurement (TODO.md, macOS).
- **Memory of the boot**: with the collector paused, glibc keeps 35 MB more resident
  (126 MB after 6,500 keys instead of 91). A pause at 300 % instead keeps 4 MB more
  and saves two thirds of the time. How much a Mac gives back is not known.
- **Resting the collector during a key**: tried, worse. `restart` opens a new cycle
  each time.
- **Sizing the event records once**: tried, no gain.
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
