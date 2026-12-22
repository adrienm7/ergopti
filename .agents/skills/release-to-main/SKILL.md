---
name: release-to-main
description: Publish a stable Ergopti release by fast-forwarding main from a green dev, optionally forcing the version with Release-As, then watch the release run. Use only when the maintainer asks in the current conversation, for "publie une version stable", "release", "pousse sur main", "sors la 1.2.3", "cut a stable release", "push main".
---

# Releasing dev to main

A push to `main` publishes a stable release `vX.Y.Z`, the update feed, the
site at ergopti.fr and the packages (`docs/tooling/ci-and-releases.md`). It
cannot be taken back once installed builds have fetched it, so this skill
runs only on the maintainer's explicit request in the current conversation;
an earlier approval, a green suite or "continue" is not one (skill
`commit-and-push`).

## 1. Check the request and the candidate

1. Name what will ship: `git fetch origin dev main`, then
   `git log --oneline origin/main..origin/dev`. `main` must be an ancestor of
   `dev` (`git merge-base --is-ancestor origin/main origin/dev`); if not,
   stop and report: `main` is never rewritten and never receives a merge.
2. The candidate is the exact `origin/dev` commit whose hosted CI run is
   green on every lane: `gh run list --branch dev --limit 5` and
   `gh run view <id> --json conclusion,headSha`. A newer unverified dev
   commit is not the candidate.
3. List what the field still owes: the open « To confirm » lines of
   `TODO-tests-windows.md`, `TODO-tests-macos.md` and `TODO-tests-linux.md`
   that touch the shipped commits. Integration is not native qualification
   (`development-and-release-branches`); the maintainer decides whether they
   block.

## 2. The version

`ci.yml` computes the next tag from the subjects since the last stable tag:
`feat` bumps the minor, `!:` or `BREAKING:` the major, anything else the
patch. When the maintainer names a version, add a commit on `dev` (through
the normal dev push, with its own authorization) whose message carries the
line `Release-As: X.Y.Z` (`git commit --trailer 'Release-As: X.Y.Z'`). The
value is MAJOR.MINOR.PATCH, strictly greater than the last stable tag and not
an existing tag, or the plan fails (`project-stable-version-release-as`).
Never start a line with `Release-As:` in any other message.

## 3. Push

```bash
git push origin <candidate-sha>:main
```

A fast-forward of the remote branch, nothing else: no local `main` commits,
no force. The pre-push hook runs `verify-change` over the pushed range; never
bypass it.

## 4. Watch the release run

Follow "Monitoring CI after a push" in skill `commit-and-push` (redirect
`gh run watch` to a file, read `--json conclusion`). When Release fails part
way, _Re-run failed jobs_ resumes it and reuses the tag and the release
already created. Report the tag, the run URL, the site and package
publication, and the field checks still owed.

## Example

« Publie la 1.3.0 » with `main` three weeks behind: check the ancestry, find
the last green dev run (`a1b2c3d…`), see that its subjects would compute
1.2.4, add the `Release-As: 1.3.0` commit to dev with the maintainer's go,
wait for that dev run to be green, push its SHA to `main`, watch the run to
`success`, and report `v1.3.0` with the macOS lines of `TODO-tests-macos.md`
that remain open.
