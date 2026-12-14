# CI timing on dev and main

Where a push's CI time goes, measured from the GitHub jobs API, and what was
changed to shorten it. `node tools/ci/run-timing.cjs <run-id>` ranks one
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

The English accessibility shard held both colour schemes (8.5 minutes
each), the behaviour checks (7.4) and the reading checks (5.6); the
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
- **Failing runs.** 9 of the 11 dev runs failed or were cancelled, and a red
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
   one page scan shard per colour scheme, one reading shard and a single
   behaviour checks shard; the hotstrings page keeps its four shards. The
   judge still requires every shard and the whole scan exactly once. Expected:
   the first Install and launch column from about 31 to about 11 minutes.
2. **The layout editor walk in its own E2E job.** `common-e2e-studio`
   ("E2E tests (Studio layout editor)") runs beside "E2E tests (Shared UI
   rendering)" in the E2E column; Build needs both, and the site deployment
   admission requires both. Expected: the E2E column from about 29 to about
   16 minutes.

Expected Common lane: about 65 minutes instead of 98, close to macOS's 53 to
60, so the run ends when its slowest OS lane does.

## Proposals awaiting a maintainer decision

- Run the production site browser tests (smoke, structure, keyboard) beside
  the accessibility shards and judge the shards in a short job after them,
  still in the Install and launch column: about 9 more minutes. It changes the
  receipts the site deployment admission reads, so it waits for approval.
- Cancel a dev push's run as soon as a mandatory job fails, so the next push
  starts at once. A red run never publishes, but the other lanes' results of
  that commit would be lost.
- Skip native lanes on dev pushes that touch only docs or the site; main and
  release runs always run everything. Today every dev push runs every lane.
- Hold the VoiceOver job until CI's macOS stages have their runners, or run it
  only on main, to give CI back its fifth macOS runner.

## After

Recorded once the first run with both changes has finished.
