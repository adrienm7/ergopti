# Mutation lot: tools-dev-bench

Developer, benchmark, locale and audit scripts. Branch
`mutation/tools-dev-bench-tests`. Tests: node + python. Rules:
[README.md](README.md).

## State (2026-12-27, Paris time)

Tests are written for the six tasks of the lot. Python files were measured with
the tool; JavaScript ones partly by hand, and with the Node lane repair of
`mutation/tools-maintainer-mutation-tests` (`72b1049e93`), whose survivors are
provisional for files a test runs with `vm`.

| Files                                            | Result                              |
| ------------------------------------------------ | ----------------------------------- |
| field report privacy scripts (5)                 | 952 of 959 killed, 7 equivalent     |
| field report reading scripts (6)                 | 98.0 to 100 %                       |
| CI and host helpers (8, python)                  | 99.0 %, 19 survivors                |
| locales and flags (3)                            | 100 %, 29 equivalents in the config |
| session bench, full catalogue, macOS metrics run | 99.2 to 99.6 %, 9 equivalent        |
| analyzer scores, demo data, graded costs (node)  | survivors found equivalent by hand  |
| AutoHotkey tools and keystroke bench (15, node)  | 99.45 %, 8 equivalent               |

## Bugs fixed

Each with a test seen red first.

- Field report redaction followed links out of the report, read only part of an
  added line, and kept identities in UTF-16 files.
- The log analysis said « nothing to fix » when it had read no record, and the
  collision check could succeed comparing nothing or quote a personal file.
- The locale repair searched a folder that no longer exists and reported success.
- The source-area census counted every driver area as a system.
- The cloud host installer lost the proxy and certificates under `sudo`.

## What is left

- Only the locale equivalents are in the configuration. The other survivors were
  judged equivalent by reading; record them after a full run of the lot with the
  repaired Node lane.
- Lua benches (`tools/bench/*.lua`, `tools/lib/*.lua`), `macos-metrics/init.lua`,
  `doctor.cjs` and `measure-issue-url-limits.cjs`: not measured.
- `prepare_windows_key_combination_cohort_inputs.py` pins a hash its committed
  input no longer has: it always refuses and its test is red. Maintainer
  decision.
- `npm run sync:ahk` copies the private AutoHotkey file over the driver entry;
  the personal section is stripped only between two banners no tracked `.ahk`
  file has, and nothing is said without them. Maintainer decision.
- The redaction keeps the second word of another person's profile folder that
  holds a space. Running the log scrub twice changes its own output.
- `hotstring-collisions.py` needs Python 3.11, which a Mac's system Python may
  not be.
