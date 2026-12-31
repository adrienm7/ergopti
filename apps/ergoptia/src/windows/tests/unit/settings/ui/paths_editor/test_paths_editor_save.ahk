; tests/unit/settings/ui/paths_editor/test_paths_editor_save.ahk

; ==============================================================================
; MODULE: Paths Editor Save Tests
; DESCRIPTION:
; What a save writes into the folders locator, when it reloads, what it refuses
; and what it tells the user, through the real configuration transition.
;
; FEATURES & RATIONALE:
; 1. A private folder per case holds the locator; the reload is the recorded
;    test double of the runner.
; 2. The runner's message box double records each refusal dialog, so each case
;    asserts the exact message the user saw.
; ==============================================================================

#Requires AutoHotkey v2.0
#Include %A_LineFile%\..\..\..\..\..\support\long_temp.ahk





; ====================================
; ====================================
; ======= 1/ Harness and world =======
; ====================================
; ====================================

_PES_Answer(Seen, Text, Title, Options) {
	Seen.Push({ Title: Title, Text: Text, Options: Options })
	return "OK"
}

_PES_Reloads() {
	global _Stub_SentText
	Count := 0
	for Item in _Stub_SentText
		if Item.kind == "reload_preserving_suspend"
			Count += 1
	return Count
}

; Runs Callback in a private folder holding the locator, recording dialogs.
_PES_World(Callback) {
	global _ConfigDir, _DefaultConfigDir, _LogsDir, _DefaultLogsDir, _PathsFile
	global _PathsEdWeb_Gui, _PathsEdWeb_ResetDone, _PathsEdWeb_SessionEpoch
	Saved := [_ConfigDir ?? unset, _DefaultConfigDir ?? unset, _LogsDir ?? unset,
		_DefaultLogsDir ?? unset, _PathsFile, _PathsEdWeb_Gui, _PathsEdWeb_ResetDone,
		_PathsEdWeb_SessionEpoch]
	static Serial := 0
	Serial += 1
	Root := TestLongTemp() . "\ergopti_pes_" . A_ScriptHwnd . "_" . A_TickCount . "_" . Serial
	Seen := []
	PreviousCritical := Critical("Off")
	try {
		DirCreate(Root)
		_PathsFile := Root . "\paths.toml"
		_DefaultConfigDir := Root . "\default\"
		_ConfigDir := Root . "\current\"
		_DefaultLogsDir := Root . "\deflogs\"
		_LogsDir := Root . "\deflogs\"
		_PathsEdWeb_Gui := 0
		_PathsEdWeb_ResetDone := false
		TestMsgBoxResponder(_PES_Answer.Bind(Seen))
		Callback.Call(Root, Seen)
	} finally {
		TestMsgBoxResponder("")
		_ConfigDir := Saved.Has(1) ? Saved[1] : unset
		_DefaultConfigDir := Saved.Has(2) ? Saved[2] : unset
		_LogsDir := Saved.Has(3) ? Saved[3] : unset
		_DefaultLogsDir := Saved.Has(4) ? Saved[4] : unset
		_PathsFile := Saved[5]
		_PathsEdWeb_Gui := Saved[6]
		_PathsEdWeb_ResetDone := Saved[7]
		_PathsEdWeb_SessionEpoch := Saved[8]
		try DirDelete(Root, true)
		Critical(PreviousCritical)
	}
}

