# Mutation lot: outside_lots_powershell_system

The PowerShell scripts of the system and of the screen: the two crash writers, the diagnostic archive, the screen and brightness workers, and the three tools of the film. Branch `mutation/outside_lots_powershell_system`, from `mutation/outside_lots_powershell`, which brings the PowerShell lane. Tests: powershell. Rules: [README.md](README.md).

**Finished: no mutant of this lot is left alive, unreached or not judged.**

## Scores

`node tools/mutation/run.cjs tools/mutation/modules/outside_lots_powershell_system.mutation.json --workers=4 --check-equivalents`, judged on 30 and 31 December.

| Script                      |      First: killed |   Mutants |    Killed | Timeout | Invalid | Equivalent |        Score |
| --------------------------- | -----------------: | --------: | --------: | ------: | ------: | ---------: | -----------: |
| `crash_worker.ps1`          |         224 of 228 |       228 |       222 |       4 |       0 |          2 |     100.00 % |
| `crash_fallback_worker.ps1` |           96 of 97 |        97 |        92 |       4 |       0 |          1 |     100.00 % |
| `brightness_worker.ps1`     |          96 of 103 |       103 |        96 |       0 |       0 |          7 |     100.00 % |
| `screen_vision_worker.ps1`  |         253 of 269 |       269 |       263 |       2 |       0 |          4 |     100.00 % |
| `diagnostics.ps1`           |     1,211 of 1,315 |     1,293 |     1,233 |       1 |       1 |         58 |     100.00 % |
| `Capture.ps1`               |           78 of 86 |        86 |        79 |       7 |       0 |          0 |     100.00 % |
| `SendInput.ps1`             |           21 of 21 |        21 |        21 |       0 |       0 |          0 |     100.00 % |
| `record-screen.ps1`         |         307 of 338 |       334 |       332 |       1 |       0 |          1 |     100.00 % |
| **Total**                   | **2,286 of 2,457** | **2,431** | **2,338** |  **19** |   **1** |     **73** | **100.00 %** |

« First » is the count of the first measure. Four of this lot's own test files were already there for the crash writers, the brightness and the diagnostics. The sources lost a few mutants since then, with the dead code below.

## Fixed in the shipped code

- **A diagnostic said the wrong reason.** When something else wrote in its session, it ended on « Duplicate collection result. » instead of the refusal to write.
- **A damaged request was accepted when it began with a byte order mark.** The strict decoding was silently replaced by a lenient one, and a damaged title was shown.
- **Dead code removed:** a `LegacyIAccessiblePattern` managed UI Automation does not have, a guard and a second close of the window nothing reaches, and three steps of the recorder that did nothing.

These scripts exist on Windows only: macOS and Linux have no counterpart to check.

## Equivalents

73, each naming one mutant (`broad-equivalents.cjs` lists none). 42 of them are the words of a refusal the script catches itself and never repeats. A second reader told to refute them refused four of the first 76: two waits of the screen worker, without which a failed recognition was told as a screen without text, the encoding above, and a byte left by a rewrite on a full disk. Tests kill them now.

## To try on a real machine (Windows)

No mutant waits for it: these are what the doubles of the tests take for granted.

1. In Windows PowerShell 5.1, after `Add-Type -AssemblyName UIAutomationClient`, `'System.Windows.Automation.LegacyIAccessiblePattern' -as [type]` gives nothing, and a diagnostic of the app says « native_uia: PASS ».
2. While a diagnostic waits for the guided step, change its `progress.json`, then finish: the worker ends on « Foreign diagnostic output refused. ».
3. Stop the WMI service, make the app crash: the report is written, and its `enrichment_errors` name `os` and `cpu`.
4. On a laptop, a brightness step moves the screen; on a desktop screen without a backlight it says the screen is not supported.
5. `npm run capture:screen -- -Only hotstrings` records its clip and replaces it in `clips.json`.

## Notes for the next session

- Two tests that compile the same double at once can redden one of them: `lib/world.ps1` names the file after `$PID`, which is the same in every sandbox. The lane then leaves that test out, and its mutants look alive. Reported to the owner of the lane.
- `test_screen_capture.ps1` counts frames over the real clock and goes red on a loaded host (9 of 16 copies at once). `test_screen_capture_clock.ps1` holds the clock. Reported to its owner.
