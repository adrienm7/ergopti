---
name: verify-change
description: Select and run the gates that cover a change with verify-change.cjs, on a host matching CI, and add a JS check with the right suite ordinal. Use after every edit, before every commit and push, when a gate is red, when adding a tools/test check or an npm test script, or for "lance les tests", "vérifie", "run the gates", "is this green".
---

# Verifying a change

A green suite is not evidence unless it is the suite that covers what you
changed. The AHK runner and the JS gate cover **disjoint ground**.

## 1. Let the tool pick the gates

```bash
node ./tools/test/verify-change.cjs           # run every gate this change needs
node ./tools/test/verify-change.cjs --plan    # just show which gates, and why
node ./tools/test/verify-change.cjs --all     # explicit full audit, not a micro-commit prerequisite
node ./tools/test/verify-change.cjs --all --diagnose  # classify extra historical/environment reds
node ./tools/test/verify-change.cjs --range=origin/dev..HEAD
```

It reads the working tree (or a range), maps each file to the gates that can
catch a regression in it, prints that reasoning, then runs them and exits
non-zero on failure. Prefer it over remembering the table below.

Three selections are added to the file rules:

- **Always-run cross-cutting checks** (`cross-cutting`, `npm run test:js:always`):
  every check marked `"always": true` in `tools/test/features/*/suite.json` —
  path and product-name ratchets, npm alias parity, i18n key resolution, shared
  literals, the architecture diagram, the format gate. They run for every
  change because a change anywhere can move them; keep each one fast, and mark
  a new repository-wide ratchet `"always": true` in its manifest entry.
- **Checks that read a changed file without naming it**, from `tools/data/check-scans.json`
  and their source; on Linux the runner refuses a check that opens any other file.
- **Feature tests on every OS**: a source under a feature folder (a folder such
  as `tap_hold/` present in at least two of `_shared/`, `windows/`, `macos/`,
  `linux/`), its shared corpus, or a `menu/data/` line naming the feature,
  selects the three driver suites (`ahk-suite`, `hs`, `linux`) and the
  feature's JS checks (`feature-js`, the checks whose test file name names the
  feature). `test-verify-change-features.cjs` fails when a test belongs to no
  gate or a feature folder maps to no test.
- **Only the tests of the change run** (everything but `--all`): each driver
  suite runs the test files of the touched features (those whose path names
  the feature, plus the tests loading the feature's test helpers; a source in a
  sub-area such as `core/network/` narrows to the tests naming it), each changed
  test file, and the tests that name a changed source no feature owns. The
  runners take the list with `run_all.ahk --files=<list>` and
  `tests/run.lua --files=<list>` (paths relative to `apps/ergoptia/src/windows/tests/` or
  the Lua driver root). The JS gate runs the feature checks and the checks whose
  script (or a module it requires directly) names a changed file. On Windows both Lua suites run in WSL with the Linux PATH only (the
  appended Windows PATH makes every `command -v` probe crawl); without WSL they
  are skipped with that reason. The Lua end-to-end runners are deferred to CI
  on Windows (through WSL they took 10 to 52 min), and the format gate checks the
  change's own files (`format.cjs --check-changed`; the whole tree took 9 min).
  The complete suites run in CI and with `--all`. A tap-hold change ran 458
  AHK tests in about 4 min on the maintainer's PC.
- **One queue over the cores**: the JS checks run over one queue, longest first
  (`unit-durations.json`, which only orders them; refresh it from full runs
  with `node tools/test/update-unit-durations.cjs <journals and logs>`), and
  the Lua files in short shards (`run-lua-shards.cjs`), all under the same job
  slots (`tools/test/lib/job-slots.cjs`). To run a complete Lua suite the same way:
  `node tools/test/run-lua-shards.cjs --driver=macos --all` (or `linux`).
- **What passed on this commit is not run again**: on a committed, clean tree
  each unit that ran and passed is kept for that exact commit, history, host
  and set of changed files (`tools/test/lib/gate-evidence.cjs`), so the pre-push hook only
  runs what is left and a red run repeats only its reds. `--fresh` ignores it.
  Commit before you verify: an uncommitted tree leaves no evidence.
- **Only reds the change introduced block** (scoped runs, so the pre-push
  hook too): a red JS check whose declared host prerequisite (`"requires"` in
  its suite.json entry: `python3`, `pwsh`, `symlink`, `git-long-paths`,
  probed by `tools/test/lib/host-prerequisites.cjs`) is missing here is
  reported as not run here; the other red checks are re-run alone, then on the
  base of the change in a temporary worktree (`tools/test/lib/change-verdict.cjs`);
  a red that says there what it says here is pre-existing and reported
  (`tools/test/lib/check-outputs.cjs` compares the lines). Lua suites are judged
  test by test, the other gates by the failures their output names
  (`tools/test/lib/gate-failures.cjs`): a gate that names none, or stopped before
  its end, always blocks. Each base answer is kept for that base commit.
  Hosted CI never skips a prerequisite. Declare `"requires"` on a check that
  needs a host tool, rather than reading its error text.
