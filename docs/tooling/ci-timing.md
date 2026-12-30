# CI timing on dev and main

Where a push's CI time goes, measured from the GitHub jobs API, and what was
changed to shorten it. `node tools/ci/verdicts/run-timing.cjs <run-id>` ranks one
finished run; this page keeps the cross-run picture. Times are in Paris time.

## Method

Jobs of the last completed `CI` runs on dev (11 runs, 2026-12-13 20:38 to
2026-12-14 17:33) and main (4 runs, 2026-12-07 to 2026-12-14), and of the last
4 `Accessibility (screen readers)` runs, read with `filter=latest`. Per lane
and stage: the span from the first job created to the last job completed, the
longest queue (created to started) and the longest job. The medians below come
from the 7 dev runs that reached the Install and launch stage.

## Baseline (before 2026-12-14)

### Per stage, median of 7 dev runs (minutes)

| Lane    | Stage              | Jobs | Span | Longest job |      Max queue | Runner                                 |
| ------- | ------------------ | ---: | ---: | ----------: | -------------: | -------------------------------------- |
| Root    | Plan and format    |    2 |  1.6 |         1.6 |            0.0 | ubuntu-latest                          |
| Common  | Unit tests         |   11 |  9.3 |         8.2 |            4.1 | ubuntu-latest                          |
| Common  | Integration tests  |    2 | 11.7 |        11.7 |            0.0 | ubuntu-latest                          |
| Common  | E2E tests          |    1 | 28.7 |        28.6 |            0.0 | ubuntu-24.04                           |
| Common  | Build              |    2 |  2.5 |         2.5 |            0.0 | ubuntu-latest                          |
| Common  | Install and launch |   14 | 32.3 |        27.1 |            0.0 | ubuntu-24.04                           |
| Windows | Unit tests         |   14 | 16.9 |        11.6 |            6.4 | windows-latest                         |
| Windows | Integration tests  |    3 |  9.3 |         9.3 |            0.0 | windows-latest                         |
| Windows | E2E, Build, launch |    3 |  6.7 |         3.7 |            0.1 | windows-latest                         |
| macOS   | Unit tests         |    7 |  4.7 |         4.5 |            2.1 | ubuntu-latest                          |
| macOS   | Integration tests  |    1 |  2.1 |         0.8 |            1.2 | ubuntu-latest                          |
| macOS   | E2E tests          |    8 | 24.4 |        15.0 |  2.6 (9.8 max) | macos-15, macos-15-intel, macos-latest |
| macOS   | Build              |    1 |  9.2 |         9.2 |            0.1 | macos-latest                           |
| macOS   | Install and launch |    5 | 11.9 |         9.3 | 2.5 (10.2 max) | macos-15, macos-latest                 |
| Linux   | Unit tests         |   11 |  8.3 |         6.3 |            4.5 | ubuntu-latest                          |
| Linux   | Integration tests  |    7 |  2.9 |         2.5 |            0.5 | ubuntu-latest                          |
| Linux   | E2E tests          |    5 | 11.6 |        11.6 |            0.0 | ubuntu-latest                          |
| Linux   | Build              |    1 |  5.5 |         5.5 |            0.0 | ubuntu-latest                          |
| Linux   | Install and launch |   20 |  5.3 |         4.7 |            1.6 | ubuntu-latest                          |
| Each    | Verdict, Release   |    1 |  0.5 |         0.6 |            0.0 | ubuntu-latest                          |

### The green dev run 49261451964 (2026-12-14 11:07, 98.5 minutes)

Lane end times, from the first job: Windows 34.5, Linux 36.2, macOS 53.1,
Common 97.9. The critical path is the Common lane alone:

| Common stage       | Start |  End | What bound it                                    |
| ------------------ | ----: | ---: | ------------------------------------------------ |
| Unit tests         |   1.8 | 12.3 | 5.7 min of queue for the 20-job account limit    |
| Integration tests  |  12.3 | 23.5 | Packaging and boot lot, 11.2                     |
| E2E tests          |  23.5 | 52.7 | one job; the layout editor walk alone took 14.5  |
| Build              |  52.7 | 55.3 | both sites                                       |
| Install and launch |  55.3 | 86.3 | accessibility shard `pages-en`, 30.9             |
| Install and launch |  86.3 | 97.3 | browser tests and shard judge, after every shard |
| Verdict, Release   |  97.3 | 98.4 |                                                  |

