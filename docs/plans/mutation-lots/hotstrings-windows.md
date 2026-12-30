# Mutation lot hotstrings-windows: handover

Branch `mutation/hotstrings-windows`. Scope: `packages/features/hotstrings/src/windows`
and what `apps/ergoptia/src/windows/hotstrings/ui` holds that is no mounted copy.
Lane `windows` (AutoHotkey under Wine), configuration
`tools/mutation/modules/hotstrings-windows.mutation.json`.

## Last pass (30 December)

The mutants the tool did not list before 29 December, then every broad equivalent. The rest keeps the verdicts below.

| Configuration        | New mutants | Killed | Equivalent | Invalid | Left |
| -------------------- | ----------: | -----: | ---------: | ------: | ---: |
| `hotstrings-windows` |         383 |    368 |         15 |       0 |    0 |
| `shortcuts-windows`  |          74 |     73 |          1 |       0 |    0 |
| `process-windows`    |          18 |     18 |          0 |       0 |    0 |

- `hotstrings-windows-b` is a part of `hotstrings-windows`: its 151 new mutants are among the 383.
- **Broad entries:** the 42 of `hotstrings-windows-b` (208 mutants) and the 2 of `hotstrings-windows` were judged with every test:
  148 mutants are equivalent, each with its own entry, the others are killed. `hotstrings-windows-b.mutation.json` now holds the
  entries of `hotstrings-windows` for its files: change both together.
- **Second reader:** of the 18 new or split equivalents, 2 were refuted and got a test (`test_menu_failed_delimiter`,
  `test_sequences_pointer_once`), 3 had an inexact reason, rewritten.
- **New tests:** `test_transient_specs`, `test_answers_of_their_own`, `test_override_replaced_settings`, `test_spaced_quotes`,
  `test_notepad_place_taken`, `test_extended_key` and the two above. No shipped line changed.
- **What only an interrupting thread would show** can often be tested: a stand-in or a property read inside the held span notes
  `A_IsCritical`.
- **Of the 30 survivors of 28 December, 8 are now killed:** `builder.ahk` 443 and 444 (six, by the repaired tool),
  `dispatch.ahk` 1064 and `magic_key_rules.ahk` 95. The 22 others keep the reason given below. Three are in the matcher's
  character callback, `inputhook.ahk` 1640 and 1641 (1639 and 1640 then), and were judged again: they resist.
- **Two files nobody had measured**, on `dev` since 27 December: `magic_key_space.ahk` (284 mutants, 271 killed, 13 equivalent) and `typed_sum.ahk`
  (615: 539 killed or stopped for their time, 74 equivalent, 2 invalid, none left). The second had 177 survivors;
  `test_typed_sum_edges` holds its edges to the answers of the shared Lua rules. A second reader refuted 4 of the 78 reasons first
  given: they have a test. The new entries are not judged again with `--check-equivalents`: each mutant met every test and survived.

## Finished (28 December, 22:21 Paris)

**Take this part first**; the sections below are the history of the lot.

- **Final run** on `e7f0c50308` (dev `726a445b87` merged), configuration whole, `--check-equivalents`, no budget,
  tool of `dc04c85e66` (`tools/mutation` restored uncommitted): **99.93 % over 43,935 mutants: 42,768 killed, 194 timeouts, 926 equivalent, 17 invalid, 30 survived, none left out**. No stale, refused or broad
  equivalent is left: every entry names one mutant by its `occurrence`.
- **Equivalents read twice:** the 147 entries split out of broad ones and the 94 written after the tests of
  28 December were each read by a second reader who had not proposed them, to refute them. 13 were refuted:
  4 got a test (`test_registry_rules`, `test_info_combo_resolver`, `test_language_index` twice), the others are
  survivors below.
- **Tests added on 28 December:** about 190 mutants killed, each test seen red with the mutant applied to the
  package source and its mounted copy, then green. No shipped line changed in this lot.
