<!-- docs/tooling/split-folder.md -->

# Splitting a crowded folder

A folder keeps 2 to 20 entries (2 to 40 for tests), so a newcomer finds a tool
in under a minute. [move-folder](move-folder.md) moves a whole folder that has an
id in `manifest/paths.json`. `split-folder` sorts the content of one: the folder
keeps its id and its place, and its files go to named subfolders.

## Command

```sh
npm run split:folder -- --map docs/design/structure-plan/tool-folder-moves.tsv            # dry run
npm run split:folder -- --map docs/design/structure-plan/tool-folder-moves.tsv --apply
```

[replay-moves](replay-moves.md) runs it from a list of moves, with what else a move
must carry. [tool-folder-moves.tsv](../design/structure-plan/tool-folder-moves.tsv) holds
every split so far, one `old path<TAB>new path` per line. An old path may hold
one `*` in its last segment, or be a whole folder (`old/**`); its new side is then
a folder ending in `/`.

`--apply` moves each file with `git mv`, then rewrites every reference to it:
repository paths, `{tools.lint}/…` templates, `rel('tools.lint', …)` calls,
`../` chains, `path.join(__dirname, …)` and Python `parents[n]`. It ends with
the names still written without their new folder, for a person to read: a script
may build a path from one.

Only the renames are staged. Commit them alone, so Git follows each file at
100 %: the pre-commit hook asks for no unstaged edit in a staged or generated file,
so restore those first, then run the command again to get them back. Then run
`npm run gen`, format, and commit the rewrites (`--touched <file>` lists them). A line about the past keeps its old path with
the `move-folder: history` comment.

## A branch started before the split

Rebase or merge as usual: Git follows the renames. Then run the same command
with `--apply` again. It moves the files the branch added at old places (the `*`
rows give their folder) and rewrites what the branch still names by its old path.
It changes nothing when there is nothing left to do. A new file no row places
stays where it is, with its references right.

## After any range that moved files

A range that moved whole folders or packages has no map: Git's own renames are one.

```sh
npm run split:folder -- --range <base>..<tip> --apply
```

A file the branch added goes where its neighbors went, by the deepest folder that
moved. When they went to several folders, or when the place is taken, it stays and
is listed. The references are rewritten as with a map.

A path in a generated file or a report that leads to no tracked file is left as it
is: the script that writes it means another folder. Read the list the command ends
with; it also names each pattern (`tools/ci/*.cjs`) over a folder the moves emptied.
