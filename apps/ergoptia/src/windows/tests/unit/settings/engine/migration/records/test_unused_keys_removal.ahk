; tests/unit/settings/engine/migration/records/test_unused_keys_removal.ahk

; ==============================================================================
; MODULE: Unused Key Removal Outcomes
; DESCRIPTION:
; A removal that changes nothing says why, in its answer and in the log: a
; preview that no longer describes the file, a backup that cannot be proved, or a
; whole-root preview altered while the backup was written.
; ==============================================================================

#Requires AutoHotkey v2.0





; =========================================
; =========================================
; ======= 1/ Outcomes and their log =======
; =========================================
; =========================================

; Removes Keys from Path and hands back the log; Result receives the answer.
_UKV_Remove(&Result, Args*) {
	Answer := 0
	Run() {
		Answer := ConfigUnusedKeysRemove(Args*)
	}
	Text := _MJR_Log(Run)
	Result := Answer
	return Text
}

_UKV_NothingToRemoveSaysSo() {
	_RCA_Refuses(ConfigUnusedKeysRemove.Bind("C:\no\config.toml", []), "ConfigUnusedKeysRemove needs at least one key to remove")
}
Test("unused keys: a removal without a key says what it needs (unused-remove-empty)", _UKV_NothingToRemoveSaysSo)

_UKV_ARemovalIsLoggedFromStartToEnd() {
	; The writer publishes only a file the boot of this version admitted.
	_MJR_With(_CUK_CurrentMetadata() . "[stale]`nk = 1`n[kept]`nj = 1`n", Body)
	Body(Path) {
		_CUK_AdmitCurrentSource(Path)
		Keys := [_CUK_RequireId(ConfigUnusedKeysFind(Path)["keys"], "stale.k=section")]
		Log := _UKV_Remove(&Result, Path, Keys, "v1")
		AssertEqual("removed", Result["status"])
		AssertContains(Log, "Removing 1 unused key(s) from '" . Path . "'")
		AssertContains(Log, "Removed 1 unused key(s) from '" . Path . "'; backup at '" . Result["backup"] . "'.")
		AssertFalse(InStr(Log, "refused"), "a removal that worked reports no refusal")
	}
}
Test("unused keys: a removal logs its start, its end and its backup (unused-remove-log)",
	_UKV_ARemovalIsLoggedFromStartToEnd)

_UKV_AMissingFileIsUnreadable() {
	_MJR_With("", Body)
	Body(Path) {
		FileDelete(Path)
		Log := _UKV_Remove(&Result, Path, [_UKR_Row("stale", "k")], "v2")
		AssertEqual("unreadable", Result["status"])
		AssertEqual(0, Result["removed"])
		AssertContains(Log, "candidate construction failed: the configuration file could not be read")
		AssertContains(Log, "Unused-key cleanup of '" . Path . "' refused (unreadable); the file was not changed.")
		AssertFalse(InStr(Log, "Cleanup deferred"), "an unreadable file is a failure, not a stale preview")
	}
}
Test("unused keys: a file that cannot be read any more is reported unreadable (unused-remove-unreadable)",
	_UKV_AMissingFileIsUnreadable)

_UKV_AStalePreviewIsOnlyDeferred() {
	Marker := _UKR_Marker("ahk.x")
	for Row in [
		["another image", "[stale]`nk = 1`n", [_UKR_Row("stale", "k")], ["another image"]],
		["a key added to an empty section", '[ahk.x]`n"" = 1`n', [Marker], []],
		["the same beside a section that would go", '[ahk.x]`n"" = 1`n[stale]`nk = 1`n', [Marker, _UKR_Row("stale", "k")], []],
		["a key already gone", "[stale]`nk = 1`n", [_UKR_Row("stale", "gone")], []]
	]
		_MJR_With(Row[2], Body.Bind(Row))
	Body(Row, Path) {
		Log := _UKV_Remove(&Result, Path, Row[3], "v3", 0, 0, Row[4]*)
		AssertEqual("changed", Result["status"], Row[1])
		AssertEqual(0, Result["removed"], Row[1])
		AssertFalse(FileExist(Result["backup"]), Row[1] . ": nothing to back up")
		AssertEqual(Row[2], FSReadUtf8Exact(Path), Row[1] . ": the file keeps every byte")
		AssertContains(Log, "Cleanup deferred: '" . Path . "' changed after the preview was opened.")
		AssertFalse(InStr(Log, "Could not persist"), Row[1] . ": a stale preview is no failed save")
	}
}
Test("unused keys: a preview the file outgrew is deferred without an error (unused-remove-stale)",
	_UKV_AStalePreviewIsOnlyDeferred)

_UKV_AnUnprovedBackupSaysWhich() {
	_MJR_With("[stale]`nk = 1`n", Body)
	Body(Path) {
		Text(Target, Content) {
			FSWriteCreateDurable(Target, Content)
			return "1"
		}
		Partial(Target, Content) {
			FSWriteCreateDurable(Target, "[stale]")
			return 1
		}
		for Index, Backup in [Text, Partial, (*) => 0] {
			Log := _UKV_Remove(&Result, Path, [_UKR_Row("stale", "k")], "v4-" . Index, Backup)
			AssertEqual("backup_failed", Result["status"])
			AssertContains(Log, "failed: the backup '" . Result["backup"] . "' could not be written and verified.")
			AssertEqual("[stale]`nk = 1`n", FSReadUtf8Exact(Path))
		}
	}
}
Test("unused keys: a backup that cannot be proved is named in the log (unused-remove-backup)",
	_UKV_AnUnprovedBackupSaysWhich)

