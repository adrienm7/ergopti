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

### 3.1 The module roots table and the Lua searcher (_additive_)

- **Script.** A new generator, `tools/build/build-module-roots.cjs`, run by
  the registry, writes two files from `mounts`.
  - `apps/ergoptia/src/<driver>/_generated/module_roots_data.lua` lists the
    dotted prefixes and the files, longest first. Paths are relative to the
    repository root.
  - `apps/ergoptia/src/windows/_generated/module_roots.ahk` is the same
    table as an AutoHotkey Map, for the data reads of step 3.2.
- **Code.** A new module, `core/lifecycle/engine/module_roots.lua` in the
  common tree, provides `searcher(name)` and `file(relative)`. Its model is
  the package test searcher in `_shared/tests/lua/core_lifecycle/driver_tests.lua`.
  The searcher goes at index 2 in these places:
  - `macos/init.lua` and `linux/ergopti_hotstrings.lua`;
  - the two `tests/run.lua`;
  - the 12 Linux child entry points, through the existing
    `literal_module_loader.prepend` route.
- **Proof.** A new gate, `test-module-roots.cjs`, requires every mounted Lua
  module through the searcher and checks that it loads the package file
  byte for byte. The copies still exist at this step, so a wrong entry
  shows up as a different file, not as a missing one. The `hs` and `linux`
  suites must stay green.
- **Time to replay.** None: these are code commits that land like any
  other.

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

- Windows: the `include` list of `tools/build/windows_bundle_manifest.json`;
- macOS: the `external` list of `tools/build/macos-bundle-manifest.json`;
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
  `node tools/maintainer/rename-shared-to-common.cjs [--report=<file>] [--apply]`
  ([its documentation](../tooling/rename-shared-to-common.md)). It does the
  following:
  1. it runs `git mv` from `apps/ergoptia/src/_shared` to
     `apps/ergoptia/src/common`;
  2. it moves the `ergoptia.shared` anchor and records its old value in
     `former`;
  3. it rewrites each `_shared` token by rule: a path segment, a whole
     quoted literal, a placeholder, a name in a regular-expression
     alternation, a word of a comment, of prose or of a string;
  4. it leaves code identifiers alone (75 of them, in 16 files, such as the
     Lua locals named `_shared`) and lists them;
  5. it runs `npm run gen` and stages everything.

  The dry run takes 1.8 s and rewrites 6,977 files.

- **The Linux exception.** The installed 1.x Linux updaters accept only a
  tarball whose top level is exactly `linux`, `_shared`, `bin` and `install.sh`
  (`packages/services/updater/src/linux/engine/installer.lua`). Every Linux
  package therefore keeps the common tree under the name `_shared`, until
  updates from 1.x are no longer supported.
  [rename-shared-to-common.keep.json](../../tools/maintainer/rename-shared-to-common.keep.json)
  lists the files that describe the package tree, 15 of them. In those
  files, only the checkout path `src/_shared` is renamed.
- **Prerequisite (_additive_).** Some Linux files serve both a checkout and
  a package: `install.sh`, `install/launch.sh`, `install/start_at_login.sh`,
  `ergopti_hotstrings.lua`, `core/fs/engine/paths.lua`,
  `core/ui/ui/webkit_host.lua` and `hotstrings/engine/engine.lua`. In those
  files, the name of the common tree must come from one place. It is one
  Lua module with two constants: `CHECKOUT` (`_shared`, and `common` after
  the rename) and `PACKAGE` (`_shared`). The shell scripts read one sourced
  file, `install/common_folder.sh`. The rename then changes only `CHECKOUT`.
- **Proof.**
  - `--all` on the branch, then the full CI of the three operating systems
    with the packaging lanes.
  - An update from each published version to a package built from the
    branch. On Linux this goes through `tests/hardware/updater/run_updater_live.sh`.
    On macOS and Windows it goes through `macos-update-proof.yml` and the
    Windows upgrade drill.
- **Time to replay.** About 2 minutes for the script and `npm run gen`.
  The gates take longer: every file changes, so `verify-change` runs
  everything.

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

## 7. The Rust core

The Rust core session creates `packages/core/ergopti-core`. The two
sessions are settling where it lives in the final shape. The proposal is
the module template, with the crate in `src/common/` and the per-OS
bindings in `src/<os>/`. The scripts of this plan never write under
`packages/core/`.
