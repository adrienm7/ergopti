---
name: orchestrate-pass
description: Orchestrate a bounded multi-agent pass with in-process subagents or a workflow (scout first, base on the latest dev, read-only fan-out, two-lens verification, structured results, per-OS fix passes). Use when one context cannot cover the task safely, for "lance des agents", "fais une passe multi-agents", "fan out", "parallelise this audit"; use coordinate-cloud-sessions for cloud child sessions.
---

# Running a multi-agent pass

Fan-out earns its cost on breadth — many files, many independent questions. It
does not earn it on depth, and it never earns it on writing.

## Scout first, then fan out

Discover the work list in your own context (list the files, find the sites, scope
the diff), _then_ parallelise over it. Fanning out before you know the shape
produces agents that each rediscover the same landscape.

## Base every agent on the latest dev

The work always targets `dev`, the newest Ergopti. `main` is the stable
release and can be weeks behind, with another tree layout. Worktree isolation
(`isolation: "worktree"` in Claude Code, and other agents' worktree features)
creates the worktree from the remote's default branch, which is `main`: on
2026-11-23 three agents started on a main three weeks old and found paths that
no longer exist on dev.

- Before spawning, fetch: `git fetch origin dev`, and note the exact commit to
  build on (the tip of `origin/dev`, or of the branch that integrates the
  agents' commits when it is ahead of dev).
- Put that commit in the prompt as the first instruction, before any reading:
  `git switch -C <branch> <commit>`, then
  `git merge-base --is-ancestor <commit> HEAD` must succeed.
- Tell an agent that commits to install the hooks first (`npm ci`, or
  `npx husky install` after `--ignore-scripts`) and to check that
  `git config core.hooksPath` prints `.husky` (skill `commit-and-push`).
- When a worktree agent reports, check its base the same way before
  integrating; a branch that does not contain that commit is redone on it,
  never merged.

## Read-only fan-out, sequential writes

Agents research and verify. **You** implement, one commit at a time. Parallel
agents editing the same tree conflict on shared files — `tests/run_all.ahk` is the
obvious one, since every new test must be registered there.

## Feed them what has already been rejected

The single highest-value thing you put in an agent prompt. Without it they will
confidently re-propose ideas this repo already tried and reverted — tooltip window
reuse, chunking the emoji registration, process-priority changes. Extract the
rejected list from `docs/memory/rejected_proposals.md` and paste it in with the
_reasons_.

Also give them: the real paths (including the config redirect, see
`perf-profiling`), the conventions that make a proposal undeliverable, and the
evidence standard — every claim carries `file:line`, and every number is labelled
**measured** or **deduced**.

## Verify with two independent lenses

One refuter is a coin flip. Two agents looking from _different angles_ is what
catches a plausible-but-wrong finding:

- **Code lens** — does the cited code actually do this? Recount the per-keystroke
  cost yourself. Is the transformation correct in this language?
- **Memory and convention lens** — does this re-raise something rejected? Is the
  cache invalidation provable? Does the named test exist, and does it cover the
  invariant?

One refutation kills the finding. In practice this rejects roughly half, which is
the point.

**A refutation is a hypothesis too.** Verify the verifier when the stakes are
high: a lens once dismissed a measured 38 ms parse as "implausible, realistically
2-5 ms". Re-benching gave 44.3 ms — the finding was right and the refutation was
wrong. Cheap to check, expensive to get backwards.

## Structural results, not prose

Give agents a schema. `agent(prompt, { schema })` returns a validated object, so
you get `file`, `line`, `verdict`, `evidence` as fields instead of parsing an
essay. It also forces the agent to commit to a shape — an agent that cannot fill
`preuve` usually has not verified anything.

## Agents read a moving tree

A long pass overlaps with your own edits and with concurrent branches. Their
line numbers are stale on arrival — **re-read the site before applying an edit**,
and match by symbol rather than by line. One recon in this repo reported findings
against files that had changed under it mid-run, and correctly said so.

## Resuming

A workflow persists its script and returns a `runId`. After a mid-run failure —
an agent dying on a schema mismatch, a quota stop — relaunch with
`{scriptPath, resumeFromRunId}`: only the longest unchanged prefix of calls, in
issue order, replays from cache. In a parallel script, editing any prompt
issued early re-runs every later call, finished ones included. Resume with the
script unchanged, and never stop a run to inject a new requirement: follow
`workflow-change-control`.

## Per-OS fix passes

A `fix/<os>` pass (one agent per OS, landed on dev by the coordinator) follows
[references/fix-os-pass.md](references/fix-os-pass.md): branch and CI rules,
file ownership, evidence folder and host notes.

## When not to do this

A single-file question, a known symbol, a mechanical edit, or anything where you
already know the answer and just need to type it. And never for the final write-up
— synthesis is where you add the value the agents cannot.
