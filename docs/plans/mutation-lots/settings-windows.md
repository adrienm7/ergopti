# Mutation lot settings-windows: finished

Branch `mutation/settings-windows-fin`, from `dev` acfc93334a. Lane `windows` (AutoHotkey, under Wine),
configuration `tools/mutation/modules/settings-windows.mutation.json`. Scope: the `settings`, `onboarding`, `apps` and
`dictionary` folders of the Windows driver and the Windows sources of the apps, dictionary and i18n packages: 48 files,
28,246 mutants with the lister repaired at `6ff898be1f`.

## State on 1 January

**No survivor: 28,246 mutants in 48 files.** 27,183 are killed by a named test and 187 by their time, 855 are listed as
equivalent (one reason each), 21 do not compile. The branch holds integration-22; `coverage-windows` is not merged in it.

- **How it was measured:** the files whose source changed after `2e1d838e38` were judged again on the branch, in three
  containers, each mutant with the tests that had killed it before or with every test that reaches it. This is not one run of
  the whole configuration: the last one is that of `2e1d838e38` (28,432 mutants, no survivor).
- **`--prove-kept`** was run on the batch kills before that: 27,267 to prove, 27,228 held, 39 fell and were killed again.
- **Equivalents:** 132 of `migrate.ahk`, 236 of `io.ahk` and those of the other large files were judged against the Windows tests
  without a time limit; what fell to a test left the list. Five of `io.ahk` (lines 2287 to 2290 and 2300) held then, and were
  not judged to the end a second time. The one of `migrate.ahk` line 1530, « return false », was added on 1 January and was
  not read by a second reader.
- **Lines no test runs:** the empty `LoggerWarn` of `bundled_app_entry.ahk`, called only when a Windows API fails.
- Every older reason was read by a second reader who had not written it and was told to refute it. No entry covers more than
  one mutant.
- The new test files are under `tests/unit/settings/`, `tests/unit/onboarding/`, `tests/unit/core/i18n/` and in the apps and
  dictionary packages.

## Open points

1. **Merge of `coverage-windows`** (`mutation/coverage_windows_end`). In `write_lease.ahk` the removal of the guards stands.
   The two rows `_AMG_ShortcutRefused` and `_AMG_RowsOpenTheirApp` of `test_apps_menu_gaps.ahk` leave: that branch has the same
   ones, and the suite does not load with both. The entries of `feature_io.ahk` whose lines it removes leave the configuration.
2. **`finish.ahk` as that branch has it** has seven survivors in `_Onboarding_Commit` (the source given back). The tests below,
   added at the end of its `test_finish_commit.ahk`, kill them (tried in a scratch copy of the merge). `feature_io.ahk`,
   `write_lease.ahk` and `send_input_parameter.ahk` were judged in the merged state: no survivor.
3. **`webview.ahk` as that branch has it** is not judged: its page tests were red in the partial copy. On this branch it has no
   survivor.
4. `RegistryLive` in `migrate.ahk` compares the registry of a file with the only one of the process: the line says « this file
   has a registry » in a roundabout way. Asking that directly would remove the entry of line 1530, and means judging the
   4,105 mutants of the file again.
5. `CryptoAesCbc` in `core/crypto/crypto.ahk` (not this lot): under Wine a wrong password on a former Encryptor container is
   accepted about 1 time in 16 instead of 1 in 256, since only the last padding byte is checked.
6. Not this lot either: `test_category_toggle_checkbox.ahk` depends on the tests run before it, and
   `test_ollama_acquisition_corners.ps1` waits a fixed 60 ms, too short on a busy machine.

```autohotkey
; What an attempt does to give the source back, and what it logs when that fails.
_OBF_Returned(Answers, Status := 'refused', Kind := 'locked') {
	Answers['ConfigTransitionRecoverOwned'] := (*) => Map('status', Status, 'kind', Kind)
	Answers['LoggerError'] := (*) => 0
	Said := '', Kept := ''
	_LMDB_Watching(Answers, (Log) => (_OBF_Commit(''), Said := _LMDB_Take(Log)))
	for Line in StrSplit(Said, '|')
		if InStr(Line, 'ConfigTransitionRecoverOwned:') == 1 || InStr(Line, 'Configuration transition failed')
			Kept .= Line . '|'
	return Kept
}

_OBF_NothingLent(World) {
	AssertEqual('', _OBF_Returned(Map('ConfigSchemaPrepareOwnedSource', (*) => false)), 'a refused loan is not given back')
	AssertEqual('', _OBF_Returned(Map()), 'a commit gives the source back itself')
	AssertEqual('fr', TOML_ParseDocument(FSReadUtf8Exact(World.path))['script']['locale'], 'setup: the last attempt was saved')
}
Test('onboarding finish: only a source still lent is given back (onboarding-source-return)', _OBF_WithWorld.Bind(_OBF_NothingLent))

_OBF_ReturnRefused(World) {
	AssertEqual('ConfigTransitionRecoverOwned:' . World.paths . ',Object|'
		. 'LoggerError:Onboarding,Configuration transition failed ({1}/{2}): {3},refused,locked,|',
		_OBF_Returned(Map('ConfigTransitionExpectedOld', (*) => 0)))
	AssertFalse(_ConfigWriteTerminalIsActive(), 'the files are free for the next save')
}
Test('onboarding finish: a refused return says who asked for it (onboarding-source-return)', _OBF_WithWorld.Bind(_OBF_ReturnRefused))

_OBF_ReturnAccepted(World) {
	AssertEqual('ConfigTransitionRecoverOwned:' . World.paths . ',Object|',
		_OBF_Returned(Map('ConfigTransitionExpectedOld', (*) => 0), 'ok', 'absent'))
}
Test('onboarding finish: a source given back is no failure (onboarding-source-return)', _OBF_WithWorld.Bind(_OBF_ReturnAccepted))
```

## Bugs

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
- a damaged line stopped the migration of the whole configuration (`7975379208`);
- a quoted `"schema_version"` made the file refused, on the three systems (`b963bd284f`);
- two requests loading the registry at once made the second file refused (`17ceae2e63`);
- the tray got no answer when a touchpad restart lost its place (`62cceb08c0`);
- earlier: a registry delete under an unknown root raised; a lone half of a character swallowed the next one in « send text »;
  the cleanup window failed without a word; the magic key kept its old label when only its case changed; a login shortcut
  whose program is gone broke the search for conflicts.

Seen and not explained:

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

- A guard that compares a function with itself, or repeats the check just before, leaves the code unless a real case makes it
  answer otherwise (maintainer, 31 December). `59cc1f0301` removed them, with 91 equivalents.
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
