<!-- docs/plans/restructure-final.md -->

# Restructure to 2.0: the scripted final steps

The maintainer asked on 2026-12-27 (21:35, Paris time) for clean code in 2.0. Everything goes in
packages, with one folder per system in each (`src/common`, `src/windows`,
`src/macos`, `src/linux`, `src/android`, `src/ios`, `src/web`). The common
folder holds the engine and the data, and the system folders hold only
adapters. This plan finishes
[restructure-by-product.md](restructure-by-product.md) sections 9.8, 9.9 and
9.12 and the TODO items « Runtime module roots through the module mount »,
« Rename `_shared` to `common`, before v2.0 » and « Discoverability » 2, 5
and 6.

Measured on `origin/dev` at `7d751e4b96` (2026-12-27).

## 1. Why every step is a script

About twenty sessions push branches at the same time. A rename made by hand
conflicts with all of them. Each step is therefore a command that runs on
any `dev` in minutes: `git mv`, rewrites derived from the tracked tree and
from committed data, then regeneration. The orchestrator replays it in a
short quiet window. The other sessions then rebase with
`git -c merge.directoryRenames=true -c merge.renameLimit=0 rebase origin/dev`,
followed by `node tools/dev/coordinator/backport-mount-edits.cjs` for any
edit made in a deleted copy (skill `coordinate-cloud-sessions`).

Every step follows the same rules:

1. **Prove it on a branch.** The step is proven on a branch from `dev` with
   `node tools/test/verify-change.cjs --range=origin/dev..HEAD` and the
   complete CI of the three operating systems. Nobody applies it to `dev`
   by hand.
2. **Replay it whole.** To replay a step, run its script on the dev of the
   day, commit the result and run the gates. A replay never
   cherry-picks an old result. A script that meets a case it does not
   know stops and names it. For example, a keep rule that matches nothing
   stops the run, and so does a file added under a moved folder that no
   rule takes.
3. **Keep the order.** The sections below are numbered in the order the
   steps land. Additive commits (marked _additive_) change no path and can
   land at any time, even while other sessions are busy.

## 2. Where things stand

The app tree holds 13,526 tracked files. The module mounts copy 2,040 of
them from packages:

| Folder of `apps/ergoptia/src` | Own files | Mount copies | What is left                                                                                                                              |
| ----------------------------- | --------: | -----------: | ----------------------------------------------------------------------------------------------------------------------------------------- |
| `_shared`                     |     2,425 |          949 | `tests` (1,625), `ui` (356), `core` (268), `settings`, `menu`, `diagnostics`, `platform`, `tray`, `onboarding`: the app's own code (9.13) |
| `windows`                     |     2,835 |          454 | `tests` (2,435), `core`, `platform`, `ai` (22), `hotstrings` (14), `metrics` (13), `layouts` (10)                                         |
| `macos`                       |     3,214 |          420 | `tests` (2,603), `launcher` (215), `core`, `ai` (44), `hotstrings` (18), `metrics` (12)                                                   |
| `linux`                       |     2,733 |          217 | `tests` (2,272), `core`, `platform`, `layouts` (38), `ai` (11)                                                                            |

Most features already have their code in their packages. What remains has
three parts. The copies themselves, which step 3 deletes. The tests, about
8,900 files, which step 6 moves. And the app's own folders, which stay in
the app (section 9.13) and get their final names in step 5.

## 3. Step (a): the drivers load modules from their package roots

The copies are there because each consumer reads a file at its old path.
Step 3 gives each consumer a resolver that reads the package instead. The
copies can then be deleted one module at a time. There are 268 mounts: 14
merge several sources, 103 sit inside another mount and 139 are single
files. A resolver is therefore a longest-prefix table, and each entry holds
an ordered list of sources, with file entries first. A single generator
writes that table from `mounts`, so the table and the copies can never
disagree.

### 3.1 The module roots table and the Lua resolver (_additive_, done)

Done on branch `restructure-final` (commit « resolve mounted Lua modules to
their package files »):

- **Table.** `tools/build/mounts/build-module-roots.cjs` turns the mounts below
  the shared, macOS and Linux trees (210 of them) into
  `{ergoptia.shared}/_generated/module_roots_data.lua`. Each entry is a
  path below its root, a kind (file or folder) and its ordered sources,
  longest path first. The command of `build-module-mounts.cjs` writes it
  from the same mounts, so the table and the copies cannot disagree.
- **Resolver.** `core/lifecycle/engine/module_roots.lua` in the common tree
  provides `file(repository, root, relative)`, `module_file(repository,
roots, name)` and `searcher(repository, roots)`. It uses `io.open` only, so
  it runs under LuaJIT, Lua 5.4 and Hammerspoon.
