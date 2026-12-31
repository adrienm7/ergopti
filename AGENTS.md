# Shared repository contract

This is the small common startup context for Claude Code, Codex, GitHub
Copilot and other repository agents; it is the only agent instruction file. Keep detailed procedures in
skills and durable technical knowledge in routed memory.

## Safety

- Preserve unrelated working-tree and index changes. Stage exact owned paths;
  never use a broad add, stash, reset, clean, or worktree move as a shortcut.
- Treat registered sibling worktrees as active user state. Do not modify,
  delete, or relocate one unless the current request explicitly puts it in
  scope.
- Reuse owned worktrees instead of creating a full repository copy per probe.
  Once no task, gate, or retained process needs one, archive it with a
  recoverable Git snapshot and remove its unused ignored caches. Keep compact
  proof files rather than complete duplicate checkouts.
- Measure storage before large validations and clean confirmed unused owned
  temporary files at completed checkpoints. Age alone does not prove that a
  workspace is inactive; never delete conversation history databases.
- Never push `dev` or `main` without explicit authorization in the current
  conversation. Commits and green tests do not imply push permission.
- Base all work on the latest `dev`: every branch, worktree and delegated
  agent starts from a freshly fetched `origin/dev`. `main` is the stable
  release, often weeks behind, and tools that create worktrees from the
  remote's default branch start on it; switch such a worktree to `dev` before
  reading code (skill `orchestrate-pass`).
- Never stop, edit-and-resume or relaunch a running multi-agent workflow to add
  a new requirement; route it to a follow-up run (skill
  `workflow-change-control`).
- Store text as LF on every OS. AutoHotkey source additionally keeps its
  UTF-8 BOM; use the repository encoding gate after touching it.

## Context routing

- Before non-trivial work, read [docs/memory/README.md](docs/memory/README.md),
  then only the topics it routes for the current surface.
- Read and write open work in the right page only: `TODO.md` (code for 2.0),
  `TODO_v3.md` (after 2.0), `TODO-tests-<os>.md` (`windows`, `macos`, `linux`:
  checks on a real machine, never in `TODO.md`); details in
  [workflow memory](docs/memory/workflow-and-verification.md#project-todo-checklist-conventions).
- Reusable procedures live canonically in `.agents/skills/`. Select skills by
  their descriptions and load only matching `SKILL.md` bodies and references.
  `.claude/skills/` is a generated mirror; never edit it directly: edit
  `.agents/skills/`, then run `npm run sync:agent-skills`.
- Use the project launcher documented in
  [docs/tooling/rtk.md](docs/tooling/rtk.md) when command output is read by a
  human or LLM. Invoke the child directly when stdout feeds a pipe,
  redirection, parser, hash, generator, or test assertion. CI remains
  network-independent and can execute the child command unfiltered.
- A small, local, low-risk edit does not require a formal or persisted plan.
  Use a plan for multi-step, cross-driver, high-risk, or audit-campaign work.

## Delivery

- Shared first: write nothing twice; system folders hold adapters only
  (skill `shared-first`).
- Choose the best solution for users, performance, accessibility and
  maintainability, even when it takes longer to build; quality includes the
  speed of the result. Apply skill `quality-bar` (engineering principles,
  derived color tokens, no px, zero !important, AAA, budgets, robustness) to
  all code and UI, and skill `website` to the site.
- Every fix and feature covers Windows, macOS and Linux. When one OS cannot
  have it, state why in the change and in the menu's reason text; a failure
  seen on one OS (a download behind a company proxy, a layout name mismatch)
  is checked on the other two before the fix is done.
- Write code, identifiers, developer documentation, logs, and commit messages
  in English. Route user-facing French text through the `i18n` skill.
- Give the maintainer every time in Paris time (Europe/Paris), never in UTC.
- Separate the words of every new name with an underscore, never a hyphen: files,
  folders, branches, ids. A hyphen stays only where an outside format demands it
  (skill `quality-bar`).
- Treat the strict convention lint as authoritative for indentation, file
  headers, section banners, documentation, and punctuation. Comments explain
  why; public APIs use the language's established documentation format.
- Keep one source of truth for defaults and shared constants. Fail fast on
  invalid state or external failure; do not add magic values, silent fallbacks,
  compatibility shims, or success paths that hide an error.
- Stateful modules have explicit initialization ownership and reject invalid or
  duplicate initialization. Use the central logger and pair lifecycle messages.
- Fix root causes and add a regression test that can fail for the original bug.
  Use `verify-change` to select proportional gates before each commit.
- Fetch, then let the pre-push hook run `verify-change` over what the push adds
  and fix every red: it refuses a push it fails. Do not run
  `--range=origin/dev..HEAD` first: on a branch built on another it repeats
  hours of gates that branch passed (skill `commit-and-push`). Never bypass the
  hook or use its maintainer-only escape.
- Change generated artifacts through their owner and regenerate them; do not
  hand-edit generated output.
- Keep local commits atomic and use English Conventional Commit subjects.
- Commit in the maintainer's name (skill `commit-and-push`), never as an AI
  assistant and without attribution trailers; a blocking gate checks it.
