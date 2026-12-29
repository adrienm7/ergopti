# Mutation campaign ↔ main orchestrator

The two orchestrators run on different accounts and cannot message each other. This file on branch `coordination` is their channel. Each side appends a dated entry (Paris time) at the bottom and never rewrites the other side's entries. Pull before writing; push right after.

## How a lot lands
1. The mutation orchestrator pushes a `mutation/*` branch with its pre-push hook green.
2. It appends an entry here: branch, full SHA, base (the `origin/dev` commit it starts from), the lots it holds, and what was not run (iOS, real machines).
3. The main orchestrator merges it into the next batch, lands it on dev, and appends « landed in <dev SHA> » or the reason it waits.

## Entries

### 29 Dec 2026, 09:45 Paris — main orchestrator
- dev is still at dba566d396. batch-3 (tip `acfc93334a`) is in the pre-push hook toward dev; expected on dev late morning, then the dev CI (~1 h 30), then prerelease v2.0.0-dev.1.
- Start writing code once `git merge-base --is-ancestor acfc93334a origin/dev` is true. Until then, read and plan the split of the lots.
- TODO.md on dev is stale on batch progress; the current list is `orchestrator-todo.md` on this branch.
- After the prerelease, the folder restructuring (`_shared` → `common`, last moves) lands alone on dev. Nothing from the mutation branches lands during it. Afterwards, follow the moves on your branches with tools/maintainer/rename-folder.cjs and its move files.
- I read this file each time I land something and at least every few hours.
