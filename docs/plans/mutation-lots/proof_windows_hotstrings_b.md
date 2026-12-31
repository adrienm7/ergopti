# Mutation lot: proof_windows_hotstrings_b

The templates and the expander of the Windows hotstrings, measured again from an empty cache, since the kills of the
finished lots had not each been confirmed in a fresh process. Rules: [README.md](README.md); history of the files:
[hotstrings-windows.md](hotstrings-windows.md).

## Result (31 December, 20:45 Paris)

**100 % of 11,813 mutants, none left:** 11,435 killed, 100 stopped for their time, 271 equivalent, 7 invalid.

| Files, below `packages/features/hotstrings/src/windows/engine`                       | Mutants | Killed | Timeouts | Equivalent | Invalid |
| ------------------------------------------------------------------------------------ | ------: | -----: | -------: | ---------: | ------: |
| `expander`, but the selection worker                                                 |   2,809 |  2,679 |       18 |        107 |       5 |
| `expander/uia_selection_worker*`                                                     |   1,228 |  1,201 |        0 |         26 |       1 |
| `template`: executor, expansion, renderer, keystrokes, sources, api, results, parser |   3,512 |  3,414 |       16 |         81 |       1 |
| `template`: calc, counters, datetime, draws, filters, generators, regex, util        |   2,704 |  2,618 |       45 |         41 |       0 |
| `template/functions`                                                                 |   1,560 |  1,524 |       21 |         15 |       0 |

Command, one run for each row, with every equivalent judged:

`node tools/mutation/run.cjs tools/mutation/modules/hotstrings-windows.mutation.json --file=<glob> --rejudge-unnamed --check-equivalents --workers=4`

- **One equivalent fell:** `template/sources.ahk`, `!IsSet(UIA)` to `(false)`. A test of `test_driver_sources.ahk` (« {url} reads the
  address of the browser in front ») kills it. Its entry is removed from both configurations.
- **26 kills name no single test:** the mutant ends the script before a test can report (a constant of the selection worker or a
  table of the insertion policy that cannot be built, for most). Each was red twice with the mutant and passed without it.
- **No shipped line changed, nor any test of these files.** The push needed two repairs of other tests that `integration-23` already
  holds: the fixed cycles of a deferred menu under Wine, and the descriptors of the Linux Encryptor.

## Tests that judge nothing on this host

They are red under Wine without any mutant, so they killed none. The reason was not looked for; they are to run on a real Windows:

- the native Unicode output: 5 tests of `test_engine_main.ahk`, 2 of `test_terminal_hotstring_transaction_owner.ahk`, 5 of
  `test_char_admission.ahk`;
- the real keyboard layouts: `test_star_slot.ahk` (neutral US and French), `test_magic_key_rules.ahk` (French AZERTY);
- `test_file_controls.ahk` (real junction cycles), 2 of `test_wrap_selection_action.ahk` (title transform of a gesture);
- `test_catalogue.ahk` of the layouts (the Git check of a source run);
- `test_caret_follow.ahk` (« the subscription outlives a worker and ends once ») was red in one run of the five only: it is
  unstable here.
