---
name: false-green-tests
description: Find tests that cannot fail (tautologies, vacuous absence checks, unregistered tests, stubs that answer for the code, pcall-only asserts) and apply the false-green ratchet. Use for test audits, a suspicious green suite, find-false-greens failures, or "ce test ne peut pas échouer", "audit des tests", "faux vert", "is this test real".
---

# Tests that cannot fail

A false green is worse than no test. It occupies the slot a real guard would
have taken, it is counted in the "3380/3380 green" figure everyone trusts, and
when the bug it was written for comes back it actively certifies the bug.

This is the most recurrent defect in this repo. The driver and verification
topics routed by `docs/memory/README.md` record it at least eight times:
`project-hs-partial-fixes-and-false-green-tests`,
`project-lua-closure-before-local-nil-global`,
`project-hs-timer-callback-errors-invisible`, `project-hs-fs-dir-drops-state`,
`project-ahk-guard-tests-must-loop-the-class`, `feedback-ahk-source-encoding`,
`project-macos-initlua-no-compile-coverage` and
`project-ahk-isset-requires-variable-load-crash`.

Run `node tools/test/find-false-greens.cjs` first. It reports the mechanical
patterns; every count is at zero in `tools/test/false-greens-baseline.json`, so
any finding is new and must be fixed, not baselined. Patterns 4 (a stub that
answers for the code under test) and 6 (a source-grep that pins the spelling)
need human judgement and are the two that have actually shipped bugs here —
read them in [references/patterns.md](references/patterns.md) even when the
tool is green.

## The patterns, in one line each

1. **Tautology** — `AssertTrue(true, "<invariant>")`: the message reads like
   coverage, nothing checks it.
2. **Vacuous absence** — "must NOT contain" on a `_DriverFuncBody` that may be
   `""`; guard with `Assert(Body != "", …)`.
3. **Unregistered test** — a `Test()` call made during a run, or a file
   `run_all.ahk` does not `#Include`, never executes.
4. **Stub answering for the code** — the stub implements a call production
   does not; diff the stub's keys and return arity against the real module.
5. **pcall-only** — `assert_true(ok)` proves only that the call returned.
6. **Spelling pin** — a source grep that certifies the current text, even a
   buggy one, or scans one function while the harm comes from its caller.
7. **Message witness** — "did it throw?" judged by `E.Message`; `Error("")`
   defeats it.
8. **Bare `try`** — AHK's catch-less `try` swallows the failed assertion.
9. **Dropped pcall status** — the Lua counterpart of 8.

Examples, history and the exact detector rules are in
[references/patterns.md](references/patterns.md).

## The ratchet

```bash
node ./tools/test/find-false-greens.cjs                    # counts vs the baseline
node ./tools/test/find-false-greens.cjs --update-baseline  # only when the count goes DOWN
```

It runs inside `npm run test:js`, so any new finding fails the gate.

The baseline in `tools/test/false-greens-baseline.json` is a **debt ledger, not an
approval**. Lower it whenever you convert one of these into a real test — never
raise it to make a change pass. Raising it is the ratchet equivalent of weakening
a test, which `ship-fix` forbids outright.

## Writing a regression test that can actually fail

Every bug fix ships with a regression test under the `AGENTS.md` delivery
contract. Before you call it done:

1. **Prove it red against a safely available unfixed state.** Prefer running the
   test before editing production code. Never stash, reset, or rewrite an active
   worktree to manufacture evidence; if no pre-fix state remains available,
   record that limitation explicitly.
2. **Assert the guarantee, not the mechanism.** "Zero shell execs" beats "the
   purge was scheduled". "No POST after the gate" beats "`stop_warmup` is
   called".
3. **Encode the root cause, so the whole class is covered.** A guard scoped to
   the one function that bit you misses the sibling site — which is the dominant
   bug shape on both drivers.
4. **Check your stub against the real module** before trusting a green run.

And know what a green suite does _not_ cover: driver and JavaScript gates cover
different surfaces. A targeted green result only supports the claim selected by
`verify-change`; a gate that cannot start is not green.