_UKV_AnOrdinaryListMayBeRebuilt() {
	_MJR_With(_CUK_CurrentMetadata() . "[stale]`nk = 1`n", Body)
	Body(Path) {
		_CUK_AdmitCurrentSource(Path)
		Keys := [_UKR_Row("stale", "k")]
		Backup(Target, Content) {
			Keys[1] := Keys[1].Clone()
			return FSWriteCreateDurable(Target, Content)
		}
		AssertEqual("removed", ConfigUnusedKeysRemove(Path, Keys, "v5", Backup)["status"],
			"only a whole-root preview is tied to its own objects")
		AssertFalse(TOML_ParseDocument(FSReadUtf8Exact(Path)).Has("stale"))
	}
}
Test("unused keys: an ordinary list may be rebuilt while the backup is written (unused-remove-rebuilt)",
	_UKV_AnOrdinaryListMayBeRebuilt)





; ======================================
; ======================================
; ======= 2/ Whole-root previews =======
; ======================================
; ======================================

_UKV_ROOT := "[[ahk.x]]`nk = 1`n"

; Removes the whole retired root while Change(Keys) runs during the backup.
_UKV_RootRefusal(Change, Reason) {
	global _UKV_ROOT
	_MJR_With(_UKV_ROOT, Body)
	Body(Path) {
		Keys := ConfigUnusedKeysFind(Path)["keys"]
		AssertEqual(1, Keys.Length)
		Backup(Target, Content) {
			Change(Keys)
			return FSWriteCreateDurable(Target, Content)
		}
		Log := _UKV_Remove(&Result, Path, Keys, "v6", Backup)
		AssertEqual("write_failed", Result["status"], Reason)
		AssertEqual(0, Result["removed"], Reason)
		AssertContains(Log, "candidate construction failed: " . Reason . ".")
		AssertEqual(_UKV_ROOT, FSReadUtf8Exact(Path), Reason)
	}
}

_UKV_AChangedRootPreviewSaysHow() {
	Collection := "The retired root preview collection changed before cleanup publication"
	Lost := "The retired root preview collection lost its captured native record"
	_UKV_RootRefusal((Keys) => Keys.Push(_UKR_Row("stale", "k")), Collection)
	_UKV_RootRefusal((Keys) => Keys.RemoveAt(1), Collection)
	_UKV_RootRefusal((Keys) => Keys[1] := Keys[1].Clone(), Lost)
	_UKV_RootRefusal((Keys) => Keys[1] := "text", Lost)
	_UKV_RootRefusal((Keys) => Keys[1]["key"] := "x", "The retired root preview changed before cleanup publication")
}
Test("unused keys: a whole-root preview altered during the backup says how (unused-root-altered)",
	_UKV_AChangedRootPreviewSaysHow)

_UKV_ARootSelectedTwiceSaysSo() {
	global _UKV_ROOT
	_MJR_With(_UKV_ROOT, Body)
	Body(Path) {
		Keys := ConfigUnusedKeysFind(Path)["keys"]
		Keys.Push(Keys[1])
		Log := _UKV_Remove(&Result, Path, Keys, "v7")
		AssertEqual("write_failed", Result["status"])
		AssertContains(Log, "The complete retired root preview may be selected only once")
		AssertFalse(FileExist(Result["backup"]))
	}
}
Test("unused keys: a whole root selected twice says so (unused-root-twice)", _UKV_ARootSelectedTwiceSaysSo)

_UKV_ARootAlteredBeforeTheWriteIsKept() {
	global _UKV_ROOT
	_MJR_With(_UKV_ROOT, Body)
	Body(Path) {
		Keys := ConfigUnusedKeysFind(Path)["keys"], Writes := 0
		Writer(*) {
			Writes += 1
			return 1
		}
		; The gateway asks this about the file between the finished plan and the write.
		Alter(Self, Asked) {
			if Asked == Path && FileExist(ConfigUnusedKeysBackupPath(Path, "v8"))
				Keys[1]["key"] := "x"
			return false
		}
		FileReadActivityBusy.DefineProp("Call", { Call: Alter })
		try Log := _UKV_Remove(&Result, Path, Keys, "v8", 0, Writer)
		finally FileReadActivityBusy.DeleteProp("Call")
		AssertEqual("write_failed", Result["status"])
		AssertEqual(0, Writes, "nothing is written for an altered preview")
		AssertContains(Log, "the configuration writer failed: The retired root preview changed before cleanup publication")
	}
}
Test("unused keys: a whole-root preview altered just before the write is refused (unused-root-late)",
	_UKV_ARootAlteredBeforeTheWriteIsKept)





; ==============================
; ==============================
; ======= 3/ Menu action =======
; ==============================
; ==============================

_UKV_TheMenuOpensTheLiveFile() {
	global ConfigurationFile
	Saved := ConfigurationFile, Opened := []
	Original := ConfigCleanupWindow.GetOwnPropDesc("Open")
	ConfigCleanupWindow.DefineProp("Open", { Call: (Self, Path) => (Opened.Push(Path), "opened") })
	try {
		ConfigurationFile := "C:\live\config.toml"
		AssertEqual("opened", ShowUnusedConfigKeysCleanup(), "the menu hands back whether the window opened")
		AssertEqual("opened", ConfigUnusedKeysShow("C:\other\config.toml"))
	} finally {
		ConfigurationFile := Saved
		ConfigCleanupWindow.DefineProp("Open", Original)
	}
	AssertEqual("C:\live\config.toml|C:\other\config.toml", _CUK_Join(Opened), "each opens the file it was asked for")
}
Test("unused keys: the menu opens the preview of the live configuration (unused-menu-opens)", _UKV_TheMenuOpensTheLiveFile)