- **Interrupting it fails it**: a gate stopped by Ctrl+C or a kill ends the run
  with exit 130, and the `pre-push` hook traps INT/TERM/HUP and aborts the push.
  Each gate prints its elapsed time.

Before every push run it over the pushed range
(`--range=origin/dev..HEAD`); the `.husky/pre-push` hook enforces it.

The default change-scoped run is the commit gate. `--all` is an explicit audit;
it can expose unrelated historical debt. `--all --diagnose` classifies a red as
a candidate regression when the current diff selects that gate, baseline/history
when the extra gate does not cover the diff, or environment when the command
could not run. Classification is triage, not exoneration: inspect the exact
assertion and reproduce it against the baseline before calling it unrelated.

A small isolated edit does not require a persistent plan merely because an
unrelated full-audit check is red. If every gate selected by the edit passes,
report the historical red separately. Multi-file campaigns, audit queues, and
high-risk state migrations still deserve a durable plan proportional to scope.

## 1b. Run on a host that matches CI, or the reds are not yours

`verify-change` (except `--plan`) and `npm run test:js` (except `--list-features`) refuse to start when the host
differs from the hosted runners (`tools/test/lib/host-toolchain.cjs`, pinned by `test-host-toolchain.cjs`):

- Node exactly as pinned in `.node-version` (generator output and Unicode tables follow the Node release);
- on Linux and macOS, `lua` must be Lua 5.4, the run must not be root, `pwsh` must be on PATH, and `USER` and
  `LOGNAME` must be set.

Fix the host instead of reading its reds: select the pinned Node (`n`, `fnm`, `nvm` or the official tarball), point
`lua` at `lua5.4` (`update-alternatives` or a shim first in PATH), run as a normal user, install PowerShell. A cloud
container starts as root with Lua 5.1 and an older Node: on 2026-10-24 about twenty "failing" gates were only these
four differences.

A Linux host runs the Windows driver's gates under Wine; install it, and every
other tool above, with `sudo bash tools/dev/install-cloud-host.sh`. Without Wine
those gates are deferred with that command, never passed.

- `ahk-parse` loads `Ergoptia.ahk`, `tests/run_all.ahk` and
  `tests/e2e/run_e2e.ahk`, then starts the real driver in three states (20 s);
- `ahk-suite` loads the same three, then runs the change's test files and every meta
  test, over one disposable Wine desktop per CPU. A time budget cuts from the end: the
  tests that name nothing of the change come last, and the next run on the commit starts
  with the files the budget left out;
- `ahk-e2e` runs the end-to-end corpus.

`tools/test/ahk-wine-ledger.json` lists the tests Wine cannot pass, each with
its cause. It only shrinks: a red outside it blocks unless the same test is also
red on the base, and a listed test that passes must be removed from it. Never
weaken a test to please Wine, and never list a new red: fix it. The Windows CI
stays the authority, a green under Wine is not a green on Windows. Replay some
files, or the whole suite, with:

```bash
node tools/test/run-ahk-wine-suite.cjs --files=<list> --report=<json>
node tools/test/run-ahk-wine-suite.cjs --all --budget=3600
```

Two gates run what only a dev push used to run, when the change reaches it:

- `site` (`npm run test:site`): a change of what a page shows, or of what the site
  reads, builds the production site, checks its search engine rules, walks the smoke
  routes and measures the visual geometry in the three listed languages. It needs a
  Chromium (`CHROMIUM_EXECUTABLE` names one); WebKit runs in CI only;
- `rename-drill` (`npm run test:rename-drill:linux`): a change of the manifests, of the
  maintainer movers or of the drill moves every movable root and renames the application
  in two scratch copies of the last commit.

A red that looks random: [references/unstable-tests.md](references/unstable-tests.md).

## 2. Two silent failures it checks first

Both are instant, and both describe bugs that a **passing** suite hides.

- **A test file `run_all.ahk` does not `#Include` never runs** (those beside a
  module: through `support/module_tests.ahk`), and a pass proves nothing of it.
- **`_DriverFuncBody("Name")` returns `""` for a name it cannot find**, so every
  ABSENCE assertion built on it passes vacuously. AHK v2 makes this sharper than
  it looks: a call to a function that does not exist is _not_ a load-time error —
  the name resolves as a variable — and production call sites are usually wrapped
  in `try`, so a typo or a half-finished rename yields a green test, no error and
  no log line anywhere.

