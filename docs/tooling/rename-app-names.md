<!-- docs/tooling/rename-app-names.md -->

# Giving the application its own name

The layout is Ergopti, the application is Ergoptia (maintainer decisions,
December 2026). The tree was written when both had one name.
`tools/audit/product-name-occurrences.cjs` says what each « Ergopti » means,
and `tools/maintainer/rename-app-names.cjs` renames those that mean the
application. Nobody makes this change by hand.

## Commands

```sh
node tools/audit/product-name-occurrences.cjs                    # the counts by class
node tools/audit/product-name-occurrences.cjs --list app         # every place of one class
node tools/maintainer/rename-app-names.cjs --verbose             # dry run, every name held back
node tools/maintainer/rename-app-names.cjs --step=text --apply   # one step
```

One step is one commit. After each step:

1. run `npm run gen`, `npm run build:layouts-index`, `npm run sync:agent-skills`,
   then `npm run format`;
2. run the same step again without `--apply`: it must find nothing. A name that
   comes back is in a generated file, and its source has another rule: correct
   the rule first;
3. run the gates of `verify-change`, then commit with the printed subject.

## Steps

| Step          | What it renames                                                      |
| ------------- | -------------------------------------------------------------------- |
| `text`        | comments, documentation, log lines and window titles                 |
| `identifiers` | functions, classes, variables and temporary names inside one version |
| `environment` | the variables of the builds, the tests and CI                        |
| `launcher`    | the Swift module of the macOS launcher, with its two folders         |

### Edits by hand

Some edits belong to the same commit as a step, because the command cannot read
what code builds or compares:

- `text`: three tests of `packages/features/keyboard/tests/macos/unit/engine/`
  build the expected log lines from the former name. `test_helper_refusals.lua`,
  `test_ke_variables_refusals.lua` and `test_rule_removal_publication.lua` take
  `Identifiers.app.name` there; the marker written in `karabiner.json` stays.
- `identifiers`: `ergoptia_pid…` contains « a_pid », which
  `test_driver_pid_single_source.ahk` looks for in every letter case. Make it
  look for the whole word: `RegExMatch(…, "i)\bA_Pid\b")`.
- `identifiers`: the caches of the test hosts change folder, so run
  `tools/dev/install-cloud-host.sh` again before the Windows suite under Wine.
- `environment`: some names keep `ERGOPTI_`, so a reader that filters on the
  prefix must accept both (`^ERGOPTIA?_`):
  - `main.swift` of the launcher, which lists the variables in the log;
  - `tools/diagnostics/macos_cold_bootstrap.py`;
  - `tools/lib/product/shell-identifiers.cjs`;
  - the tests `linux-launch-installation.cjs`,
    `test-linux-native-module-admission.cjs`, `test-macos-bundle-layout.cjs`,
    `identifiers.test.cjs`, `literal_loader_probe.lua`,
    `compositor_focus_native.lua`, `test_boot_journal.lua` and
    `test_bundled_apps_mutation.lua`.

- every step: `npm run record:check-scans`, for the files whose place or text a
  check reads; and the baseline of `test-product-name-literals.cjs`, which counts
  the application's own name but not « Ergopti », so each renamed place enters
  its count for the first time. That recount needs the maintainer's word.

### The launcher step needs a Mac

Run it alone, last, where Swift builds. The paths and the bytes of its sources
are pinned by approvals of native runs
(`tools/diagnostics/fixtures/number-row-current-test/`) and by the builder of the
owned runtime (`owned_runtime_product_build.py`), so those runs must be made
again. By hand, in the same commit: one more pair in `STRUCTURE_MOVE_INVERSE` of
`macos_native_http_receiving_facts_test.py`, from the new first line of
`ManagedHTTPWorker.swift` to the former one, and the paths of the two folders in
the baselines of `tools/lint/baselines/`.

The `environment` step prints the prefixes that code completes at run time
(`ERGOPTI_`, `ERGOPTI_OLLAMA_`): check that this list is still complete.

## What stays

Every rule with a `defer` protects an installed version or a user's machine:
settings, folders, registry and keychain entries, services, committed binaries,
messages between two versions. Its reason is in
`tools/audit/product-name-occurrences.rules.json`. Such a name changes only with
a migration and its test, never with this command.

The command also holds a name back, and prints it, when:

- another place keeps it, so one half would no longer find the other;
- a tracked file carries it;
- its new name already means something else in one of its files;
- a pattern spells it with an escaped dash;
- another place reads the same quoted text as something else (a title and its
  test): correct the rule of one of them;
- shipped code writes it between quotes and no one reviewed it.

For the last case, read each place. When the name never leaves the running
version, add it to `reviewed_literals`. When it reaches a file, a service, the
registry or another version, add it to a rule with a `defer`.
