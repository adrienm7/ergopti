# repairs_entry_points: what is left (31 December)

Branch `mutation/repairs_entry_points`, `b75eacaf5e204e44bd2cbff1db2be11a5c9b62c9`.

- `Ergoptia.ahk` 865, number 0 -> 1, both occurrences: not judged. In a smoke boot only (the stand-in for the native menu, and the other side of the same choice); a second reader has not read them.
- `Ergoptia.ahk` 869, condition -> (true) and "" -> "mutated": not judged. A user's boot never sets the hook, so `Inspect()` gets nothing either way: to be read as equivalents.
- `Ergoptia.ahk` 1664, condition -> (true), (false), != -> =, "" -> "mutated", and 1665 removed: not judged. No boot test arms `_DriverStartupSmokeInspectShell`; one fact recorded from it in `entry_probe.ahk` kills the three that skip the call.
- `Ergoptia.ahk` 1586, `BootProfile_StageEnd("hotstrings")` removed: not judged. The healthy boot already asserts « Boot stage 'hotstrings' done », in order: see why that text is still found.
- The 41 equivalents of the entry file were not re-run by the tool (`--check-equivalents` leaves changes outside a function « not judged »); a second reader read them, four were refuted and have tests now.
- `--prove-kept` was not run: the cache was empty at the start, so every Windows kill dates from today.
- `hotstrings-linux-daemon.mutation.json`: seven entries (`input_capture_gate` five times, `math.max(0, #buffer_cps` twice) name no change of the file. Lines this branch did not touch; for the owner of that lot.
- The complete Linux suite ran once before the last edits (60,498 passed, 3 red that encoded the former rule, repaired and run again since). The complete macOS driver suite is green.
- `record:check-scans` says « did not pass here: windows-proxy-override-e2e » on this host.
- `_ErrorDialog_Open`: repaired by the session of `mutation/diagnostics-windows-diag-fin`.
- Join: the lot page also has a section added by `mutation/doubtful_kills_macos`; `spawned_script.lua` holds the same commit as `dev` (`91a4bc0ecb`).
