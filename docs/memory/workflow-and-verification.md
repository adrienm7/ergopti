<!-- docs/memory/workflow-and-verification.md -->

# Workflow and verification memory

## Repository safety

### project-edit-of-a-mount-is-lost-without-a-conflict

A module mount is a tracked copy of a package file at its old path, so Git sees
no rename when a module moves. A commit of an older branch applies to the copy
with no conflict, `npm run gen` rewrites the copy from the package, and the
work is gone with every gate green (found 2026-12-22, before any loss was
seen). `git cherry-pick` runs no pre-commit hook, so the hook alone cannot stop
it: `check-mount-edits.cjs` also reads each commit of a pushed range. Action:
after replaying an older branch's commits, and before any generation, run
`node tools/dev/coordinator/backport-mount-edits.cjs --base=<revision before>`.

### feedback-commit-push

Never push `dev` or `main` without explicit approval in the current
conversation. Local commits do not imply release approval.

### development-and-release-branches

Develop on `dev`; advance `main` by fast-forward from `dev` only for a release
explicitly authorized by the maintainer. Do not develop or commit directly on
`main`. The October 12 historical consolidation had explicit permission for
exceptional merges; that permission is not a standing exception for later work.
Native qualification remains distinct from integration: if the maintainer
explicitly requests integration before device receiving, preserve the missing
receiving in TODO and the handover rather than reporting a native pass.

### feedback-agents-start-from-dev

The maintainer (2026-11-23): all work is based on `dev`, always the newest
Ergopti. Claude Code's `isolation: "worktree"` creates the agent's worktree
from the remote's default branch, `main`, which was three weeks and one tree
reorganization behind dev; three agents read stale paths. Action: fetch
`origin/dev` before delegating, give each agent the exact commit to start from
with `git switch -C <branch> <commit>` as its first step, and check
`git merge-base --is-ancestor <commit> HEAD` on its branch before integrating
(skill `orchestrate-pass`).

### feedback-hooks-installed-before-committing

