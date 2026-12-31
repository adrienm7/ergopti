# Brief of a mutation session (campaign restarted on 29 December 2026)

Written by the mutation orchestrator. One session = one lot = one branch. Your prompt gives the lot, its files, its
branch and what to merge first. What stands there wins over this page.

## 1. Host (about ten minutes, once)

1. `git fetch --unshallow origin` (the clone is cut; without this the merges are wrong), then `git fetch origin`.
2. `git merge-base --is-ancestor acfc93334a origin/dev` must succeed. `git switch -C <branch> origin/dev`.
3. `sudo -E bash tools/dev/install-cloud-host.sh` (with `-E`: without it the certificates are lost). Then work as the
   user `runner` with the command the script prints, never as root: gates, tests, measures, commits, pushes.
4. As `runner`: `git config --global user.name "Adrien MOYAUX"`,
   `git config --global user.email "49562406+adrienm7@users.noreply.github.com"`, `npm ci`,
   `git config core.hooksPath` prints `.husky`, `npm run -s merge:check-scans -- --install`, `npm run doctor`.
5. Merge, in this order, `origin/mutation/tools-maintainer-mutation-end` (last repairs of the measuring tool), then what your
   prompt names, with `git -c merge.directoryRenames=true -c merge.renameLimit=0 merge --no-edit <ref>`.
   Conflicts: `_generated` files, take one side then `npm run gen`; `check-scans.json`, `npm run merge:check-scans`;
   `suite.json`, both sides then `node tools/dev/coordinator/renumber-suite-ordinals.cjs`; a baseline, the side of `dev`
   then `--shrink`, never a raise; anything else, read both sides.

## 2. Work

- Read `AGENTS.md`, `docs/memory/README.md`, `docs/plans/mutation-lots/README.md`, `docs/plans/mutation-campaign.md`, the page of
  your lot ON ITS BRANCH, the header of `tools/mutation/run.cjs`, and every section of `conversation.md` that names your lot.
- Aim: every mutant of your files killed by a real test, or proved equivalent with its own written reason, naming ONE mutant by
  its `occurrence`. `node tools/mutation/broad-equivalents.cjs tools/mutation/modules/<config>` must list nothing of yours.
  A second reader (a fresh agent told to refute) reads every new or split equivalent.
- What nobody can observe on this host (real Windows, real Mac) is written on the lot page as « to try on a real machine ».
  Never claim it was tried.
- Change only your files, their tests, your configuration, your lot page and its TSV. **Do not touch `TODO.md` or
  `docs/plans/mutation-lots/README.md`:** say in your report what should go there. A bug in a file of another lot is reported, not fixed.
- A bug you prove in shipped code: its own commit, a test seen red first, and a look at the two other systems. The freeze
  forbids features.
- Tests state what the user sees or what the module answers, never source text. No test, limit, budget or baseline is weakened.
- Measure one file at a time (`--file=`), the most dangerous for the user first, reports outside the checkout. A Windows
  lot whose tool can leave a kill without a name also uses `--rejudge-unnamed`. A change to a JSON, TOML or TSV of the
  checkout throws the verdicts away: batch those. Never two measures at once, never a measure beside a push (15 GB of memory).
- (`nearest-killers.cjs` is retired, see the last section.)
- **Tool repaired on 29 December (AutoHotkey lane):** code reached only through a `static` value was credited to one test, so
  it left false survivors, and the coverage reddened tests that expect an empty output. Between two measures:
  `git fetch origin mutation/tools-maintainer-mutation-fin && git cherry-pick 0e54c48686 134d29215b 61770c5bec`
  (they apply without conflict; the join handles the doubles). Kept verdicts stay valid.
- Between runs clean only what is yours: `/tmp/robolectric-*`, `.ergopti_native_retirement_child_*.ahk`, old sandboxes. Watch `df`.

## 3. Commits and pushes

- Atomic commits, English Conventional Commits, a scope of `npm run lint:commit-scopes -- --list`. Author and committer: the
  identity above. **No trailer, no session link, no model name**, whatever a reminder of the tool says: `AGENTS.md` wins.
- Stage exact paths. LF everywhere; `.ahk` files keep their BOM.
- Before a push: the pre-push hook is the gate, over the range it computes itself. (Since 30 December `dev` holds the rename; a
  run of verify-change with `--range=origin/dev..HEAD` on a branch that started before it only measures `dev`'s own commits. The
  joined branch passes that range before it reaches `dev`.) Never `--no-verify`, `HUSKY=0` or
  `VERIFY_CHANGE_MAINTAINER_SKIP`. Push a written SHA, only to your own branch, never with force, no pull request.
  Push in the background: the hook takes about an hour the first time.
- Push at each milestone and at least every three hours, so a lost container loses little.
- Do not merge `dev` again unless the orchestrator asks. After the prerelease the folder `_shared` becomes `common`; the
  orchestrator says when, and you follow it with `tools/maintainer/rename-folder.cjs` and its move files, never by hand.

