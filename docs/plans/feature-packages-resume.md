<!-- docs/plans/feature-packages-resume.md -->

# Resuming the feature-packages branch

What is left, in order. Delete this page with the last item.

1. Repair what the complete CI finds red on the tip of this branch. The native Windows tests matter most: they do not run on Linux.
2. Run the whole AutoHotkey suite under Wine again (`run-ahk-wine-suite.cjs --all --budget=5400`): it has not run since the landing of 31 December was joined.
3. Once the landings that go first are on `dev`, merge `dev` one last time, commit, then run `npm run replay:moves -- --late <commit before the merge> --apply --commit`. It was rehearsed without its generator and commit steps.
4. In that merge, look by hand for files added to the old place of a feature that moved into its package: the command does not cover those groups.
5. Give the tip to the session that holds `untracked_mounts`: its commits go on top.
6. Second landing: the eight groups that give every module one shape, with the package file ledger in the same commits.
7. Then one function per language for the shared data paths, and the product names.
8. The `tools-test` group of the move lists waits for the end of the mutation campaign.
9. Try on a real Windows computer: the build of the Lua host, and a field report from a source run with its own configuration folder.
10. Tell the owner of the mutation campaign that `outside_lots_ci_readers.mutation.json` was edited here, for paths only.
