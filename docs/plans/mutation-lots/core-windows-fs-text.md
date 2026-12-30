# Mutation lot core-windows-fs-text

Branch `mutation/core-windows-fs-text-fin`. Files: `{ergoptia.windows}/core/fs` and `core/text`, taken out of
[core-windows](core-windows.md). Lane `windows` (Wine), configuration
`tools/mutation/modules/core-windows-fs-text.mutation.json`: every equivalent names one mutant.

## Command

    node tools/mutation/run.cjs tools/mutation/modules/core-windows-fs-text.mutation.json \
      --workers=4 --check-equivalents --rejudge-unnamed --file=<source> --report=<file outside the checkout>.json

One file at a time. Judging with the tests of `core/text` and `core/fs` alone first (a private `tests` list in a
measuring copy) settles nearly everything in minutes: a kill there is a kill. What is left then meets every test.

## State

| File below `core`                      | Mutants | Killed | Equivalent | Invalid | Open |
| -------------------------------------- | ------: | -----: | ---------: | ------: | ---: |
| `fs/adapters/drive_type.ahk`           |      11 |     11 |          0 |       0 |    0 |
| `fs/adapters/file_publication.ahk`     |     215 |    201 |         14 |       0 |    0 |
| `fs/adapters/file_system.ahk`          |   3,155 |  2,999 |        155 |       1 |    0 |
| `fs/adapters/ports.ahk`                |      45 |     44 |          1 |       0 |    0 |
| `fs/adapters/sqlite_copy_on_write.ahk` |     343 |    338 |          5 |       0 |    0 |
| `fs/adapters/sqlite_native.ahk`        |      10 |     10 |          0 |       0 |    0 |
| `fs/adapters/storage.ahk`              |     380 |    372 |          8 |       0 |    0 |
| `fs/engine/app_folders.ahk`            |      21 |     21 |          0 |       0 |    0 |
| `fs/engine/sqlite3.ahk`                |     740 |    724 |         16 |       0 |    0 |
| `text/engine/json.ahk`                 |   1,534 |  1,416 |        118 |       0 |    0 |
| `text/engine/number.ahk`               |     135 |    131 |          4 |       0 |    0 |
| `text/engine/source_text_codec.ahk`    |     204 |    191 |         13 |       0 |    0 |
| `text/engine/utils.ahk`                |     547 |    520 |         27 |       0 |    0 |
| `text/engine/toml/config_loader.ahk`   |   1,322 |  1,278 |         43 |       1 |    0 |
| `text/engine/toml/config_snapshot.ahk` |     645 |    612 |         32 |       1 |    0 |
| `text/engine/toml/document.ahk`        |   2,914 |  2,755 |        153 |       6 |    0 |
| `text/engine/toml/helpers.ahk`         |   1,614 |  1,553 |         60 |       1 |    0 |
| `text/engine/toml/inline_tables.ahk`   |     237 |    228 |          9 |       0 |    0 |
| `text/engine/toml/loader.ahk`          |   1,546 |  1,472 |         74 |       0 |    0 |
| `text/engine/toml/refusals.ahk`        |      54 |     52 |          2 |       0 |    0 |
| `text/engine/toml/text_forms.ahk`      |     201 |    186 |         14 |       1 |    0 |
| Total                                  |  15,873 | 15,114 |        748 |      11 |    0 |

A mutant that made the tests hang counts as killed. The tests of `core/text` and `core/fs` gave these verdicts, file by file; a mutant they left open got a new test, or a reason a second reader checked. The equivalents met those two folders only: a run of the command above, with every test, is still to be made. It is long, since a mutant nothing kills meets the whole suite (over fifty minutes for two of them).

## Last pass (30 December)

The 141 mutants the tool did not list before 29 December: 141 killed, 0 equivalent, 0 invalid, with the tests of `core/text` and
`core/fs`. No entry was broad.

- **An entry excused another mutant than its own:** in `file_system.ahk`, one more `Closed := false` is listed since then, so the
  reasons of the occurrences 3 and 4 had moved by one place. They are 4 and 5 again, and the new one (line 1478) is killed.
- **Entry removed:** the one of the older signature of `TOML_ParseDocument`, which named nothing.
- **New tests:** `test_same_length_damage` (a cut character as long as « � » that replaces it) and `test_folder_close_raises`.

## Traps

- **A mutant may take all the memory** (11.8 GB once: a loop that only grows a text). End any `mutation_*.ahk` process
  above 3 GB before the kernel chooses one.
- A second reader refuted 60 reasons that looked right. Try first: a byte order mark twice, half a character, a control
  character, `{} # flag = 1`, a trigger that starts with « # », a name TOML refuses, the count of characters read.
- **A NUL ends a text for `=`, `StrCompare`, `switch` and `loop parse`, not for `==`.** Compare whole texts with `==`.
- Wine does not keep the read-only attribute of a folder: a test needs a stand-in for it.
- The TOML reader accepts an unknown escape (`\q`) and refuses `\u0000`: use the second for a refused text.
- The logger refuses a `_SharedDir` changed during a test: such a case goes in a fixture with a stand-in disk.

## To try on a real machine

- `_TOML_ReapStaleTemps("name.toml", 0)` with an abandoned `\name.toml.4294967295-1.tmp` in the root of the current
  drive must leave it there. Every caller gives a full path, and Wine refuses the private drive letter a test needs.
