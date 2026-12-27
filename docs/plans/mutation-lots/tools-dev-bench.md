# Mutation lot: tools-dev-bench

Developer, benchmark, locale and audit scripts. Branch
`mutation/tools-dev-bench-tests`. Tests: node + python. Rules:
[README.md](README.md).

## State (2026-12-27, Paris time)

Every file of the lot is measured and at 100 % with its equivalents, each
listed with a reason in the configuration. The Python and Lua files were
measured per task with narrow test lists: a final run of the whole
configuration is still to do. JavaScript used the repaired Node lane
(`b2d562b1ef`).

## Bugs fixed

Each with a test seen red first.

- Field report redaction followed links out of the report, read only part of an
  added line, and kept identities in UTF-16 files.
- The log analysis said « nothing to fix » when it had read no record, and the
  collision check could succeed comparing nothing or quote a personal file.
- The locale repair searched a folder that no longer exists and reported success.
- The source-area census counted every driver area as a system.
- The cloud host installer lost the proxy and certificates under `sudo`.

- The Linux hot path bench broke on a quote in the checkout path and reported
  zero milliseconds.
- `npm run sync:ahk` could publish the private AutoHotkey file whole: it now
  refuses unless the personal section is certain.

## What is left

- The Windows cohort preparer's pin is repaired, yet it still refuses: retained
  paths that moved, DLLs not classified, one stale test name. Its cohorts have
  to be requalified on the Windows PC.
- The redaction keeps the second word of another person's profile folder that
  holds a space. Running the log scrub twice changes its own output.
- `hotstring-collisions.py` needs Python 3.11, which a Mac's system Python may
  not be.
