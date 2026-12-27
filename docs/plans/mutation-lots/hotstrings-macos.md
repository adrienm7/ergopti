# Mutation lot hotstrings-macos: handover

Branch `mutation/hotstrings-macos-end`. Scope: `{hotstrings}/src/macos` and
`{ergoptia.macos}/hotstrings/ui`. Lane `macos`, configuration
`tools/mutation/modules/hotstrings-macos.mutation.json`, which now also selects the
package tests.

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