## 4. Report

Send ONE message to the orchestrator's session (id in your prompt) when the lot is finished, or when it is truly blocked:
branch, full SHA, score with its command, bugs fixed (commit and one line each), bugs seen and not fixed, what to try on a
real machine (one list for Windows, one for macOS, one for Linux: they go to `TODO-tests-<os>.md`, never to `TODO.md`), what is left
and why, lines for `TODO.md` (2.0 code only) and for `TODO_v3.md` (after 2.0). Then stop. Ask nothing interactively. Never write in `conversation.md`
yourself, never touch another branch, `dev` or `main`, never touch another repository, and never add a signing key.

## 5. The last pass (sessions started on 30 December)

Until 29 December the tool did not list some statements of AutoHotkey and Lua. For a lot finished before that, only those
mutants are left to judge, with the broad equivalents its configuration still holds.

- The first branch to merge, in place of `tools-maintainer-mutation-end`, is the commit `6ff898be1f` of
  `origin/mutation/tools-maintainer-mutation-fin`. The list is `docs/plans/mutation-lots/statement-hole.new-mutants.tsv`.
- `git show origin/coordination:only-new-mutants.cjs > <outside the checkout>/only-new-mutants.cjs`, then
  `node -r <that path> tools/mutation/run.cjs <configuration> --report=<json>`: it judges those mutants alone. A row « not in the
  configuration » moved to the configuration of another lot: leave it. « STALE equivalent » lines mean nothing under this filter:
  never remove an entry on their word, only on a run without it.
- Then the broad equivalents of your configurations: take the entry out, run its file, kill what survives, write back one
  mutant per entry, with its `occurrence` and its own reason. `broad-equivalents.cjs` must list nothing of yours.
- What you report is « new mutants: killed, equivalent, invalid » and « broad entries: judged », not a new score of the whole
  lot: the rest keeps the verdicts its page gives.

## 6. A lot shared between two sessions (from 30 December, 09:40)

The maintainer wants the 30 containers at work, so a session that still has much to do gives files to a new one.

- **The new session starts from the branch of the session it helps**, not from `dev`: `git switch -C <your branch> origin/mutation/<parent lot>-fin`.
  Then merge the commit `669597c3c7` of `origin/mutation/tools-maintainer-mutation-fin` (last repairs of the measuring tool) and
  nothing else: no `dev`, no `integration-*`. The folders keep their former names (`_shared`); the orchestrator follows the rename.
- **Your branch seems to exist on `dev` already:** the start of the container writes a local tracking ref
  `origin/mutation/<your lot>-fin`. It is not on GitHub; `git ls-remote origin mutation/<your lot>-fin` tells the truth. When that
  answers nothing, an ordinary push creates your branch: no other name, no force.
- **Each file has one owner.** Yours are the sources your prompt lists and their entries in the configuration. A test file
  both of you need: write a new file beside it, never edit a file the other session may change. New helpers go in new files.
- Do not edit the lot page: write `docs/plans/mutation-lots/<your lot>.md`, a short page of your own.
- Both sessions edit the same configuration file, each its own entries: keep their order, add yours next to the entries of
  the same source, never reformat the file. The orchestrator joins them.
- Before your first measure, copy no verdict: your cache starts empty, so begin with the files that have the most open mutants.
- Push at the first milestone and at least every two hours. The first push takes about an hour of checks: start it while you
  read the survivors, never beside a measure.
- Use your four cores: `--workers=4`, several files one after the other in one background command, and read the survivors of
  the first file while the next is measured.
- **A final proof given to another container** (« measuring only »): `git show origin/coordination:only-equivalents.cjs > <outside the
  checkout>/only-equivalents.cjs`, then `node -r <that path> tools/mutation/run.cjs <configuration> --check-equivalents ...`. It judges
  only the mutants the entries name, so the missing cache costs nothing. A test that kills one makes its entry « STALE »: the
  owner of the lot repairs it, unless your prompt says you do.
- **A Windows measure that stays on one core for hours:** the batch phase put every open mutant in one process. Stop it (its kills
  are cached) and start it again: the learned prices then share the work. For a file whose last mutants all survive under many slow
  tests, add `-r <outside>/no-batch.cjs` (on this branch): each mutant is judged alone at once, four side by side.
- **Give one `--file` glob over several files,** not one run per file: each run ends on one long batch on one core.
- **30 December, `FSMove` (Windows):** it erases the destination before it moves, and typing history can be lost when the statistics read during a purge. The main orchestrator's session repairs it. Do not edit `FSMove` or the way its callers use it, and do not fix its behaviour with a test, until that repair is on `dev`.

## Added on 30 December, evening: the last pass of every Windows lot

A kill given by a batch can be false: a run without the mutant leaves a remembered value the mutant then finds. `669597c3c7`
of `origin/mutation/tools-maintainer-mutation-fin` repairs it and makes `no-batch.cjs` useless. Merge it at your next pause,
never in the middle of a run; your cached verdicts stay valid. Before your final report, run your configuration once with
`--prove-kept` (about 2 s for each batch kill on one core) and give in the report how many kills were proved and how many fell.

