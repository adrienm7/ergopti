; tests/unit/settings/engine/io/test_io_pause_chords.ahk

; ==============================================================================
; MODULE: Script chords around a press and a pause
; DESCRIPTION:
; How a script chord gives AltGr back after its action, which chords answer
; while the driver is paused, and the file that carries them across a reload:
; what it refuses, in which words, and what the log says when it fails.
; ==============================================================================

#Requires AutoHotkey v2.0

; What the driver starts with, read before any test runs.
global _TIPC_BootCarried := _ScriptShortcutPausedChordsFromReload





; ===========================
; ===========================
; ======= 1/ Fixtures =======
; ===========================
; ===========================

; Checks everything a refusal tells: its type, whole message, thrower and subject.
_TIPC_Refused(Fn, Kind, Message, What, Extra := "") {
	Caught := 0
	try Fn.Call()
	catch as Err
		Caught := Err
	AssertTrue(Caught is Kind, "refused: " . Message)
	AssertEqual(Message, Caught.Message)
	AssertEqual(What, Caught.What, "the refusal names the function that threw it: " . Message)
	AssertEqual(Extra, Caught.Extra, "the refusal names its subject: " . Message)
}

; Runs Body(Scope) with private script chords; stubs and carried state are
; restored afterwards.
_TIPC_Case(Name, Body) {
	Run() {
		global _ScriptShortcutPausedChordsFromReload
		Scope := _MNU_Scope(), Carried := _ScriptShortcutPausedChordsFromReload
		try _TIOS_With(() => Body.Call(Scope))
		finally {
			Scope.Restore()
			_ScriptShortcutPausedChordsFromReload := Carried
		}
	}
	Test("io pause chords: " . Name, Run)
}

; Runs Body(Folder) with the paths locator in a private folder.
_TIPC_WithFolder(Body) {
	global _PathsFile
	Saved := IsSet(_PathsFile) ? _PathsFile : unset
	Folder := TestLongTemp() . "\io_pause_chords_" . A_TickCount
	DirCreate(Folder)
	try {
		_PathsFile := Folder . "\paths.toml"
		Body.Call(Folder)
	} finally {
		_PathsFile := IsSet(Saved) ? Saved : unset
		DirDelete(Folder, true)
	}
}

_TIPC_Chords(Action, On := true) => Map("assignments", _TIOS_Assignments(Action), "on", On)





; ====================================
; ====================================
; ======= 2/ Giving AltGr back =======
; ====================================
; ====================================

_TIPC_ChordCleanup(Scope) {
	Cleared := [], Waited := [], Held := "", Family := _TestSetAltGrFamily(true)
	Scope.Stub(KS_WaitReleased, (Key, Seconds) => (Waited.Push(Key . ":" . Seconds), true))
	Scope.Stub(KS_IsHeld, (Key) => Key == Held)
	Scope.Stub(_ScriptComboClearAltGr, (Name, Level, Fn, After) => Cleared.Push([Name, Fn, After]))
	Release := (*) => true
	try {
		ResetScriptComboKeys("SC01C", Release)
		ResetScriptComboKeys("SC01C")
		AssertEqual("SC01C:2", Waited[1], "the chord's own key is given two seconds to come up")
		AssertEqual(2, Cleared.Length)
		AssertEqual(KS_AltGrKeyName(), Cleared[1][1])
		AssertTrue(Cleared[1][2] == Release, "the given release is used")
		AssertTrue(Cleared[2][2] == _ScriptComboReleaseThroughHook, "production releases through the hook")
		AssertFalse(Cleared[1][3], "the first look has not waited yet")
		Held := "SC01C"
		ResetScriptComboKeys("SC01C", Release)
		AssertEqual(2, Cleared.Length, "a key still down keeps its AltGr")
	} finally _TestRestoreAltGrFamily(Family)
}
_TIPC_Case("AltGr is cleared only once the chord's key is up", _TIPC_ChordCleanup)

; The state asked with "" is the logical one: a release that already went
; through leaves it up, and a second Up could land on the user's next press.
_TIPC_AltGrLook(Scope) {
	global _TapHoldKeyIsDown, _ScriptComboArmFn
	SavedDown := _TapHoldKeyIsDown, SavedArm := _ScriptComboArmFn, SavedLevel := A_SendLevel
	Levels := [], Armed := [], Physical := true, Logical := true
	Release := (Name) => (Levels.Push(Name . "@" . A_SendLevel), true)
	Scope.Stub(KS_IsHeld, (*) => false)
	try {
		_TapHoldKeyIsDown := (Name, Mode) => Mode == "P" ? Physical : (Mode == "" && Logical)
		_ScriptComboArmFn := (Fn, Delay) => Armed.Push([Fn, Delay])
		SendLevel(1)
		_ScriptComboClearAltGr("RAlt", 3, Release, false)
		AssertEqual(0, Levels.Length, "a user still on AltGr keeps it")
		AssertEqual(50, Armed[1][2], "the release is looked for again 50 ms later")
		Physical := false, Logical := false
		Armed[1][1].Call()
		AssertEqual(0, Levels.Length, "a release that went through needs no second Up")
		Logical := true
		Armed[1][1].Call()
		AssertEqual("RAlt@3", _TIOK_Joined(Levels), "a swallowed release is repeated at the chord's own level")
		AssertEqual(1, A_SendLevel, "the caller's level is put back")
	} finally {
		SendLevel(SavedLevel)
		_TapHoldKeyIsDown := SavedDown, _ScriptComboArmFn := SavedArm
	}
}
_TIPC_Case("AltGr is looked at again until the user lets go", _TIPC_AltGrLook)

