<!-- tools/maintainer/renames/README.md -->

# Folder renames

Each file here describes one rename that
[rename-folder.cjs](../rename-folder.cjs) applies. The move is data, so the
tool stays generic and the same command replays a move on any later dev
([rename-folder.md](../../../docs/tooling/rename-folder.md)).

A move file holds:

- `anchor`: the path id of `manifest/paths.json` whose last folder is renamed;
- `to`: the new name of that folder;
- `receipts`: the review receipts that pin whole files by sha256;
- `builds`: the builders whose committed product records a file the move
  rewrites, run before the generators;
- `installed`: what stands before the name when it names the tree of an
  installed package, in any file. Each token is decided alone, because one
  line can name the checkout and the package;
- `describes`: the files about the move itself, never rewritten;
- `keep`: the lines and files that keep the old name, each with its reason.
  A `line` rule keeps the lines its pattern matches. A `package-tree` rule
  keeps every token but the checkout path in a file that describes an
  installed package. A `package-tests` rule also renames the sibling of a
  driver root, in a test that stages a package beside the checkout. An
  `as-written` rule keeps every token of a file, such as the edits of a move
  that is over;
- `applied`: once the move has landed, the commit that applied it. The tool
  then refuses to run it again, and its test checks that the anchor holds
  the new name.

| File                    | Move                                                      |
| ----------------------- | --------------------------------------------------------- |
| `shared-to-common.json` | `apps/ergoptia/src/_shared` to `apps/ergoptia/src/common` |

`drill.sh` rehearses a move in a scratch worktree (rename-folder.md, Drill).
`follow.sh` brings a branch over a move that landed after it left.
`app-names.sh` gives the application its own name, and `join_dev.sh` brings a
branch over it and over the underscores
([underscores.md](../../../docs/tooling/underscores.md)).
