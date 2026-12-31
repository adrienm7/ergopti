# Mutation lot: outside_lots_powershell

Nine PowerShell scripts shipped with the Windows app that no lot measured: the updater (download,
staging, swap), the uninstaller, the two installers of keyboard layouts, and the three `ollama_*`
scripts that download, unpack and keep Ollama. Branch `mutation/outside_lots_powershell`. Rules: [README.md](README.md).

The lot first held 27 scripts. The eighteen others have lots of their own, which start from the lane
and the tests of this one: `outside_lots_powershell_network` and `outside_lots_powershell_system`.

## State

**Finished on 31 December 2026 (06:20, Paris): 100.00 %, 4,666 mutants out of 4,666, nothing left alive or
not judged.** One mutant is no valid script and counts for nothing (`install_keyboard_layout.ps1`).

| Script                           | Mutants | Killed | Time limit | Equivalent |
| -------------------------------- | ------: | -----: | ---------: | ---------: |
| `ollama_managed_files.ps1`       |   1,774 |  1,700 |          1 |         73 |
| `ergopti_updater_download.ps1`   |   1,190 |  1,162 |         10 |         18 |
| `ergopti_updater_swap.ps1`       |     448 |    418 |         11 |         19 |
| `ergopti_uninstall.ps1`          |     314 |    306 |          3 |          5 |
| `ollama_managed_acquisition.ps1` |     257 |    247 |          1 |          9 |
| `ollama_download_archive.ps1`    |     256 |    234 |          0 |         22 |
| `ergopti_updater_staging.ps1`    |     238 |    227 |          0 |         11 |
| `install_keyboard_layout.ps1`    |     146 |    143 |          0 |          2 |
| `add_user_keyboard_layout.ps1`   |      43 |     42 |          0 |          1 |

All were judged from scratch that night; four then needed a test, and the last run kept the 4,032 verdicts
those tests do not touch. The 160 equivalents have a reason each, in the configuration. A second reader
tried to refute them: some thirty became tests, and the reasons of others were corrected.

## How it is measured

```sh
node tools/mutation/run.cjs tools/mutation/modules/outside_lots_powershell.mutation.json --workers=4 --check-equivalents
```

- The lane `powershell` ([powershell_lane.cjs](../../../tools/mutation/powershell_lane.cjs)) runs the scripts
  with PowerShell 7 on Linux, over a Windows held in memory: `tools/test/windows_scripts/lib/`. A test
  is one file run alone (`npm run test:windows-scripts` runs them all, in under a minute).
- A script must keep running under Windows PowerShell 5.1. The doubles give the types 5.1 gives (whole
  numbers, dates), but no test here proves that a script parses or runs there.
- A full run takes several hours: run it again and it carries on from the verdict cache.

## Bugs fixed

- The uninstaller left the app under its temporary name when the Recycle Bin refused it (04ce244a49).
- Removing the earlier versions of Ollama left the journal of the removal open (1a87d2689d).
- A window scanned for its words answered an object for one word and nothing for none, instead of a list
  (7e1f4bf203). Windows only: Linux and macOS build this list another way.
- The video recorder looked for a field of the products manifest that no longer exists, and refused to
  start (3fc8860b68). The tool is for Windows only.

## Kept, though the driver never takes it

`Invoke-ErgoptiUpdaterDownload` and `New-ErgoptiUpdaterProxyCredentials` (`ergopti_updater_download.ps1`), with
the branches of `ergopti_updater_staging.ps1` for a release of unknown size: `self_update.ahk` refuses a
size of zero or less before it starts any script. They stay because a test of the CI runs them on a real
Windows: `test-windows-proxy-override-e2e.cjs` gives the worker a size of zero. The fixtures
`updater_download_receipts.ps1` and `updater_staging_diagnostic.ps1`, `test_updater_staging_observation.ps1` and two
AHK meta tests read or run them too. Moving these to the download the driver takes would free some 200
lines; it needs a real Windows.

## Repaired afterwards

On `mutation/repairs_powershell`, each with a test seen red first; the changed sources were judged again.

- `NO_PROXY=[::1]`, or any entry curl ignores, refused every download on Windows.
- The swap checks the digest of the copy it installs, no longer its size alone.
- The updater names the present product and version to a server, on the three systems.
- A first write of the diagnostic that failed left a file that refused the next ones, and no archive was made.
- The variables written and never read are gone; `npm run test:powershell-unread-variables` finds them.
- Three tests of the suite `windows-scripts` also run in the Windows CI, under Windows PowerShell 5.1. The others
  cannot: their doubles need Linux or the .NET of PowerShell 7, or would let a missed call change the machine.

## To try on a real Windows

None of this was tried here.

- Every script under Windows PowerShell 5.1, started as the driver starts it.
- An update from this version to the next one: the swap now receives the digest.
- A download with `HTTPS_PROXY` set and `NO_PROXY=[::1]`.
- The C# of the assemblies beside the scripts, COM, the registry, the access rights, the elevation prompt.
- An uninstallation the Recycle Bin refuses: the app must keep its name.
- A window scanned with no word in it, then with one (repaired here, in a script of the system lot).
- `npm run capture:screen` (the same).
- A keyboard layout installed, then removed, for one user and for the machine.