`npm ci --ignore-scripts` skips Husky's `prepare`, so the pre-commit hook
(format, regeneration of staged sources' projections, lint) and the
commit-msg identity check never ran in a cloud session and its agents
(2026-11-23); CI then found an unformatted file and a stale parity table.
Action: before the first commit in any checkout or worktree, check
`git config core.hooksPath` is `.husky`, else run `npx husky install`.

### project-stable-version-release-as

ci.yml's `Compute tag and version` numbers the next stable tag from the
subjects since the last one: any `feat` bumps the minor, `!:` or `BREAKING:`
the major. To force a version, put a line of its own `Release-As: 1.0.4` in a
commit message after the last stable tag (`git commit --trailer
'Release-As: 1.0.4'`); the newest such commit wins. It must be MAJOR.MINOR.PATCH
with no `v` or leading zeros, strictly greater than the last stable tag and not
an existing tag, or the plan fails rather than falling back to the computed
bump. dev ignores it with a notice. Never write such a line in prose: an
explanatory commit that starts a line with `Release-As:` reaches main too.

### project-fast-prerelease-shared-units

`prerelease-fast.yml` publishes an untested dev prerelease (Windows and/or
Linux, or all three with macOS, which must be offered to the dev updaters)
through the composite actions `build-windows`, `build-linux`,
`build-managed-ollama`, `build-macos` and `publish-release` that ci.yml's
package, E2E Ollama build and release jobs also run; a fast macOS build
stamps `CFBundleVersion` `B.R` (published appcast build, fast run number)
because Sparkle would never offer a run number below ci.yml's;
`tools/test/ci-pipeline.cjs` inlines their steps into the calling job, so a
workflow contract test still finds each step in its job. Change a build or
publication step in the action, never in a caller. Its default tag
`vX.Y.Z-dev.N.fast.M` is owned by no update channel, so ci.yml's dev counter,
its published-commit guard, the feeds and `build_changelog.py` (which
`--exclude`s it) ignore it; keep it out of `series_re` and channels.json
(docs/tooling/fast-prerelease.md).

### project-explicit-dev-fetch-tracking

A cloud checkout can have `remote.origin.fetch` limited to main. In that case,
`git fetch origin dev` downloads FETCH_HEAD but leaves origin/dev stale. Ensure
an additive `+refs/heads/dev:refs/remotes/origin/dev` mapping and dev upstream
`refs/heads/dev`, then fetch and compare origin/dev with
`git ls-remote origin refs/heads/dev` before integration. Preserve other fetch
mappings; never infer current dev from a main-only upstream.

### feedback-archive-finished-cloud-sessions

The maintainer asked (2026-11-06) that every cloud session or container an
agent starts (`create_session`, worktree agents) is archived as soon as its
work is finished and its result collected, to keep the session list clean.
Action: once a child session has reported and its branch is pushed or
integrated, call `archive_session` on it in the same turn; never leave a
finished child idle.

### feedback-test-before-merge

Live-driver fixes stay on their branch until the maintainer has exercised them
in the real application. Automated tests cannot model every keyboard host.

### feedback-stash-drop-by-index-trap

Stash indices move after every deletion. Re-resolve the exact stash object id
before dropping another entry; never iterate destructive operations over stale
numeric indices.

### project-git-stash-in-this-checkout-pops-a-stranger

This checkout may contain stashes created by other worktrees. Inspect stash
parents and paths before applying or dropping one.

### project-fix-branches-fast-forward-only

The maintainer runs one agent per OS on `fix/windows`, `fix/macos` and
`fix/linux`, and Codex agents also push straight to dev with the maintainer's
credentials. dev and main stay linear (maintainer, 2026-10-21): bring a
`fix/*` branch's missing commits onto dev by rebase or cherry-pick, never
`git merge`, then fast-forward the `fix/*` branch to dev only when it is an
ancestor (never a rewrite). Fetch and rebase onto origin/dev right before any
push. Preflight before pushing dev: push HEAD to `tmp/preflight-dev` and run
`gh workflow run ci.yml --ref tmp/preflight-dev -f scope=complete`; push
dev only once that run is green.

### project-hook-failure-from-a-foreign-dirty-file

When a pre-commit hook fails because of another agent's uncommitted file,
wait until that file is committed, or commit through a private index
(`GIT_INDEX_FILE` seeded from `HEAD`, only the owned paths added) with the
hooks still running, then move the branch with a compare-and-swap
`git update-ref <ref> <new> <old>`. Never use `--no-verify`: it skips the gates
for the owned paths too. Quality over speed: never weaken a test to land.

### project-pre-commit-formatters

Run the pinned ruff 0.15.8 and Prettier on the changed files before every
commit.

### project-todo-checklist-conventions

Each open item has one place, so that a session reads only the page it needs
(maintainer, 2026-12-30). `TODO.md`: code work for 2.0. `TODO_v3.md`: whatever
waits until after 2.0. `TODO-tests-windows.md`, `TODO-tests-macos.md` and
`TODO-tests-linux.md`: every check a real machine or a person must do, never
in `TODO.md`; a check for several systems gets one line in the page of each.
A code item that waits for such a check stays in `TODO.md` and names it.
A new line of those pages carries a `field-point` id: add the point to the
`field_todo_coverage.json` of that system, then write the table again with
`tools/dev/field-report/field-todo-summary.py --os <os> --doc`.

These pages hold open work only, with no separate
handoff file (an agent writes what is left into the item itself). A finished
item is removed and its lessons go to `docs/memory`; its history stays in Git
(`git log --follow -p -- TODO.md`; the long form before the 2026-11-17 pruning
is `git show e20edbf92b:TODO.md`, before the 2026-10-31 shrink
`git show 2a0083cb11:TODO.md`, before the 2026-10-31 pass
`git show 1aa287427a:TODO.md`, before the 2026-10-30 pass
`git show 7f80d3d141:TODO.md`). The hardware checks live only in
`TODO-tests-macos.md`, `TODO-tests-windows.md` and `TODO-tests-linux.md`, one
line per check naming the field-run step or hand action and the commits it
confirms; phone trials and other hands-on tasks are in `TODO-local.md`.
`TODO.md` keeps what is in progress, the themes of "Remaining code work" (one
session each, with the folders it owns), "Mutation and coverage",
"Maintainer decisions pending" and "Maintainer's own tasks" (the form before
the 2026-12-29 pass is `git show 97e6c51dca:TODO.md`). Commit ids written before
2026-11-16 in older documents may name the pre-rewrite dev history (git
filter-repo replaced the « Claude » identities that day); find the commit by
its subject on the current `dev` when an id no longer resolves.
Item numbers are stable and never reused. Tags:
**[CODE]** software to write or adopt; **[CI]** only a hosted or native CI run
qualifies it; **[PHYS-W]**, **[PHYS-M]**, **[PHYS-L]** needs a real Windows PC,
Mac or Linux machine. Open questions sit in TODO's "Maintainer decisions
pending", each naming the default kept meanwhile; an answer moves into the
item or into [maintainer decisions](maintainer-decisions.md).

### project-physical-qualification-stays-open

Unless an item says otherwise, native macOS and Linux qualification and every
physical-device acceptance stay OPEN and their qualification flags false:
portable tests, containers and software-supplied events are never physical
evidence. The maintainer has a Windows PC (physical tests on request) and a
work Mac (reproduce on CI first, then ask for at most one short command); there
is no Linux machine.

### feedback-local-load-and-disk

Maintainer, 2026-11-17: at most 5-6 agents at once on the maintainer's PC and
at most 2 of them running heavy local suites (full AHK groups, WSL Lua suites,
interactive desktop checks); prefer CI on temporary `ci/verify-<sha>` branches,
deleted after reading. After each agent, remove its worktree and scratch files;
purge stale scratch folders, the WSL root account's copies and the npm cache, and
compact the WSL disk image when no agent uses WSL (C: once fell to 2.8 GB free).

### project-preserve-external-runtimes-during-tests

Tests and probes never kill an external Ollama server, the personal locator or
another live process, never download runtimes or models without authorization,
and keep large artifacts on owned D: storage (C: ran out of space during site
and runtime checks).

### project-field-report-collectors-share-one-git-contract

The three `tools/dev/field-report/collect-*-field-report` collectors take their branch prefix,
report folder and base config key from `identifiers.json` `field_report`; the two
shell ones share `tools/dev/field-report/field-report-git.sh`, which the PowerShell one
mirrors by hand, so change a git step in both. The same holds for the step
runner (`tools/dev/field-report/field-report-steps.sh`: "step k/N", heartbeat, bound,
`step_times.tsv`) and the machine facts: a step output line
`fact<TAB><type><TAB>key=value...` is what `tools/dev/field-report/field-report-facts.py`
reads into `env.json` and the analysis ranks (two drivers at once first). A new
fact needs no parser change, only its type in `FACT_TYPES`. On Windows a WMI
query costs about 2.4 s on the maintainer's PC: find processes with
`Get-Process` and ask `Win32_Process` once per new pid, never a `LIKE` scan per
sample; write every epoch with the invariant culture (a French Windows writes a
decimal comma the timeline cannot parse).

## Communication

### feedback-times-in-paris

State every time told to the maintainer in Paris time (Europe/Paris, with the
CET/CEST offset applied), never in UTC. Tools, CI and schedulers report UTC;
convert before writing it, for example with `TZ=Europe/Paris date`.

### feedback-maintainer-commands-absolute

Every command an agent asks the maintainer to run names its programs by
absolute path (`/bin/ls ~/Library/Keyboard\ Layouts`, `/usr/bin/defaults read
com.apple.HIToolbox`, `/usr/bin/plutil -p`, `/usr/bin/swiftc`, a
`%SystemRoot%\System32` path on Windows). The maintainer aliases common
commands (an eza-style `ls`) and their PATH can hold replacements, so a bare
name shows a different program's output or options. This follows
`decision-absolute-command-paths` in `maintainer-decisions.md`.

## Verification

### feedback-regression-tests

Scoped verification runs `format:check` independently of the JS suite when a
formatter-owned source changes. `test:format-gate` tests the formatter wrapper;
it does not check the checkout's formatting. CI checks formatting before JS,
so passing all JS checks alone cannot establish that this prerequisite passes.
Action: use the verification planner and install the repository's Git hooks
with `npm run prepare` in a fresh coding checkout.

Every requested bug fix needs a regression test for its root cause. A source
scan is appropriate only when behavior cannot be called directly.

### feedback-local-gate-mirrors-ci

Use the repository verification planner and run every selected gate. A green
subset is not a green change, and the supported Node engine floor matters.

### project-host-toolchain-matches-ci

Local runners refuse a host that differs from the hosted runners
(`tools/test/lib/host-toolchain.cjs`): Node exactly as in `.node-version`, and on
Linux and macOS `lua` as Lua 5.4, a non-root user, `pwsh` on PATH and `USER`/`LOGNAME` set. On
2026-10-24 a cloud container (root, Lua 5.1, Node 22.22.0, no pwsh) produced about
twenty false reds: `table.pack` missing, uid and sudo paths, Unicode 16 generator
output, PowerShell gates. Fix the host before triaging any red. Plans
(`verify-change --plan`) and `--list-features` execute nothing and skip the check.

### project-js-driver-gates-share-generated-writers

Do not run JS and driver suites concurrently in one checkout. The manifest
generator and JS drift guards write, mutate and restore live generated outputs;
`test-features-manifest-no-drift.cjs` even rewrites unchanged snapshots. A driver
reader can observe a truncated or deliberately mutated manifest. Let JS finish
before starting driver verification, as the normal verification planner does.
Atomic generator publication alone would not isolate the guards' mutations.

### project-red-gate-triage

A red outcome is not automatic proof that the current diff caused it. The
default `verify-change` run is the commit gate because it selects checks by
changed surface. Use `--all --diagnose` to classify extra reds as a candidate
regression, baseline/history, or environment; reproduce the exact failure
against the baseline before declaring it unrelated. An unrelated full-audit red
is reported but does not turn a passing scoped micro-change into a regression.

### project-build-linux-step-times-out-on-windows

`build-domain.cjs` caps its `build:linux` step at 60 s. On a Windows checkout
that step once copied ~609 files through MSYS bash in ~89 s, aborted mid-copy
and took three `test:js` checks down with it: features-manifest no-drift, the
drift-guard coverage test, and the generator registry. Measured 2026-09-26 the
whole `build:domain` pipeline took 19 s there. Confirm with a direct run before
spending time on those reds; a timeout is environment, not drift.

### project-windows-bare-bash-is-wsl

From PowerShell or cmd a bare `bash`, and Python's `shutil.which("bash")`, is
WSL's launcher: the script runs inside Linux with `/mnt/<drive>` paths and a
`.git` file naming a Windows path. From Git Bash the same name is Git's bash,
so six JS checks were red from PowerShell only (2026-09-26). npm runs every
script line through cmd.exe, so the same holds for a package.json script: the
`test:linux` gates once ran the Linux suite inside WSL from PowerShell. Action:
spawn bash through `tools/lib/host/git-bash.cjs` or `tools/lib/host/git_bash.py`, start
a bash script from package.json with `node ./tools/lib/host/git-bash.cjs <script>`,
and let node spawn any other program (`tools/test/run-linux-lua.cjs` picks the
Lua runtime). `test-bash-resolution.cjs` rejects a bare bash or sh in a spawn,
an exec command string, a Python argument list or a package.json script, a
second resolver, and a PATH lookup. Off Windows the resolvers answer
`/bin/bash`, the interpreter the `#!/bin/bash` scripts name (bash 3.2 on
macOS).

### project-linux-suite-windows-test-mode

`test:linux` and `test:linux:e2e` certify the actual POSIX target. On Windows,
`tools/test/run-linux-lua.cjs` requires Linux LuaJIT in the default WSL
distribution, verifies `jit.os` and the runtime version, then uses
`wsl.exe --cd <absolute current driver root> --exec luajit <entry> <arguments>`.
It runs the current checkout bytes and preserves the native exit status without
shell reconstruction. Missing WSL or Linux LuaJIT fails preparation; it never
falls back to Windows Lua. Linux and macOS retain direct runtime selection.

`findRuntime()` remains a host-runtime locator for deliberately native diagnostic
fixtures. `linux/tests/win_compat.lua` supports those Windows-host observations:
its `/tmp` and HOME namespaces, drive mapping, `pwd -W` and Git userland bridge
are test infrastructure, not proof of POSIX child exit status, byte-preserving
files, permissions or kernel behavior. A mandatory Linux observation must execute
on the native target, without a skip or an assertion relaxed for Windows.

### project-luajit-popen-is-not-an-exit-receipt

LuaJIT's Lua 5.1 `io.popen():close()` can return true after a child exits with
an error. Use the E2E child-capture helper's actual wait status instead of
inferring success from printed output. Decode LuaJIT's numeric wait status
and PUC Lua's exit tuple explicitly. Publish successful scenario results only
after native cleanup; an intentionally fatal output refusal needs its exact
nonzero exit and a separate failure receipt, never a healthy cleanup claim.

### project-refused-port-fixture-is-an-unheld-port

A bound socket that never listens refuses a connection on Linux, but XNU's
`tcp_input` silently drops a SYN matching a TCPS_CLOSED socket, so on macOS
the client waits until its deadline instead of getting ECONNREFUSED. A fixture
that needs a refused endpoint reserves a port and closes it before use (a RST on
every OS), and its portable control proves no socket holds the port.

### project-python-format-uses-the-pinned-ruff

`format:check` runs ruff at the version pinned in CI (0.15.8), whose line
wrapping differs from newer releases. Format Python with that exact version
before committing; a newer local ruff can accept a file the CI check refuses,
and that refusal blocks every lane.

### project-plans-are-proportional

Small isolated edits do not need a persistent plan. Use a short checklist for a
multi-file or risky change, and a durable artifact-backed plan for an audit,
campaign, migration, or series of dependent commits. A red unrelated historical
check does not by itself expand the work into a planned campaign.

### project-gate-scripts-must-be-wired

A script under `tools/test/` is not a gate until the normal suite invokes it.
When adding a guard, prove it is wired into the command developers actually run.

### project-source-scan-loops-need-a-floor

A scan that finds zero subjects is a false green. Assert a meaningful minimum
match count before asserting that every match is valid.

### project-source-scanning-guards-must-strip-comments

Source-policy tests must distinguish executable code from comments and strings,
otherwise documentation can trigger failures or make a forbidden token appear
covered.

### project-corpus-harness-must-model-the-matching-rule

Corpus tests must use the production matching semantics, including boundaries,
case flags, and precedence. A simplified oracle can bless the wrong behavior.

### project-corpus-harness-must-not-decide-the-answer

Expected values must be independent of the implementation under test. Do not
derive both the answer and the assertion through the same production helper.

### project-a-green-probe-can-mean-redundant-guards

If a mutation probe remains green, determine whether another guard catches the
same defect before calling the test vacuous.

### project-hs-partial-fixes-and-false-green-tests

For lifecycle bug classes, test every construction, activation, callback, and
teardown sibling. A test covering only the originally reported call site can
stay green while the same invariant remains broken elsewhere.

### project-a-test-must-own-every-module-its-subject-asks

Isolated tests must stub or reload every module their subject imports. Accidental
module-cache state makes suite order part of the result.

### project-a-boolean-return-that-means-two-things-hides-a-stale-test

Do not overload one boolean with operational success and state change. Tests can
otherwise pass while checking the wrong contract.

### project-drift-guard-precondition-not-a-flake

Drift guards may require generated prerequisites or a clean index. Establish and
report those preconditions explicitly instead of retrying a deterministic red.

### project-release-gates-scan-versioned-input

Parity and release scans enumerate the Git index. Untracked personal/runtime
files must not alter release evidence.

### feedback-ahk-suite-needs-temp-space

The AHK runner writes process-specific results under `%TEMP%`. Low free space can
produce misleading assertion failures; check the newest result file and disk
space before debugging the test body.

### project-ahk-temp-path-spelling

Windows may enumerate `%TEMP%` through a different long/short path spelling than
the caller used. `A_LoopFileFullPath` also rewrites case. Store-scoped ledger
receipts must retain the supplied root prefix consistently across cold reads,
incremental reads and cache coverage; append `A_LoopFileName` to that root instead
of mixing canonical enumeration paths with caller-spelled metadata. Pin both
case variants in behavioral cache and history-seed tests.

### project-ahk-suite-runnable-here-plus-os-purity-ratchet-nondeterminism

The Windows AHK suite runs on this machine even when the launcher returns before
the child. Read the newest `%TEMP%/ergopti_test_results_*.txt`; do not declare the
suite unavailable.

### project-hosted-ci-evidence-limits

GitHub shows only about ten error annotations per step, so CI emits one bounded
aggregate notice; the hosted console log loses Unicode in test case names, so
count results from the execution manifest, not the console. Manual `ci.yml`
dispatches choose `os_lanes` (all, one OS or a pair) and `scope`, run under a
per-run concurrency group, and never run Release / Publish, which stays push-only.
A dev push that publishes nothing, or a pull request, runs only the native
lanes its changed files affect (`tools/ci/scope/change-impact.cjs`, the one owner of
the rule; verify-change prints the same plan in the pre-push hook). A dev push
counts the changes of each part of the run (a Unit row, a lane's stages after
Unit, a Common lot, the site chain) from the newest dev run that proved that
part green (`job-ledger.cjs`; manual runs count). A part a newer run
left red runs again whole, whatever the push changes, until it is green; the run
summary and the persisted plan name it. The stages after Unit run only when a
change can reach a package or a launch. `impact-classes.cjs` names what breaks
less than a lane: packaged hotstring TOML and ratchet baselines run no OS lane,
translations and shared window assets only the unit tests that read them, one
unit test only itself, a lane's workflow only that lane, new npm scripts only
the lanes that run them. Common runs the checks the pre-push hook would select
(`common-scope.cjs`). `ci.yml`, `manifest/`, `tools/ci`, `tools/lib`, the
lockfile, toolchain pins and unclassified paths run everything, and
`test-ci-part-plan.cjs` fails on an unclassified tracked path. A tools file runs
the lanes whose workflow closure reaches it; a docs, site or driver file another
lane quotes keeps that lane. The Release preflight requires every lane the plan left out
skipped. A manual run of a branch narrows too (`scope=changed`, its default,
`run-level.cjs`): every part counts its changes from where the branch left
`base` (`dev` by default), and dev's own reds are named, not carried. A branch
that holds changes of `ci.yml` or `tools/ci` beside its base runs everything, so
compare it with the branch that brought them. main, a manual run of dev, one
whose scope is `complete` and every publishing run are complete:
they keep every lane and add what `ci-complete.yml` holds (screen readers, live
checks of the Windows driver, rename drill, layout installer, macOS updates). No timer starts one (maintainer,
2026-12-24: a full CI every night is computing for nothing). The run summary
lists why each lane ran and what a push left out (`complete-only.cjs`).
GitHub dispatches only a workflow file that exists on the default branch: to
run a job that only a branch has (2026-10-24, the macOS Swift, Go and Karabiner
header cells), push a throwaway `push`-triggered workflow to a
`tmp/ci-validate-*` ref and delete the ref afterwards; never add it to dev.

### project-planner-named-is-not-run

A path in a comment is no read (2026-12-29). A web source names `verify-change.cjs`
in prose, and the planner followed it to every tool the checks know: each AutoHotkey
test ran the site, and each new test, through `check-scans.json`, ran three systems.
A check of Common a job does not run joins neither that job's closure nor what it
reads (`unexecuted` in `change-impact.cjs`); what a job runs is what its commands
name, require or start by a whole path (`script-requires.cjs`). To find why a part
runs, read the reason in the run's plan, then look for who names the file.

### project-pre-push-verdict-reuse

The pre-push hook keeps each passing verify-change verdict in the Git common
directory (`ergopti-push-verdicts.json`, `tools/test/push-verdict.cjs`), keyed
on the stable patch-ids of the pushed commits. The same patches pushed again
on a base that descends from the verified one reuse it: only gates the current
plan adds, and gates the upstream changes to the patch's own files select,
run (`verify-change --only-gates`). When the remote moves during a run without
touching the pushed files, the hook rebases the clean current branch and
pushes it itself (the nested hook reuses the verdict), then stops the stale
push with exit 1: read its last line before treating that as a failure.

A working branch is measured from the pushed commit it differs from the least
(2026-12-29, `tools/test/lib/push-base.cjs`), whole tree against whole tree: the
tip of the integration branch it was started from or merged, else its own tip or
where it left dev. That tree passed this hook already. A child branch of 18 files
was measured from dev before, 1,059 files. Only a commit this checkout saw at the
tip of a remote branch counts: fetch the integration branch before starting from
it or merging it. Pushes to dev and main are measured from what they hold.

A refused push keeps what passed (2026-12-24). Every JS check, driver test file and
gate that passed is kept with its commit (`tools/test/lib/gate-evidence.cjs`); after
the fix, one runs again only when a file changed since then selects it
(`carried-evidence.cjs`), and the log names the commit it comes from. The checks of
every change, those that read the history, and everything after a changed dependency
or test runner run again. What only reads the tree (format, encoding, the checks of
every change, the Lua `tests/meta`) runs first and stops the push by itself in about
a minute.

### project-gate-speed-mechanisms

Measured 2026-12-22 on four cores: all JS checks took 33.5 minutes in three
fixed shares and the macOS Lua suite 22.5 minutes in one process. What made
the difference, in order: removing repeated work inside a few checks (14 of 869
held half the time), one longest-first queue over the cores, Lua shards, and
never running again what passed on the same commit. Before adding a check or
when one grows: profile it (`node --cpu-prof`), look for one text scanned,
parsed or formatted again per item, and share it with `memoizeBySource`
(`tools/lib/drivers/script-source.cjs`, frozen results) or, for a pure computation that
several processes repeat, `derived` (`tools/lib/host/derived-cache.cjs`, keyed on
its data and code). A shell script that starts a process per file is slow for
users too: `install.sh`, `ownership.sh` and `uninstall.sh` hash in batches. Deal
a check of many independent cases over the queue with `openShare`
(`lib/check-shares.cjs`), and run cases that mostly wait side by side with
`runChecks` (`lib/concurrent-checks.cjs`). A test fixture that saves
`package.loaded` entries must restore the absent ones too
(`helpers.keep_loaded`): in shards no earlier file may have loaded them.

A page test whose scenarios each open their own page runs them over one browser
per core with `runScenarios` (`tools/test/lib/browser-scenarios.cjs`); read its
printed times first, since one scenario that walks every locale alone sets the
length of the run. Registered generators start through
`tools/build/run-generator.cjs`, which writes a file only when it changes. An
identity taken from `PATH` must leave out what Git and npm prepend: the pre-push
hook sees another `PATH` than the shell that pushed. A CI job that needs the
history for its commits fetches it with `--filter=blob:none` (104 to 13 s), and
a script that pages through past runs reads them side by side
(`readGitHubApis`).

### project-macos-lane-runner-budget

Hosted macOS jobs share five concurrent runners across the account; a sixth
queues. Every native lane is strictly sequential (Unit, Integration, E2E, Build,
Install and launch, Verdict): a failure skips every later stage and no stage
runs beside another. Common alone runs its E2E jobs beside Integration, and
its Build waits for both. The macOS Build used to start after Integration beside
E2E and wait in `managed-ollama-reuse.cjs await-qualified` for both
qualified native inputs (measured 2026-10-20: the lane was bound by the runner
budget and by long cells, not by test time). It now needs `e2e-hs`, so the wait
is satisfied on its first poll and is kept only as the proof that both inputs
exist. The price is the E2E critical path added in front of Build, which the
maintainer estimates at +2 to +6 minutes overall; the gain is one readable
graph and no macOS minutes spent packaging a commit whose E2E is red. The
macOS 26 launcher XCTest and the native probes of the build host left Build for
the E2E cell `launcher-native` (measured in run 40176334355: about ten minutes
of the 16 Build spent outside its input wait), so Build only builds, packages
and signs, in about six minutes on a non-release run. The two clean managed
Ollama builds run in their own job, `e2e-ollama-build`, which `e2e-hs` and
Build need: a matrix cell cannot `needs` another cell, and in run 44072500520
the Intel receiving cell, polling beside a build still queued for a runner, hit
its 45-minute bound ("handoff never arrived"). Every E2E cell now starts after
both builds (the Intel build took about 12 minutes there), a few minutes more
on the stage in exchange for a receiver that cannot race its producer;
`macos-stage-roles.cjs` STAGE_JOBS owns the split and both jobs keep the name
"E2E tests", which the handoff's cell lookup reads. Inside each job the plan
starts the longest cells first: the Intel build, then the Intel XCTest and
runtime cells, the Apple silicon native cell, the launcher cell, with the short
tooltip cell and the dispatch-only cells last (run 40498535042: the Intel
XCTest cell queued 8.7 minutes behind short cells and ended the stage). The launcher cell's move out
of Build traded about one more macOS runner-minute per run (a second job's
setup) for a critical path about 7 to 10 minutes shorter.
On a push E2E holds seven macOS cells for five runners, two builds then five
cells, so neither of its jobs queues a macOS cell. The Intel
managed native role still runs its XCTest cohorts in a second cell, and the
test build runs four launch lots, two for each processor (scenarios in turn, a
proved fresh runner between them via `macos_launch_reset.py`), beside the cold
cell: five macOS jobs.

GitHub had no Apple silicon Mac for 41 of the 80 jobs that asked for one on
2026-12-22 and 23, while `macos-26-intel` (same macOS, Xcode 26.6 and SDK 26.5)
was served within 15 s in the four tries of a trial. That image only builds:
Hammerspoon, `NSOpenPanel` and the application switcher never answer there (run
51506311593). Every run, a release included since 2026-12-24, therefore builds on it and launches on
`macos-15-intel`, and its Apple silicon cells, the launcher XCTest of macOS 26 among them, stand beside the stages in the
`apple-*` jobs (`applePlan` of `macos-stage-roles.cjs`), which run the stage jobs'
own steps through a YAML anchor and which no stage needs. « Verdict (Apple
silicon) » is red for a cell that failed. One GitHub never started is « not proven
on Apple silicon », with the last day it was proven: red for macOS 15 in a run that
publishes and on main, never for macOS 26, which holds nothing back until GitHub
serves it reliably. GitHub may still color the lane « cancelled » for a Mac it did
not have: Release reads the lane's `verdict` output, not that color. Build packages
the Apple silicon Ollama an earlier dev run qualified for the same sources
(`managed-ollama-reuse.cjs`), a dev prerelease too, and waits for its own only when
there is none; a stable release reuses nothing. The crash-on-launch guard of the
release archive runs in each launch lot, since no panel answers on the build image.

The last Apple silicon lot runs on macOS 26 instead of macOS 15 and, after
its scenarios, receives the cold MLX bootstrap Build used to run before signing,
from an application it builds itself (the receiver needs the build tree's pinned
Hammerspoon archive): Install and launch covers macOS 15 and 26 without a sixth
job, and Build runs no test (measured in run 40192411091: the cold step took 17 s of Build, the cold cell
3.5 minutes with its build). The verdict requires exactly one cold receipt per
cold-receiving cell of the plan (`receivesColdBootstrap`), so two, from
macos-15 and macos-latest. Action:
count macOS jobs per stage against the five-runner budget before splitting a
cell, and keep the receipt chain one link per stage (`PREDECESSORS` in
`tools/ci/verdicts/macos-stage-roles.cjs`); the chain refuses a missing stage. The
managed Ollama build and its qualification belong to macOS E2E on purpose;
Build downloads the `managed-ollama-inputs-*` it packages and republishes the
archives as `assets-managed-ollama-<architecture>`, so every published
`assets-*` file comes from a Build job. The cold bootstrap rebuilds its own
application at Install and launch on purpose.

### project-ci-run-timing-and-rerun-facts

`node tools/ci/verdicts/run-timing.cjs <run-id>` ranks a finished run's lanes, jobs
(with queue time) and steps; the report reporter prints the ten slowest AHK and
Lua tests. The account runs at most 20 jobs at once across every workflow,
5 on macOS (measured 2026-12-14, [CI timing](../tooling/ci-timing.md)): split a
job only where fewer than 20 run beside it, and shorten the Common lane first,
which set the whole run's length. Measured 2026-10-23: the Flatpak runtime download from Flathub took
34 to 45 minutes in three of five runs and under two otherwise, so the
Flatpak build (now a step of `package-linux`, installed by the `flatpak` install lot) ended the Linux lane; the runtimes are now cached before
the application is installed and the install step is bounded at 20 minutes.
`gh run rerun --failed` lists every job it did not execute again as a copy under
the new attempt with the original start and completion times, so the receipt of
such a job names the older attempt: `producingAttempt` in
`site-deploy-admission.cjs` maps the copy back. A launch-gate failure that a
rerun then passes used to be lost, because the evidence artifact is overwritten;
the failing attempt is now kept as `launch-gate-failed-*-attempt-N` (7 days).
The single "Quit did not end both processes within 10 s" (2026-10-22, scenario
`symlink_logs_dir`, passed on rerun) was the `osascript` Quit AppleEvent
timing out after 10 s with the launcher log silent since startup, not a slow
exit; the gate now records an unanswered Quit and which process outlived it.
Vendor-header C++ tests of the owned runtime compile only in
`remap-runtime-build.yml`, against Karabiner-Elements at the revision of
`remap_runtime_patch.py`.

### project-linux-container-host-only-reds

These reds on the Linux container are host limits, not bugs. Lua
`local-server-detection-native` needs `ss` (install iproute2). macOS
`new commits beyond origin/dev are clean` fails when the checkout or its
worktree admin folder is not owned by the running user: the suite isolates
`HOME`, so a global `safe.directory` is not read, and the same ownership breaks
the JS catalogue and clock-evidence gates' `git` calls. JS
`test-ahk-tap-follower`, `test-linux-install-sandbox`,
`test-linux-runtime-native-registration`, `test-macos-managed-bootstrap-http`,
`test-managed-ollama-protocol`, `test-managed-remote-retirement` (no pwsh),
`test-linux-deb-package-owner` (refuses root) and
`test-drift-guard-covers-every-output` (worktrees only, node_modules symlink).
As root, Lua fails every EACCES, unreadable or denied case, Linux test 102,
four `test_sqlite_first_open` native cases, the macOS screenshot EACCES, the two
mlx-repair unreadable neighbor cases, errors-log refuses denied, and the eight
`release-arming-physical` cases (they refuse root). Confirm a red with
`setpriv --reuid=65534 --regid=65534 --clear-groups` and `XDG_RUNTIME_DIR`
set. Run the macOS suite per group: one process slows down progressively there.

### project-js-gate-host-limits-on-windows

On a Windows host the full JS gate has a known set of host-bound reds that are
not product defects: symlink-privilege refusals (error 1314), Linux-only archive
assembly, the Linux installer sandbox service, drive-letter paths given to POSIX
constructors and backslash `LUA_CPATH`. Classify them with
`verify-change --all --diagnose` and compare with the hosted run before
attributing a red to a change.

### screen-reader-walk-determinism

Guidepup's NVDA and Orca clients keep only speech said while one of their own
commands captures; the walk taps each client's speech event into one
transcript (`tools/test/screen-reader/transcript.cjs`) and waits, bounded, for
silence before and after each move. Before trusting a finding or seeding
`baseline.json`, compare two hosted runs of one commit row by row: a row in
one report only is a harness race, not a page defect. Orca's X server has no
window manager (give the window the focus with `xdotool`), and Orca stays in
a field's focus mode after the field loses the focus (read
`DocumentPresenter.InFocusMode`).

