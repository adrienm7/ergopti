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

**100 % on each of the 26 files: 10,692 mutants, none open.** Each file was measured on
its own, over the list of the repaired lister (`6ff898be1f`). The table adds these runs
up; no single run covered the 26 files, and verdicts whose source and test had not
changed were kept from earlier runs. `input/text_sender`, `system/time_zone` and
`system/locale` ran with the command above; the 23 others ran with `--quick` added.

| File                          | Mutants | Killed | Timed out | Invalid | Equivalent |
| ----------------------------- | ------- | ------ | --------- | ------- | ---------- |
| `input/hotkey_registrar`      | 1,645   | 1,492  | 0         | 0       | 153        |
| `input/text_sender`           | 1,079   | 1,041  | 0         | 1       | 37         |
| `input/key_state`             | 995     | 961    | 3         | 1       | 30         |
| `system/control`              | 939     | 901    | 6         | 0       | 32         |
| `focus/secure_field_detector` | 794     | 763    | 2         | 1       | 28         |
| `input/keyboard_hook_guard`   | 703     | 682    | 1         | 1       | 19         |
| `focus/window_info`           | 610     | 584    | 0         | 0       | 26         |
| `system/vision/screen_vision` | 528     | 523    | 1         | 0       | 4          |
| `input/hook_dispatcher`       | 527     | 518    | 0         | 1       | 8          |
| `system/screen_capture`       | 361     | 350    | 5         | 1       | 5          |
| `input/keyboard_hook`         | 358     | 337    | 0         | 0       | 21         |
| `system/raw_input`            | 317     | 309    | 0         | 0       | 8          |
| `focus/window_manager`        | 300     | 293    | 1         | 0       | 6          |
| `system/second_launch`        | 300     | 291    | 0         | 0       | 9          |
| `input/key_names`             | 221     | 221    | 0         | 0       | 0          |
| `system/accessibility`        | 200     | 196    | 0         | 0       | 4          |
| `system/vision/region_select` | 157     | 157    | 0         | 0       | 0          |
| `system/notifier`             | 143     | 136    | 0         | 0       | 7          |
| `system/game_chat_ports`      | 134     | 132    | 0         | 0       | 2          |
| `system/raw_input_hub`        | 95      | 90     | 0         | 0       | 5          |
| `system/time_zone`            | 82      | 78     | 0         | 0       | 4          |
| `system/app_identity`         | 75      | 74     | 0         | 0       | 1          |
| `input/probe_native`          | 50      | 50     | 0         | 0       | 0          |
| `input/recording_field`       | 44      | 43     | 0         | 0       | 1          |
| `system/locale`               | 26      | 25     | 0         | 0       | 1          |
| `system/session_end_watch`    | 9       | 9      | 0         | 0       | 0          |
| Total                         | 10,692  | 10,256 | 19        | 6       | 411        |

- 411 equivalents are recorded, each naming one mutant with its own reason.
- **80 of them were not run against the whole suite.** They are defaults of globals and
  entries of static tables, which `--quick` judges with the tests that enter their file
  and not with the 11,000 or so others. The full run costs about one suite for each,
  more than 100 hours. The other 331 met every test
  that can reach them and passes here without a mutant.
  - 59 sit in names that no other file spells (`hotkey_registrar` 44, `keyboard_hook` 12,
    `control` 2, `raw_input_hub` 1).
  - The other 21 are named elsewhere. They were put in place by hand and the 51 test files
    that name them, or launch a fixture that does, gave the same results as on the
    clean source (678 passed).
  - They are in `hotkey_registrar` 44, `keyboard_hook` 14, `secure_field_detector` 11,
    `window_info` 6, `control` 2, `keyboard_hook_guard`, `notifier` and `raw_input_hub` 1 each.
- Nothing is open, so the lot has no survivors file.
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
A fifth agent read the last two, both in the secure field detector, and refuted
both. The same argument undid four older entries: all six now have a test.
No entry was added after that reading.

## Pitfalls

- A test that retries on a moving clock must set its state again at each try.
- A test may pass on the faulty code because its own double repairs the state:
  see it red on the old source first.
- Interrupt a split write between its last two steps, not at each of them.
- A chord bound for real in one test leaves an inert native variant that another
  test finds taken: give each its own function key.
- A file at the root of a drive is shared by every process of the run: record the
  write in the process instead of looking for the file.
- The error callback of an uncaught error runs before `finally`: put a replaced
  `FileAppend` back before the checks of a child scenario.
- The repaired lister renumbers the occurrences of a statement: check that each
  recorded equivalent still names the mutant its reason describes.
