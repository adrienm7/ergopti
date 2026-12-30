# Mutation lot settings-windows: finished

Branch `mutation/settings-windows-fin`, from `dev` acfc93334a. Lane `windows` (AutoHotkey, under Wine),
configuration `tools/mutation/modules/settings-windows.mutation.json`. Scope: the `settings`, `onboarding`, `apps` and
`dictionary` folders of the Windows driver and the Windows sources of the apps, dictionary and i18n packages: 48 files,
28,432 mutants with the lister repaired at `6ff898be1f` (merged on 30 December, 256 more than before).

## State on 30 December

**No survivor: 100 % of 28,432 mutants.** 27,267 are killed by a named test and 193 by their time, 957 are equivalent (one
reason each), 15 do not compile.

- **Final run** on `2e1d838e38`, whole configuration, `--check-equivalents --rejudge-unnamed --quick --mutant-budget=60`. Every
  kill was confirmed on that tree.
- **What that run did not judge to the end:** 359 mutants met the budget of 60 seconds of tests. 351 are listed equivalents, in
  the files nearly every settings test goes through (`migrate.ahk`, `transition_runtime.ahk`, `io.ahk`, `write_lease.ahk`,
  `transition.ahk`). The other 8 are kills whose test comes late in the order: replayed with that test, all 8 died.
- **The same run without a budget was started and stopped after four hours:** an equivalent of `io.ahk` meets about 1,400 tests,
  some 25 minutes each. It would take more than a day.
- The run found four equivalents that new tests kill: they left the configuration, so 957 are left.

- Every reason was read by a second reader who had not written it and was told to refute it: 44 of the 663 new ones fell
  and got a test. No entry covers more than one mutant.
- The new test files are under `tests/unit/settings/`, `tests/unit/onboarding/`, `tests/unit/core/i18n/` and in the apps and
  dictionary packages.

Bugs fixed, each with a test seen red first:

- the scan for unused keys raised at startup on a line of text in brackets inside a string (`3d9f578113`);
- a bracket in a comment, a quoted key or an inline table above the schema number made the migration refuse the file, or
  drop the comment beside the number (`24bcc0ce9e`);
- a crash journal without its `paths.toml` was carried to the new folder, where every later start stopped on it (`6252c02271`);
- a change whose journal came within five bytes of 64 KiB was applied and could never be closed (`d7ea318a42`);
- the language read from the configuration kept the fallback catalogues settled for the default language (`2ce004c9c5`);
- the Encryptor left the decrypted text in memory when its file could not be written (`6df51a4e14`);
- start at login from the root of a drive used the current folder of that drive (`1ae9825d28`);
- the wizard got no answer when a gesture start lost its reservation (`baf765c078`);
- the application picker dropped a selected application whose window closed while the list was read (`581972b496`);
- earlier: a registry delete under an unknown root raised; a lone half of a character swallowed the next one in « send text »;
  the cleanup window failed without a word; the magic key kept its old label when only its case changed; a login shortcut
  whose program is gone broke the search for conflicts.

Seen and not fixed (files of other lots, or a decision to take):

- `packages/features/gestures/src/windows/engine/config.ahk` raises « Touchpad restart reservation was lost before PID
  publication. » in the case fixed here for the wizard.
- The shared Lua migration (`_shared/settings/engine/migration/migrate.lua`, macOS and Linux) drops the comment beside
  `schema_version` when it stamps the file.
- A quoted stamp key (`"schema_version" = 1`) is refused by the migration's validation although the code that stamps
  handles it. A test pins the refusal: to decide.
- A first load of the shipped registry that starts another one makes the second file's boot refuse. A test pins it.
- `test_encryptor_gaps.ahk`, « each failure says what happened », was red twice on a loaded machine and green 300 times in a
  row alone: the cause is not known.

Not a bug: a magic key « Ù » is kept when the default is « ù », since AutoHotkey folds the case of A to Z only. A test says so.

## To try on a real machine

Nothing here was tried on a real Windows:

- start at login for a driver placed at the root of a drive, then a new session, and its row in the startup apps of Windows;
- the move of the old folders on a PC whose Start Menu is redirected;
- a script chord whose release passes through the real keyboard hook;
- a configuration another program holds open while the migration reads or replaces it;
- the elevated gesture worker behind a real permission prompt, and the real reload after the wizard;
- closing the paths editor while WebView2 is still starting;
- a cloned application (`mklink /J`), and the picker beside an elevated program that hides its path;
- `RegOpenKeyExW` with the root handles `Reg_KeyExists` passes (zero-extended; Wine takes both forms).

## Command

```bash
node tools/mutation/run.cjs tools/mutation/modules/settings-windows.mutation.json \
	--workers=4 --check-equivalents --rejudge-unnamed --report=<json outside the checkout>
```

The verdict cache (`.mutation-cache`) is not pushed: a new container judges everything again. To judge one file, choose the
tests that name its functions: the lane then settles about 700 mutants in eight minutes.

## Decisions taken

- No guard of a configuration write, migration, restore or reset leaves the code,
  even one that decides nothing (parent's rule). `ReconcileOwnersLive` in
  `settings/engine/io.ahk` always returns true and was restored for that reason.
- Product fixes made by this lot, each in its own commit with its test: the
  bundled apps say which step failed, a forward-slash program name launches, a
  data-folder migration keeps the entry `paths.toml` names when it did not move.
- The fix keeping the comment of a line a settings save rewrites is the settings
  lot's (`mutation/settings`); it is not on this branch.

## Traps

- A case run twice in one process must boot a fresh configuration path: a boot is
  owned by its path for the whole process.
- The verdict cache (`.mutation-cache`) is not pushed; it lived in this session.
- A killed Windows run leaves Wine session folders and can leave
  `.ergopti_native_retirement_child_*.ahk` in the tests folder of the push
  worktree; `check-scans` then fails. Delete them, and never delete the session
  folder of a run still alive.
- Regenerate the site's file counts after adding test files.
- A background command stops at two hours; a rerun carries on from the cache.
- A shallow clone overflows the convention lint's commit listing: unshallow.