### project-manual-windows-probes

Probes no command runs, kept on purpose for a question only a real Windows
session answers (maintainer, 2026-12-26). Under `tools/diagnostics/`:

- `ahk-line-sampler.ahk`: a running AHK script, the test runner included, is
  slow or stuck and the hot line is unknown.
- `run-windows-group7-window.ps1`: what a native tooltip costs in pixels, DPI
  and GDI objects, for one window chosen by handle and process.
- `run-windows-group7-send.ps1`: whether `SendEvent` or `SendInput` text
  arrives intact behind the native arbiter, before a send backend changes.
- `notepad-callers.ps1` (with `.ahk` and `.md`): whether the literal and AI
  acceptance callers land exactly in the modern Notepad.

Each runs on an interactive desktop with an idle keyboard and is manual
evidence, never a CI verdict.

## Audit and documentation evidence

### project-audit-findings-are-hypotheses

An audit finding is a hypothesis until reproduced against current source and
tests. Severity language is not evidence.

### project-audit-evidence-must-be-reproducible

Keep the exact command, subject count, and failing observation for audit claims.
Reject claims that depend only on a stale line number or narrative.

### project-audit-tracking-artifacts-are-unreliable

Audit Markdown becomes stale quickly. Once findings are closed, delete the
tracking artifact and retain only durable invariants here or in tests.