- **Proof.** The gate `test-module-roots.cjs` runs the real resolver under
  the host's Lua. All 1,007 mounted Lua files resolve, by path and by
  module name, to the exact source their copy came from, and the 6,325
  files the app tree owns resolve to nothing. A deliberately wrong source
  in the table fails it.
- **Not yet loaded.** No driver installs the searcher. The macOS and Linux
  bundles leave the resolver and its table out (`module-roots` group of
  each bundle manifest) until step 3.3 ships the packages they name.
- **Next, still in step 3.1.** Install the searcher _after_ the path
  searcher, so a driver's own file keeps its precedence once the copies
  are gone. It goes in `macos/init.lua`, `linux/ergopti_hotstrings.lua`,
  the two `tests/run.lua` and the 12 Linux child entry points, through
  `literal_module_loader.prepend`.

### 3.2 Data reads through the table (_additive_)

- **Lua.** `Paths.shared(rel)` on macOS and Linux asks `module_roots.file(rel)`
  first. That covers 156 call sites unchanged. The 17 mounted files that
  find their own root with `debug.getinfo` switch to `module_roots.file`.
- **Windows.** A new function, `SharedPath(rel)` in `core/fs`, is backed by
  `module_roots.ahk`. It replaces the 96 `_SharedDir . "\…"` sites. A
  bulk-edit script does it (skill `bulk-edit`), with a dry-run count
  before and after.
- **Proof.** The `ahk-suite`, `hs` and `linux` suites, `test-shared-root-resolvers.cjs`
  extended to the table, and a gate that refuses a new `_SharedDir . "\`
  concatenation.

### 3.3 Packages in the bundles (_additive_)

Each package's `src/{common,<os>}`, `catalog` and `_generated` folders are
added at their repository-relative paths, as the layout registry already
is:

- Windows: the `include` list of `tools/build/windows/windows_bundle_manifest.json`;
- macOS: the `external` list of `tools/build/macos/macos-bundle-manifest.json`;
- Linux: the `copy_tree` lines of `build-linux-driver.sh`, below `linux/`,
  because the 1.x updaters accept no other top-level folder (section 5).

On Linux, the `linux/` and `_shared/` whitelist of `bytecode_package.valid_relative`
and of `compile_bytecode.lua` grows to cover `linux/packages/`. The table
then gets one base per layout: the repository root in a checkout, `_BundleDir`
on Windows, `Contents/Resources` on macOS, and the driver root on Linux.
The bundle builder writes that base. A resolver never probes for it.

- **Proof.** The packaging lanes of the three CI runs: the bundle-content
  tests, the Linux package layout test and the macOS seal.

### 3.4 One module unmounted per commit (_replayable_)

- **Script.** `node tools/maintainer/unmount-module.cjs --module <id> [--apply]`.
  It does the following:
  1. it rewrites every AutoHotkey `#Include` that names a copy so that it
     names the package file. The relative path is computed, as
     `windows/tests/support/module_tests.ahk` already does for 1,948
     includes;
  2. it rewrites every literal that names a copy (tools, tests,
     documentation) through the pairs of `mountFiles()`;
  3. it removes the module's entries from `mounts` and deletes the copies;
  4. it rekeys the literal baselines;
  5. it runs `npm run gen` and stages exactly what it touched.

  A copy that is still read by a path the resolvers do not cover stops the
  script and names the reader.

- **Order.** Modules with no web page come first: `dictionary`,
  `clipboard`, `apps`, `gestures`, `tap-hold`, `keyboard`, `shortcuts`,
  `actions`, `workflows`, `updater`, `i18n`, `ai`, `metrics`, `hotstrings`,
  then `layouts`, `layout/editor`, `analyzer` and `optimizer`.
- **Open point.** The 138 includes from mounted `.ahk` files back into the
  app tree have no good answer yet. Rewritten as package-to-app hops, they
  would tie the packages to the app's layout. Inverting them into the app
  entry avoids that. The script lists them per module, and each module's
  commit resolves its own.