- **The survivors that are left, each with its reason** (none can be shown by a test of this lane):
  - Thread order only (a thread interrupting at one precise moment): `menu/hotstrings.ahk` 84, `cache.ahk` 772, 778
    and 837, `dispatch.ahk` 1064 (`Critical` of the Notepad undo route), `inputhook.ahk` 1639 (`!= ""` to
    `(true)` and to `"mutated"`) and 1640 (only during a registry transition or rebuild).
  - Values set at load and replaced by the boot load before any reader (`category_glyph.ahk` 24 to 26,
    `catalogue/config.ahk` 21, 22, 34, 72 twice): only a test reading the declarations could tell, and the
    source-read ratchet refuses one.
  - `catalogue/config.ahk` 101: the unit harness never loads `feature_state.ahk`; a child harness would be needed.
  - `registry.ahk` 185 (`0x400` to `1025`): refuses a read-only folder, but Wine keeps no read-only bit on a
    folder. To try on a real Windows: a personal folder marked read-only must still be read.
  - `builder.ahk` 443 and 444 (six mutants): killed by `test_engine_match.ahk` (« HSE comma-shift case variants »,
    seen red), which the tool never runs against them: `_BuildUppercasedSymbols` runs once through a `static`
    initializer, and the coverage credits only the first test. Reported to `tools-maintainer-mutation`.
  - `hotstring_choice.ahk` 22, `hotstring_palette.ahk` 116: only the first opaque session token sent to the page
    changes (`…-2` for `…-1`); nothing compares it but itself.
  - `cache.ahk` 645: the staging counter's start only matters with a leftover stage file of a crashed run that
    had the same window handle.
  - `personal_toml_editor.ahk` 75: `priority.json` is ASCII by contract; only a file holding a non-ASCII
    `personal` text would be read otherwise.
  - `magic_key_rules.ahk` 95: the shipped families name no extended key (SC1xx); only an edited
    `magic_key.json` would tell.
  - `terminator_records.ahk` 428: see the bug below; the strict parse refuses what the loose one admits.
- **Seen, not fixed (shipped code):** a `config.toml` key written `"x."<TAB>.<TAB>".y" = 1`, valid for the
  strict document reader, makes every delimiter edit of that file fail: the physical row drops the outer quotes
  and the strict reparse refuses a control character. It fails safe (nothing is written).
- **Tool gap for `tools-maintainer-mutation`:** a function reached only through a `static` initializer is
  credited to the first test that runs it, so its other killers never judge its mutants (`builder.ahk` 443 and 444).
- **Dotted key** `keys.KeyF` under `[home_row]`: already one table on Windows here (`home_row_settings.ahk`
  reads the document; `home_row/settings.json` holds it on the three systems). `ParseTomlFile` in
  `core/text/engine/toml/helpers.ahk` stays flat; this lot's configuration does not list that file.

## Resumed (27 December, 12:40 Paris)

**Take this part first**; « Stopped here » below gives the figures from before.

- **The 541 `open` rows are being judged**, those rows only: a local filter in `collect()` of `run.cjs` keeps the mutants
  whose file, line, operator, original and replacement are an `open` row of the list. Several of them already
  have a test, so no test is written for them before their verdict. The first 541 `open` rows of the list are this
  lot's; the later ones belong to `mutation/hotstrings-windows-b-end`.
- **The 111 broad equivalents:** 42 are about files of the other branch, which has its own entries: they are left as they
  were here. The other 69 named 233 mutants, each read on its own line: 151 have an entry of their own, 81 were no
  equivalents and lost their entry, and one is `open` in the list (`menu/hotstrings.ahk`, line 84).
  This is a reading, **not a measure**: the final run with `--check-equivalents` judges it.
- **Of these 81**, 62 seem to have a test already. 8 (`personal_toml_io.ahk`, the defaults of the write steps) are caught by
  `test_refusal_of_native_write.ahk`, seen red on each. The last 11, lines 67, 212, 242,
  250, 260 and 1435 of `menu/hotstrings.ahk` and line 735 of `catalogue.ahk`, are caught by `test_menu_refused_rows.ahk` and
  `test_clear_override_write.ahk`, seen red on each.
- **Trap:** `apps/ergoptia/src/windows/hotstrings/engine` is a tracked copy of the package's sources, and the suite loads the copy.
  A change tried by hand in `packages/` alone leaves every test green.

## Stopped here (27 December, 09:25 Paris)

The quota ended the work. « Under way » tells how it came.

- **Scores.** Seven files measured whole: 97.67 % (7,452 mutants, 183 left). Since then those 183 have a test seen red by hand or a
  reason read by a second person, **not measured again**: `personal_toml_io`, `personal_toml_preservation`, `extension_packs`,
  `scope`, `typography`, `calc`, `personal_toml_editor_webview`.
  Forty-five other files (all the user interface, `adapters`, `data`, `engine/catalogue`, `engine/dynamic`, `engine/expander` without `typed_word` and
  `uia_selection_worker*`, and `matcher/prefix_watcher`): 15,876 mutants, 15,000 killed, 335 under a listed reason that was not judged again,
  541 not settled. Floor of the score there: 96.5 %.
- **The other 47 files** (`matcher`, `template` but `calc`, and a few beside) are on `mutation/hotstrings-windows-b-end`, with their
  equivalents in `hotstrings-windows-b.mutation.json`.
