# Mutation lot hotstrings-macos: handover

Branch `mutation/hotstrings-macos-end`. Scope: `{hotstrings}/src/macos` and
`{ergoptia.macos}/hotstrings/ui`. Lane `macos`, configuration
`tools/mutation/modules/hotstrings-macos.mutation.json`, which now also selects the
package tests.

## Doubtful kills judged again (31 December, branch `mutation/doubtful_kills_macos`)

22 test files could fail beside others ([diagnostics-menu-lua-fin.md](diagnostics-menu-lua-fin.md), « Tests that fail
beside themselves »), so an old kill that rests on one proved nothing. The mutants they reach were judged again without any
kept verdict; each kill was confirmed by a second run.

| Judged again                    | Mutants |
| ------------------------------- | ------- |
| Killed                          | 1,836   |
| Listed equivalents, alive again | 134     |
| Kills that fell                 | 27      |
| of which killed by a new test   | 23      |
| of which equivalent, now listed | 4       |
| Total                           | 1,997   |

- The survivors were judged by every test that reaches them: this configuration has one lane.
- 37 kills still rest on `test_config.lua` alone. By hand: red three times out of three with each mutant, green three times
  out of three without.
- **The guards of a save** (`config.lua` 433 to 481, 19 mutants, which this page called out of reach): no file the reader
  accepts reaches them (2.3 million generated files, 824,000 accepted). They are played with the reader replaced.
- The 4 equivalents are steps of the epoch of `config.lua`. A second reader tried to refute them (3,000 random call sequences
  compared with the original, none differs) and refuted a fifth proposal, which got a test.
- **Bug fixed:** a bracket inside a bare value (`foo = 1 [`) refused every later change of the override file on macOS.
- **Seen, not fixed (settings-windows):** `_ConfigMigrateRecordScan` of `migrate_records.ahk` counts such a bracket too. With
  `bad = 1 [` in `config.toml`, a migration that has something to change fails (« unterminated TOML assignment ») and every
  settings write of the session is refused. Reproduced under Wine; the Lua drivers accept the same bytes.

### Listed equivalents and changed lines, on the repaired tool

- **Equivalents:** an older tool could stop at a test that was red by itself, so each was judged again against every test that
  reaches it: 1,109 mutants, 1,104 alive. The 5 others, and 8 entries that named no mutant any more, stood for code that is
  gone or no longer dead: 13 entries removed. The 3 entries of the message handler of `hotstring_editor/init.lua` had slipped
  one statement down; they name lines 498, 573 and 619 again. Every numbered entry was compared with the lines it was
  written for: no other one moved.
- **Lines changed since `ff80c2c6a9`:** 146 mutants, 123 killed, 23 survived. 20 are killed by new tests (the ports, the AI
  context and the log of the typed sums, a sum before the expander starts, a second paste refused while the first still
  waits for its timer, the editor that can no longer read its file). The 3 others were on a line the editor did not need,
  removed.
- **Whole files:** `config.lua`, `typed_sums.lua` and `hotstring_editor/init.lua` were then measured in full, 2,656 mutants.
  One survived, in the editor (the import dialog said to be open although the window closed on its way to the front). A new
  test kills it, seen red with the mutant.

## Last pass (30 December, branch `mutation/last-hotstrings-lua-fin`)

- **The statements the tool used to miss:** 70 new mutants of `hotstrings-macos`, all killed: 65 by the tests of before,
  5 by new ones (the last word left behind by a final expansion, the word a Backspace gives back to the dictionary, the
  prediction context after a protected word, the space of a dynamic hotstring, the trace of a choice list closed empty).
- **No broad equivalent** is left in `hotstrings-macos` nor in `hotstrings-common`.
- **`hotstrings-common` was blind:** its tests had moved to the package and the configuration selected none of them, on
  either lane. The selection is repaired. Its 18 new mutants are killed. Its 65 broad entries stood for 177 mutants: 82 were
  killed as soon as those tests ran, 7 by new tests, 88 are equivalent, each with its own reason and a second reader.
- **`shared-dictionary`:** its 11 new mutants are killed by one contract both Lua drivers run
  (`words_transaction_contract.lua`).
- The whole configuration was not measured again: the score below is that of 29 December.

## Repairs (29 December, branch `mutation/hotstrings-macos-fin`)

**Take this part first.** It starts from the finished measure below (`c744da2964`) and nothing was measured again.

- **A damaged personal file, decided by the maintainer:** on the three systems, in every hotstring file of the user's
  own, each readable line works and one notice names the file and the lines left out. A shipped file stays strict.
  - Linux kept the readable lines of `personal_hotstrings.toml` alone; an additional file, the user's copy of a shipped
    category and an extension cost the whole file, and every hotstring at the start.
  - macOS registered them, yet the shared admission of additional files switched a damaged one off without a word.
  - Windows refused a damaged additional file whole, and never told which line was left out in any file.
  - A line dropped in silence by the Lua reader (« "abc" = » cut short, « = = = », a text without its quotes) is told too.
  - A file cut short gives its readable lines. When not one is left, Linux keeps the last healthy version, else the
    shipped category; Windows and macOS load what is left.
  - The editors of macOS and Linux name the damaged line instead of saying that another program holds the file; no save
    is made over a line missing from the page. Windows already did both.
