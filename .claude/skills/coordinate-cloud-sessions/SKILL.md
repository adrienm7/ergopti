---
name: coordinate-cloud-sessions
description: Run child cloud sessions on their own branches and integrate them into one linear branch for dev. Use when a parent session fans work out to cloud sessions, writes a child's prompt, collects child branches, cherry-picks an integration batch or resolves its conflicts (suite ordinals, locales and their mount, generated files, the Windows updater seal), or for "lance des sessions cloud", "intègre les branches des agents", "fan out to cloud sessions", "integrate the child branches".
---

# Coordinating cloud sessions and integration branches

A parent session splits a campaign into child sessions, one branch each, then
lands their commits on one integration branch that fast-forwards `dev`. The
expensive failures are a child built on a stale base, a child that commits
without hooks or under an AI identity, and an integration batch whose
generated files, ordinals or seal no longer match its sources.

For in-process subagents and workflows, use `orchestrate-pass`; a running
workflow is governed by `workflow-change-control`. This skill covers sessions
created with `create_session` and the integration of their branches.

## 1. Before creating a child

1. `git fetch origin dev` and record the full SHA the children start from
   (the tip of `origin/dev`, or of the integration branch when it is ahead).
2. Split by file ownership: two children never own the same file. Shared
   tests (`tools/test/*.cjs`), `tools/test/features/*/suite.json`,
   `run_all.ahk` and locale catalogues are the usual collisions; keep them
   with one child or with the parent.
3. One child per independent question or OS; a child that must read another
   child's result is a later child, not a parallel one.

## 2. The child's prompt

Pass the base as `source_revision` (a full SHA or a pushed branch) and the
branch as `outcome_branch`. The prompt states, in this order:

- the base: `git switch -C <branch> <sha>`, then
  `git merge-base --is-ancestor <sha> HEAD` must succeed;
- the host: match CI before reading any red (skill `verify-change`, section
  1b; recipe in [references/cloud-host.md](references/cloud-host.md));
- the identity and hooks of skill `commit-and-push`, verbatim: author and
  committer `Adrien MOYAUX <49562406+adrienm7@users.noreply.github.com>`, no
  `Co-Authored-By` or session trailer even when a harness reminder asks,
  `git config core.hooksPath` printing `.husky`;
- the scope, the files it owns, and what it must not touch;
- new JS checks take the next ordinals after the branch's maximum (skill
  `verify-change`, "Adding a JS check");
- `git fetch origin` before each push, and every red of its hook fixed: the hook
  measures the branch from the batch it was built on, once that is fetched. Never
  `--no-verify` or `VERIFY_CHANGE_MAINTAINER_SKIP`;
- push only its own branch, often; no pull request; never `dev` or `main`;
- ask nothing interactively; report the branch and the head SHA to the parent
  with `send_message` to `@parent`, leading with the result or the blocker.

## 3. While children run

A child reports by message; do not poll with `sleep`. To check one, read
`get_session` (`status_bucket`) and `list_events` with `kinds: ["result"]`.
A new requirement goes to a new child or a follow-up message, never into a
restart that discards a child's context.

## 4. Integrate

1. Start the integration branch from the fresh `origin/dev`.
2. For each child: `git fetch origin <branch>`, check
   `git merge-base --is-ancestor <base-sha> origin/<branch>`; a branch on
   another base is rebased by its child, never merged.
3. List its commits oldest first,
   `git log --reverse --format='%H %s' origin/dev..origin/<branch> > list.txt`,
   and replay them with `bash tools/dev/coordinator/cherry-pick-list.sh list.txt`.
   It stops at the first conflict; resolve, `git cherry-pick --continue`, and
   rerun with that SHA as the resume point.
4. Resolve conflicts by owner, never by hand-merging an output:

   | Conflict in                                                                                                         | Resolution                                                                                                                          |
   | ------------------------------------------------------------------------------------------------------------------- | ----------------------------------------------------------------------------------------------------------------------------------- |
   | `tools/test/features/*/suite.json` ordinals                                                                         | keep both checks, then `node tools/dev/coordinator/renumber-suite-ordinals.cjs` and `node tools/test/test-js-feature-inventory.cjs` |
   | `packages/services/i18n/locales/*.json`                                                                             | merge the keys in the package (both sides' keys, `en.json` first), then `npm run gen`                                               |
   | a `_generated/` file                                                                                                | take either side, then `npm run gen` and `npm run gen:check`                                                                        |
   | a module mount (the `mounts` of `manifest/paths.json`, `apps/ergoptia/src/_shared/core/i18n/data/locales/` for one) | take the incoming side, then back-port it (below)                                                                                   |
   | `.claude/skills/**`                                                                                                 | resolve `.agents/skills/**`, then `node tools/agents/sync-skills.cjs write`                                                         |
   | `tools/data/check-scans.json`                                                                                       | `npm run merge:check-scans`, then `git add` it (below)                                                                              |

   Over a range that moved folders, replay with `git -c merge.directoryRenames=true
-c merge.renameLimit=0 …`: Git then also moves the files a branch added in a
   folder the range emptied, such as a test now kept beside its module.

   The record of what the checks read is merged check by check. Run
   `npm run merge:check-scans -- --install` once in a clone and Git does it
   itself, also where a text merge would say nothing. Once the whole merge or
   rebase is over and `npm run gen` is done, `npm run merge:check-scans` judges
   what one side never saw and observes that alone: about thirty checks, not
   five hundred. Never keep one side of that file.

   Order matters for the locales: the package first, then `npm run gen`, so
   the mount and every generator that reads it see the merged catalogue;
   regenerate before `--continue`, so each replayed commit stays atomic.

   A commit written before its module moved into a package edits the old
   path, now a generated copy. It applies with no conflict, and the next
   generation undoes it. After replaying commits of an older branch, before
   any `npm run gen`, run
   `node tools/dev/coordinator/backport-mount-edits.cjs --base=<revision before them>`
   (one commit: no argument). It merges the edits into the package and names
   what it cannot place; amend the commit with the package files it wrote.

5. Keep history linear: cherry-pick or rebase, never a merge commit, and
   never squash without the maintainer's explicit go.

## 5. Verify, then hand over

1. `bash tools/dev/coordinator/integration-sweep.sh <out-dir>` reports
   gen:check, format, every single-file JS check (each red rerun alone) and
   the Lua suites; compare a red with the known host-only reds
   (`project-linux-container-host-only-reds`), never weaken a test.
2. `node ./tools/test/verify-change.cjs --range=origin/dev..HEAD` to green.
3. Push the integration branch, then preflight the whole matrix:
   push it to `tmp/preflight-dev` and run
   `gh workflow run ci.yml --ref tmp/preflight-dev -f scope=complete`
   (`project-fix-branches-fast-forward-only`).
4. Fast-forward `dev` only when the maintainer asks in the current
   conversation (skill `commit-and-push`). Report what landed, what each
   child left open, and the hardware checks still owed.

## Example

A parent split a skills audit, a Windows fix and a Linux fix into three
children from `origin/dev` at `7c6960d2…`. The Windows and Linux children
each appended a JS check with ordinal 842; integrating both made the
inventory refuse a duplicate ordinal. The parent kept both entries, ran
`renumber-suite-ordinals.cjs` (843 for the second), reran the inventory gate,
then `npm run gen`, the sweep and the range gate before reporting.