- **`hotstrings-windows.survivors.tsv`** holds the 541 `open` rows, then the rows of the 47 files as they were on 26 December.
- **To resume:** `git checkout 56288bac93 -- tools/mutation ':!tools/mutation/modules'`, uncommitted, then the command below with
  `--quick --rejudge-unnamed "--file={a,b,…}"`. The cache of verdicts is lost with the container: about 7,500 mutants an hour on 4 cores.
- **At most 165 kills** of the seven files name no test, counted with a tool that did not confirm a red: the command judges them again.
- **111 entries of the equivalents name several mutants** (no `occurrence`), so a survivor can be excused by the reason of its neighbor. After
  the measure, write one entry for each mutant that really survives, its reason checked on that line, and drop the others.
- **Tests that judge nothing** in the measure although green in the suite: the Unicode completions of `test_char_admission` and
  `test_engine_main` (Wine), and some that lacked `personal_info_editor/init.ahk`, which the new tool loads.
- **Then:** the final run without a budget and with `--check-equivalents`, and the review of the matcher, still to come.
- **Bugs seen, not corrected:** in `TODO.md` (`[home_row] enabled = 1`, list of lists, apostrophe after a pause), and `_HsEdWeb_TryOpen` never
  reads its `DefaultSection`: `OpenPersonalEditor(section)` opens no section.

## Under way (27 December)

Branch `mutation/hotstrings-windows-end`, made from the branch above. It holds dev `ff096b65e4`.
The figures of « State » and of « Scores » are those **before** this work.

- **Done:** a test or a written reason for each of the 390 `survived` rows of the list, and for the
  110 `open` rows of `personal_info_editor/init.ahk`. The new tests were seen red on the change for
  most of them; the reasons were tried on the code, but only a run with `--check-equivalents` judges them.
- **Left:** measure, then the other `open` rows of the list: they met only some of their tests.
  Many of the `survived` rows were caught by a test already there, so measure before writing.
- `personal_info_editor/init.ahk`: the changes of lines 295, 580 and 606 never end, and those of
  292, 573, 582 and 593 may not either. The tool may leave them without a verdict.
- **Known reds, also on dev:** `test_config_file_steps`, `test_toml_canonical_steps`,
  `test_toml_editing_steps` (they expect a trailing comment to be lost) and `test_duration_transaction`.
- **Second reading:** two readers who had not proposed the new equivalents tried to refute them. Each one
  refuted has a test, or an entry that names only the half that holds.
- **Measured on this branch (27 December, 08:20 Paris, `0596598548`, `--quick --mutant-budget=60`, equivalents not run
  again):** 97.67 % over 7,452 mutants, 169 survived and 14 not judged. By file: `personal_toml_editor_webview` 96.64 %,
  `extension_packs` 97.36 %, `personal_toml_io` 99.36 %, `personal_toml_preservation` 92.23 %, `scope` 97.05 %,
  `typography` 98.86 %, `calc` 99.34 %. Tests for what is left are being written. **Every other file is being measured.**
  At most 165 kills come from a group of tests whose killer is not named.
- **Tool:** take `ahk-runner.cjs` of `9111a20c`, uncommitted, and in its `MODULE_TESTS` branch hand over what a dropped test
  includes, as the branch below it does: `files.get(file).includes.flatMap((test) => handOver(test, seen))`. Without it
  the measure stops with « the coverage of … ran nothing ».
- **Three TOML tests of dev expect something else here** (`test_config_snapshot_steps`, `test_config_loading_steps`,
  `test_toml_reading_steps`): a refused file says why, and an integer is read over 64 bits or refused with its
  line, where Windows kept a text. macOS and Linux answer the same to the same four numbers, with the
  same words, and the three systems replay `integer_range_vectors.json`; LuaJIT rounds beyond 2^53.
- **Bugs repaired (Windows only):** a personal text of some thousands of characters raised « PCRE execution error »,
  and a forbidden escape (« \uD800 ») raised too: every hotstring of the file was lost with that line. Texts of
  200,000 characters load now, and a damaged line costs itself alone and is logged. This also changed
  `loader.ahk`, `helpers.ahk` and `inline_tables.ahk` of `core/text/engine/toml`, given to this lot by the
  coordinator. The new patterns gave the same answers as the old ones on the 69,708 lines of the 667 TOML files.
  The same defect is repaired in `ai/engine/api/remote.ahk`, `menu/engine/helpers.ahk`, `config_loader.ahk` and
  `layouts/ui/layout_manager/editor_window.ahk`. The form stays where no long text comes: `ai/engine/api/common.ahk` and
  `ai/engine/defaults.ahk` read short shipped files, `ollama_payload.ahk` and `settings/profiles.ahk` hold it in
  functions no shipped code calls. `keyboard/engine/layers/loader.ahk` goes to the lot keyboard-windows, and a damaged
  line that makes macOS and Linux refuse a whole file to hotstrings-macos.
