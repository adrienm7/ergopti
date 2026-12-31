<!-- apps/ergoptia/docs/testing/coverage.md -->

# Coverage of the JavaScript and Python sources

One command runs the checks with recorders on and says which lines, functions and
branches of the sources none of them executes:

```bash
npm run coverage                                 # every check, about 45 minutes on four cores
npm run coverage -- --only=<check id or file>    # these checks again, then the figures
npm run coverage -- --missing                    # the checks no answer is kept of
npm run coverage -- --report                     # the figures by folder, runs nothing
npm run coverage -- --report --list=tools/build  # every place left in these files
npm run coverage -- --report --check             # fails when a file has more left than the floor says
npm run coverage -- --report --shrink            # writes back what is no longer left
```

What each check executed is kept in `.coverage-cache/` and counts while the source
has the same text. After writing a test, `--only` with that test is enough.

## The floor

`tools/lint/baselines/coverage-baseline.json` lists each file something is left in, with
how many lines, functions and branches; a file it does not name is executed whole. The
counts only fall: after new tests, measure, then write them back with `--shrink`.

A measure is too long for a push, so no push makes one. The check `coverage-measure`
only holds the floor to its own totals and to the sources that exist. A source that
lost its tests is seen by the next measure with `--check`, not before.

A source another branch brought with something left is a rise as well: test it.

A few places are seen by one run and not by the next, so `--check` can name a file for
one branch no change explains. Measure the check that runs it again before looking
further (`--only=<check>`).

### The place left

One statement of the measured total runs in no test:
`tools/diagnostics/number_row_current_network_causal.py`, line 325 and the side of
line 306 that leads to it. It is dead code, but the digest of this file is sealed by the
maintainer's review of the diagnostic: removing it needs that review renewed.

## What is measured

Every tracked `.js`, `.cjs`, `.mjs`, `.ts`, `.svelte` and `.py` file, except those
`tools/test/coverage/scope.cjs` leaves out with a reason. A file a mount copies counts
in its package. The files it keeps apart with a reason are measured too, and shown
under the total instead of in it.

- A **line** counts when a statement begins on it.
- A **function** counts when its body was entered.
- A **branch** is each side of a condition, an `if` without `else` having two, each
  case, each operand of `&&`, `||` and `??` after the first, and the body of a loop
  and of a `catch`.

Coverage says that a place ran, never that a test looked at what it did: that is what
[mutation testing](mutation-testing.md) says.

## Go

`npm run coverage:go` runs the Go tests of the application's native network helpers. On
Linux on 2026-12-30 they run 1364 of the 1365 statements of the helpers of the managed
Ollama and the proxy relay, and all of the route plan. `tools/test/coverage/go-reasons.json`
says why the last one cannot run; the command fails on a statement without a test nor a
reason, and on a reason that names nothing left. CI does not run it. The files only Windows
or macOS builds are not in this figure.

## The macOS launcher

`npm run coverage:swift` compiles the launcher with counters on Linux, in the package and
the cage of the Swift mutation lane, and runs every test that needs no Mac. It takes about
ten minutes with Swift 6.1.2 (`ERGOPTI_SWIFT_TOOLCHAIN` names its `usr` folder). Pass
`--lane=<checkout>` to measure another checkout: the lane is on the branch
`mutation/swift-fin` until it joins `dev`.

It prints the share of each file, then the lines no test runs. On 2026-12-30, at
`f54a9118be` of that branch, its 2,398 tests run 20,802 of 22,624 lines (91.95 %) and
3,435 of 3,836 functions (89.55 %) of the 85 files compiled there. 118 more tests need a
Mac, so what they alone reach counts as not run. Four files are compiled only on a Mac,
whole or in part, for 886 lines: they are listed under the table and are in no figure.
There is no floor, and CI does not run it.

## What the measure does not see

- **A check that is red** covers nothing. It is named under the table.
- **A process killed by a signal**, or that ends in `os.exec`, leaves no JavaScript
  report, unless it was forked and had answered its parent. Python writes each line as it runs and loses nothing.
- **A check a recorder disturbs** (it forbids opening a file, or compares its whole
  environment) is run again without that recorder, to know that it is green. What the
  disturbed run executed counts. The check is named with the recorder it refuses.
- **WebKit and Firefox:** only Chromium reports what a page executes. A suite that
  needs another browser counts up to where this host stopped it.
- **Other systems:** a check for Windows or macOS alone does not run on Linux.
- **The browser suites of the built site** need a build this command does not make.
- **Default values** of parameters: V8 does not count them.
- **An `if` without `else` in Python:** the recorder keeps lines, so the side that
  skips the body is not told apart and not listed.
- **Scripts written inside an HTML page**, and code built from a text at run time.
