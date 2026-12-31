# Mutation Testing — JS Domain Layer

## What Is Mutation Testing?

Mutation testing automatically introduces small, deliberate bugs ("mutants") into
the source code and checks whether the test suite catches them. If the tests still
pass after a mutant is introduced, that mutant "survived" — meaning the test suite
has a blind spot at that code path.

The mutation score is the percentage of mutants that were killed by the tests:

```
mutation score = (killed mutants) / (total mutants) × 100
```

A score of 80% means the tests caught 80% of the artificial bugs Stryker generated.
Coverage-based metrics (line, branch) do not measure this — a line can be executed
without any assertion checking its output.

## Why We Use It

The JS domain layer (`apps/ergoptia/src/common/core/text/data/domain/`) contains the authoritative
reference algorithms for Registry tail-char bucketing, HotstringMatcher, and
Expander logic. These specs are shared across the AHK and Hammerspoon drivers; a
silent regression in the reference algorithm propagates to all drivers.

Mutation testing ensures that the test suite does not just execute the code — it
actually validates the outcomes at every branch. It is the strongest signal we have
that the domain contracts are correctly pinned.

## How to Run

```bash
npm run test:mutation
```

Stryker will:

1. Take a baseline run of `scripts/test-mutation-targets.cjs` to confirm all tests
   pass with the original code.
2. Generate mutants from the files listed in `stryker.config.mjs` under `mutate`.
3. For each mutant, run the test script against the mutated code.
4. Produce an HTML report at `reports/mutation/mutation.html`.
5. Print a summary to the console.

The run exits with a non-zero code if the mutation score drops below the `break`
threshold (currently **50%**).

## Configuration

The configuration lives in `stryker.config.mjs` at the project root.

| Setting          | Value                                                                                                          |
| ---------------- | -------------------------------------------------------------------------------------------------------------- |
| Test runner      | `command` (runs `node scripts/test-mutation-targets.cjs`)                                                      |
| Mutated files    | `apps/ergoptia/src/common/core/text/data/domain/**/*.js`<br>`apps/ergoptia/src/common/core/ports/**/*.spec.js` |
| Excluded         | `_generated/`, `node_modules/`                                                                                 |
| Report output    | `reports/mutation/mutation.html`                                                                               |
| Threshold: break | 50% — run fails below this score                                                                               |
| Threshold: low   | 65% — score shown in orange in the report                                                                      |
| Threshold: high  | 80% — score shown in green in the report                                                                       |

## Current Baseline

The mutation test infrastructure was introduced in item 5.3.3. Run
`npm run test:mutation` once after setup to establish the baseline score and
record it here.

## Reading the Report

Open `reports/mutation/mutation.html` in a browser after a run. The report shows:

- **Killed** (green): the mutant was detected — the test suite is effective here.
- **Survived** (red): the mutant was not detected — a test covering this outcome
  is missing or too weak.
- **No coverage** (gray): no test executed this code at all.
- **Timeout** (yellow): the mutant caused an infinite loop or extreme slowdown.

Focus investigation on **Survived** mutants. For each one, ask:

1. Is the surviving mutation in a path that genuinely needs a new assertion?
2. Or is the surviving line unreachable dead code that should be removed?

## Threshold Policy

| Score    | Meaning                                       | CI action    |
| -------- | --------------------------------------------- | ------------ |
| < 50%    | Test suite provides inadequate mutation cover | Build fails  |
| 50 – 64% | Low coverage — investigate survivors          | Warning      |
| 65 – 79% | Acceptable — continue improving               | Pass         |
| ≥ 80%    | Strong coverage                               | Pass (green) |

When adding new domain logic, add corresponding tests to
`scripts/test-mutation-targets.cjs` that assert the boundary conditions of the
new code. The goal is to keep the score in the green band (≥ 80%).

## The Lua, AutoHotkey and Python code

Stryker knows none of these languages, so `tools/mutation/` covers them with the same
rule: every mutant is killed by a unit test, or named one by one as equivalent
with the reason nothing can observe it.