### project-plan-entries-go-stale-faster-than-code

Re-measure TODO and plan claims before acting. Code movement and prior fixes make
old counts unreliable.

### project-menu-manifest-json-is-generated

Edit the menu manifest's canonical source, not generated JSON. Run the owning
generator and its drift guard.

### project-md-gate-needs-eol-lf

Byte-compared generated Markdown needs `eol=lf`; otherwise a Windows checkout can
fail despite identical text.

### project-heredoc-normalises-trailing-newlines

Shell heredocs append a newline. Use exact-stdin helpers when payload bytes or a
missing terminal newline are part of the contract.

### project-python-slice-replace-can-shred-a-file

Do not perform broad scripted slice replacement without heading-based matching,
a dry run, corruption checks, and before/after structure comparison.

### project-repository-text-is-lf

`.gitattributes` makes LF the checkout and index contract for repository text,
including Markdown and scripts. AutoHotkey files additionally keep their UTF-8
BOM. Do not mass-renormalize an active dirty worktree: apply the attribute to
newly written files and let an explicitly reviewed normalization commit handle
pre-existing checkout drift.

### project-editor-formatting-uses-local-prettier

VS Code and Zed enable format-on-save only for the languages handled by the
repository's local Prettier and Svelte plugin. Global format-on-save stays off,
and tracked files prefer modified-range formatting. Both editors fall back to
the full buffer when range information is unavailable, so new files still
format without rewriting an ordinary tracked legacy file. Both editors prefer
LF for new files. Lua and AutoHotkey remain outside automatic formatting.

