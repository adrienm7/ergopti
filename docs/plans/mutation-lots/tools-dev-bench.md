# Mutation lot: tools-dev-bench

Developer, benchmark, locale and audit scripts. Branch
`mutation/tools-dev-bench-tests`. Tests: node + python. Rules:
[README.md](README.md).

## State (2026-12-27, Paris time)

Tests are written for the six tasks of the lot. The JavaScript files of the
configuration were measured with the repaired Node lane (`b2d562b1ef`): 3,514
mutants, 100 % with 26 equivalents listed there. Python files were measured per
task.

| Files                                            | Result                              |
| ------------------------------------------------ | ----------------------------------- |
| field report privacy scripts (5)                 | 952 of 959 killed, 7 equivalent     |
| field report reading scripts (6)                 | 98.0 to 100 %                       |
| CI and host helpers (8, python)                  | 99.0 %, 19 survivors                |
| locales and flags (3)                            | 100 %, 29 equivalents in the config |
| session bench, full catalogue, macOS metrics run | 99.2 to 99.6 %, 9 equivalent        |
| analyzer scores, demo data, graded costs (node)  | 100 % of the configured files       |
| AutoHotkey tools and keystroke bench (15, node)  | 100 %, equivalents listed           |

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

- The Python survivors are judged equivalent by reading and are not in the
  configuration yet, but the locale ones: record them after one full Python run.
- Lua benches (`tools/bench/*.lua`, `tools/lib/*.lua`), `macos-metrics/init.lua`,
  `doctor.cjs` and `measure-issue-url-limits.cjs`: not measured.
- The Windows key-combination cohort preparer is run by nothing and would still
  refuse: most retained paths of its frame have moved, eleven built DLLs of the
  bundle manifest are not classified as produced, and one expected test name is
  the old one (« reload the driver », now « applied live »).
- `npm run sync:ahk` now writes nothing when the personal section cannot be
  delimited for certain, but it publishes the comments above its first
  `#InputLevel` line and everything outside the two banners.
- The redaction keeps the second word of another person's profile folder that
  holds a space. Running the log scrub twice changes its own output.
- `hotstring-collisions.py` needs Python 3.11, which a Mac's system Python may
  not be.
