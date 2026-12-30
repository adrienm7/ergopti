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

One step is one commit. `tools/maintainer/renames/app-names.sh` takes them all,
the launcher's excepted, each with its generators, its formatters and its
commit. It starts from a clean checkout and can be run again. After it:

1. `npm run record:check-scans`, in a commit of its own when it changes
   something. Each step already carries the record over
   (`renames/carry-check-record.cjs`): a check whose script only took the new
   names reads the same files. What is left to observe was stale before;
2. `tools/dev/install-cloud-host.sh` before the Windows suite under Wine: the
   caches of the test hosts change folder;
3. the gates of `verify-change`.

It stops when a step finds something the second time: that name is in a
generated file and its source has another rule, so correct the rule first.

The counts of `test-product-name-literals.cjs` are written again in each commit
(maintainer decision, 30 December 2026): the gate counts the application's own
name but not « Ergopti », so each renamed place enters them for the first time.

## Steps

| Step          | What it renames                                                      |
| ------------- | -------------------------------------------------------------------- |
| `text`        | comments, documentation, log lines and window titles                 |
| `images`      | the application's pictures and the names of new screenshots          |
| `identifiers` | functions, classes, variables and temporary names inside one version |
| `environment` | the variables of the builds, the tests and CI                        |
| `launcher`    | the Swift module of the macOS launcher, with its two folders         |

### Edits

Some edits belong to the same commit as a step, because the command cannot read
what code builds or compares: a filter on the prefix `ERGOPTI_`, which some
names keep, or a test that builds a log line from the former name. They are in
the `edits` of the step, in the rules file, and the command makes them. An edit
whose text is found neither before nor after stops the run: the file changed, so
write the edit again.

### Pictures

A picture of the layout keeps the layout's name. The pictures of the application
move to its name, and `media/ergopti_plus/` still answers on the site: a static
host cannot redirect a picture, so the `public` map of `manifest/paths.json`
publishes the folder at both addresses. `test-site-public-map.cjs` holds the list
of the former ones. Screenshots saved before keep their name on the user's disk.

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
