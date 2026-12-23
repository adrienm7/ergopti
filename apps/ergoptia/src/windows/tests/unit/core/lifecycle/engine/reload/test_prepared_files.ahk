; tests/unit/core/lifecycle/engine/reload/test_prepared_files.ahk

; ==============================================================================
; MODULE: Reload Prepared Files Tests
; DESCRIPTION:
; A prepared driver serves what it read before the previous one ended. These tests
; change real files after that reading, in every way a program or the user can, and
; hold each change to be seen before a key is served.
; ==============================================================================

#Requires AutoHotkey v2.0

; Runs Body(Dir, Files) on a folder with two files and an excluded one.
_RPF_With(Body) {
	Dir := A_Temp . "\ergopti_prepared_" . A_ScriptHwnd . "_" . A_TickCount
	DirCreate(Dir . "\sub"), DirCreate(Dir . "\metrics")
	; The names a change is told by are the long ones, where TEMP may be a short one.
	Loop Files, Dir, "D"
		Dir := A_LoopFileFullPath
	try {
		FileAppend("one", Dir . "\config.toml", "UTF-8-RAW")
		FileAppend("two", Dir . "\sub\pack.toml", "UTF-8-RAW")
		FileAppend("m", Dir . "\metrics\data.sql", "UTF-8-RAW")
		Files := ReloadPreparedFiles()
		Files.AddFile(Dir . "\sub\absent.toml")
		Files.AddFolder(Dir, [Dir . "\metrics\"])
		AssertEqual("", Files.Refusal)
		Body.Call(Dir, Files)
	} finally DirDelete(Dir, true)
}

_RPF_Rewrite(Path, Text) {
	FileDelete(Path)
	FileAppend(Text, Path, "UTF-8-RAW")
}

_RPF_NothingChanged() {
	_RPF_With((Dir, Files) => (
		AssertEqual("", Files.Change(), "untouched files are the same"),
		FileAppend("more", Dir . "\metrics\data.sql", "UTF-8-RAW"),
		_RPF_Rewrite(Dir . "\config.toml", "one"),
		AssertEqual("", Files.Change(), "metrics and a save of the same bytes are no change")))
}
Test("reload prepared files: the same bytes are no change (reload-handover-byte-proof)", _RPF_NothingChanged)

; Windows gives a temporary folder its short form: every prepared reload of a hosted
; machine once took the metrics for changed files.
_RPF_AnExcludedFolderHasSeveralNames() {
	_RPF_With(_RPF_CheckNames)
}
_RPF_CheckNames(Dir, *) {
	Short := Dir
	Loop Files, Dir, "D"
		Short := A_LoopFileShortPath
	for Folder in [Dir, Short, StrReplace(Dir, "\", "/")] {
		for Excluded in [Dir . "\metrics", Short . "\metrics\", StrReplace(Dir, "\", "/") . "/METRICS/"] {
			for Path in ReloadPreparedFiles.List(Folder, [Excluded, Dir . "\absent"])
				Assert(!InStr(Path, "data.sql"), Excluded . " must be skipped below " . Folder)
		}
	}
}
Test("reload prepared files: an excluded folder is skipped under each of its names (reload-handover-short-path)",
	_RPF_AnExcludedFolderHasSeveralNames)

_RPF_EveryChangeIsSeen() {
	for What, Alter in Map(
		"\config.toml", (Dir) => _RPF_Rewrite(Dir . "\config.toml", "two"),
		"\sub\pack.toml", (Dir) => FileDelete(Dir . "\sub\pack.toml"),
		"\sub\absent.toml", (Dir) => FileAppend("", Dir . "\sub\absent.toml"),
		"\tap_hold.toml", (Dir) => FileAppend("x", Dir . "\tap_hold.toml"))
		_RPF_With(_RPF_CheckChange.Bind(What, Alter))
}
_RPF_CheckChange(What, Alter, Dir, Files) {
	Alter.Call(Dir)
	Seen := Files.Change()
	; A file known as absent changes when it appears; another one is new.
	AssertEqual((What == "\tap_hold.toml" ? "a new file: " : "a changed file: ") . Dir . What, Seen)
}
Test("reload prepared files: a changed, deleted or added file is seen (reload-handover-byte-proof)",
	_RPF_EveryChangeIsSeen)

_RPF_WhatCannotBeProvenIsRefused() {
	_RPF_With(_RPF_CheckRefusals)
}
_RPF_CheckRefusals(Dir, Files) {
	Small := ReloadPreparedFiles(4)
	Small.AddFolder(Dir, [Dir . "\metrics"])
	Assert(InStr(Small.Refusal, "more than 4 bytes") > 0, "a folder too large is not prepared: " . Small.Refusal)

	Held := FileOpen(Dir . "\config.toml", "rw-rwd")
	try {
		Locked := ReloadPreparedFiles()
		Locked.AddFile(Dir . "\config.toml")
		Assert(InStr(Locked.Refusal, "unreadable (") == 1, "an unreadable file is not prepared: " . Locked.Refusal)
		Assert(InStr(Files.Change(), "unreadable since (") == 1, "nor taken for unchanged later")
	} finally Held.Close()

	Written := FSWriteFiletime(Dir . "\config.toml")
	Parsed := ReloadPreparedFiles()
	Parsed.AddParsed(Dir . "\config.toml", Written + 1)
	AssertEqual("", Parsed.Change(), "a file older than the process is what AutoHotkey loaded")
	Parsed.AddParsed(Dir . "\config.toml", Written)
	Assert(InStr(Parsed.Change(), "changed while") == 1, "a later one may not be: " . Parsed.Change())
}
Test("reload prepared files: an unreadable, too large or freshly parsed file is not trusted (reload-handover-byte-proof)",
	_RPF_WhatCannotBeProvenIsRefused)