Guard every source-scanning test with `Assert(Body != "", …)` for this reason.

## 3. The file-to-gate map, and why each pairing exists

| You touched                                 | Gate that catches it                      | Why it is not obvious                                                                   |
| ------------------------------------------- | ----------------------------------------- | --------------------------------------------------------------------------------------- |
| any `.ahk`                                  | `test:ahk-encoding`                       | a lost BOM or a stray CRLF breaks the parser in ways the error message does not explain |
| `windows/**.ahk`                            | AHK `run_all.ahk`                         | the unit + meta suite                                                                   |
| `windows/**.ahk` outside `tests/`           | AHK `tests/e2e/run_e2e.ahk`               | behavior, not just structure                                                            |
| an `ADAPTER_*` map, `_shared/core/ports/**` | **`test:js`**                             | port compliance runs ONLY in the JS gate                                                |
| `_shared/**`, any shared constant           | **`test:js`** (+ `test:hs`, `test:linux`) | single-source and cross-driver parity checks                                            |
| `locales/**`, any user-facing string        | **`test:js`**                             | the translations audit                                                                  |
| `macos/**`                                  | `test:hs`                                 | —                                                                                       |
| `linux/**`                                  | `test:linux`                              | —                                                                                       |
| a page, or data the site reads              | `test:site`                               | a view that leaves the site makes its geometry list stale                               |
| `manifest/**`, `tools/maintainer/**`        | `test:rename-drill:linux`                 | the gates of the renamed tree run nowhere else before the push                          |
| section banners, anything                   | `lint:conventions:strict`                 | already enforced by the pre-commit hook                                                 |

**The row that has actually bitten us:** adding one name to an `ADAPTER_*`
contract map left the AHK suite at a full 3380/3380 green while the
cross-driver port contract was broken. `test:js` was the only thing that saw it.
That map declares the port every driver must satisfy — a Windows-only helper
belongs in the adapter file but **not** in the map.

Historical Markdown under `docs/audits/performance/` selects `report-style`
(the strict convention lint), without the complete JS suite. Other Markdown
keeps its existing JS coverage. Mixed changes retain every applicable gate;
when JS is selected, it already runs the same convention lint, so report-style
is omitted as a proven duplicate, including in full audits.
In diagnostic mode, a failure of that covering JS suite remains blocking for
the report change; inspect the exact failing check before attributing its cause.

`test:doc-paths` only rejects obsolete pre-reorganization driver roots in
Markdown under `apps/ergoptia/`. It is not a general Markdown link checker
and does not inspect audit reports. Check changed links and moved references
directly; never describe a green doc-paths result as proof that every link works.

## 4. What "the full local gate" means

`npm run test:js` is the one that gets skipped and the one that matters: it wraps
the pinned-source-read ratchet, `lint:conventions:strict`, port compliance,
priority parity, the translations audit and the TOML format check. **A green AHK
suite can still ship a red CI.**

If `test:js` runs fewer checks than the `planned_count` that
`npm run test:js -- --list-features` prints, or any `MODULE_NOT_FOUND`, the gate did not run — install
dependencies first (`npm ci`, hooks included).

## 4b. Adding a JS check

Every JS check is one entry of a `tools/test/features/<feature>/suite.json`;
`tools/test/test-js-feature-inventory.cjs` refuses a check without one.

1. Write the test in `tools/test/` with a file header and a root-cause note,
   and make it able to fail (skill `false-green-tests`).
2. Add the npm script (`"test:<name>": "node ./tools/test/<file>.cjs"`).
3. Append the entry at the **end** of the feature's `checks` array: a unique
   `id`, `ordinal` = the highest ordinal of every suite on your branch + 1
   (global ordinals are contiguous from 1 and increase within each file),
   `name`, `cmd`, `args`, `repro`; `"always": true` for a repository-wide
   ratchet, `"requires"` for a host tool.
4. Run `node tools/test/test-js-feature-inventory.cjs`, then
   `npm run record:check-scans` (Linux, strace).

Two branches that each took the next ordinal collide when integrated; the
integrator keeps both and runs
`node tools/dev/coordinator/renumber-suite-ordinals.cjs`, then
`npm run merge:check-scans` (skill `coordinate-cloud-sessions`).

## 5. Before committing

Run the gates, then follow `ship-fix` (regression test encoding the root cause)
and `commit-and-push` (one fix per commit, never push `dev` or `main`). The
pre-commit hook enforces conventions but knows nothing about the suites — it is
not a substitute for this step.
