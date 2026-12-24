<!-- tools/maintainer/package-moves/README.md -->

# Prepared package moves

Each folder here is one feature's move out of the application, ready to replay on
the `dev` of the day with `tools/maintainer/move-to-package.cjs`, which explains
the files it holds. Applying a move deletes its folder.

Apply them in this order, one commit each, because a later folder also holds
files an earlier move takes:

1. `workflows`
2. `actions`, which needs the action branch on `dev`: it names the files that
   branch adds to the gesture folders, and the generated list it rewrites.
3. `keyboard`, which takes the CapsWord files of the shortcuts.
4. `shortcuts`, which needs the same branch.
5. `gestures`

```sh
node tools/maintainer/move-to-package.cjs tools/maintainer/package-moves/workflows --apply
```

A file added since the preparation stops the move with its name: give it a place
in `move.json`. A replacement whose old text is gone stops it too.

Once the last move is committed, run `npm run record:check-scans` and commit the
record on its own: the checks read new folders. It re-observes every check whose
source moved, about 40 minutes for these five, so run it in the background.
