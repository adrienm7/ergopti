<!-- tools/maintainer/package-moves/README.md -->

# Prepared package moves

Each folder here is one feature's move out of the application, ready to replay on
the `dev` of the day with `tools/maintainer/move-to-package.cjs`, which explains
the files it holds. Applying a move deletes its folder.

Apply them in this order, one commit each, because a later folder also holds
files an earlier move takes:

1. `workflows`
2. `actions`
3. `gestures`
4. `keyboard`, which takes the CapsWord files of the shortcuts.
5. `shortcuts`
6. `tap-hold`, into the package that already holds its browser version.

From a clean tree, this applies the ones named, one commit each:

```sh
for move in workflows actions gestures keyboard shortcuts tap-hold; do
	node tools/maintainer/move-to-package.cjs "tools/maintainer/package-moves/$move" --apply &&
		git commit -m "refactor($move): move the feature into its package" || break
done
```

A file added since the preparation stops the move with its name: give it a place
in `move.json`. A replacement whose old text is gone stops it too.

Once the last move is committed, run `npm run record:check-scans` and commit the
record on its own: the checks read new folders. It re-observes every check whose
source moved, about 40 minutes for these five, so run it in the background.