_TIPC_NativePorts(Scope) {
	Sent := [], Timer := []
	Scope.Stub(SendEvent, (Keys) => Sent.Push(Keys))
	AssertTrue(_ScriptComboReleaseThroughHook("RAlt"), "the owner is told the key went up")
	AssertEqual("{RAlt Up}", _TIOK_Joined(Sent))
	Look := (*) => 0
	Scope.Stub(TimerArmOneShotMs, (Fn, Delay) => (Timer.Push([Fn, Delay]), "armed"))
	AssertEqual("armed", _ScriptComboArmTimer(Look, 70))
	AssertTrue(Timer[1][1] == Look && Timer[1][2] == 70, "the next look is a real one-shot timer")
}
_TIPC_Case("the key goes up by one event and the next look by one timer", _TIPC_NativePorts)





; ===================================
; ===================================
; ======= 3/ Reading the file =======
; ===================================
; ===================================

_TIPC_FileRefusals(Scope) {
	Text := ScriptShortcutPausedChordsText(_TIPC_Chords("none"))
	Last := "script_altgr_escape=none`n"
	for Row in [
		[Text . "noequals`n", "Malformed paused script chord line.", "noequals"],
		[Text . "=x`n", "Malformed paused script chord line.", "=x"],
		[Text . "a=x`n", "The paused script chords hold an unknown key.", ""],
		[StrReplace(Text, "chords_enabled=1`n"), "The paused script chords lack their switch.", ""],
		[StrReplace(Text, "chords_enabled=1", "chords_enabled=yes"), "The paused script chords lack their switch.", ""],
		[StrReplace(Text, Last), "The paused script chords lack a slot.", "script_altgr_escape"],
		[StrReplace(Text, Last, "script_altgr_escape=`n"), "The paused script chords hold an unknown action.", ""],
		[StrReplace(Text, Last, "script_altgr_escape=gone`n"), "The paused script chords hold an unknown action.", "gone"]
	]
		_TIPC_Refused(ScriptShortcutPausedChordsParse.Bind(Row[1]), ValueError, Row[2],
			"ScriptShortcutPausedChordsParse", Row[3])
}
_TIPC_Case("each fault of the chords file is told in its own words", _TIPC_FileRefusals)

_TIPC_FilePlace(Scope) {
	global _PathsFile
	Saved := IsSet(_PathsFile) ? _PathsFile : unset
	try {
		_PathsFile := "C:\io probe\paths.toml"
		AssertEqual("C:\io probe\suspend_restore.chords", ScriptShortcutPausedChordsPath())
		Asked := []
		Scope.Stub(SuspendHandoffMarkerPath, (Path, *) => (Asked.Push(Path), "asked"))
		_PathsFile := ""
		AssertEqual("", ScriptShortcutPausedChordsPath(), "no locator, no file")
		_PathsFile := unset
		AssertEqual("", ScriptShortcutPausedChordsPath(), "nor before the locator is known")
		AssertEqual(0, Asked.Length, "no folder is derived from an unknown locator")
	} finally _PathsFile := IsSet(Saved) ? Saved : unset
}
_TIPC_Case("the chords file sits beside the suspend marker", _TIPC_FilePlace)





; =======================================
; =======================================
; ======= 4/ Pausing and resuming =======
; =======================================
; =======================================

; The first pause of a fresh driver is an ordinary one: its chords are the
; configured ones, whatever an older file or an older pause says.
_TIPC_OrdinaryPause(Scope) {
	global ScriptShortcutPausedChords, _ScriptShortcutPausedChordsFromReload
	Old := ScriptShortcutPausedChordsText(_TIPC_Chords("script_quit"))
	Deleted := []
	Begin := ScriptShortcutPausedChordsBegin.Bind("f", (*) => true, (*) => Old,
		(Path) => (Deleted.Push(Path), true))
	_ScriptShortcutPausedChordsFromReload := _TIPC_BootCarried
	ScriptShortcutPausedChords := _TIPC_Chords("script_reload")
	Log := _TIFW_Logged(Begin)
	AssertEqual("none", ScriptShortcutPausedChords["assignments"]["script_altgr_enter"])
	AssertEqual("f", _TIOK_Joined(Deleted), "the stale file goes")
	AssertEqual("", Log, "a removed stale file is no event")
	_ScriptShortcutPausedChordsFromReload := true
	Log := _TIFW_Logged(Begin)
	AssertEqual("script_quit", ScriptShortcutPausedChords["assignments"]["script_altgr_enter"])
	AssertContains(Log, "Script chords of pause time restored after a reload while paused.")
	AssertEqual(1, Deleted.Length, "a carried file is kept for the next reload")
	Begin.Call()
	AssertEqual("none", ScriptShortcutPausedChords["assignments"]["script_altgr_enter"],
		"only the pause the reload replays reads the file")
}
_TIPC_Case("only a carried pause takes its chords from the file", _TIPC_OrdinaryPause)

