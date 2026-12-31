# What is left for `ci:local`

State of 1 January 2027, on `802514f73a`. Run a lane with
`npm run ci:local -- --complete --only='<regex>' --jobs=1` on a quiet machine.

1. **Red, not repaired:** `^complete/` → both installer jobs of the Linux layout, one test:
   `test_layout_package_contract.GenerationTwoTests.test_links_and_files_of_the_old_installer`.
2. **Never run here:** `^unstable/`, and the last rows of `^core/` (unit tests). The results of
   `^lua-coverage/` and `^macos/` were not read.
3. **Not possible here:** real Windows and Mac jobs, Orca (needs Linux 7), jobs that write to GitHub.
4. **To check:** five reasons of the Lua coverage may be stale (three in the macOS actions, one in
   the hotstring expander, one in the keyboard generator).
