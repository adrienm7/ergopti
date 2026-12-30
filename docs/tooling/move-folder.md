<!-- docs/tooling/move-folder.md -->

# Moving a folder

Every repository path read across a folder boundary is defined once, in
`manifest/paths.json` ([repo-paths.md](repo-paths.md)). A folder move is one
command, never a hand edit.

## Command

```sh
node tools/maintainer/move-folder.cjs --id corpus --to packages/analysis/corpus            # dry run
node tools/maintainer/move-folder.cjs --id corpus --to packages/analysis/corpus --apply
node tools/maintainer/move-folder.cjs --plan moves.json --apply                     # one unit
```

`moves.json` is a list of `{ "id": "<root or anchor>", "to": "<path>" }`; a
target may be a template (`"{shared}/corpus"`).

The dry run (the default) prints each move and the files it would rewrite.
`--apply`:

1. refuses when a folder it moves has staged or unstaged changes;
2. lets a root or anchor listed in `remote_contracts` (installed apps or a
   pasted command fetch it from GitHub) move, and then runs
   `tools/build/mounts/build-remote-mirrors.cjs`, which keeps an exact copy of it at
   every frozen path until the D8 window closes (`--allow-remote-break` skips
   the mirrors: only the CI drill does, in a scratch copy);
3. refuses when another id inside the moved folder is spelled literally rather
   than as a template of the moved id;
4. runs `git mv` for each folder, outermost first;
5. writes the new manifest value and appends the old path to `former`, so the
   path ratchet refuses it from then on;
6. rewrites the old path in the `literal_holders` (every Markdown file and a
   few frozen data files), or in every
   tracked text file outside history with `--rewrite-literals` (for a root
   whose consumers are not all derived yet).
   It leaves a line that pins a past path exactly as written: one that ends
   with the comment `move-folder: history` (after `#`, `//`, `--` or `;`), and
   every line of a block opened by a `move-folder: history-begin` comment and
   closed by a `move-folder: history-end` comment. Mark the historical side
   of an inverse table or a whole-source hash pin this way; an unclosed or
   nested block stops the move. JSON cannot carry the comment: its pins stay
   owned by their reseal tools;
7. runs every generator (`npm run gen`), unless `--no-gen`;
8. stages exactly the moved, rewritten and generated paths and commits nothing.

Then run `node tools/test/test-repo-path-literals.cjs` (and `--shrink` when
counts fell), the site build and the targeted tests before committing.

Three traps a move met (part 3 of the app batch, 2026-12-21):

- One plan cannot move a folder and a folder inside it: the outer `git mv`
  runs first and the inner source is gone. Give the inner folders their own
  anchors, move them first, commit, then move the outer folder.
- The pre-commit hook formats every staged file. A tool configured by path
  (ruff's `per-file-target-version`, for one) must name the new place before
  the move commit, or the hook reformats the moved files and the commit stops
  being a pure rename. Check with `git show -M --numstat`.
- `--rewrite-literals` also rewrites prose that names the old place on
  purpose (a decision, a plan's history): read every rewritten Markdown line
  and put the past back where the sentence is about the past.

## Rollback

A move is one commit: `git revert` it, or run the inverse move (`--to` the old
path), which the CI rename drill exercises.
