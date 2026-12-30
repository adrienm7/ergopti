# optitest

Runs only the checks a change can break, and keeps what already passed.

It is being taken out of a larger repository, piece by piece. What is here works
and is tested; there is no command yet.

- `job_slots`: shares the host's cores between several runners, longest first.
- `coverage`, `record_entries`: which files a check reads, said briefly.
- `strace_reads`: the files any program of a check read, on Linux.
- `watch`: the files the Node programs of a check read, on every system.
- `selection`: the checks that read a changed file, from the record and their source.
- `evidence`: the results kept for a commit and for a base, on this host.
- `carrier`: what passed on an earlier commit and still holds.
- `verdict`, `base_checkout`: whether a red is the change's, the base's or the host's.

It needs Node 22 or later and no dependency. Test it with `npm test`.

## Limits

Only Linux has `strace`, which sees every program. On Windows and macOS only the
reads of Node are seen.