### project-private-payloads-need-explicit-formatter-config

Prettier resolves configuration from the target file, even when its executable
comes from the repository. Formatting a payload outside the checkout without
`--config <checkout>/.prettierrc` therefore changed quotes and indentation across
otherwise untouched source. Pass the explicit repository configuration for
private payloads, then compare their diff against the original bytes; AST
equivalence alone does not detect unrelated formatting churn.

## Agent context

### project-codeql-last-instance-is-not-the-fixing-commit

GitHub CodeQL keeps `most_recent_instance.commit_sha` at the last detected
vulnerable source after a finding becomes fixed. Verify the completed analysis
source separately from each alert's `state` and `fixed_at`; requiring that
instance field to equal the fixing commit falsely rejects a successful rescan.
A test-only finding still needs source-to-consumer review before dismissal.
Bounded original-code oracles can intentionally retain a defective expression;
prove their input bounds and keep large adversarial inputs on the corrected
production implementation. Dismiss only the specific reviewed finding with
its rationale, never the query or an entire test directory.

CodeQL's Go autobuilder can synthesize a repository-root module when it finds
none. Its `./...` package pattern then ignores directories beginning with `_`,
including `common`, and an apparently successful build can extract zero
packages. Shared Go code needs a discoverable module at its package root and
physical `go:embed` inputs before extraction. Generate those inputs from their
canonical owners and preserve the upstream application's separate module when
copying the package into a native build.