The English accessibility shard held both color schemes (8.5 minutes
each), the behavior checks (7.4) and the reading checks (5.6); the
hotstrings shards took under 3 minutes each.

### Facts that bound every run

- **Account limits.** The repository is public on a free account: at most 20
  jobs run at once across all workflows, 5 of them on macOS. Every run
  measured peaked at 17 to 21 running jobs and 4 or 5 macOS jobs; the first
  stage queues 4 to 7 minutes because about 45 Unit jobs start together. A
  new shard only helps where fewer than 20 jobs are running.
- **Sequential stages.** Inside a lane each stage needs the whole previous
  stage. The four lanes already run side by side, so the cost is the sum of
  one lane's stages: Common's 98 minutes against 34 to 53 for the OS lanes.
- **Concurrency.** A dev push waits for the running dev run; GitHub keeps
  one pending run per group and cancels the older pending one, so only the
  newest push waits (7 of the 11 dev runs listed were superseded while
  queued). Measured wait before the first job: 0 to 55 minutes, median 17. Seen from a push, "over 2 hours" was this wait plus a 85 to 98 minute
  run.
- **Main runs.** The 4 main runs lasted 128 to 323 minutes of wall clock
  because they were rerun 2 to 5 times; their last attempts took 10 to 36
  minutes. Their time is reruns of red jobs, not the graph.
- **Failing runs.** 9 of the 11 dev runs failed or were canceled, and a red
  run still runs to its end (45 to 90 minutes) while the next push waits.
- **Screen readers.** The accessibility workflow takes 58 to 63 minutes (NVDA
  and Orca) and holds one macOS runner for 43 to 50 minutes (VoiceOver,
  queued 5 to 10 minutes itself), one of the 5 macOS runners CI's macOS E2E
  and Install and launch cells wait for (their 9.8 and 10.2 minute queues).

## Changes (2026-12-14)

The graph keeps one row per lane and one column per stage; both changes add
jobs inside an existing column.

1. **Accessibility shards per scheme and kind of work.** `planShards` in
   `tools/test/browser/site-accessibility.playwright.cjs` gives each language
   one page scan shard per color scheme, one reading shard and a single
   behavior checks shard; the hotstrings page keeps its four shards. The
   judge still requires every shard and the whole scan exactly once. Expected:
   the first Install and launch column from about 31 to about 11 minutes.
2. **The layout editor walk in its own E2E job.** `common-e2e-studio`
   ("E2E tests (Studio layout editor)") runs beside "E2E tests (Shared UI
   rendering)" in the E2E column; Build needs both, and the site deployment
   admission requires both. Expected: the E2E column from about 29 to about
   16 minutes.

Expected Common lane: about 65 minutes instead of 98, close to macOS's 53 to
60, so the run ends when its slowest OS lane does.

## Changes (2026-12-15, approved by the maintainer)

3. **Browser tests beside the accessibility shards.** "Install and launch"
   (the browser tests of each received site) now needs Build only and runs
   beside the shards; one job, "Install and launch (Site accessibility
   judge)", judges every shard of both targets after both, and the Verdict
   waits for it. The site deployment admission requires the judge's success
   beside each target's receipts. Expected: about 9 more minutes off the
   Common lane.
4. **Native lanes left out of docs and site dev pushes.** A dev push that
   publishes nothing and changes only `docs/`, `src/` or root Markdown files
   runs Common alone (`tools/ci/ci-path-scope.cjs`, replaced on 2026-12-18 by
   the change impact planner below, which reads its folders
   from `manifest/paths.json`). The changes count from the last green dev
   push, so a queued push that a newer one replaced still reaches the native
   lanes; a file a native source reads in a quoted string keeps every lane.
   main, complete manual runs and every publishing run keep every
   lane, and the Release preflight requires the left-out lanes skipped.
5. **VoiceOver on main only.** The VoiceOver walk runs on main, pull
   requests to main and manual runs; NVDA and Orca still walk every push.
   CI gets its fifth macOS runner back on dev.
6. **A running main run finishes.** A newer main push used to cancel the
   running main run; main now waits like dev, and only the newest waiting
   push survives.

