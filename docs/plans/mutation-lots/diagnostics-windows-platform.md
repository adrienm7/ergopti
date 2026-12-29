# Mutation lot diagnostics-windows-platform: handover

Branch `mutation/diagnostics-windows-platform-fin`. Scope: the 26 files of
`{ergoptia.windows}/platform/**/*.ahk`, taken from the lot
[diagnostics-windows](diagnostics-windows.md). Lane `windows` (Wine),
configuration `tools/mutation/modules/diagnostics-windows-platform.mutation.json`.

## Command

One file at a time, as a non-root user, with the report outside the checkout:

```
node tools/mutation/run.cjs tools/mutation/modules/diagnostics-windows-platform.mutation.json --file=<source> --check-equivalents --rejudge-unnamed --report=<report.json>
```

## State

**Under way: the final measure of the 26 files has not finished.** The figures below
are the last complete measure of each file, most of them older than the tests and
the equivalents written since. They are not the final score.

| File                                                                                                                                                     | Last complete measure                       | Open then                                    |
| -------------------------------------------------------------------------------------------------------------------------------------------------------- | ------------------------------------------- | -------------------------------------------- |
| `system/raw_input`, `input/key_names`, `system/app_identity`, `input/probe_native`, `input/recording_field`, `system/locale`, `system/session_end_watch` | 740 mutants, every one killed or equivalent | 0                                            |
| `system/screen_capture`                                                                                                                                  | 356 killed                                  | 5, recorded since                            |
| `system/vision/screen_vision`                                                                                                                            | 512 killed                                  | 12 cut by the budget: tests or entries since |
| `input/hook_dispatcher`                                                                                                                                  | 491 killed                                  | 31                                           |
| `input/keyboard_hook_guard`                                                                                                                              | 675 killed, 1 timed out                     | 22                                           |
| `input/key_state`                                                                                                                                        | 943 killed, 2 timed out                     | 47                                           |
| `input/text_sender`                                                                                                                                      | 1,009 killed                                | 49                                           |
| `input/hotkey_registrar`                                                                                                                                 | 1,470 killed                                | 167                                          |
| `focus/window_info`                                                                                                                                      | 570 killed                                  | 37                                           |
| `focus/secure_field_detector`                                                                                                                            | 752 killed, 2 timed out                     | 25                                           |
| `focus/window_manager`                                                                                                                                   | 291 killed, 1 timed out                     | 4                                            |
| `input/keyboard_hook`                                                                                                                                    | 312 killed                                  | 27                                           |
| `system/control`                                                                                                                                         | 899 killed, 6 timed out                     | 9                                            |
| `system/second_launch`                                                                                                                                   | 278 killed                                  | 24                                           |
| `system/accessibility`                                                                                                                                   | 186 killed                                  | 16                                           |
| `system/vision/region_select`                                                                                                                            | 145 killed                                  | 12                                           |
| `system/notifier`                                                                                                                                        | 131 killed                                  | 9                                            |
| `system/game_chat_ports`                                                                                                                                 | 119 killed                                  | 15                                           |
| `system/raw_input_hub`                                                                                                                                   | 88 killed                                   | 6                                            |
| `system/time_zone`                                                                                                                                       | 78 killed                                   | 4                                            |

- "Open then" counts what survived, was not covered or was cut by the mutant budget.
  Each one was read and given a test, a simpler source or a recorded equivalent
  afterwards; the final measure is what will confirm it.
- 417 equivalents are recorded, each naming one mutant.
- Tests that need the packaged screen vision worker are red in the sandbox of the
  tool, so its child fixtures judge that file there.

## Bugs fixed

- A password manager coming to the front could pass for a plain window for an
  instant: the window, its process and its verdict were stored one by one, and a
  key or a timer that ran between the last two read the verdict of the window
  before it. They are published together. macOS and Linux keep no verdict per
  window.
- A stopped hook dispatcher kept the names of its subscribers, so the cost of one
  registered again without a name was counted under its former owner.
- The text sender's warning about an unknown modifier printed the whole list, not
  the modifier.
- An output the system refused with an empty error text was not logged.
- A digitizer report refused with an empty error text was not logged. Windows only:
  the other systems have no such hub.
- A region selection canceled while its overlay opened left its timer behind.
  macOS and Linux use the selection tool of the system.

## Seen, not fixed (another lot's file)

- `hotstrings/engine/expander/typed_sum.ahk` holds unguarded module-level state
  that no ledger names: `meta/suite/test_require_state_pattern.ahk` is red on
  `dev` too (base `acfc93334a`).

- `platform/system/vision/screen_vision.lua` of the macOS driver, lines 173 and 200,
  still spells "initialized" the British way in its two messages.

## To try on a real machine

None of these was tried: everything ran under Wine. They come from the parent lot
and stand outside this folder.

- `core/ui/adapters/native_text.ahk` line 58 (`lpDefaultChar`).
- The equivalences of `GetFileInformationByHandleEx` and `GetMenuStringW`.
- `core/ui/adapters/page_background.ahk` line 27 (a Windows older than build 19041).

## Second reading

Three agents told to refute read the 427 entries recorded at that point. They
refuted 45, which now have a test or lost their code, and corrected the reason
of 30 others.
A fourth agent read the 70 entries added after that: it refuted 3 (two have a
test, the third was the region selection bug above) and corrected 3 reasons.

## Pitfalls

- A test that retries on a moving clock must set its state again at each try.
- A test may pass on the faulty code because its own double repairs the state:
  see it red on the old source first.
- Interrupt a split write between its last two steps, not at each of them.
- A chord bound for real in one test leaves an inert native variant that another
  test finds taken: give each its own function key.