### feedback-never-restart-a-running-workflow

A multi-agent workflow must not be stopped, edited and resumed to inject a
requirement the user adds mid-run. The resume cache replays only the longest
unchanged prefix of calls, in issue order. In a parallel lane script, one edited
early prompt makes every later call run live, finished steps included. On
2026-09-23 three such restarts discarded agents that had worked 20 to 77
minutes; the elapsed time had been guessed from conversation turns. Route new
requirements to follow-up runs. Stop only for active damage, after measuring
in-flight time from transcript timestamps and asking the user. Follow the
`workflow-change-control` skill.

### project-agent-startup-is-routing-only

`AGENTS.md` contains the small cross-agent safety, routing, and universal
delivery contract. Keep catalog tables, driver details, audit procedures, and
examples in on-demand skills or memory; duplicating them in startup files
spends context and creates stale authorities.

### project-universal-code-authorities

`AGENTS.md` owns rules that apply to every code change; the strict convention
lint owns mechanical style, and
`apps/ergoptia/src/common/core/logger/data/SPEC.md` owns the logger contract.
Adapter files such as `.github/copilot-instructions.md` only route clients to
those authorities. Skills must link to the owner rather than inventing numbered
adapter sections.

### project-agent-skills-have-one-source

`.agents/skills/` is canonical and `.claude/skills/` is a deterministic mirror.
Edit the canonical tree, run `tools/agents/sync-skills.cjs write`, then its
`check` mode. Keep skill descriptions short, mutually distinct, and explicit
about both positive and negative triggers.