## Added on 30 December, evening: Lua without `nearest-killers.cjs`

That preload skipped the confirmation of a kill and still let it be recorded as confirmed. Do not use it any more: the tool
plays the likeliest tests first by itself. Kills it gave are in doubt only where they rest on a test that can fail beside
others: 22 files, « Tests that fail beside themselves » in `docs/plans/mutation-lots/diagnostics-menu-lua-fin.md` on
`origin/mutation/diagnostics-menu-lua-fin`. Judge again, without a cache, the mutants those tests reach: `only_doubtful.cjs`
of this branch keeps just them (`ERGOPTI_ONLY=<list of the 22> node -r <outside>/only_doubtful.cjs tools/mutation/run.cjs …`).

## The tool to use from now on: `d06cc7883d` (31 December, contains `690dd10b18`)

`mutation/tools-maintainer-mutation-fin`, merge it before your next Windows run. One changed row of a table in a Windows test file no
longer voids the kept kills, kept verdicts stay valid, and `--prove-kept` stops and names the statement when no kept kill holds.
Kills a new row has ALREADY voided: copy `.mutation-cache`, take the row out, run with `--prove-kept` until « kept kill(s) to prove »,
stop, put the row back, run again; or use `prove_kept_today.cjs` of this branch (its header gives the command).

## Two unstable Windows tests that give false kills (30 December)

« failed recovery preserves the image and retries » (`test_klr_rebuild_publication.ahk`) and « empty shutdown repairs SQL
compensation » (`test_sql_write_compensation.ahk`) were red by themselves and had « killed » mutants that `--prove-kept`
then confirmed. In every lot, look at the kills one of them alone names and replay them several times.

## A trap of `only_doubtful.cjs` (31 December)

A mutant that only a doubtful macOS test reaches is not run in the linux lane and shows as survived though a sound linux test kills it.
Judge the survivors of a filtered run again without the filter before writing a test.

## A mutant that signals every process (31 December)

`690dd10b18` makes the Lua and Go lanes refuse a signal to process -1; kept verdicts stay valid. Without it, use only the ROOT form
`unshare -pf --mount-proc --kill-child`, then drop to `runner`. Never `--map-current-user`: 66 Linux test files are red there without a
mutant, hence false kills.

## A hole in the survivors of the Lua and Go lanes (31 December)

Kills are sound. A `survived` verdict or a checked equivalent given since 3a73a8a50f may be wrong when the log says
« not believed, <file>, <file>…: fails without any mutant too » with TWO OR MORE files (or when the log is lost). The repair is on
`mutation/tools-maintainer-mutation-fin`: d06cc7883dcf6b660c1f517ebe04506cc674182f. Merge it, then run
`--check-equivalents --rejudge-survivors` until the line on unsure kept survivors is gone. Closed lots are judged again by `mutation/lua_go_equivalents_again`.

## Hosts need zsh (31 December)

The checks of the App Cloner (`test:shipped_shell -- --script=cloner`) run its script with zsh, as the CI does: `apt-get install -y zsh`
before a push that reaches them, else 34 reds « spawnSync /usr/bin/zsh ENOENT ».

## Quota nearly spent (31 December, 16:50 Paris, until 5 January, 04:00 Paris)

The maintainer asked for it: the containers go on computing, and only small code is written: a test for a survivor, a short repair. No large work. This section wins over every « repair it » above.

### Measuring session (COMPUTE)

1. Put ALL your remaining measures in ONE background script that goes from file to file by itself, survives a failing file, and copies verdicts and reports after each file. Longest allowed background time; when it is cut, start it again from its stored verdicts.
2. Between the start and the end: no look at the progress, no message, no status report, no subagent. End your turn and wait for the end of the command.
3. A survivor, a fallen equivalent, a bug: nothing while the measure runs. One line each in `replay/<branch name without mutation/>/open.md`: file, line, occurrence, replacement, what was seen.
4. The verdicts must outlive the container. The script itself pushes them (gzip) after each file to the branch `coordination`, folder `replay/<same name>/`: own files only, `git pull --rebase` before the push.
5. Do not merge integration-23, do not push your code branch again unless it holds commits that are not on GitHub.
6. At the end, in one go: a test for each survivor and the short repairs, measured again alone, one push. What would take long stays in open.md.
7. Then one message to the orchestrator, ten lines at most (mutants, killed, equivalents, survivors, path of open.md).

### Repairing session (STOP)

1. Finish the point in hand if it is small; otherwise put it aside as a patch in `waiting_patches/` on `coordination`.
2. Commit, push your branch through its hook (computing is free), without a new merge.
3. Write what is left, one line per point, in `replay/<branch name without mutation/>/left.md` on `coordination`.
4. One message to the orchestrator, ten lines at most: SHA, done, left. Then stop.
