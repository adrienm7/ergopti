<!-- docs/tooling/turborepo-trial.md -->

# Turborepo trial

Does a task runner with a cache make the local gates and CI faster than what
the repository already has? Measured on 2026-12-30.

**Advice: do not adopt it.** On the same tests it saves nothing when they run.
When nothing has to run it saves a few seconds, and in return it reports a
cached success for tests that would fail. The package tests it can cache are
under 3 % of Common's JavaScript checks.

## What was compared

- **Today:** `verify-change.cjs --range=<base>..HEAD`. It picks the checks that
  read a changed file, from `check-scans.json` (the files each check was seen
  opening), and keeps what already passed on this commit, or on an earlier one
  when nothing changed since reaches it. CI's lots use the same selection
  (`common-lots.cjs`).
- **Turborepo by package:** 2.11.18, pinned, local cache, telemetry off, one
  `test` task in each of the 18 JavaScript packages that have tests, with its
  default inputs: the package folder and its declared dependencies.
- **Turborepo by check:** one task for each of the 1,423 recorded checks, with
  inputs copied from `check-scans.json` and empty commands. It measures what
  Turborepo itself costs with inputs as exact as ours.

The host is a 4-core Linux container with Node 22.22.2. Each figure is the
median of three runs, then the lowest and the highest. "Cold" means no kept
result; "warm" means the same commit already passed. The Rust core's check needs
`cargo`, which this host lacks: it runs in CI only.

## Times in seconds

| Change       |         Today, cold |      Today, warm | Turborepo by package |
| ------------ | ------------------: | ---------------: | -------------------: |
| Nothing      |    0.37 (0.37–0.39) |         the same |     0.21 (0.19–0.21) |
| One package  |       400 (395–428) |    6.9 (6.8–7.1) |     4.98 (4.92–5.00) |
| Shared data  |       814 (753–882) | 11.8 (11.5–11.8) |     0.98 (0.96–1.01) |
| Linux driver | 1,444 (1,289–1,548) | 13.5 (12.9–13.5) |     0.19 (0.17–0.20) |

For Turborepo the column gives the first run after the change, with every other
package in its cache. The next run takes 0.2 s in each case. Its first run ever,
with an empty cache, takes 37.2.

Today's command and Turborepo do not run the same work: ours runs every
check the change can break, Turborepo the tests of the packages alone. On the
same work, the package tests, today's runner takes 32.2 (32.1–33.6) and
Turborepo 37.2 (35.3–40.3), both cold.

## What each one runs again

| Change       | Today                                                                | Turborepo by package            |
| ------------ | -------------------------------------------------------------------- | ------------------------------- |
| Nothing      | nothing                                                              | nothing                         |
| One package  | format, 103 JavaScript checks                                        | `keyviz`, `layouts`, `emulator` |
| Shared data  | 147 JavaScript checks, 113 AutoHotkey and 522 Lua test files         | `tap-hold`                      |
| Linux driver | 218 JavaScript checks, 363 AutoHotkey and 1,002 Lua files, Linux E2E | nothing                         |

The changes are a comment in `keyviz`, in the tap-hold defaults (the package
file and its mount) and in the Linux timer scheduler.

## Checks Turborepo skips and must not

- **A false success, reproduced.** The tests of `packages/features/tap-hold`
  replay `decision_vectors.json`, which lives in the application's shared tree.
  With one expected result of that file made wrong, Turborepo answered "1
  cached, 1 total" and exit code 0; the test itself fails (54 pass, 1 fails).
  Today's selection picks that check for the same file.
- **It is the rule here, not the exception.** Of the 11 checks that run package
  tests, 7 read files outside their package, mostly without a
  declared dependency. Declaring them by hand makes a second `check-scans.json`
  that nothing verifies, while ours is recorded with strace and guarded: a check
  that opens an unrecorded file fails.
- **Repository-wide checks have no package.** All but 86 of the 1,423 recorded
  checks read something outside `tools/`, and four in five read at least two
  places. The 47 checks that run for every change read the whole tree, the Git
  history or the list of changed files.
- **Exact inputs cost more than they save.** With one task per check, Turborepo
  found no extra work to skip safely: it left out the 47 checks of every change
  and 3 to 13 that today's selection adds from the names in their source. It
  needs a 4.6 MB `turbo.json` and 18 to 23 s to find that nothing changed.

## In CI

Two complete dev runs of 29 and 30 December took about 2,000 machine minutes
each. All of Common took about 200, and the package tests 3, or 174 s of the
6,257 s of JavaScript checks. The rest is the native lanes, the complete checks
and the repeated runs that look for unstable tests, which a cache by
package cannot shorten. A lot also spends 43 to 78 s outside its checks
(checkout, `npm ci`, Ubuntu packages), which no runner avoids.

## Costs of adopting it

- `node_modules` grows from 402 to 471 MB, for one binary per platform, in
  every checkout and in each of the about 120 CI jobs that run `npm ci`.
- When that binary is missing, the launcher runs `npm install` by itself, which
  a Windows PC behind a company proxy may refuse. Windows was not tried.
- No setting in `turbo.json` turns telemetry off: it takes an environment
  variable or a command on each machine.
- It needs a `packageManager` field and a `test` script in every package, beside
  the entries of `suite.json` that run the same tests.
- A CI cache has to be stored, restored and trusted, and the planner stays: the
  native lanes, the ratchets and the evidence are outside Turborepo.

Reconsider it when most checks read only their own package and its declared
dependencies.

## What the measures improved here

No check was removed or narrowed.

| Change                                                                        |                            Before |                   After |
| ----------------------------------------------------------------------------- | --------------------------------: | ----------------------: |
| The checks' recorded times, so that the longest start first                   | Release ci lot 250, Shared ui 193 | 174 and 146 (simulated) |
| One reading of the checkout per plan: the CI part plan check                  |                              76.2 |                    29.5 |
| The AutoHotkey runner followed only when an AutoHotkey file changed: `--plan` |                               7.4 |                     4.5 |

The measures also found a false red. The Linux end-to-end children used the
session's runtime folder, where the unit suite that runs beside them held the
driver's lock: a comment in a Linux source failed the local gate in both of the
first runs. Each child now has a folder of its own.

Then the three largest items left, done the same day. Each lot three times on
the same host, median, lowest and highest:

| Lot                   |        Before |         After |
| --------------------- | ------------: | ------------: |
| Input and actions     | 201 (190–239) |  100 (96–107) |
| Ai and network        |    73 (70–74) | 163 (152–195) |
| Generators and parity | 125 (115–131) | 107 (104–121) |

1. `word-context` is two checks. Side by side in one lot they gained nothing,
   since each half uses every core, so the half that judges the quality of the
   predictions moved to the lot with the most room. Here the longest of the
   three lots only goes from 201 to 163; in CI, where Input and actions took
   404 in run 52713343754, the gain is still to be read.
2. The generators run at once when that proves the same result
   (`settle-generators.cjs`): 17 instead of 35 for all of them on an up-to-date
   tree. The lot gains less, because its longest check damages outputs on
   purpose and keeps the declared order.
3. `npm run update:unit-durations` brings the recorded times up to date from the
   last CI run of `dev`.