### project-rtk-is-local-integration

Interactive agents use the launcher in `docs/tooling/rtk.md` only for output
read by a human or LLM. RTK 0.43.0 may rewrite output, so a pipe, redirection,
capture, structured parser, hash, generator, or test assertion invokes the
child directly. The launcher may install only the pinned, checksum-verified
user-local binary and never modifies persistent `PATH` or global hooks. CI
must retain the raw-command fallback and never download RTK.

### project-a-walk-in-a-language-must-prove-it

The site pins its Lab frames to `?lang=fr`, and the typing trainer reads only
the locale its host seeds (`window._i18n_locale`). A browser context in another
language therefore measures the framed screens in French again: the visual
geometry gate gave the same 77 defects in English and German before it set
both. Action: a walk that claims a language changes the frame's address and the
seeded locale, then asserts `document.documentElement.lang`. The fixtures of
the app windows also receive the catalogue as it is on disk, so `{@app}` shows
there though every real host fills it.

### project-structure-step-runner

The phase 2 structure migration is complete (S01 to S38 on dev); its
`tools/audit/structure/` engine (`apply-step.cjs`, `run-phase2.cjs`,
`repin.cjs`, `edits.cjs`) stays for later moves. What one migration decided is
data, in `docs/design/structure-plan/<date>/`: a step follows the files
`rules.json` names and never rewrites `edits.json`. A later migration brings its
own folder and names it in `migration.cjs`. `apply-step --apply` and the
runner refuse to write without `ERGOPTI_STRUCTURE_PHASE=2`. Fix the tooling,
never the stepped output, each fix with a regression test that fails on the
previous tooling. `repin.cjs` re-pins whole-file hashes itself; a hash of a
derived value needs an `edits.cjs` `DERIVED_PINS` entry recorded before the
step (`repin.cjs --derive-out`). Sources read through
`tools/lib/drivers/config-key-source-view.cjs` (which patches `fs.readFileSync`) are
hashed as the expanded view. Stop every process in a worktree before reusing
it: a stale measurement once wrote into a tree a step was being applied to.
After a dev merge, regenerate `docs/design/structure-plan/move-map.tsv` with
`npm run audit:structure-plan`, or a file that moved on dev keeps its old row.

### project-external-skills-are-reviewed-dependencies

Do not bulk-install a skill pack or use an unreviewed skill-store auto-update.
If a local gap is measured, vendor only the narrow skill needed at a pinned
revision after reviewing its instructions, scripts, hooks, network use, license,
and trigger collisions; keep the repository-specific skill authoritative.