; The locator bytes a save of these two folders must publish.
_PES_Expected(Root, ConfigDir, LogsDir) {
	return ConfigTransitionPathsTomlContent(ConfigDir, Root . "\default\", LogsDir, Root . "\deflogs\")
}

_PES_AssertRefusal(Seen) {
	AssertEqual(1, Seen.Length, "the user is told exactly once")
	AssertEqual(WindowTitle(t("paths_editor.save_failed_title")), Seen[1].Title)
	AssertEqual(t("paths_editor.save_failed"), Seen[1].Text)
	AssertEqual("Iconx", Seen[1].Options)
}

; The lifecycle bundle must be free again, so a later save is not refused.
_PES_AssertFree() {
	global _PathsFile
	Again := ConfigTransitionAcquireLifecycleBundle(_PathsFile, [_PathsFile])
	AssertTrue(ConfigTransitionResultIs(Again, "bundle_acquired"), "the save must release its owner")
	_ConfigWriteTerminalRelease(Again["bundle"])
}





; =========================
; =========================
; ======= 2/ Saves ========
; =========================
; =========================

_PES_SaveFolder(Input, Expected, Root, Seen) {
	global _PathsFile
	Before := _PES_Reloads()
	_PathsEdWeb_Save(StrReplace(Input, "{root}", Root))
	Target := StrReplace(Expected, "{root}", Root)
	AssertEqual(_PES_Expected(Root, Target, ""), FileRead(_PathsFile, "UTF-8"))
	AssertEqual(Before + 1, _PES_Reloads(), "a new folder reloads once")
	AssertEqual(0, Seen.Length)
}
Test("paths save: a folder typed with slashes and spaces is stored with its trailing separator",
	_PES_World.Bind(_PES_SaveFolder.Bind("  {root}/picked  ", "{root}\picked\")))
Test("paths save: a folder that already ends with a separator is not given a second one",
	_PES_World.Bind(_PES_SaveFolder.Bind("{root}\picked\", "{root}\picked\")))
Test("paths save: an emptied configuration folder means the default folder",
	_PES_World.Bind(_PES_SaveFolder.Bind("   ", "{root}\default\")))

_PES_Unchanged(LogsArg, Root, Seen) {
	global _PathsFile, _PathsEdWeb_Gui
	Window := _PEB_Window()
	_PathsEdWeb_Gui := Window
	Before := _PES_Reloads()
	_PathsEdWeb_Save(Root . "\current", LogsArg)
	AssertFalse(FileExist(_PathsFile) != "", "nothing is written")
	AssertEqual(Before, _PES_Reloads(), "nothing is reloaded")
	AssertEqual(1, Window.Destroyed, "the editor closes")
	AssertEqual(0, Seen.Length)
}
Test("paths save: the unchanged folders only close the editor", _PES_World.Bind(_PES_Unchanged.Bind(0)))
Test("paths save: an empty logs field over the default logs folder is unchanged",
	_PES_World.Bind(_PES_Unchanged.Bind("")))

_PES_LogsOnly(Root, Seen) {
	global _PathsFile
	Logs := Root . "\chosen\" . AppDirsFolderName() . "\"
	_PathsEdWeb_Save(Root . "\current", Root . "\chosen")
	AssertEqual(_PES_Expected(Root, Root . "\current\", Logs), FileRead(_PathsFile, "UTF-8"),
		"a changed logs folder alone is saved")
	AssertTrue(DirExist(Logs) != "", "the chosen logs folder exists before it is stored")
	AssertEqual(0, Seen.Length)
}
Test("paths save: changing only the logs folder is saved and creates it", _PES_World.Bind(_PES_LogsOnly))

_PES_KeepsLogs(Root, Seen) {
	global _PathsFile, _LogsDir
	_LogsDir := Root . "\kept\"
	DirCreate(_LogsDir)
	_PathsEdWeb_Save(Root . "\moved", 0)
	AssertEqual(_PES_Expected(Root, Root . "\moved\", Root . "\kept\"), FileRead(_PathsFile, "UTF-8"))
}
Test("paths save: a configuration change keeps the stored logs folder", _PES_World.Bind(_PES_KeepsLogs))

_PES_WriterDefaultKeepsLogs(Root, Seen) {
	global _PathsFile, _LogsDir
	_LogsDir := Root . "\kept\"
	AssertEqual(true, _PathsFile_Write(Root . "\moved\"))
	AssertEqual(_PES_Expected(Root, Root . "\moved\", Root . "\kept\"), FileRead(_PathsFile, "UTF-8"))
	_PES_AssertFree()
}
Test("paths save: the writer without a logs argument keeps the stored logs folder",
	_PES_World.Bind(_PES_WriterDefaultKeepsLogs))

_PES_CreatesLocatorFolder(Root, Seen) {
	global _PathsFile
	_PathsFile := Root . "\absent\paths.toml"
	AssertEqual(true, _PathsFile_Write(Root . "\moved\", ""))
	AssertEqual(_PES_Expected(Root, Root . "\moved\", ""), FileRead(_PathsFile, "UTF-8"))
}
Test("paths save: a locator folder that does not exist yet is created",
	_PES_World.Bind(_PES_CreatesLocatorFolder))





; ============================
; ============================
; ======= 3/ Refusals ========
; ============================
; ============================

_PES_BadLogs(LogsInput, Root, Seen) {
	global _PathsFile, _PathsEdWeb_Gui
	Window := _PEB_Window()
	_PathsEdWeb_Gui := Window
	Blocker := Root . "\a_file"
	FileAppend("x", Blocker, "UTF-8")
	Before := _PES_Reloads()
	AssertEqual(false, _PathsEdWeb_Save(Root . "\moved", StrReplace(LogsInput, "{blocker}", Blocker)))
	_PES_AssertRefusal(Seen)
	AssertFalse(FileExist(_PathsFile) != "", "nothing is written")
	AssertEqual(Before, _PES_Reloads())
	AssertEqual(0, Window.Destroyed, "the editor stays open")
}
Test("paths save: a relative logs folder writes nothing and keeps the editor open",
	_PES_World.Bind(_PES_BadLogs.Bind("relative\logs")))
Test("paths save: an uncreatable logs folder writes nothing and keeps the editor open",
	_PES_World.Bind(_PES_BadLogs.Bind("{blocker}\sub")))

; The page's own save, not the shared writer alone: the user can still pick another folder.
_PES_SavedRelativeConfig(Root, Seen) {
	global _PathsFile, _PathsEdWeb_Gui
	Window := _PEB_Window()
	_PathsEdWeb_Gui := Window
	Before := _PES_Reloads()
	AssertEqual(false, _PathsEdWeb_Save("relative/dir"), "the page's save tells the refusal of the writer")
	_PES_AssertRefusal(Seen)
	AssertFalse(FileExist(_PathsFile) != "", "nothing is written")
	AssertEqual(Before, _PES_Reloads())
	AssertEqual(0, Window.Destroyed, "the editor stays open")
}
Test("paths save: a relative configuration folder keeps the editor open", _PES_World.Bind(_PES_SavedRelativeConfig))

_PES_RelativeConfig(Root, Seen) {
	global _PathsFile
	Before := _PES_Reloads()
	AssertEqual(false, _PathsFile_Write("relative\dir\", ""))
	_PES_AssertRefusal(Seen)
	AssertFalse(FileExist(_PathsFile) != "")
	AssertEqual(Before, _PES_Reloads())
}
Test("paths save: a relative configuration folder is refused and reported",
	_PES_World.Bind(_PES_RelativeConfig))

_PES_OwnedElsewhere(Root, Seen) {
	global _PathsFile
	Held := ConfigTransitionAcquireLifecycleBundle(_PathsFile, [_PathsFile])
	AssertTrue(ConfigTransitionResultIs(Held, "bundle_acquired"))
	Before := _PES_Reloads()
	try {
		AssertEqual(false, _PathsFile_Write(Root . "\moved\", ""))
		} finally _ConfigWriteTerminalRelease(Held["bundle"])
	_PES_AssertRefusal(Seen)
	AssertFalse(FileExist(_PathsFile) != "")
	AssertEqual(Before, _PES_Reloads())
}
Test("paths save: a save while another transaction owns the locator is refused",
	_PES_World.Bind(_PES_OwnedElsewhere))

_PES_CommitRefused(Root, Seen) {
	global _PathsFile
	DirCreate(_PathsFile)
	Before := _PES_Reloads()
	AssertEqual(false, _PathsFile_Write(Root . "\moved\", ""))
	_PES_AssertRefusal(Seen)
	AssertEqual(Before, _PES_Reloads(), "an unwritten locator never reloads")
	_PES_AssertFree()
}
Test("paths save: a locator that cannot be written is reported, without a reload",
	_PES_World.Bind(_PES_CommitRefused))





; ============================
; ============================
; ======= 4/ Rollback ========
; ============================
; ============================

_PES_Rollback(Root, Seen) {
	global _PathsFile
	Old := _PES_Expected(Root, Root . "\old\", "")
	FileAppend(Old, _PathsFile, "UTF-8-RAW")
	Acquired := ConfigTransitionAcquireLifecycleBundle(_PathsFile, [_PathsFile])
	Bundle := Acquired["bundle"]
	try {
		New := _PES_Expected(Root, Root . "\new\", "")
		Committed := ConfigTransitionCommitOwned(_PathsFile,
			[ConfigTransitionPresentTarget(_PathsFile, New)], Bundle)
		AssertTrue(ConfigTransitionResultIs(Committed, "committed_new"))
		AssertEqual(New, FileRead(_PathsFile, "UTF-8"))
		AssertEqual(false, _PathsFile_RollbackRefusedReload(Bundle), "a restored locator retains nothing")
		AssertEqual(Old, FileRead(_PathsFile, "UTF-8"))
		AssertEqual(false, _PathsFile_RollbackRefusedReload(Bundle), "nothing left to restore is not a failure")
		AssertEqual(0, Seen.Length)
	} finally _ConfigWriteTerminalRelease(Bundle)
}
Test("paths save: a refused reload restores the previous locator silently", _PES_World.Bind(_PES_Rollback))
