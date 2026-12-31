# optitest

Runs only the checks a change can break, and keeps what already passed.

It is being taken out of a larger repository, piece by piece. What is here works
and is tested; there is no command yet.

- `job_slots`: shares the host's cores between several runners, longest first.
- `coverage`, `record_entries`: which files a check reads, said briefly.
- `strace_reads`: the files any program of a check read, on Linux.
- `watch`: the files the Node programs of a check read, on every system.
- `guard`: refuses a check that reads a file whose change would not run it.
- `selection`: the checks that read a changed file, from the record and their source.
- `evidence`: the results kept for a commit and for a base, on this host.
- `carrier`: what passed on an earlier commit and still holds.
- `tree_changes`: the changes no record of reads can speak for.
- `runner`, `command`: runs a list of checks, one or several at once, longest first.
- `journal`, `run_report`: what each check did, on the disk at once, and for a person.
- `verdict`, `base_checkout`: whether a red is the change's, the base's or the host's.

A result is kept by what it was made from: the commit and the host. A check that looks
at those alone never runs twice on one commit, whatever range or branch is asked for;
one that looks at the changed files or at the history runs again when they differ. The
host is its system, its user, its tools and the environment variables the checks name.

A result passes from one commit to the next only when nothing changed since reaches its
check: no file it read by any program, and no link. A file that came or went gives up
every result, for a check may have looked for it and found nothing.

It needs Node 22 or later and no dependency. Test it with `npm test`.

## Limits

Only Linux has `strace`, which sees every program. On Windows and macOS only the
reads of Node are seen.

A check that asks the network, the clock or a program outside `PATH` depends on what no
record sees: mark it `always`. A result is kept for a day at most.