- **Bugs of « Seen, not fixed », each confirmed by a test seen red first:**
  - `set_override` wrote a `show_tooltip` that is no truth value, on macOS and Linux (Windows checked it).
  - A refused `init` could leave the common autocorrection admitted.
  - The editor gave up in silence when reading its file raised.
  - An override header followed by a comment refused every change to its category (macOS alone).
  - The codec accepts a line without `=`: the scanner no longer waits for its bracket to close, so later changes pass.
  - The clipboard suspicion was right, by another path: when the second paste of one programmable output is refused at its
    last look, a cancellation left the pasted text on the clipboard and lost the user's copy.
- **No failing test possible, dead code removed:** the repeat fallback after an ordinary key, and the second `M.is_open`.
- **Left as they are, with the reason:**
  - The fail-closed policy of `personal_info_fields.lua` never validates, and masks the separators too: the Linux tests
    state that everything is hidden, separators included, which is the safe side when the declaration is lost.
  - `menu/custom.lua` still handles `personal_ext_` groups: the loader, the counters and the priorities still use that name.
- **Section names TOML refuses bare,** such as « [[Équipe d'été]] »: an additional personal file holding one was refused
  whole on Windows. It is read as the personal file is; macOS and Linux already did, now with a test on the same file.
- **To try on real machines:** the notice of a damaged file (balloon on Windows, notification on macOS and Linux) at the
  start and at a reload, with a damaged line in the personal file and in an additional one.
- **The equivalents of the files changed here** were not read again: the next measure says which are stale.

## Finished (29 December)

« State on 27 December » below is the history of the lot.

- **Final run** on `ff80c2c6a9` (it holds `mutation/hotstrings-windows-end` `befae7840a` and dev `dba566d396`), whole
  configuration, `--check-equivalents`, no budget, tool of `dc04c85e66` (`tools/mutation` restored uncommitted):
  **99.89 % over 26,678 mutants**: 25,500 killed, 17 timeouts, 1,127 equivalent, 7 invalid, 27 survived, none
  left out. A second run of the same tree after dropping 11 stale entries gave 99.87 % (33 survived, 2 entries
  stale): 8 mutants change verdict from one run to the next (below). No stale, refused or broad equivalent: every entry names one mutant by its `occurrence`.
- **Equivalents read twice:** the 238 entries split out of broad ones and the 504 written after the tests of
  29 December were each read by a second reader trying to refute them. 37 were refuted: 6 got a test, 11 became
  stale once the new tests killed them, the rest are survivors below.
- **Tests added on 29 December:** about 190 mutants killed, each test seen red with the mutant applied to the
  package source and its mounted copy, then green. No shipped line changed in this lot today.
- **The survivors that are left, each with its reason:**
  - `config.lua` 444, 448, 453, 466, 470 and 481 (16 mutants): the guards over the bytes of the override file
    are reached only through the `show_tooltip` bug below; a test would pin that bug.
  - `config.lua` 649 (`writes_blocked = true` to `false` at creation): the begin step of `init` sets it again
    before any reader.
  - Thread or callback order only: `utils.lua` 1623 (the clock read again a few microseconds later),
    `hotstring_editor/init.lua` 427 (only a re-entrant close inside `force_focus`).
  - Readings that disagree, to settle by a third reader: `personal_info.lua` 371 (`or` to `and`: one reader
    makes `save_info` raise when the reload fails, another finds that path always returns « ok ») and
    `hotstrings_config_window/init.lua` 837 (a delay message with an empty group).
  - Not built in time: `expander.lua` 2018 (twice, only `try_expand("")` reaches it, with a longer-over record
    waiting), `init.lua` 2139 (twice, the typography layer's provisional state after an erase),
    `utils.lua` 196 (see the clipboard suspicion below).
  - `hotstring_editor/init.lua` 202: the editor bug below; the mutant only adds the missing log line.
- **Verdicts that change between two runs of the same tree** (8 mutants): `config.lua` 306 and 444 (refusal
  texts), 498 (the schema refusal log), 1118 and 1209 (`+` to `-` on an epoch), the `"\0"` row separator,
  `extension_packs.lua` 407 (`table.sort(names)` deleted) and `registry_groups.lua` 519 (its name guard). Their
  killers depend on the order of a Lua table walk or of the tests; each needs a test that fixes that order
  before its verdict counts.
- **Seen, not fixed then (see « Repairs » above):**
  - `set_override` does not check that `show_tooltip` is a boolean: a value whose text holds `[` or a line
    break writes unclosed bytes, and the next change is refused.
  - The editor gives up in silence when reading its file raises (`ensure_file`); a read that only answers an
    error status is logged.
  - The fail-closed masking policy of `personal_info_fields.lua` never validates (`math.huge % 1` is NaN): its
    fields are dead and `Mask.mask` masks the separators too, against the declared `preserve_separators`.
  - A refused `init` leaves the common autocorrection admitted when a reload inside its delay callback admitted
    it; `reload` and a lost adoption reset it.
  - Suspected, not shown: a second paste refused inside one programmable publication, then the publication
    canceled, may clear the user's clipboard instead of restoring it (`utils.lua` 196).
  - The repeat fallback of `init.lua` 1645 to 1647 can never fire, though its comment promises it.
  - The shared TOML codec accepts a line without `=` (`foo [`): the file loads, then every later change is
    refused with « unterminated TOML assignment ».
- **To try on a real Mac:** the space after a magic-key expansion (type a hotstring the magic key ends, then a
  sign, Return and Backspace), a personal file with a damaged line, and the settings window with it.

## State on 27 December

Every file was measured once with a narrowed test list, then tests were added. No
final run of the whole configuration was made, no new equivalent is listed, and
`hotstrings-macos.survivors.tsv` is the list from before this session.

| Files                                                   | State after the new tests                                                                |
| ------------------------------------------------------- | ---------------------------------------------------------------------------------------- |
| `expander/init.lua`                                     | 133 open survivors: 89 killed, 44 proposed equivalents                                   |
| `expander/utils.lua`, `registry.lua`, `expander.lua`    | listed survivors handled, 25 proposed equivalents in `utils.lua`                         |
| `catalogue/config.lua`                                  | 136 survivors left, all proposed equivalents, no full re-measure                         |
| `catalogue/personal_hotstrings.lua`                     | 266 / 272, 6 proposed equivalents                                                        |
| `dynamic/personal_info.lua`                             | 857 / 968: 20 log messages, 90 proposed equivalents                                      |
| `dynamic/init.lua`                                      | 173 / 180, 6 proposed equivalents                                                        |
| `dynamic/rules_engine.lua`                              | 33 survivors left of 859, all proposed equivalents                                       |
| `catalogue/extension_packs.lua`                         | 72 survivors: second bound-file owner, discovery errors, generation signature            |
| `expander/language_filter.lua`, `magic_key_display.lua` | 7 and 9 survivors                                                                        |
| `catalogue/config_schema.lua`                           | 9 survivors, all in the uncalled `is_bare_segment`                                       |
| UI files (15)                                           | measured; about 193 proposed equivalents, mostly in the editor, the window and the menus |
| the other engine files                                  | every mutant killed or proposed equivalent                                               |

Fixed, each with a test seen red first: a second `defer_sort` lost the pending sort;
the reason an override file could not be read never reached the log; one damaged line
of a personal file dropped every hotstring (on Linux, the shipped ones too).

Left: the settings window does not show the damaged line; the editor says a damaged
file is open elsewhere (`err_file_line` and `err_file_invalid` exist); Windows does not
tell the user which line it left out.

Damaged lines: macOS tolerates them in every file of the user's own; Linux only in
`personal_hotstrings.toml` (copies of shipped categories and packs are refused there).
On both, a truncated personal file now loads without the unreadable lines instead of
keeping the last healthy version: no test covers it, decide before shipping.

Seen, not fixed: an override header followed by a comment refuses every change to its
category; `set_override` does not check that `show_tooltip` is a boolean;
`hotstring_editor/init.lua` defines `M.is_open` twice; `menu/custom.lua` still handles
`personal_ext_` groups; the repeat fallback comment on an expired winner does not match
the code.

To resume: `node -r <path>/nearest-killers.cjs tools/mutation/run.cjs
tools/mutation/modules/hotstrings-macos.mutation.json --file=<source> --report=<json>`
(`nearest-killers.cjs` is on the `coordination` branch). Read each proposed equivalent
again before listing it, then run `--check-equivalents`.

## Command

```sh
node tools/mutation/run.cjs tools/mutation/modules/hotstrings-macos.mutation.json \
  --workers=4 --file='<source>' --report=<report.json>
```

Measure one file at a time: the expander's eleven files took about five hours.
Engine files are judged by the tests under `tests/unit/hotstrings` (plus the
game chat mode test under `unit/layouts`): judging them with every test cost
several seconds a mutant. UI files also use `unit/menu` and `unit/settings`.

## Decisions taken

- No guard leaves the code because no test reaches it: it is played, or listed
  as equivalent after an input was tried, or left as a survivor.
- Every shipped change has its own `fix` or `refactor` commit.
- Some expander tests replace a collaborator with a double: they judge the
  keymap's decision, not the whole chain.

## Pitfalls

- The macOS sources are mounted byte for byte into the app: edit the package,
  then run `node tools/build/build-module-mounts.cjs`.
- `behaviors.json` pins the SHA-256 of the expander sources: repin and run
  `npm run gen` after changing them.
- New test files change the site data and the check-scan records: run
  `npm run record:check-scans`, `npm run record:check-scans -- js-0219` and
  `npm run gen` before a push.
- A failing test in the tree stops the next measure at its baseline.
- A shallow clone makes the commit hook fail with `ENOBUFS` after a merge.
- Several survivors in `registry.lua` only differ for a name equal to the
  tool's placeholder `mutated`.