- **Web.** The `lab.ui` mounts (pages, `i18n.js`, `keyviz.css` and the two
  workers' `importScripts`) stay until the app assembles its tree at build
  time (9.12). No small runtime resolver exists for them on the three
  WebView hosts, and none could be checked from Linux.
  _Decided by the agent on 2026-12-27, to review by the maintainer._
- **Proof.** The full gates with `os_lanes=all` for each module.
- **Time to replay.** About 1 minute of script plus `npm run gen`, then the
  gates of the module's three drivers.

## 4. Step (b): the remaining package moves (_replayable_)

These moves use `node tools/maintainer/move-to-package.cjs <prepared folder>`,
whose prepared moves live in `tools/maintainer/package-moves/`. Once a
module is unmounted (step 3.4), its move takes a new flag, `--no-mount`:
the readers then follow the package through the resolvers, and nothing is
copied back. In order:

1. `gestures`: the leftovers, 2 to 3 files per driver;
2. `actions` and `workflows`;
3. `shortcuts`: the leftovers, 5 to 9 files per driver;
4. the driver halves of `tap-hold`;
5. the `ai`, `hotstrings`, `metrics`, `layouts` and `updater` leftovers;
6. part 2 of the app: `catalog/` (the menus and defaults), `module.json`
   and `package.json`, after which `ergoptia` leaves `legacy`.

Each move needs the branches that touch it to have landed first. The
`needs` field of `move.json` says which. Time to replay: about 1 minute
per move, plus its gates.

## 5. Step (c): the rename `_shared` → `common` (_replayable_, last before 2.0)

- **Script.**
  `node tools/maintainer/rename-folder.cjs --move=tools/maintainer/renames/shared-to-common.json [--report=<file>] [--apply]`
  ([its documentation](../tooling/rename-folder.md)). The apply
  runs on a clean tree and does the following:
  1. it runs `git mv` from `apps/ergoptia/src/_shared` to
     `apps/ergoptia/src/common`;
  2. it moves the `ergoptia.shared` anchor and records its old value in
     `former`;
  3. it rewrites each `_shared` token by rule: a path segment, a whole
     quoted literal, a placeholder, a name in a regular-expression
     alternation, a word of a comment, of prose or of a string. On the
     head of 2026-12-28 that is 6,981 files;
  4. it leaves code identifiers alone (75 of them, in 16 files, such as the
     Lua locals named `_shared`) and lists them;
  5. it reseals every sha256 pin of a file it rewrites (88 of them: the 12
     behavior receipts and the fixed source images of tests). It stops on a
     receipt already awaiting review;
  6. it renews the prints of the 7 French READMEs that were current, points
     the Markdown links of history files at the renamed folder (their prose
     stays as written), realigns the section banners whose title lost a
     letter, americanizes the rewritten lines, formats what it staged and
     writes the Claude skill mirror, as the commit hook and the generators
     would;
  7. it runs `npm run gen` (116 generators) and stages everything.

  Then the replay records what the checks read (`npm run record:check-scans`,
  about 25 minutes), adds `tools/data/check-scans.json` and commits.

- **The Linux exception.** The installed 1.x Linux updaters accept only a
  tarball whose top level is exactly `linux`, `_shared`, `bin` and `install.sh`
  (`packages/services/updater/src/linux/engine/installer.lua`). Every Linux
  package therefore keeps the common tree under the name `_shared`, until
  updates from 1.x are no longer supported.
  [shared-to-common.json](../../tools/maintainer/renames/shared-to-common.json)
  lists the files that describe the package tree, 15 of them, and in those
  files only the checkout path is renamed. It also lists 3 lines that name
  the package tree: the two package constants and the receipt rows of
  `start_at_login.sh`. A keep rule that matches nothing stops the run.
- **Prerequisite (_additive_, done).** Some Linux files serve both a
  checkout and a package. They now take the two names from
  `core/fs/engine/common_folder.lua` and the `common_folder.sh` beside it:
  `CHECKOUT` (`_shared`, and `common` after the rename) and `PACKAGE`
  (`_shared`). The files are the entry point, `core/fs/engine/paths.lua`,
  `core/ui/ui/webkit_host.lua`, the hotstring engine, `install.sh` and
  `install/launch.sh`. The rename then changes only `CHECKOUT`, and the
  rename gate checks both files. `install/ergopti-hotstrings` takes both
  names from there too.
- **Proof.**
  - A drill on the branch head: the apply, then the commit with every hook,
    then `verify-change` over that commit, which runs every gate because
    every file changes. After that, the full CI of the three operating
    systems with the packaging lanes.
  - An update from each published version to a package built from the
    branch. On Linux this goes through `tests/hardware/updater/run_updater_live.sh`.
    On macOS and Windows it goes through `macos-update-proof.yml` and the
    Windows upgrade drill.
- **Drills.** The first drills of 2026-12-28 left 44 JS checks and 26 Linux
  Lua files red, nearly all because a line named the checkout and the
  installed package at once. The move file now decides that token by token
  (`installed`), keeps the finished migration as written (`as-written`) and
  runs the builders whose products record a rewritten file (`builds`).

#### Replay on a newer `dev`

Everything below is a command, so nothing is merged by hand. On a branch
that holds the commits before the rename:

1. `git switch -C restructure-land origin/dev`, then cherry-pick the
   preparing commits with
   `bash tools/dev/coordinator/cherry-pick-list.sh <list>`. Leave out the
   commits that only record what the checks read, the ratchet baselines and
   the rename itself;
2. initialize the three shared-first ratchets again, because the new `dev`
   brings new files: delete the three baselines, then run
   `npm run test:adapter-only-folders -- --init`,
   `npm run test:cross-language-duplicates -- --init` and
   `npm run test:phone-setting-ids -- --init`, and commit;
3. `node tools/maintainer/rename-folder.cjs --move=tools/maintainer/renames/shared-to-common.json`
   plans only. When a keep rule matches nothing, `dev` moved the line: correct
   the rule before the next step;
4. the same command with `--apply` on the clean tree, then commit what it
   staged;
5. `npm run record:check-scans -- --moved-since=HEAD~1`, then commit
   `tools/data/check-scans.json`;
6. write the rename commit in the move file's `applied` field and commit;
7. `node ./tools/test/verify-change.cjs --range=origin/dev..HEAD`, then push.

#### Bring another branch over the rename

A branch that left before the rename runs one command, then merges the rest
of `dev` as usual:

```sh
bash tools/maintainer/renames/follow.sh <rename commit> tools/maintainer/renames/shared-to-common.json
```

Take the script from `origin/dev` when the branch does not hold it yet. It
merges the commit before the rename, where only the true conflicts of the
branch appear, applies the same rename to the result, then records the rename
commit as merged. The files the branch added under `_shared/` move with the
folder, and the old name inside them is rewritten by the same rules.
Finish with `npm run merge:check-scans`.

### 5.1 One reusable folder renamer (maintainer, 2026-12-28; _additive_)

Every script stays after it has run, so the repository can be rearranged
again, in any direction. Done on 2026-12-28: the rename tool became
`tools/maintainer/rename-folder.cjs`, which renames or moves any folder
named by an anchor or a path. Its arguments are the source, the target
and a keep file. Each move keeps its keep rules as data:
`tools/maintainer/renames/<move>.keep.json`, with the `_shared` → `common`
rules as the first file. The token rules, the hash-pin reseal, the
restamped translations, the history links and the post-edit fixes become
parameters of the old and new names.

- The tool sits beside `move-folder.cjs` (a folder whose readers follow
  the manifest) and `move-to-package.cjs` (code into a package, behind a
  mount). `tools/maintainer/README.md` says which of the three to use, and
  so does skill `bulk-edit`, or a new skill `move-paths`.
- Its test runs on planted trees: a small checkout with a shared folder, a
  Linux package tree, a pinned file, a French README and a history file.
  It therefore never depends on the live tree and never rots once the
  rename has landed.
- The drill moves into the repository as
  `tools/maintainer/rename-folder-drill.sh` (scratch worktree, apply,
  commit with hooks, check-scans record, the gates of the commit).

### 5.1b The structure-plan tools stay (maintainer, 2026-12-28)

`tools/audit/structure/` (`plan.cjs`, `rules.cjs`, `edits.cjs`,
`apply-step.cjs`, `run-phase2.cjs`, `repin.cjs`, `census.cjs`) are kept for
a later rearrangement, never retired. They mix the rules of the 2026-11
migration (`_shared/lua` becoming `_shared`, `_shared/modules` scattering,
the S00 and S01 steps) with reads of today's tree. They are fixed function
by function:

1. each rule of that migration moves out as data, in one rule file of that
   migration next to its plan under `docs/design/structure-plan/`, where
   the history keeps it as written;
2. the tools name today's trees through the manifest (`ergoptia.shared` and
   the drivers' anchors) and apply a migration's rule file, so they stay
   generic over the tree of the day;
3. their tests (`test-structure-path-forms`, `test-structure-repin`,
   `test-structure-run-phase2`, `test-structure-shared-root-switch`) run on
   planted trees with the 2026-11 rule file.

The rename then leaves the rule file as written and needs no keep rule for
these tools.

### 5.2 No repository path written in code (maintainer, 2026-12-28)

Every repository path comes from one file, `manifest/paths.json`, and its
anchors. Every package and every app reads it through one reader per
language.

What exists on 2026-12-28:

- the readers generated by `codegen-repo-paths.cjs`: JavaScript
  (`tools/lib/repo-paths.cjs`), Python, shell (`paths.env`), Lua (in the
  shared tree) and AutoHotkey;
- the workflow path filters, generated from the manifest;
- the literal ratchet, `test-repo-path-literals.cjs`, which only shrinks:
  9,494 literals in 2,162 files on `7d751e4b96` (slash 8,089, hop 913,
  piecewise 453, backslash 39).

The order:

1. **Readers first (_additive_).** Generate readers for Swift (the macOS
   launcher), Java and Kotlin (Android) and Go (the native HTTP client and
   the relay), each with a test that reads one anchor. The CI workflows
   take their paths from `paths.env` through one setup step.
2. **Literals language by language**, the ratchet lowered in each commit,
   as scripted rewrites (skill `bulk-edit`): tools and tests (JavaScript,
   then Python), then the workflows, then shell, then Lua, AutoHotkey,
   Swift, Java and Go. The relative hops follow each language's reader. A
   frozen contract (`remote_contracts`, a pasted install command) keeps its
   literal with its reason in the manifest, which is the one allowed place.
3. **The hard gate.** Once the baseline is empty,
   `test-repo-path-literals.cjs` refuses any literal, and the baseline file
   is removed.

The rename of step 5 then changes only the manifest and the generated
readers. Until step 2 is over, it rewrites the literals left.

## 6. Step (d): colocated tests and one `module.json` per module (_replayable_)

- A driver's tests of a module go to `packages/<group>/<module>/tests/<os>/{unit,integration,e2e}/`.
  The rule of `tools/lib/drivers/driver-tests.cjs` already covers the nine
  modules moved on 2026-12-25. The app's own tests go to
  `apps/ergoptia/tests/<os>/…`, and the shared test tables to
  `tests/common/unit/*.cases.json`.
- **Script.** It extends `move-to-package.cjs` with a test plan per module.
  It reuses the `tests/unit/<module>/…` names of the runners and the
  `--files` lists, so the timings, groups and CI shards stay valid. What
  another script starts by path (PowerShell, Python, fixtures) stays where
  it is until its starter takes the path from the manifest.
- **Proof.** `test-js-feature-inventory.cjs`, `test-verify-change-features.cjs`,
  the complete driver suites and `test-module-structure.cjs` with a
  shorter `legacy` list.

## 6b. What does not land with the rename (2026-12-29)

The rename lands alone and first, because about fifteen branches wait
behind it. Each move below stays to do, on a second branch, for its reason:

| Move                                                           | Why not in the same landing                                                                                                                                      |
| -------------------------------------------------------------- | ---------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| Loaders and data reads through the module roots (3.1, 3.2)     | It changes which file each installed driver loads. The bundles hold no package before 3.3, so it cannot be switched on alone.                                    |
| Packages in the bundles (3.3)                                  | The Windows executable, the macOS seal and the updates from each published version must be proven on those systems.                                              |
| Mount copies deleted, one module per commit (3.4)              | It needs 3.3. The 138 includes from packages back into the app and the web pages of the three WebView hosts have no answer yet.                                  |
| Prepared package moves (4)                                     | Done: all are on `dev`. The views and menu rows left in the app's feature folders belong to the app (structure plan, section 9.13).                              |
| The app's own `catalog/`, `module.json`, `package.json` (4)    | The menus and defaults have readers in five languages by path, and the bundles list them; it follows 5.2, which gives each language its reader.                  |
| Tests beside each module (6)                                   | About 8,900 files, whose folders also name the CI shards and the recorded durations. A landing of that size would hide a fault of the rename.                    |
| The structure tools read rule files (5.1b)                     | Kept and working after the rename: the move file keeps their finished edits as written. Turning each rule into data changes no path, so it can land at any time. |
| `tools/build`, `tools/diagnostics` and `tools/test` by folders | The maintainer put it after the mutation campaign, whose configurations name these files.                                                                        |
| Frozen Linux layout folder (`xkb_installation`)                | The pasted install command already published reads it at this path; it stays until that contract ends (`remote_contracts`).                                      |
| `_shared` inside the Linux packages                            | Every installed 1.x updater refuses an archive without a top-level `_shared` folder; it stays until updates from 1.x end.                                        |

## 7. The Rust core

The Rust core session creates `packages/core/ergopti-core`. The two
sessions are settling where it lives in the final shape. The proposal is
the module template, with the crate in `src/common/` and the per-OS
bindings in `src/<os>/`. The scripts of this plan never write under
`packages/core/`.
