# Mutation lot: outside_lots_drivers

The hand-written driver sources no other lot held. Rules: [README.md](README.md).

## How the files were found

Every tracked `.lua`, `.ahk`, `.go`, `.sh` and `.ps1` was compared, on 30 December, with the `mutate` patterns of all
configurations of `dev` (`d7adde5593`) and of the 48 `mutation/*-fin` branches of GitHub, read by `readConfig`. Equal
contents count once, and a path is followed through the renames of `manifest/paths.json`.

| Source                                                            | Lane    | Mutants |
| ----------------------------------------------------------------- | ------- | ------: |
| `core/fs/adapters/ledger_scrub.lua` of macOS                      | macos   |      54 |
| `vendor/{karabiner-elements,remap-runtime}/manifest.lua` of macOS | macos   |      34 |
| `packages/core/ergopti-core/src/linux/index.lua`                  | linux   |      25 |
| `packages/core/ergopti-core/src/windows/index.ahk`                | windows |      59 |
| `tools/mutation/go/{main,module,operators,weave}.go`              | go      |     568 |

## Measure

**100 % over 740 mutants**, equivalents judged, from an empty cache on 30 December: 722 killed, 6 timeouts, 1 equivalent,
11 invalid, no survivor and no stale entry. A second reader refuted three other equivalents, now killed by a test. Every line of these files is run by a test; `go test -cover` gives 100 % of the statements of
`tools/mutation/go`, which had 86.6 %.

```sh
node tools/mutation/run.cjs tools/mutation/modules/outside_lots_drivers.mutation.json --check-equivalents
```

The Go lane measures its own lister: `tools/mutation/go` is a module as any other, and its tests stand beside it.
`js-go-mutation` runs them.

## Repaired in the lister

A module without a test, or one that uses none of `os`, `strconv` and `sync`, stopped the lane with « could not import
os »: the woven switch imports these packages, and only those of the module were listed.

## Not to be mutated: written by a generator

- `learned.ahk` and `learned_addresses.ahk` (`codegen-learned.cjs`, from `learned.lua`, which `settings` holds). They
  belong to the word engine that moves to Rust.
- `startup_tray_projection.ahk` (the canonical menu generator) and `repo_paths.lua` (`codegen-repo-paths.cjs`).
- The 43 files of `apps/ergoptia/src/windows/_generated`, the 13 of the macOS and Linux `_generated` folders,
  `module_roots_data.lua`, the three of `menu/engine/_generated`, `retry_generated.lua` and
  `vendor/ergopti_user_hotstrings.ahk`.
- In `apps/ergoptia/src/common`: `tables_data`, `linux_app_identities_data`, `secure_apps_data`, `unicode_case/data`,
  `function_words_data`, `insertion_policy_data`, `personal_info/defaults`, `queries`, `row_format_data`,
  `hotstring_family_data`, `roi_case`, `roi_policy_core`, `tokens_data`, `vault_data`, `studio_ngrams_contract`,
  `manifest_data`, `value_schema_data`, `brightness_actions_data`, `slot_roles_data`, `catalogue_data` and
  `sequences_data`.
- The nine former layouts below `packages/layout/layouts/docs/history`, and three small shell files.

Left alone too, written by others: `ComVar.ahk`, `Promise.ahk`, `UIA.ahk`, `WebView2.ahk` and `hs_asm`.

## Still in no lot

- **21 shipped shell scripts, 8,429 lines**: the Linux `install.sh` and `uninstall.sh`, the installers of the AI servers
  of macOS, App Cloner and Encryptor, `release_stage.sh`, the xkb installer. The shell lane can measure them.
- **27 shipped PowerShell scripts, 6,611 lines**: Ollama, the updater, the crash and network workers, the keyboard
  layout installer, the video recorder. No lane reads PowerShell.
- Not shipped: the Lua of `tools/diagnostics`, `tools/coverage`, `tools/build`, `tools/codegen/layouts` and
  `tools/prototypes`, and `coverage.lua`, `failfast.lua` and `loads.lua` of `tools/mutation`.

## Nothing here to try on a real machine

The two adapters of the shared core are tested over a scripted core, and no driver calls them yet. `run-bindings.sh`
replays the real library; it was not run here.
