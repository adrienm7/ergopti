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

## A file from somebody else

A backup can hold `.ahk` files, which the program runs on Windows, `.lua` files, which it
runs on macOS and Linux, workflows, which can run a command, and keys bound to an action that starts a program. A restore therefore:

- reads the list of the archive before it unpacks it, and refuses an entry that leaves its
  folder or that is a link;
- asks before it brings code that is not already there, byte for byte. Without an answer
  `restore` changes nothing and answers `asks_code` (is there code this computer runs, which
  other systems run the rest, how many such keys);
- asks about the code of every system, and says which one runs it: a settings folder shared
  with a Windows PC would carry a restored `.ahk` file there;
- without the code, leaves out the code of every system, and takes the value of these keys
  out of `config.toml`: such a key then starts nothing. One whose value is already here is not asked about;
- without the code, leaves off the switches of `config.toml` that run it, unless they were
  already on here.

The kinds of files and the switches are in `config_backup.personal_code` of
`packages/services/updater/catalog/common/defaults.json`. The actions that start a program
are those marked `launches` in `packages/features/actions/catalog/common/actions.toml`.

## A restore that is cut

- What a restore replaces is saved first, in the `backups` folder of the settings, and the
  last message says in which folder.
- `backups/restore-unfinished.json` exists from before the first file is written until after
  the last one. A write that fails puts everything back at once. After a power cut, the next
  start puts everything back before it reads the settings, then says so once. The settings
  are then all the old ones or all the new ones.
- Words and statistics are only ever added, before the settings: a cut can leave them added,
  and restoring again adds nothing twice. This is accepted.
- When the disk refuses to delete that file after everything is back, the error is in the
  logs and the next start puts everything back again. This is accepted too: what was
  changed since then is lost, but the settings stay whole.

`packages/services/updater/src/common/engine/config_backup/unfinished.lua` does it, and
`src/windows/engine/config_backup_unfinished.ahk` on Windows.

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
