# Swift lot: where to resume

1. Branch `mutation/swift-fin` holds the three parts; the other two branches are joined.
2. Next: a macOS run on its tip. The launcher tests are the job « Launcher XCTest and
   native probes (macOS 26) »; its failure artifact holds one transcript per part.
3. Read `workers.log`, `owned.log` and `desktop.log`: every red, and the last test started.
4. Never run on a Mac yet: the `VHIDReport*` classes after `VHIDReportChannelEntryTests`.
5. Repair each red, in the tests or with one commit and one test when the launcher is wrong.
6. Once green there: the trial on the maintainer's Mac (`swift.md`, « To try on a real
   Mac »). Nothing lands on dev before it.
7. Then the last measure, with `--check-equivalents` (`tools/mutation/run.cjs`).
8. The survivors that remain are in `swift.survivors.tsv`, most only for a Mac.
9. The four network files still await the maintainer's review of their change.
