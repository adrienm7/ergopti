# Remaining mutation lots

Code whose tests no mutation run has measured yet, cut into thirty lots that
share no file: one container each. A mutation run changes the code one small
piece at a time and checks that a test fails; the aim is 100 %. The campaign's
rules are in [mutation-campaign.md](../mutation-campaign.md), the tool's manual
in the header of `tools/mutation/run.cjs`.

Two phases, on one branch per lot, `mutation/<lot>`:

1. **Measuring**: a session measures and writes the « Work to do » of the lot's
   page. It writes no test.
2. **Writing**: another session, with up to six agents, writes the tests.

| Lot                                                       | Tests                                 | Files | Mutants |
| --------------------------------------------------------- | ------------------------------------- | ----: | ------: |
| [keyboard-macos-adapters](keyboard-macos-adapters.md)     | macos                                 |    32 |  10,203 |
| [keyboard-macos-engine](keyboard-macos-engine.md)         | macos                                 |    12 |  11,399 |
| [keyboard-macos-runtime](keyboard-macos-runtime.md)       | macos                                 |    26 |  11,546 |
| [keyboard-linux](keyboard-linux.md)                       | linux                                 |    19 |   7,917 |
| [keyboard-windows](keyboard-windows.md)                   | windows                               |    46 |  13,561 |
| [tap-hold-windows](tap-hold-windows.md)                   | windows                               |    12 |   8,958 |
| [actions-macos-shortcuts](actions-macos-shortcuts.md)     | macos                                 |    12 |   9,205 |
| [actions-macos-engine](actions-macos-engine.md)           | macos                                 |    19 |   9,286 |
| [actions-workflows-windows](actions-workflows-windows.md) | windows                               |    24 |  10,858 |
| [actions-workflows-lua](actions-workflows-lua.md)         | linux + macos (shared files: both)    |    42 |   8,012 |
| [gestures-linux](gestures-linux.md)                       | linux                                 |    21 |   7,995 |
| [gestures-macos](gestures-macos.md)                       | macos (shared files: both Lua lanes)  |    19 |   6,255 |
| [gestures-windows](gestures-windows.md)                   | windows                               |    16 |   6,812 |
| [shortcuts-macos](shortcuts-macos.md)                     | macos                                 |    28 |  10,757 |
| [shortcuts-windows](shortcuts-windows.md)                 | windows                               |    22 |   9,308 |
| [shortcuts-lua](shortcuts-lua.md)                         | linux; common files in both Lua lanes |    41 |  11,551 |
| [entry-points](entry-points.md)                           | per file                              |    35 |  14,308 |
| [web-metrics](web-metrics.md)                             | JavaScript                            |    24 |  12,140 |
| [web-hotstring-editor](web-hotstring-editor.md)           | JavaScript                            |    25 |  10,987 |
| [web-imports-palette](web-imports-palette.md)             | JavaScript                            |   101 |   6,913 |
| [web-layout-editor](web-layout-editor.md)                 | JavaScript                            |    10 |   7,489 |
| [web-dialogs](web-dialogs.md)                             | JavaScript                            |    20 |   8,567 |
| [web-packages](web-packages.md)                           | JavaScript                            |    27 |   7,753 |
| [tools-build-python-a](tools-build-python-a.md)           | python                                |    22 |  15,735 |
| [tools-build-python-b](tools-build-python-b.md)           | python                                |    32 |   7,428 |
| [tools-build-node](tools-build-node.md)                   | node                                  |    67 |  14,913 |
| [tools-dev-bench](tools-dev-bench.md)                     | node + python                         |    73 |  19,600 |
| [tools-maintainer-mutation](tools-maintainer-mutation.md) | node                                  |   126 |  20,846 |
| [tools-diagnostics-python](tools-diagnostics-python.md)   | python                                |    93 |  37,259 |
| [tools-diagnostics-rest](tools-diagnostics-rest.md)       | node + lua + per file                 |    47 |  15,890 |

353,451 mutants in all. Lots not in this table are being worked on elsewhere: do
not touch their files.

## Rules of both phases

- Work only on `mutation/<lot>`. Never push `dev` or `main`, never force, no pull
  request. The integrator brings the branches to `dev`.
- The repository is public: nothing private. Commits are in the maintainer's name
  (skill `commit-and-push`), with no trailer and no mention of an assistant.
- Nothing of this runs in GitHub Actions.
- Run tests as a normal user, not as root, with
  `XDG_RUNTIME_DIR=$(mktemp -d)` (mode 700). The Windows tests run under Wine: see
  the header of `tools/test/run-ahk-wine-suite.cjs`.
- The tool of this campaign is newer than the one on `dev`. In each checkout:
  `git fetch origin mutation/layouts-windows && git restore --source=fd41cb60dc tools/mutation`.
  Commit none of it but your own configuration; once `dev` holds it, skip this step.
- One measurement per checkout at a time. `.mutation-cache` keeps the verdicts.
- Leave `tools/mutation/*.cjs` alone, except in the lot that measures it. Only
  `tools/mutation/modules/<lot>.mutation.json` is yours.

## Measuring

1. Write the lot's configuration, modeled on the one of a finished neighbor. Name
   the test folders that can reach the files, not the whole suite. A generated file
   leaves the lot; so does a file another configuration already measures.
2. Measure from the largest risk to the smallest: what the user types or could lose
   first. `--shard=1/8` gives a first estimate of a large lot; then file by file,
   with `--report`. For the Windows files, `--quick --mutant-budget=60`.
3. Fill « Work to do »: per file, the score, the number of survivors and of mutants
   no test reaches; then a list of tasks for up to six agents, each owning its
   source files and its new test files, with the behaviors to test in one line each
   (not the mutants), the existing test to imitate, and any suspected bug.
4. Beside the page, `<lot>.survivors.tsv`: file, line, state, operator, original,
   replacement. No other report is committed.
5. When `.mutation-cache` compresses below 40 MB, push it alone on the orphan branch
   `mutation/<lot>-cache` so that the next session starts from the verdicts.

Commit and push after each file measured. A page with half of its files measured
is useful; one that waits for the last file is not.

## Writing

1. Start from `mutation/<lot>`, restore the cache branch if there is one, read the
   page.
2. At most six agents, each on its own source files. One of them, or you, measures;
   the others write.
3. A test states what the user sees or what the module answers. It never asserts
   source text nor copies the code. New test files only, 500 lines and functions of
   80 lines at most; no test, limit or ratchet is weakened.
4. A mutant no input can observe goes to `equivalents` with its reason, after a real
   input was tried. Never remove a guard of safety, privacy, history, capture,
   reset, uninstall, update or settings writing because no test reaches it: test it.
5. A real bug is fixed in its own commit, with a test seen red first, and is looked
   for on the other two systems.
6. Commit and push after each source file. Before the last push: a run with
   `--check-equivalents` and no budget, then
   `node ./tools/test/verify-change.cjs --range=origin/dev..HEAD` without a red.
   Remove the lot's page and its TSV in the last commit.
7. Announce one SHA per finished lot, with its score, its bugs and what is left.