```bash
npm run test:mutation-drivers -- tools/mutation/modules/shared-dictionary.mutation.json
```

- One `tools/mutation/modules/<name>.mutation.json` per module names the lanes
  (`linux`, `macos`, `windows`, `python`), the files to mutate and, to go faster, the unit
  tests that may kill them. A shared file mutated in two lanes is killed by
  either one.
- Name a module's package source, never its mount: both receive the mutant.
- `--file=<path>`, `--sample=<n>`, `--shard=<i>/<n>` and `--budget=<s>` serve the
  work in progress; a partial run never passes. `--report=<json>` lists the
  survivors with the tests that reached them.
- Verdicts are kept in `.mutation-cache/`, so a run after a new test replays
  only what that test can change.
- Meta tests never count: they read the source text and would kill a mutant
  without running the code.
- The AutoHotkey lane runs under Wine (skill `verify-change`, section 1b). It
  measures once which tests enter each function, code run while the script loads
  included, and keeps that measure. Then one process judges up to 250 mutants of a
  file: a kill counts when the test fails with the mutant, passes at once
  without it and fails again with it.
- A mutant no test kills there gets a process of its own, about one second on
  four cores, so nothing an earlier mutant left can hide it. `--quick` skips
  that second look: its survivors may include killed mutants, never the reverse.
- A mutant meets at most 30 s of tests in that lane, the quickest first. The
  slower ones beyond are left out: a survivor may then be one they would kill.
- The Python lane needs CPython 3.12+ on Linux or macOS, and its target names
  its `tests`: unittest files, plain scripts, and the Node or Bash checks
  (`test-*.cjs`, `test_*.sh`) that run Python code. A file whose name does not
  start with `test_` or `test-`, or end with `_test`, is a helper and is skipped.
- It runs only the test cases that reach the mutated statement, each in its own
  process, and leaves out, with a message, a test that turns red when only a
  comment of the source changes.

## The Node scripts of the tools

The lane `node` of the same command covers the scripts of `tools/`, whose
checks are plain scripts Stryker judges far too slowly.

```bash
npm run test:mutation-drivers -- <name>.mutation.json --check-ceiling=20
```

- Each check that names a mutated file, directly or through other scripts, runs
  once under V8 coverage; a mutant then runs only the checks that execute its
  place, the quickest first. This coverage is kept for every configuration while
  the scripts a check executes are unchanged. A `tests` list makes the first run
  shorter.
- A test file of the tests folder counts before it is registered in a suite.
- A mutant is served by a module hook, so a check that only reads the source
  cannot kill it. It is written to the sandbox's disk only for a check that
  executes the script without loading it.
- A check longer than `--check-ceiling` (20 seconds by default), one that must
  run alone and one that is red without any mutant are left out. A survivor whose
  file such a check could reach says so (`[2 checks not run]`, `unrun` in the
  report): its verdict is not the whole suite's.
- The checks run without credentials and behind a closed proxy, in a copy of the
  repository without a remote.

## The C sources

The lane `c` of the same command covers the shipped C: the native library and the
workers of Windows, the update archive of Linux, the launcher of macOS.

- The mutants come from clang's own tree of the file, read with the flags of its
  own system, so they need `clang`, `gcc`, `gcov` and, for a Windows source, the
  mingw cross compiler (`gcc-mingw-w64-x86-64-posix`) and Wine.
- `tools/test/lib/c_programs.cjs` names the test programs and how the release
  compiles each source. A new C test is one entry there, one case per row of its
  `tests[]` table; `npm run test:c` runs those no other gate runs.
- A Linux program runs in the namespaces of the shell lane, without sanitizers at
  first, which is two to three times quicker; a mutant nothing noticed is judged
  again with the address and undefined behavior sanitizers. A Windows one is a real
  Windows binary under Wine; what only a real Windows shows stays on the hardware checks.
- The macOS sources compile against doubles of Apple's headers
  (`tools/test/support/darwin_portable`): the test answers for the kernel, so it
  judges the decisions, never the real layouts.
