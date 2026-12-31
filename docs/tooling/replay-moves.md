<!-- docs/tooling/replay-moves.md -->

# Replaying the moves of the restructuring

The moves left of the restructuring touch thousands of references, and other
branches move `dev` while they wait. So no branch carries their result: a list
says what moves, and one command makes the result again on any later `dev`.

## Command

```sh
npm run replay:moves -- --list                                  # the groups, in order
npm run replay:moves -- --group tools-build                     # dry run
npm run replay:moves -- --group tools-build --apply --commit    # act, one commit
```

`--apply` asks for a clean tree and stages the result; `--commit` commits it with
every hook on; `--no-gen` leaves the generators out, to read a rehearsal sooner.
Several `--group` run in the order of the list, which is the order they land in.

## What a group holds

Everything is data in `tools/maintainer/moves/`:

| File                         | Holds                                                                                                                                                                                              |
| ---------------------------- | -------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| `groups.json`                | The groups: their kind, their files below, the commit message                                                                                                                                      |
| `<group>.tsv`                | One move per line, as [split-folder](split-folder.md) reads it. The `*` rows place the files another branch adds later                                                                             |
| `<group>.edits.json`         | The replacements no rule derives, each with enough text around it to occur once, or `files` and `pattern` for the same line in many files, or `sort` and `by` for a JSON list to put back in order |
| `helpers.json`               | The test helpers that take a tool by its bare name (`call`), or files that list such tools, and the folder they look in                                                                            |
| `packages/<group>/move.json` | What a group of kind `package` moves, and the mounts that serve the old folders, as `move-to-package.cjs` reads it                                                                                 |
| `projections.json`           | The pins of an earlier text a test rebuilds from a live file, and how to rebuild it                                                                                                                |

## What the command does

1. Moves the files and rewrites their references (`split-folder.cjs`, or
   `move-to-package.cjs` for a group of kind `package`).
2. Follows the bare names whose folder the same file says elsewhere: a Python
   import of a sibling, `HERE / "a.py"`, `"$SCRIPT_DIR/a.sh"`, `load('a.cjs')`.
3. Renews the path banners, the spelling and the format. A check that quotes a
   respelled line word for word follows it. Then applies the listed
   replacements. The run stops and names every one that no longer fits.
4. Renews the hash pins of every file it changed, chains included, with the byte
   count a roster keeps after a hash, and the prints of the French READMEs. A pin
   that was already stale stays for its own gate. A fingerprint computed over
   several files, such as the sources of the Windows navigation DLL, follows too.
5. Runs the generators, lowers the ratchets whose counts fell (one that rose stops
   the run), and stages everything.

After the last group, `npm run record:check-scans -- --moved-since=<commit before
the first group>` records what the checks read at the new places.

## When a replay stops

- **« found 0 times, expected once »**: the line changed on `dev`. Read it, then
  correct the entry of `<group>.edits.json`. A file another branch may remove first
  is marked `mayBeGone`, and `names` in `groups.json` gives the folder names a
  rename may change.
- **« both go to »** or **« both exist »**: a branch added a file under a name the
  map already gives. Add an exact row for it.
- **A check is red afterwards**: a name was built in a way no rule follows. Fix it
  in the replayed tree, add the replacement to `<group>.edits.json`, replay.

## A branch started before a group landed

`follow.sh`, beside the lists, brings the branch over in one command, by replaying
the landed groups on the branch itself:

```sh
bash follow.sh <commit of the first group> <commit of the last group> <group>...
```

A conflict stops it before the replay: resolve it, commit, run it again. Then merge
the rest of `dev` as usual, and renew the scan records of the checks.
