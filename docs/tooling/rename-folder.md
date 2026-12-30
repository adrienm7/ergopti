<!-- docs/tooling/rename-folder.md -->

# Renaming a folder that code still names

The repository has three tools that move folders. Each is kept after it has
run, so the repository can be rearranged again in any direction.

| Tool                              | Use it when                                                                                                                    |
| --------------------------------- | ------------------------------------------------------------------------------------------------------------------------------ |
| [move-folder.cjs](move-folder.md) | every reader of the folder follows `manifest/paths.json`: the move is a `git mv`, a manifest change and a literal rewrite      |
| `move-to-package.cjs`             | code moves into a package and a module mount keeps it at its old place (restructure plan section 9.12)                         |
| `rename-folder.cjs` (this page)   | code in every language still spells the folder's name, such as `_shared`: each occurrence is renamed by rule, as data per move |

## Command

```sh
node tools/maintainer/rename-folder.cjs --move=tools/maintainer/renames/shared-to-common.json                       # dry run
node tools/maintainer/rename-folder.cjs --move=tools/maintainer/renames/shared-to-common.json --report=/tmp/r.json  # details
node tools/maintainer/rename-folder.cjs --move=tools/maintainer/renames/shared-to-common.json --apply               # clean tree
```

A move file of `tools/maintainer/renames/` names the path id whose last
folder is renamed and the new name. It also holds the review receipts, the
files about the move and the keep rules; its
[README](../../tools/maintainer/renames/README.md) describes each field.
`--apply` does the following:

1. it runs `git mv` of the folder;
2. it moves the anchor and records its old value in `former`;
3. it rewrites every tracked text file outside the manifest's `history`
   globs and the `move-folder: history` markers;
4. it reseals every sha256 pin of a file it rewrote, and stops on a review
   receipt already awaiting review;
5. it computes again every pin derived from several files, such as a
   fingerprint of sources, and runs the builders the move names;
6. it renews the prints of the French READMEs that were current;
7. it points the Markdown links of history files at the new folder;
8. it realigns section banners, americanizes the rewritten lines, formats
   what it staged and writes the Claude skill mirror;
9. it runs `npm run gen`;
10. it stages the result and commits nothing.

Then record what the checks read (`npm run record:check-scans`), commit,
and write the commit in the move file's `applied` field. The tool then
refuses to run the move again.

## What is renamed

An occurrence of the old name is renamed when it is one of the following:

- a path segment (beside `/` or `\`);
- a whole quoted literal (`'_shared'`);
- a `<_shared>` placeholder;
- a folder name in a regular-expression alternation (`(linux|_shared)`);
- a word of a comment, of Markdown or of a string.

Code identifiers stay as written, such as the Lua locals named `_shared`,
and the report lists them. A token is never part of a longer name:
`test_shared_bubble` and `_shared_status` are not tokens.
`tools/lib/text/name-tokens.cjs` holds these rules.

## What keeps the old name

Each rule of a move's `keep` list carries its reason:

- A `line` rule keeps the lines its pattern matches.
- A `package-tree` rule names a file that describes an installed package
  (a builder or an updater). There, only the checkout path is renamed. For
  `_shared` → `common`, every Linux package keeps `_shared`, because the
  installed 1.x updaters accept only a tarball whose top level is exactly
  `linux`, `_shared`, `bin` and `install.sh`.
- A `package-tests` rule names a test that stages a package beside the
  checkout. It also renames what the test reaches as the sibling of a
  driver root.
- An `as-written` rule keeps a whole file, such as the edits of a move that
  is over.

The `installed` patterns of a move apply to every file. They describe what
stands before the name when it is the tree of an installed package
(`/usr/lib/ergopti/`), so a line may name both the checkout and the package.

A keep rule that matches nothing stops the run, so the data cannot rot
while dev moves.

## Drill

`tools/maintainer/renames/drill.sh <base> <move file>` rehearses a move in
a scratch worktree, without touching the checkout. It does the following:

1. it applies the move;
2. it commits with every hook;
3. it records what the checks read;
4. it runs `verify-change` over that commit, which runs every gate because
   every file changes.

## A branch made before the move

`tools/maintainer/renames/follow.sh <rename commit> <move file>` brings it
over: it merges the commit before the rename, applies the same rename to the
result, then records the rename commit as merged. The files the branch added
in the folder move too.

`tools/test/test-rename-folder.cjs` tests the tool on a planted checkout,
then plans every pending move on the live tree.
