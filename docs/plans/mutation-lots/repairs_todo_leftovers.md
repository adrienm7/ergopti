# Repairs left over from TODO.md

What the repair session on `mutation/repairs_todo_leftovers` did, and what is left. It started from
`mutation/integration-22`; `mutation/integration-23` is not merged into it.

## Done, to tick in TODO.md

- Linux without its tap-hold engine: the daemon keeps the menu and what does not remap, grays the rest and says so.
- Metrics, Windows: the callers of `KLWV_IsCurrent` keep the entry they looked at; half a batch is cut from `data.sql` when
  `state.json` is lost. `json_extract` of the purge receipts was already repaired (`c25e41ad80`).
- Five Windows statistics tests red inside the mutation tool only: they read the text of a source the tool rewrites.
- Convention lint and a file that disappears during its scan.
- `tray/adapters/README.md` of Windows, and the one of macOS, which was as old.
- Windows tray: a start without a high-contrast state, one rule for the color of the speed widget.
- Notepad diagnostic red under load: its harness destroyed the window that held the foreground.

## Left

- Damaged line `x = a[` on Windows: `migrate_records.ahk` is repaired on `mutation/settings-windows-fin` (`7975379208`);
  tick the line when that branch is joined. The refusal in `personal_toml_preservation.ahk` cannot be reached: a case says so.
- `test_encryptor_gaps.ahk` (« each failure says what happened ») and `test_clipboard_clear_receipt_owner.ahk` were never red
  here in several hundred runs beside ten busy processes. Nothing was changed: keep the line open until a red run is kept
  with its log.
- `KLWV_Close` and `KLWV_Hide` still look in the window table, then read and delete in it, without `Critical`.
- `reader/db.ahk` of Windows reads `metadata_json` and `meta_json` with `json_extract` and no `json_valid` in the system-day
  and Wi-Fi-day sums: one damaged row would refuse the whole query.
- The pages `metrics-windows*.md`, `menu-windows-tray-clipboard.md` and `core-shared.md` still describe some of the repaired
  points as open.

## Measured

Only the changed lines, each file with its own configuration, no survivor: Windows metrics (`metrics-windows`), menu style
(`menu-windows-tray-clipboard`), Linux (`tap-hold`, `entry-points`, `keyboard-linux`, `hotstrings-linux-daemon`), tools
(`tools-lint`, `tools-lib`). Five changes of `journal/sql_append.ahk` are recorded as equivalent, with their reasons. The whole
lots were not measured again.

## To try on a real machine

- Windows: end the application during a metrics write, remove `state.json`, start again: the statistics open and hold the last rows.
- Windows: start with a contrast theme on, then off.
- Linux: start with tap-hold settings nobody can read: one notice, a gray remapping menu, hotstrings that work.