- **Repaired after the reviews**, each with a test seen red first: a damaged priority no longer loses the other
  hotstrings; the editor names the damaged line when it cannot save; a power of a template refuses what is no number;
  a broken extension is left alone when another is switched (Windows) or loaded (Linux; macOS was right).
- **Dotted keys (Windows only):** `keys.KeyF = "ctrl"` under `[home_row]` of `tap_hold.toml`, a binding of an extension's manifest
  and the Win shortcuts read again after a change were read as flat rows. They are read as documents now, and
  `home_row/settings.json` and `extension_binding_vectors.json` hold the three systems. `config.toml` was already read so.
  `ParseTomlFile` stays flat: its other readers read shipped files only.
- **Seen, not repaired:** `enabled = 1` under `[home_row]` turns it on under Windows and is refused elsewhere; the macOS and
  Linux editors do not name the damaged line; Linux `shortcuts/ui/menu/shortcuts.lua` lists a broken extension without telling it.
- **Latent, not reachable:** if the path of the personal information file changed while
  its editor opens, the opening would stop but report success. The path is only set at the start.
- **To resume:** `.agents/skills/coordinate-cloud-sessions/references/cloud-host.md` for the host, then
  the command below. The tool of dev is in the branch: skip its restore step.

## To try on a real Windows

Everything ran under Wine, which types into no real application. Keep a copy of `personal_hotstrings.toml` first.

1. **Fast typing.** In Notepad, Word, a browser field and Windows Terminal, type twenty triggers in a row without a pause,
   an end character after each. Expected: every text is whole, in order, with no letter lost or doubled.
2. **Change of window during a send.** Fire a hotstring of 2,000 characters and press Alt+Tab at once. Expected: nothing is typed
   in the second window beyond what was already sent, and the next hotstring there works.
3. **Undo and selection.** Fire a hotstring, press Backspace at once, then type the trigger again. Do it once with text selected.
   Expected: the trigger comes back, then expands again; the clipboard still holds what it held.
4. **A long hotstring.** In the editor, save one whose text is a page of code of 10,000 characters full of quotes and backslashes.
   Expected: it is saved, types whole, and the other hotstrings still work after a restart of the driver.
5. **A damaged file.** Close the driver, add the line `x = { output = "\uD800" }` between two hotstrings, start it. Expected: the
   two others expand, the log says one is left out without its text, the editor refuses to save, and the file is unchanged.
6. **Read again after a save.** Change a hotstring in the editor and fire it without a restart; then change the file in
   another program and open the editor again. Expected: the new text both times.
7. **Settings window and Studio.** With the damaged file of step 5, open both. Expected: every section and the two hotstrings are listed.
8. **Personal information.** Open its editor, change a value, save, and fire the tag. Expected: the preview hides the private
   value, and the text typed is the new one.

## State

- 43458 mutants in 97 files: 41421 killed, 625 covered by a written reason
  (equivalent), 390 survived, 1022 not settled. The run was stopped before its end.
- Floor of the score: 96.70 %. A mutant not settled met some of its tests only; many of
  them should fall to tests that already exist, so finish the run before writing tests.
- 48 of 97 files have nothing left. No file is unmeasured.
- Most equivalents come from rules tried once on a real input, a few from the code alone. They were
  **not** judged again with `--check-equivalents`; on lines that came back from dev
  (see Decisions) the reason fits the text of the line but was not tried again there.
- `hotstrings-windows.survivors.tsv` lists what is left, `survived` or `open` (not settled).
- Integrated by the coordinator: `5daa18e0d5` and `57ee04ae6c`. After them the branch
  holds one test commit (`caddbf735a`), the merge of the tool `f5e61313e7`, the merge of
  dev `94b0bf23eb`, and this handover: no change of the product.

## Command

Take the last tool first (faster on the slow tail): restore `tools/mutation/ahk-batch.cjs`
and `tools/mutation/ahk-compose.cjs` from `f534da20ba`, uncommitted.

```sh
node tools/mutation/run.cjs tools/mutation/modules/hotstrings-windows.mutation.json \
	--workers=3 --mutant-budget=60 --report=<json>
```

Add `--file=<path or glob>` for a part. The final run has no `--mutant-budget` and has
`--check-equivalents`; a run without the latter exits 1 because of the listed equivalents.

## What to do next