_TIPC_PauseFaults(Scope) {
	global ScriptShortcutPausedChords, _ScriptShortcutPausedChordsFromReload
	_ScriptShortcutPausedChordsFromReload := false
	Touched := []
	Touch := (Path) => (Touched.Push(Path), false)
	ScriptShortcutPausedChordsBegin("", Touch, Touch, Touch)
	AssertEqual(0, Touched.Length, "no file is looked for without a path")
	ScriptShortcutPausedChordsBegin("f", (*) => false, Touch, Touch)
	AssertEqual(0, Touched.Length, "an absent file is not deleted")
	Log := _TIFW_Logged(() => ScriptShortcutPausedChordsBegin("f", (*) => true, Touch, Touch))
	AssertContains(Log, "A stale paused script chords file could not be removed: f.")
	_ScriptShortcutPausedChordsFromReload := true
	Log := _TIFW_Logged(() => ScriptShortcutPausedChordsBegin("f", (*) => true, _TIOC_Raise.Bind("locked"), Touch))
	AssertContains(Log, "The script chords of pause time could not be restored (locked); the configured chords answer.")
	AssertEqual("none", ScriptShortcutPausedChords["assignments"]["script_altgr_enter"])
}
_TIPC_Case("a chords file that cannot be used is told and the pause holds", _TIPC_PauseFaults)

_TIPC_ResumeFaults(Scope) {
	Words := "The paused script chords file could not be removed on resume: "
	AssertContains(_TIFW_Logged(() => ScriptShortcutPausedChordsEnd("f", (*) => true, (*) => false)), Words . "f.")
	AssertContains(_TIFW_Logged(() => ScriptShortcutPausedChordsEnd("f", (*) => true, _TIOC_Raise.Bind("locked"))),
		Words . "locked.")
	AssertEqual("", _TIFW_Logged(() => ScriptShortcutPausedChordsEnd("f", (*) => true, (*) => true)),
		"a clean resume says nothing")
}
_TIPC_Case("a chords file that outlives the pause is told", _TIPC_ResumeFaults)

_TIPC_CarryFaults(Scope) {
	global ScriptShortcutPausedChords
	Persist := ScriptShortcutPausedChordsPersist
	AssertContains(_TIFW_Logged(() => Persist("f", (*) => true, (*) => "")),
		"A reload while paused has no chords of pause time to carry.")
	ScriptShortcutPausedChords := _TIPC_Chords("none")
	Words := "The script chords of pause time could not be written: "
	AssertContains(_TIFW_Logged(() => Persist("f", (*) => false, (*) => "")), Words . "f.")
	AssertContains(_TIFW_Logged(() => Persist("f", _TIOC_Raise.Bind("full"), (*) => "")), Words . "full.")
}
_TIPC_Case("chords that cannot be carried are told", _TIPC_CarryFaults)

_TIPC_RealFile(Scope) {
	global ScriptShortcutPausedChords, _ScriptShortcutPausedChordsFromReload
	_ScriptShortcutPausedChordsFromReload := false
	_TIPC_WithFolder(Body)
	Body(Folder) {
		global ScriptShortcutPausedChords, ScriptShortcutAssignments, _ScriptShortcutPausedChordsFromReload
		File := Folder . "\suspend_restore.chords"
		FSWriteDurable(File, "stale")
		ScriptShortcutPausedChordsOnSuspend(true)
		AssertFalse(FileExist(File), "pausing removes the stale file")
		AssertTrue(ScriptShortcutPausedChords is Map, "and takes the chords of now")
		AssertTrue(ScriptShortcutPausedChordsCarry(), "a reload while paused writes them")
		AssertEqual(ScriptShortcutPausedChordsText(_TIPC_Chords("none")), FSRead(File))
		ScriptShortcutAssignments := _TIOS_Assignments("script_quit")
		_ScriptShortcutPausedChordsFromReload := true
		ScriptShortcutPausedChordsOnSuspend(true)
		AssertEqual("none", ScriptShortcutPausedChords["assignments"]["script_altgr_enter"], "the next driver reads them")
		ScriptShortcutPausedChordsOnSuspend(false)
		AssertFalse(FileExist(File), "resuming removes the file")
		AssertFalse(ScriptShortcutPausedChords is Map, "and the configured chords answer again")
	}
}
_TIPC_Case("the chords of pause time cross a reload on the real disk", _TIPC_RealFile)
