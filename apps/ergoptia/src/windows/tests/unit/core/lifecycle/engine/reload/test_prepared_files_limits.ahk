; tests/unit/core/lifecycle/engine/reload/test_prepared_files_limits.ahk

; ==============================================================================
; MODULE: Reload Prepared Files Limit Tests
; DESCRIPTION:
; How many bytes a preparation may hold, in which order its refusals speak, and
; how paths are matched. The changes it must see are in test_prepared_files.ahk.
; ==============================================================================

#Requires AutoHotkey v2.0

; Runs Body(Dir) on a folder with files of 3, 4 and 0 bytes.
_PFL_With(Body) {
	Dir := A_Temp . "\lifecycle_prepared_limits_" . A_ScriptHwnd . "_" . A_TickCount
	DirCreate(Dir . "\sub")
	Loop Files, Dir, "D"
		Dir := A_LoopFileFullPath
	try {
		FileAppend("abc", Dir . "\a.toml", "UTF-8-RAW")
		FileAppend("defg", Dir . "\sub\b.toml", "UTF-8-RAW")
		FileAppend("", Dir . "\sub\empty.toml", "UTF-8-RAW")
		Body.Call(Dir)
	} finally DirDelete(Dir, true)
}

_PFL_TheBudgetIsShared(Dir) {
	Exact := ReloadPreparedFiles(7)
	Exact.AddFile(Dir . "\a.toml")
	AssertEqual(3, Exact.Held)
	Exact.AddFile(Dir . "\sub\b.toml")
	Exact.AddFile(Dir . "\sub\empty.toml")
	Exact.AddFile(Dir . "\absent.toml")
	AssertEqual("", Exact.Refusal, "the budget itself is allowed")
	AssertEqual(7, Exact.Held, "an empty or absent file weighs nothing")
	AssertEqual(4, Exact.Copies.Count)
	AssertEqual("", Exact.Change())
	Short := ReloadPreparedFiles(6)
	Short.AddFile(Dir . "\a.toml")
	Short.AddFile(Dir . "\sub\b.toml")
	AssertEqual("the files to compare hold more than 6 bytes", Short.Refusal)
	AssertEqual(1, Short.Copies.Count, "the file that went over is not kept")
	Short.AddFile(Dir . "\sub\empty.toml")
	AssertEqual(1, Short.Copies.Count, "after a refusal nothing more is read")
	AssertEqual(8388608, ReloadPreparedFiles().MaxBytes, "8 MB by default")
}
Test("reload prepared files: the copies share one budget (reload-prepared-limits)", () => _PFL_With(_PFL_TheBudgetIsShared))

_PFL_AFolderIsWeighedFirst(Dir) {
	Whole := ReloadPreparedFiles(7)
	Whole.AddFolder(Dir)
	AssertEqual("", Whole.Refusal)
	AssertEqual(3, Whole.Copies.Count)
	AssertEqual(7, Whole.Held)
	Small := ReloadPreparedFiles(6)
	Small.AddFolder(Dir)
	AssertEqual("the files to compare hold more than 6 bytes", Small.Refusal)
	AssertEqual(3, Small.Held, "the file that would go over is not even read")
	Listed := ReloadPreparedFiles.List(Dir, [])
	AssertEqual(3, Listed.Count)
	AssertEqual(3, Listed[Dir . "\a.toml"])
	AssertEqual(4, Listed[Dir . "\sub\b.toml"])
	Skipped := ReloadPreparedFiles.List(Dir, [Dir . "\sub"])
	AssertEqual(1, Skipped.Count)
	AssertTrue(Skipped.Has(Dir . "\a.toml"))
	; A folder whose name starts like an excluded one is still compared.
	DirCreate(Dir . "\sub2")
	FileAppend("h", Dir . "\sub2\c.toml", "UTF-8-RAW")
	AssertEqual(2, ReloadPreparedFiles.List(Dir, [Dir . "\sub"]).Count)
}
Test("reload prepared files: a folder too large is refused before it is read (reload-prepared-limits)",
	() => _PFL_With(_PFL_AFolderIsWeighedFirst))

_PFL_AParsedFileMustBeOlder(Dir) {
	Written := FSWriteFiletime(Dir . "\a.toml")
	Fresh := ReloadPreparedFiles()
	Fresh.AddParsed(Dir . "\a.toml", Written)
	AssertEqual("changed while this process loaded it: " . Dir . "\a.toml", Fresh.Stale)
	AssertEqual(Fresh.Stale, Fresh.Change(), "what was wrong at the copy stays wrong")
	Old := ReloadPreparedFiles()
	Old.AddParsed(Dir . "\a.toml", Written + 1)
	Old.AddParsed(Dir . "\absent.toml", 0)
	AssertEqual("", Old.Stale, "a file that does not exist was not loaded")
	AssertEqual("", Old.Change())
	Large := ReloadPreparedFiles(2)
	Large.AddParsed(Dir . "\a.toml", Written + 1)
	AssertEqual("the files to compare hold more than 2 bytes", Large.Stale, "a parsed file that cannot be compared is not trusted")
	AssertEqual(Large.Stale, Large.Change())
}
Test("reload prepared files: a file AutoHotkey loaded must be older than the process (reload-prepared-limits)",
	() => _PFL_With(_PFL_AParsedFileMustBeOlder))

_PFL_APathHasNoCase(Dir) {
	Files := ReloadPreparedFiles()
	Files.AddFile(StrUpper(Dir . "\sub\b.toml"))
	Files.AddFile(StrUpper(Dir . "\a.toml"))
	Files.AddFile(StrUpper(Dir . "\sub\empty.toml"))
	Files.Folders.Push(Map("folder", Dir, "excluded", []))
	AssertEqual("", Files.Change(), "Windows names one file in either case")
	FileAppend("more", Dir . "\sub\empty.toml", "UTF-8-RAW")
	AssertEqual("a changed file: " . StrUpper(Dir . "\sub\empty.toml"), Files.Change())
}
Test("reload prepared files: a path is one file whatever its case (reload-prepared-limits)",
	() => _PFL_With(_PFL_APathHasNoCase))