1. Finish the run (see the cache below), then review what is left file by file, the
   largest first: `personal_toml_io.ahk`, `personal_info_editor/init.ahk`,
   `matcher/send.ahk`, `matcher/match.ahk`, `cache.ahk`.
2. The files of the matcher, of the send path and of the three WebView editors hold guards that
   came back from dev on purpose. Give them a test, or a reason that names the
   invariant; do not remove them.
3. Final run with `--check-equivalents`; remove the entries it names stale.

Product work left: none known in this lot. Reported to the other lots: the Linux daemon
asks the reminder and the dictionary after an expired winner, and `route_bound_sources`
raises when two extensions supply one section.

## Decisions taken

- No guard leaves shipped code because no test reaches it (safety, privacy, history,
  capture, update, write), and no more shipped line is simplified: tests and reasons only.
- HCD-1: after a hotstring typed too slowly only the magic key's fallbacks answer; the
  reminder and the dictionary do not. Typography still writes the typed character, as
  on macOS.
- Two extensions that supply one built-in section: the first found (order of the roots)
  keeps it, the later is left out whole and both are logged. Install and refresh refuse.
- A broken extension or file is left out at the start, never stops it.
- An integer past 64 bits refuses `config.toml` as a whole, and the log names the line.
- The repaired triggers `=$` and `=+` also fire inside a word on macOS and Linux: left to
  the maintainer.
- `UserHotstringOwner.Reload` still answers 1 after a stop: a test on dev asks for it.

## Pitfalls

- `Critical`, the preview's rebuild check and other orders between threads cannot be
  shown by a test: they are listed with that reason.
- Sources of the package are mounted into the driver: run
  `node tools/build/mounts/build-module-mounts.cjs` after an edit. `matcher/*.ahk` changes also need the
  receipts of `behaviors.json`, then `npm run gen`.
- JS gates quote some functions of the menu word for word (`_HS_PersonalRows`,
  `_HS_RenderTree`, `_HS_TomlFileRow`, `_HS_LanguageSwitchRow`).
- `feature_state.ahk` is not loaded by the unit tests: the trigger check in `config.ahk` is
  behind `IsSet`.
- `AssertEqual` ignores case; use `AssertExact(Expected, Actual, Why)`.
- `Map("group", ...)` is the key a registration reads: with a capital it is ignored in silence.
- After a merge keep this branch's side of `tools/data/check-scans.json`, then run
  `npm run record:check-scans`: the other side records hundreds of checks again.
- Tests that need real keys, the clipboard or git are red under the coverage run and
  judge nothing there, so a few survivors are noise.
- Seen red once in a full run, green alone: `test_wpm_empty_source_hold_owner.ahk`
  (mouse activity) and `test_prepared_files.ahk` (short names under Wine).
- Of a full Windows run, 142 tests are not executed: 130 of the layout matrix, 12 that need a
  facility of Windows; none belongs to the hotstrings.

## Verdict cache

`.mutation-cache` of this session (about 120 MB) is not pushed. Without it every verdict is
measured again: about three hours with three workers for the bulk, then the slow tail.

## Scores

