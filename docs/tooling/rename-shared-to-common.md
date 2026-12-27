<!-- docs/tooling/rename-shared-to-common.md -->

# Renaming `_shared` to `common`

The app's shared folder, `apps/ergoptia/src/_shared`, becomes
`apps/ergoptia/src/common` in a single change, and one command makes it.
The command is replayed on the dev of the day in a quiet window
([restructure-final.md](../plans/restructure-final.md) section 5). Nobody
makes this change by hand.

## Command

```sh
node tools/maintainer/rename-shared-to-common.cjs                       # dry run, summary
node tools/maintainer/rename-shared-to-common.cjs --report=/tmp/r.json  # every file and identifier
node tools/maintainer/rename-shared-to-common.cjs --apply               # on a clean tree
```

`--apply` does the following:

1. it moves the folder with `git mv`;
2. it moves the `ergoptia.shared` anchor and records its old value in `former`;
3. it rewrites every tracked text file outside the manifest's `history`
   globs and the `move-folder: history` markers;
4. it runs `npm run gen`;
5. it stages the result and commits nothing.

The tests under `tools/test/test-rename-shared-to-common.cjs` hold every
rule below.

## What is renamed

The script renames a `_shared` token when it is one of the following:

- a path segment (beside `/` or `\`);
- a whole quoted literal (`'_shared'`);
- a `<_shared>` placeholder;
- a folder name in a regular-expression alternation (`(linux|_shared)`);
- a word of a comment, of Markdown or of a string.

It leaves code identifiers as written, such as the Lua locals named
`_shared`, and the report lists them. A token is never part of a longer
name: `test_shared_bubble` and `_shared_status` are not tokens.

## What keeps `_shared`

Every Linux package keeps the common tree under the name `_shared`. The
installed 1.x updaters accept only a tarball whose top level is exactly
`linux`, `_shared`, `bin` and `install.sh`, and they probe
`_shared/build_stamp.txt`.

`tools/maintainer/rename-shared-to-common.keep.json` lists the files that
describe that package tree, each with its reason. In those files, only the
checkout path `src/_shared` is renamed. Some files serve both a checkout
and a package, such as `install.sh`, `launch.sh` and `paths.lua`. Those
take the name of the common tree from one constant, which is the rename's
prerequisite.

A keep rule that matches nothing stops the run. Update the list when dev
moves.
