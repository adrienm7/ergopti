<!-- packages/services/backup/README.md -->

# @ergopti/backup

Saves settings, hotstrings, layouts, learned words and statistics in one encrypted file, and brings them back on another computer.

## Purpose

One file takes what a person made and what the program learned to a new computer,
from Windows, macOS or Linux to any of the three. The module owns the file's format
and the order of the work. The settings themselves are copied and put back by the
updater's configuration backup, the learned words are joined by the dictionary, and
the statistics travel through the steps of the metrics package.

## Public API

- `src/common/backup_job.lua` (macOS and Linux): `new(ports)` gives `save`, `open` and
  `restore`. `src/windows/backup_job.ahk` gives `Backup_Save`, `Backup_Open` and
  `Backup_Restore`.
- `src/common/backup_commands.lua` and `src/windows/backup_commands.ahk`: the questions of
  the three rows of the Configuration menu, their order, and the sentence of each refusal.
- `src/common/backup_file.lua` and `src/windows/backup_file.ahk`: the header alone. The
  format and its reasons are written at the top of the first one.

The password chosen for a file and the recovery code of the statistics each open it.
Nobody can open it without one of them.

## Data

`catalog/common/backup.json` holds the constants of the format: they are already on
people's disks, so a change of one needs a new version. `npm run gen` projects them into
`_generated/backup_data.lua` and into the Windows driver.

## Tests

The same cases run on the three computers, through the real shell, tar and openssl on
macOS and Linux, and through CNG and tar on Windows. All of them open the file of
`apps/ergoptia/src/common/tests/corpus/backup/backup_vectors.json`.

- `tests/linux/` and `tests/macos/` run the shared contract
  `apps/ergoptia/src/common/tests/lua/backup/backup_job_contract.lua`.
- `tests/windows/` holds the Windows cases.

## How to add…

- How to save something new: add it to the folder `gather` fills in
  `src/common/backup_job.lua` and `_Backup_Gather` in `src/windows/backup_job.ahk`, bring
  it back in both restores, then add it to the shared vector.