| File                                                                            | Mutants | Killed | Equivalent | Survived | Not settled | Floor    |
| ------------------------------------------------------------------------------- | ------- | ------ | ---------- | -------- | ----------- | -------- |
| `{hotstrings}/src/windows/engine/catalogue/personal_toml_io.ahk`                | 2784    | 2462   | 68         | 168      | 86          | 90.65 %  |
| `{ergoptia.windows}/hotstrings/ui/personal_info_editor/init.ahk`                | 668     | 535    | 23         | 0        | 110         | 82.95 %  |
| `{hotstrings}/src/windows/engine/matcher/send.ahk`                              | 1306    | 1217   | 14         | 0        | 75          | 94.20 %  |
| `{hotstrings}/src/windows/engine/catalogue/catalogue.ahk`                       | 968     | 882    | 12         | 55       | 19          | 92.26 %  |
| `{hotstrings}/src/windows/engine/catalogue/cache.ahk`                           | 1073    | 995    | 5          | 0        | 73          | 93.16 %  |
| `{hotstrings}/src/windows/engine/matcher/engine_main.ahk`                       | 1175    | 1087   | 20         | 0        | 68          | 94.11 %  |
| `{hotstrings}/src/windows/engine/catalogue/personal_toml_preservation.ahk`      | 832     | 766    | 1          | 0        | 65          | 92.18 %  |
| `{ergoptia.windows}/hotstrings/ui/personal_toml_editor_webview.ahk`             | 1067    | 999    | 5          | 0        | 63          | 94.07 %  |
| `{hotstrings}/src/windows/engine/catalogue/io.ahk`                              | 1145    | 1078   | 11         | 51       | 5           | 95.06 %  |
| `{hotstrings}/src/windows/engine/matcher/inputhook.ahk`                         | 2441    | 2341   | 45         | 0        | 55          | 97.70 %  |
| `{hotstrings}/src/windows/engine/catalogue/language_conflicts.ahk`              | 406     | 358    | 1          | 0        | 47          | 88.40 %  |
| `{hotstrings}/src/windows/engine/matcher/match.ahk`                             | 502     | 454    | 8          | 0        | 40          | 91.90 %  |
| `{ergoptia.windows}/hotstrings/ui/hotstrings_config_window/webview.ahk`         | 763     | 719    | 7          | 37       | 0           | 95.11 %  |
| `{hotstrings}/src/windows/engine/matcher/dispatch.ahk`                          | 2365    | 2275   | 54         | 0        | 36          | 98.44 %  |
| `{hotstrings}/src/windows/engine/template/functions/encodings.ahk`              | 322     | 283    | 4          | 0        | 35          | 88.99 %  |
| `{hotstrings}/src/windows/engine/dynamic/typography/typography.ahk`             | 982     | 938    | 15         | 0        | 29          | 97.00 %  |
| `{ergoptia.windows}/hotstrings/ui/hotstrings_config_window/hcw_helpers.ahk`     | 439     | 411    | 0          | 0        | 28          | 93.62 %  |
| `{hotstrings}/src/windows/engine/catalogue/extension_packs.ahk`                 | 591     | 564    | 1          | 0        | 26          | 95.59 %  |
| `{hotstrings}/src/windows/engine/catalogue/scope.ahk`                           | 640     | 616    | 3          | 0        | 21          | 96.70 %  |
| `{hotstrings}/src/windows/engine/catalogue/personal_file_controls.ahk`          | 727     | 705    | 2          | 20       | 0           | 97.24 %  |
| `{ergoptia.windows}/hotstrings/ui/hotstring_palette.ahk`                        | 531     | 511    | 1          | 0        | 19          | 96.42 %  |
| `{hotstrings}/src/windows/engine/catalogue/common_autocorrection_migration.ahk` | 221     | 203    | 1          | 17       | 0           | 92.27 %  |
| `{hotstrings}/src/windows/engine/dynamic/user_code.ahk`                         | 826     | 790    | 20         | 0        | 16          | 98.01 %  |
| `{hotstrings}/src/windows/engine/matcher/terminator_records.ahk`                | 1171    | 1155   | 1          | 0        | 15          | 98.72 %  |
| `{hotstrings}/src/windows/engine/catalogue/personal_info_mask.ahk`              | 328     | 314    | 0          | 14       | 0           | 95.73 %  |
| `{hotstrings}/src/windows/engine/catalogue/personal_info_preview.ahk`           | 143     | 128    | 2          | 13       | 0           | 90.78 %  |
| `{hotstrings}/src/windows/engine/matcher/registry.ahk`                          | 499     | 485    | 1          | 0        | 13          | 97.39 %  |
| `{ergoptia.windows}/hotstrings/ui/hotstrings_config_window/hcw_mutations.ahk`   | 380     | 363    | 5          | 0        | 12          | 96.80 %  |
| `{hotstrings}/src/windows/engine/expander/longer_match.ahk`                     | 315     | 298    | 6          | 0        | 11          | 96.44 %  |
| `{hotstrings}/src/windows/engine/catalogue/config.ahk`                          | 13      | 4      | 0          | 0        | 9           | 30.77 %  |
| `{hotstrings}/src/windows/engine/template/sources.ahk`                          | 382     | 363    | 10         | 0        | 9           | 97.58 %  |
| `{hotstrings}/src/windows/engine/magic_key_rules.ahk`                           | 47      | 39     | 1          | 0        | 7           | 84.78 %  |
| `{hotstrings}/src/windows/engine/matcher/buffer_effects.ahk`                    | 179     | 168    | 4          | 0        | 7           | 96.00 %  |
| `{ergoptia.windows}/hotstrings/ui/hotstring_choice.ahk`                         | 167     | 160    | 2          | 0        | 5           | 96.97 %  |
| `{ergoptia.windows}/hotstrings/ui/menu/hotstrings.ahk`                          | 2015    | 1911   | 99         | 5        | 0           | 99.74 %  |
| `{ergoptia.windows}/hotstrings/ui/menu/switches.ahk`                            | 92      | 88     | 0          | 4        | 0           | 95.65 %  |
| `{hotstrings}/src/windows/data/catalogue/scope_overrides.ahk`                   | 175     | 165    | 6          | 0        | 4           | 97.63 %  |
| `{hotstrings}/src/windows/engine/catalogue/category_glyph.ahk`                  | 104     | 100    | 0          | 0        | 4           | 96.15 %  |
| `{ergoptia.windows}/hotstrings/ui/personal_toml_editor.ahk`                     | 44      | 39     | 2          | 0        | 3           | 92.86 %  |
| `{hotstrings}/src/windows/data/catalogue/user_code.ahk`                         | 517     | 514    | 0          | 0        | 3           | 99.42 %  |
| `{hotstrings}/src/windows/engine/text_case.ahk`                                 | 38      | 36     | 0          | 0        | 2           | 94.74 %  |
| `{ergoptia.windows}/hotstrings/ui/hotstring_editor_shortcut.ahk`                | 199     | 198    | 0          | 1        | 0           | 99.50 %  |
| `{hotstrings}/src/windows/engine/catalogue/app_scope.ahk`                       | 20      | 19     | 0          | 1        | 0           | 95.00 %  |
| `{hotstrings}/src/windows/engine/catalogue/helpers.ahk`                         | 144     | 143    | 0          | 0        | 1           | 99.31 %  |
| `{hotstrings}/src/windows/engine/catalogue/personal.ahk`                        | 19      | 18     | 0          | 1        | 0           | 94.74 %  |
| `{hotstrings}/src/windows/engine/catalogue/text_expansion.ahk`                  | 91      | 90     | 0          | 1        | 0           | 98.90 %  |
| `{hotstrings}/src/windows/engine/dynamic/typography/layer.ahk`                  | 167     | 163    | 3          | 0        | 1           | 99.39 %  |
| `{hotstrings}/src/windows/engine/import_detection.ahk`                          | 54      | 53     | 0          | 1        | 0           | 98.15 %  |
| `{hotstrings}/src/windows/hotstrings.ahk`                                       | 55      | 54     | 0          | 1        | 0           | 98.18 %  |
| `{hotstrings}/src/windows/adapters/registry_notify.ahk`                         | 91      | 91     | 0          | 0        | 0           | 100.00 % |
| `{hotstrings}/src/windows/adapters/template_desktop.ahk`                        | 371     | 371    | 0          | 0        | 0           | 100.00 % |
| `{hotstrings}/src/windows/adapters/user_hotstrings_native.ahk`                  | 30      | 30     | 0          | 0        | 0           | 100.00 % |
| `{hotstrings}/src/windows/data/catalogue/personal_scope.ahk`                    | 238     | 237    | 1          | 0        | 0           | 100.00 % |
| `{hotstrings}/src/windows/data/magic_key.ahk`                                   | 123     | 117    | 6          | 0        | 0           | 100.00 % |
| `{hotstrings}/src/windows/engine/catalogue/autocorrection.ahk`                  | 121     | 121    | 0          | 0        | 0           | 100.00 % |
| `{hotstrings}/src/windows/engine/catalogue/distances.ahk`                       | 636     | 636    | 0          | 0        | 0           | 100.00 % |
| `{hotstrings}/src/windows/engine/dynamic/hotstrings.ahk`                        | 284     | 283    | 1          | 0        | 0           | 100.00 % |
| `{hotstrings}/src/windows/engine/expander/caret_word.ahk`                       | 132     | 132    | 0          | 0        | 0           | 100.00 % |
| `{hotstrings}/src/windows/engine/expander/insertion_output.ahk`                 | 155     | 154    | 1          | 0        | 0           | 100.00 % |
| `{hotstrings}/src/windows/engine/expander/insertion_policy.ahk`                 | 358     | 355    | 3          | 0        | 0           | 100.00 % |
| `{hotstrings}/src/windows/engine/expander/opportunity.ahk`                      | 299     | 291    | 8          | 0        | 0           | 100.00 % |
| `{hotstrings}/src/windows/engine/expander/reminder.ahk`                         | 257     | 256    | 1          | 0        | 0           | 100.00 % |
| `{hotstrings}/src/windows/engine/expander/sentence_language.ahk`                | 86      | 85     | 1          | 0        | 0           | 100.00 % |
| `{hotstrings}/src/windows/engine/expander/typed_word.ahk`                       | 294     | 294    | 0          | 0        | 0           | 100.00 % |
| `{hotstrings}/src/windows/engine/expander/uia_selection_worker.ahk`             | 1223    | 1197   | 26         | 0        | 0           | 100.00 % |
| `{hotstrings}/src/windows/engine/expander/uia_selection_worker_entry.ahk`       | 3       | 3      | 0          | 0        | 0           | 100.00 % |
| `{hotstrings}/src/windows/engine/matcher/action_entry.ahk`                      | 179     | 179    | 0          | 0        | 0           | 100.00 % |
| `{hotstrings}/src/windows/engine/matcher/backspace_steps.ahk`                   | 116     | 116    | 0          | 0        | 0           | 100.00 % |
| `{hotstrings}/src/windows/engine/matcher/builder.ahk`                           | 444     | 443    | 1          | 0        | 0           | 100.00 % |
| `{hotstrings}/src/windows/engine/matcher/cascade.ahk`                           | 130     | 130    | 0          | 0        | 0           | 100.00 % |
| `{hotstrings}/src/windows/engine/matcher/collisions.ahk`                        | 325     | 325    | 0          | 0        | 0           | 100.00 % |
| `{hotstrings}/src/windows/engine/matcher/count_policy.ahk`                      | 2       | 2      | 0          | 0        | 0           | 100.00 % |
| `{hotstrings}/src/windows/engine/matcher/engine.ahk`                            | 92      | 92     | 0          | 0        | 0           | 100.00 % |
| `{hotstrings}/src/windows/engine/matcher/injection_plan.ahk`                    | 129     | 129    | 0          | 0        | 0           | 100.00 % |
| `{hotstrings}/src/windows/engine/matcher/inline_completion.ahk`                 | 167     | 167    | 0          | 0        | 0           | 100.00 % |
| `{hotstrings}/src/windows/engine/matcher/live_toggle.ahk`                       | 9       | 9      | 0          | 0        | 0           | 100.00 % |
| `{hotstrings}/src/windows/engine/matcher/preview_switches.ahk`                  | 23      | 23     | 0          | 0        | 0           | 100.00 % |
| `{hotstrings}/src/windows/engine/template/api.ahk`                              | 135     | 129    | 6          | 0        | 0           | 100.00 % |
| `{hotstrings}/src/windows/engine/template/calc.ahk`                             | 433     | 418    | 15         | 0        | 0           | 100.00 % |
| `{hotstrings}/src/windows/engine/template/counters.ahk`                         | 110     | 108    | 2          | 0        | 0           | 100.00 % |
| `{hotstrings}/src/windows/engine/template/datetime.ahk`                         | 513     | 512    | 1          | 0        | 0           | 100.00 % |
| `{hotstrings}/src/windows/engine/template/draws.ahk`                            | 140     | 138    | 2          | 0        | 0           | 100.00 % |
| `{hotstrings}/src/windows/engine/template/executor.ahk`                         | 277     | 276    | 1          | 0        | 0           | 100.00 % |
| `{hotstrings}/src/windows/engine/template/expansion.ahk`                        | 474     | 468    | 6          | 0        | 0           | 100.00 % |
| `{hotstrings}/src/windows/engine/template/filters.ahk`                          | 362     | 359    | 3          | 0        | 0           | 100.00 % |
| `{hotstrings}/src/windows/engine/template/functions/casing.ahk`                 | 192     | 191    | 1          | 0        | 0           | 100.00 % |
| `{hotstrings}/src/windows/engine/template/functions/line_tools.ahk`             | 111     | 107    | 4          | 0        | 0           | 100.00 % |
| `{hotstrings}/src/windows/engine/template/functions/number_words.ahk`           | 405     | 405    | 0          | 0        | 0           | 100.00 % |
| `{hotstrings}/src/windows/engine/template/functions/numbers.ahk`                | 337     | 337    | 0          | 0        | 0           | 100.00 % |
| `{hotstrings}/src/windows/engine/template/functions/typography.ahk`             | 192     | 191    | 1          | 0        | 0           | 100.00 % |
| `{hotstrings}/src/windows/engine/template/generators.ahk`                       | 45      | 45     | 0          | 0        | 0           | 100.00 % |
| `{hotstrings}/src/windows/engine/template/keystrokes.ahk`                       | 92      | 92     | 0          | 0        | 0           | 100.00 % |
| `{hotstrings}/src/windows/engine/template/regex.ahk`                            | 775     | 763    | 12         | 0        | 0           | 100.00 % |
| `{hotstrings}/src/windows/engine/template/renderer.ahk`                         | 710     | 680    | 30         | 0        | 0           | 100.00 % |
| `{hotstrings}/src/windows/engine/template/results.ahk`                          | 205     | 203    | 2          | 0        | 0           | 100.00 % |
| `{hotstrings}/src/windows/engine/template/tag_parser.ahk`                       | 1218    | 1193   | 25         | 0        | 0           | 100.00 % |
| `{hotstrings}/src/windows/engine/template/util.ahk`                             | 283     | 281    | 2          | 0        | 0           | 100.00 % |
