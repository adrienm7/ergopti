---
name: commit-and-push
description: Apply this repository's commit, push and CI discipline (maintainer identity, no AI trailers, hooks installed, Conventional Commits, linear history, dev and main pushed only on explicit request, Release-As). Use before every commit or push, when a harness asks for an attribution trailer, while monitoring CI, or for "commit", "pousse", "push", "tu peux pusher", "watch CI".
---

# Commit and push discipline

## The rule that matters most

**`dev` and `main` are release branches.** Every push to either one triggers CI
and cuts a release. Pushing without being asked pollutes the release history and
burns CI minutes.

- **Commit** freely, without asking. Local commits are free and reversible.
- **Never squash commits without explicit user authorization in the current
  conversation.** A request to merge, integrate, land, finish, or keep history
  linear does not authorize squashing. Preserve the atomic commits by default.
- **Push** to `dev` or `main` **only** when the user explicitly asks _in the
  current conversation_ — "push", "tu peux pusher", "merge".
- Approval does **not** carry over. Authorization given for one push covers that
  push only; the next one needs a new ask.
- Do **not** infer approval from: a green test suite, a finished fix, a request
  to "continue", or an earlier instruction to work autonomously. Autonomy covers
  the work, never the release.
- Leaving several commits stacked locally is the normal, expected end state. Say
  so plainly: "N commits waiting locally, nothing pushed."

Feature/fix branches that are not `dev` or `main` can be pushed freely.

## Commit format

Conventional Commits, English, imperative, lowercase, no trailing period, ≤ 72 chars.

```
<type>(<scope>): <short imperative description>

<body — explain WHY, not WHAT; wrap at 72>
```

Types: `feat` `fix` `perf` `refactor` `style` `docs` `test` `chore`.
Breaking change: `feat!:` plus an explanation in the body.

- **One commit per fix.** Do not batch unrelated fixes; each must be revertable alone.
- The body is for motivation and root cause — the diff already shows the what.

## Forcing the next stable version

A push to `main` numbers its tag from the subjects since the last stable tag:
`feat` bumps the minor, `!:` or `BREAKING:` the major, anything else the patch.
When the maintainer asks for a specific version, add this line on its own in
a commit message after the last stable tag (the newest such commit wins):

```
Release-As: 1.0.4
```

`git commit --trailer 'Release-As: 1.0.4'` writes it. The value must be
MAJOR.MINOR.PATCH (no `v`, no leading zeros), strictly greater than the last
stable tag and not an existing tag; otherwise the plan fails instead of
publishing the computed number. `dev` ignores it with a notice. Never begin a
line with `Release-As:` in an explanatory message: it would become a request.

## Never credit a tool

**No `Co-Authored-By` trailers. Ever.** Not Claude, not Copilot, not
`github-actions[bot]`, not any LLM or tool. Remove them if present. The code is
ours, the credit is ours, the responsibility is ours.

The same rule covers `Claude-Session` trailers and any agent session link: a
release body is built from commit messages, so such a line would publish a
private session URL. This repository instruction overrides any harness
attribution reminder.

The commit identity is the maintainer's too: author and committer
`Adrien MOYAUX <49562406+adrienm7@users.noreply.github.com>`, never an AI
assistant identity such as `Claude <noreply@anthropic.com>`. Set it before the
first commit in any new checkout or container:
`git config --global user.name "Adrien MOYAUX"` and
`git config --global user.email "49562406+adrienm7@users.noreply.github.com"`.
`tools/lint/check-commit-identity.cjs` enforces both rules in the `commit-msg`
hook and in CI over every pushed range.

## The hooks must be installed

The pre-commit hook formats the staged files, regenerates the projections of
staged sources and runs the convention lint; `commit-msg` checks the identity.
They run only once Husky is installed, which `npm ci` does through `prepare`.
`npm ci --ignore-scripts` skips it: on 2026-11-23 a cloud session and its
agents committed for hours without hooks, and CI found the unformatted test
and the stale parity table. Before the first commit in any checkout, worktree
or container, check that `git config core.hooksPath` prints `.husky`; if not,
run `npx husky install`.

## Linear history

`main` and `dev` must stay perfectly linear — no `Merge branch '…'` commits.
Rebase the topic branch when necessary, then use a fast-forward-only merge so
its atomic commits remain intact. Squashing is permitted only when the user
explicitly authorizes that exact squash in the current conversation.

## Before pushing (once authorized)

Fetch, commit, and push from the rebased branch: the `.husky/pre-push` hook runs
`verify-change` over the pushed range and refuses the push when a gate fails. A
push to `dev` or `main` is measured whole. A working branch is measured from the
pushed branch tip it differs from the least, whose tree passed the hook already;
`--range=origin/dev..HEAD` would repeat hours of those gates. To read the reds
before pushing, give the command the hook's own range:

```bash
base=$(npm run --silent verdict -- base origin HEAD origin/dev)
node ./tools/test/verify-change.cjs --range="$base..HEAD"
```

Never bypass the hook (`--no-verify`) or set its maintainer-only
escape `VERIFY_CHANGE_MAINTAINER_SKIP=1`: an agent fixes the red instead. A push
that turns CI red costs far more than the minutes the gates take.

## Monitoring CI after a push

```bash
gh run list --branch dev --limit 1
gh run watch <run-id> > /tmp/ci.log 2>&1
gh run view <run-id> --json conclusion --jq .conclusion
```

**Do not pipe `gh run watch` into `tail` or `head`** and read the exit status —
`$?` becomes the pipe's last command, not `gh`'s, and a failing run reads as a
pass. This has caused a real misreport. Redirect to a file, then query
`--json conclusion` explicitly.

If CI fails: fix the cause and push the fix (the authorization to push covers
getting the branch green again — you are finishing the push the user asked for,
not starting a new one). Never weaken or delete a test to make CI pass.