Not adopted: canceling a dev run as soon as a mandatory job fails, since
a running run must never be lost.

## After

Not measured yet: every dev run since the changes landed (2026-12-15 01:00)
failed in Unit tests on unrelated rename work, so none reached Build or
Install and launch. Run 49434513165 confirmed the new plan step ("Native
lanes run: .agents/skills/ahk-driver/SKILL.md is outside the docs and site
sources."). Once a dev run is green, record it here with
`node tools/ci/verdicts/run-timing.cjs <run-id>`: the Common lane's end against the
98 minutes of run 49261451964 and its E2E and Install and launch columns.

## Changes (2026-12-18): only the affected native lanes

`tools/ci/scope/change-impact.cjs` replaces the docs and site scope, which never
fired: it counted from the last green dev run, and none had been green since
2026-12-16. A dev push or a pull request now runs only the native lanes its
changed files affect; each part counts from its own last green run, and
Common always runs. Plan design and next steps: restructure plan section 9.11.

Lane ends and runner minutes of the two latest dev runs that reached every
Build (50298975134 and 50277138516, averaged): macOS 70 min / 139, Common
59 / 230, Windows 36 / 106, Linux 31 / 106, root 3.

The planner applied to the last 99 dev commits, each pushed alone:

| Lanes run           | Commits | Run ends after | Runner minutes |
| ------------------- | ------: | -------------: | -------------: |
| all three           |      59 |         70 min |            583 |
| Common only         |      18 |         59 min |            233 |
| Windows only        |      14 |         59 min |            339 |
| Linux only          |       4 |         59 min |            339 |
| macOS only          |       3 |         70 min |            372 |
| macOS and Linux     |       1 |         70 min |            478 |
| **average, before** |         |     **70 min** |        **583** |
| **average, after**  |         |     **66 min** |        **468** |

Runner minutes drop by about 20 % and the macOS lane, which shares five
hosted runners across the account, is left out of 40 % of pushes. The run's
end barely moves because Common (59 min) is now the floor: its site chain
(Shared UI and Studio E2E, Build, accessibility, judge) takes about 30 of
those minutes. Skipping it for changes that touch no site, shared UI or
package source (step 2b) would end a Common-only or single-lane run near
31 to 36 minutes. These are estimates from job timings, to be checked on the
first narrowed dev runs.

## Changes (2026-12-18): narrowing inside Common and inside a lane

Restructure plan section 9.11, step 2.

1. **Common's site chain only for site changes.** The two E2E jobs, both
   site builds, their browser tests, the accessibility shards and the judge
   run only when a changed file reaches a site page or a shared UI window
   (`common_site` in the plan, counted from the last green site judge). The
   Common verdict now holds the JS completeness check and admits the skipped
   chain against the persisted plan; the site deployment of a push that
   skipped it publishes the site the named green run tested.
2. **Unit rows of the touched features only.** A lane whose change is only
   feature sources and tests runs only the Unit rows holding those features'
   tests, each with that file list; Integration, E2E, Build and Install and
   launch run whole.

The planner applied to the last 99 dev commits, each pushed alone: the site
chain is skipped for 44 and runs for 55 (21 shared infrastructure, 12 a tool
the site jobs run, 10 a file a web source reads, 7 shared UI or data, 4
unclassified paths, 1 a site source). Without the chain, Common ends after
its Unit and Integration stages and the verdict, about 25 minutes instead of
59, so a docs-only push should end near 25 minutes and a single-lane push
when that lane does (Linux about 31, Windows about 36 before its Unit rows
narrow). Measured runs: below, once dev has run them.

## Changes (2026-12-22): the plan, the JavaScript lots and the E2E column

Run 51085319080 (dev `c37aa138`) against run 51036212098, job times from the
API, in minutes:

| Job or stage                               | Before | After |
| ------------------------------------------ | -----: | ----: |
| Release plan (every lane waits for it)     |    4.5 |   1.4 |
| Common, Unit stage, runner minutes         |     45 |    19 |
| Common, Unit stage, longest job            |    9.4 |   2.7 |
| Common, Integration, packaging and boot    |   16.6 |   2.6 |
| Common, Integration, generators and parity |   11.3 |   4.6 |
| Common, E2E, Studio layout editor          |   15.6 |   7.1 |
| Common, first job to the end of E2E        |   48.3 |  25.5 |

The plan fetches the history without file contents and reads the past runs side
by side; a JavaScript lot uses every core of its runner; the layout editor walk
runs over one browser per core. Shared UI rendering, which had stopped on a red
after 3.4 minutes before, ran whole in 14.8: its accessibility audit of the app
windows took 558 s on one core and now runs over all of them (not measured in
CI yet).

Two more changes follow, not measured yet. Common's E2E jobs start with Integration
instead of after it. A job no hosted runner took is run again, three times at most
(`.github/workflows/rerun-unstarted.yml`). It waits beside each push of dev:
started by `workflow_run`, which GitHub reads from main alone, it had never run.
Each push has its own wait: until 2026-12-23 a newer push ended it, so with several
pushes a day nothing ran again. It stops once a newer run has finished. A re-run on
dev has a concurrency group of its own and is asked only while no push is queued,
so it neither holds a newer push nor takes its waiting place. Beside a real red in
another lane, the missing jobs run again one after the other, since GitHub re-runs
either one job or every failed one. A separate workflow for the Apple silicon jobs
was weighed and left: the release checks every lane inside one run.
The macOS E2E cells also start once the managed Ollama builds are over, whatever
their result, so a missing Apple silicon Mac stops the one cell that needs its
build. From 2026-12-22 to 23 no such Mac came for 41 of 80 jobs (macos-15 and
macos-latest alike), while all 46 jobs of macos-15-intel were served.

### Why no run narrows

The planner counted each lane from its own last green verdict (each part of the run
from its own last green since 2026-12-23). Over the 30
finished dev pushes from 2026-12-20 14:13 to 2026-12-22 11:38 no lane had one:
Common, Windows and Linux had a real red in all 30, macOS in 26. Seven runs
lacked a machine for at least one job; it was the only red of macOS in four.

## Measured: thirty dev runs since the narrowing (2026-12-22 21:25 to 2026-12-24 11:01)

Every dev run finished in that window, first attempts only, from the first job
started to the last one ended.

| Runs                 | Count | Wall clock, median (range) | Runner minutes, median |
| -------------------- | ----: | -------------------------: | ---------------------: |
| before (16 December) |     2 |                     70 min |                    575 |
| with the site chain  |     9 |             52 min (42-65) |                    487 |
| without it           |    21 |             40 min (25-63) |                    268 |
| all                  |    30 |             42 min (25-65) |                    278 |

| Lane    | Ran in | End, median | Runner minutes, median | Ended last in |
| ------- | -----: | ----------: | ---------------------: | ------------: |
| Common  |     30 |      22 min |                     48 |             9 |
| macOS   |     30 |      40 min |                     54 |            16 |
| Linux   |     28 |      27 min |                     84 |             1 |
| Windows |     27 |      29 min |                    103 |             4 |

- **The site chain is what narrowing saves.** Left out of 21 runs of 30, it halves
  the runner minutes. Common ends at 52 min with it and at 20 without.
- **A native lane is rarely left out:** Windows three times, Linux twice, macOS
  never. A dev push carries the commits of several sessions, and one shared file
  is enough to run all three. A skipped lane shows when a push is small.
- **macOS ends last without the site chain** (15 runs of 21). Its later stages waited
  for its Apple silicon cells, which queue longest; the lane that builds and launches
  on Intel outside a release leaves them beside the stages. Measure it once dev has it.
- **All thirty were red,** so nothing here says what a green run costs, and the
  release checks of a skipped lane have not run to their end yet.

## Changes (2026-12-29): a run keeps to what its branch reaches

- A manual run of a branch follows the plan (`scope=changed`, the default) and
  can count from another branch (`base`). Simulated on 40 recent branches, with
  the classes repaired the same day, all three systems and the site run for 17
  of them instead of 37; macOS and Linux for 22 instead of 39.
- The screen readers build the site once. In run 52292179704, 20 of their 24
  machines spent 97 minutes building the same site, and fetched the whole Git
  history for its dates. Expected, not measured yet: about two hours of machine
  time less for each complete run, 50 minutes of them on the eight Macs.
- The job listings are read 30 at a time: pages of 50 answered 502 on two dev
  runs of six.
