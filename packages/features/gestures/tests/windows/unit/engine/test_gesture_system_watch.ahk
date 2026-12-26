; tests/unit/gestures/engine/test_gesture_system_watch.ahk

; ==============================================================================
; MODULE: Watching the System's Own Gestures
; DESCRIPTION:
; The Windows touchpad settings decide which gesture slots are usable. These
; tests cover what the driver does around that reading: what a slot says before
; anything was read, the re-check when the Gestures submenu opens or after the
; driver rewrote the registry, the tray rebuild it asks for, the end of the
; watch at exit, and what the log says.
;
; The tray rebuild is observed as a queued request: a rebuild marked as already
; running records the request without building anything.
; ==============================================================================

#Requires AutoHotkey v2.0





; ==============================
; ==============================
; ======= 1/ Test Doors ========
; ==============================
; ==============================

; Runs Body and returns how many tray rebuilds it asked for, building none.
_GMNU_RebuildRequests(Body) {
	global _TrayRootActive, _TrayRootRequestedGeneration, _TrayRootLatestAuthorizeFn
	global _TrayRootLatestWorkerFn, _TrayRootLatestCallerLlm, _TrayRootRetryGeneration
	global _TrayRootAutomaticRetryCount
	Saved := [_TrayRootActive, _TrayRootRequestedGeneration, _TrayRootLatestAuthorizeFn,
		_TrayRootLatestWorkerFn, _TrayRootLatestCallerLlm, _TrayRootRetryGeneration,
		_TrayRootAutomaticRetryCount]
	_TrayRootActive := true
	try {
		Body.Call()
		return _TrayRootRequestedGeneration - Saved[2]
	} finally {
		_TrayRootActive := Saved[1], _TrayRootRequestedGeneration := Saved[2]
		_TrayRootLatestAuthorizeFn := Saved[3], _TrayRootLatestWorkerFn := Saved[4]
		_TrayRootLatestCallerLlm := Saved[5], _TrayRootRetryGeneration := Saved[6]
		_TrayRootAutomaticRetryCount := Saved[7]
	}
}

; Runs Body and returns every log line it wrote, none folded as a repeat.
_GMNU_Logged(Body) {
	global _LOGGER_TEST_SINK, _LOGGER_REPEAT_ENABLED, _LOGGER_DEDUP_KEY
	SavedSink := _LOGGER_TEST_SINK, SavedRepeat := _LOGGER_REPEAT_ENABLED
	Lines := []
	_LOGGER_REPEAT_ENABLED := false, _LOGGER_DEDUP_KEY := ""
	_LOGGER_TEST_SINK := (Line) => Lines.Push(Line)
	try Body.Call()
	finally {
		_LOGGER_TEST_SINK := SavedSink, _LOGGER_REPEAT_ENABLED := SavedRepeat
	}
	Text := ""
	for Line in Lines
		Text .= Line . "`n"
	return Text
}

; Runs Body with the cached availability and the watched menu restored after.
_GMNU_WithState(Body) {
	State := GestureSystemState()
	Slots := State["slots"], Ready := State["ready"], Watched := State["menu"]
	try Body.Call(State)
	finally {
		State["slots"] := Slots, State["ready"] := Ready, State["menu"] := Watched
		SetTimer(RebuildTrayMenu, 0)
		SetTimer(_GestureSystemRefreshAndRebuild, 0)
	}
}

; A published snapshot no registry read can equal, so the next check finds the
; menu stale on any machine.
_GMNU_PublishStale(State, Handle) {
	State["slots"] := Map("no_such_slot", true), State["ready"] := true, State["menu"] := Handle
}

; Returns once a timer armed now, later than the driver's own, has run: every
; timer the driver armed before it has had its turn by then.
_GMNU_AwaitLaterTimer() {
	global TEST_NATIVE_SETTLE_TIMEOUT_MS
	Ran := []
	Marker := () => Ran.Push(1)
	SetTimer(Marker, -50)
	Started := A_TickCount
	while !Ran.Length && TickElapsed(Started) < TEST_NATIVE_SETTLE_TIMEOUT_MS
		Sleep(10)
	AssertEqual(1, Ran.Length, "the marker timer ran")
}

_GMNU_Refuse(Name) {
	throw OSError("registry read refused for the test")
}

; Runs a script in its own AutoHotkey process, which includes the driver file
; under test and answers for its collaborators, and returns what it noted.
; @param DriverFile {String} Path below the Windows driver folder.
; @param Body {Array} Script lines: the script itself, then the doubles.
_GMNU_RunChild(DriverFile, Body) {
	Directory := A_Temp . "\ergopti-gesture-child-" . A_TickCount . "-" . Random(10000, 99999)
	DirCreate(Directory)
	Script := Directory . "\probe.ahk", Report := Directory . "\report.txt"
	Source := "#Requires AutoHotkey v2.0`n#NoTrayIcon`n#Warn All, Off`n"
		. '#Include "' . A_ScriptDir . "\..\" . DriverFile . '"' . "`n"
		. "Note(Text) => FileAppend(Text . " . '"``n"' . ", A_Args[1], " . '"UTF-8"' . ")`n"
		. "try {`n"
	Doubles := ""
	InDoubles := false
	for Line in Body {
		if (Line == "; doubles")
			InDoubles := true
		else if InDoubles
			Doubles .= Line . "`n"
		else
			Source .= Line . "`n"
	}
	Source .= "} catch as Err {`n" . 'Note("ERROR " . Err.Message . " line " . Err.Line)' . "`n}`nExitApp(0)`n" . Doubles
	try {
		FileAppend(Source, Script, "UTF-8")
		Quote := Chr(34)
		Code := RunWait(Quote . A_AhkPath . Quote . " /ErrorStdOut=UTF-8 " . Quote . Script . Quote
			. " " . Quote . Report . Quote, Directory, "Hide")
		AssertEqual(0, Code, "the child script must run to its end: " . Script)
		AssertTrue(FileExist(Report) != "", "the child script noted nothing: " . Script)
		return FileRead(Report, "UTF-8")
	} finally DirDelete(Directory, true)
}





; =======================================
; =======================================
; ======= 2/ Before Any Reading =========
; =======================================
; =======================================

; At boot nothing was read and no submenu is published: a slot says it could
; not be verified, and a first reading has no menu to rebuild.
_GMNU_BeforeAnyReading() {
	Report := _GMNU_RunChild("gestures\ui\conflicts.ahk", [
		"global GESTURE_SLOTS := []",
		'global GESTURE_REG_PATH := "HKEY_CURRENT_USER\Software\ErgoptiPlusTests\None"',
		'Note("available=" . GestureSystemSlotAvailable("tap_3"))',
		'Note("reason=" . GestureSystemUnavailableReasonKey("tap_3"))',
		"global Rebuilds := 0",
		'_GestureSystemRefreshAndRebuild((Name) => "", () => (Rebuilds += 1))',
		'Note("rebuilds=" . Rebuilds)',
		"; doubles",
		"LoggerStart(*) => 0", "LoggerSuccess(*) => 0", "LoggerError(*) => 0"])
	AssertEqual("available=0`nreason=gestures.system.slot_unverified`nrebuilds=0`n",
		StrReplace(Report, "`r"))
}
Test("Gestures availability: before any reading a slot is unverified and no menu is rebuilt",
	_GMNU_BeforeAnyReading)

; A slot the system has no setting for is never offered, and a slot the cached
; reading does not name is unavailable.
_GMNU_UnknownSlot() {
	AssertFalse(GestureSystemSlotConfigured("no_such_slot", (Name) => ""), "no setting, not configured")
	_GMNU_WithState((State) => (
		State["slots"] := Map(), State["ready"] := true,
		AssertFalse(GestureSystemSlotAvailable("tap_3"), "a slot absent from the reading is unavailable")))
}
Test("Gestures availability: an unknown slot is never offered", _GMNU_UnknownSlot)

; A registry value that does not exist reads as empty text, "not assigned".
_GMNU_AbsentValue() {
	Read := GestureSystemRegistryReader("HKEY_CURRENT_USER\Software\ErgoptiPlusTests\NoSuchPrecisionTouchPad")
	AssertEqual("", Read.Call("no_such_value"))
}
Test("Gestures availability: an absent registry value reads as empty", _GMNU_AbsentValue)

; Without a reader the machine's touchpad settings are read, one answer per slot.
_GMNU_DefaultReader() {
	global GESTURE_SLOTS
	Snapshot := GestureSystemReadSnapshot()
	AssertEqual(GESTURE_SLOTS.Length, Snapshot.Count)
	for Slot in GESTURE_SLOTS
		AssertTrue(Snapshot.Has(Slot), Slot . " is answered")
}
Test("Gestures availability: the default reading answers every slot", _GMNU_DefaultReader)

_GMNU_ReadingIsLogged() {
	_GMNU_WithState((State) => _GMNU_ReadingIsLoggedInner())
}
_GMNU_ReadingIsLoggedInner() {
	Good := _GMNU_Logged(() => GestureSystemRefresh((Name) => ""))
	AssertContains(Good, "Reading system gesture settings", "the reading is announced")
	AssertContains(Good, "System gesture settings cached", "and closed")
	Bad := _GMNU_Logged(() => GestureSystemRefresh(_GMNU_Refuse))
	AssertContains(Bad, "could not be read: registry read refused for the test", "the refusal is logged with its cause")
}
Test("Gestures availability: a reading and its refusal are logged", _GMNU_ReadingIsLogged)

; Two readings of different sizes differ, whichever side holds more.
_GMNU_LargerSnapshotDiffers() {
	AssertFalse(_GestureSystemSameSnapshot(Map("tap_3", true), Map("tap_3", true, "tap_4", true)))
}
Test("Gestures availability: a reading with one more slot differs", _GMNU_LargerSnapshotDiffers)





; ==============================================
; ==============================================
; ======= 3/ Rewrites and the Menu Open ========
; ==============================================
; ==============================================

_GMNU_Requested() {
	_GMNU_WithState(_GMNU_RequestedInner)
}
_GMNU_RequestedInner(State) {
	State["menu"] := 0, State["ready"] := false
	GestureSystemRequestRefresh()
	AssertFalse(State["ready"], "the caller never waits on the reading")
	_GMNU_AwaitLaterTimer()
	AssertTrue(State["ready"], "the settings are read on the next turn")
	State["ready"] := false
	_GMNU_AwaitLaterTimer()
	AssertFalse(State["ready"], "they are read once, not on a period")
}
Test("Gestures availability: a registry rewrite asks for one later reading", _GMNU_Requested)

_GMNU_RebuildOnlyWhenStale() {
	_GMNU_WithState(_GMNU_RebuildOnlyWhenStaleInner)
}
_GMNU_RebuildOnlyWhenStaleInner(State) {
	Nothing := (Name) => ""
	AssertTrue(GestureSystemRefresh(Nothing))
	State["menu"] := 777
	Calls := []
	Count := () => Calls.Push(1)
	_GestureSystemRefreshAndRebuild(Nothing, Count)
	AssertEqual(0, Calls.Length, "an unchanged reading rebuilds nothing")
	State["menu"] := 0, State["slots"] := Map("no_such_slot", true)
	_GestureSystemRefreshAndRebuild(Nothing, Count)
	AssertEqual(0, Calls.Length, "with no published menu there is nothing to rebuild")
	_GMNU_PublishStale(State, 777)
	AssertEqual(1, _GMNU_RebuildRequests(() => _GestureSystemRefreshAndRebuild(Nothing)),
		"a changed reading rebuilds the tray")
}
Test("Gestures availability: the tray is rebuilt only when a published menu is stale", _GMNU_RebuildOnlyWhenStale)

_GMNU_PopupGate() {
	_GMNU_WithState(_GMNU_PopupGateInner)
}
_GMNU_PopupGateInner(State) {
	Reads := []
	Read := (Name) => (Reads.Push(Name), "")
	Act := []
	Cancel := () => Act.Push("cancel")
	Schedule := () => Act.Push("schedule")
	State["menu"] := 0
	_GestureSystemCheckPopup(0, Read, Cancel, Schedule)
	State["menu"] := 777
	_GestureSystemCheckPopup(12345, Read, Cancel, Schedule)
	AssertEqual(0, Reads.Length, "another menu opening reads nothing")
	AssertTrue(GestureSystemRefresh((Name) => ""))
	_GestureSystemCheckPopup(777, Read, Cancel, Schedule)
	AssertTrue(Reads.Length > 0, "the Gestures submenu re-reads the settings")
	AssertEqual(0, Act.Length, "unchanged settings leave the menu open")
	_GMNU_PublishStale(State, 777)
	Log := _GMNU_Logged(() => _GestureSystemCheckPopup(777, Read, Cancel, Schedule))
	AssertEqual(2, Act.Length, "changed settings close and rebuild the menu")
	AssertTrue(State["ready"], "a readable change keeps the state verified")
	AssertContains(Log, "changed since the menu was built")
	AssertTrue(GestureSystemRefresh((Name) => ""))
	Log := _GMNU_Logged(() => _GestureSystemCheckPopup(777, _GMNU_Refuse, Cancel, Schedule))
	AssertContains(Log, "could not be read on menu open: registry read refused for the test")
	AssertFalse(State["ready"])
}
Test("Gestures availability: the menu open re-checks only the Gestures submenu", _GMNU_PopupGate)

; Sends the native "this submenu is about to open" message to the driver.
_GMNU_SendPopup(Handle) {
	DllCall("user32\SendMessageW", "Ptr", A_ScriptHwnd, "UInt", 0x117, "Ptr", Handle, "Ptr", 0)
}

_GMNU_OpenAndExit() {
	_GMNU_WithState(_GMNU_OpenAndExitInner)
}
_GMNU_OpenAndExitInner(State) {
	Submenu := Menu()
	Submenu.Add("row", (*) => 0)
	try {
		GestureSystemWatchMenu(Submenu)
		AssertEqual(Submenu.Handle, State["menu"], "the built submenu is the watched one")
		_GMNU_PublishStale(State, Submenu.Handle)
		AssertEqual(1, _GMNU_RebuildRequests(() => (_GMNU_SendPopup(Submenu.Handle), _GMNU_AwaitLaterTimer())),
			"opening the stale submenu rebuilds the tray once")
		_GMNU_PublishStale(State, Submenu.Handle)
		GestureSystemUnwatchMenu()
		AssertEqual(0, _GMNU_RebuildRequests(() => (_GMNU_SendPopup(Submenu.Handle), _GMNU_AwaitLaterTimer())),
			"after the exit teardown an open menu is left alone")
	} finally {
		OnMessage(0x117, GestureSystemOnInitPopup)
		Submenu.Delete()
	}
}
Test("Gestures availability: the watch starts with the submenu and ends at exit", _GMNU_OpenAndExit)

; A stale submenu that is really on screen is closed by the driver itself.
_GMNU_StaleMenuCloses() {
	_GMNU_WithState(_GMNU_StaleMenuClosesInner)
}
_GMNU_StaleMenuClosesInner(State) {
	Submenu := Menu()
	Submenu.Add("row", (*) => 0)
	Forced := []
	Backstop := () => (Forced.Push(1), DllCall("user32\EndMenu"))
	try {
		GestureSystemWatchMenu(Submenu)
		_GMNU_PublishStale(State, Submenu.Handle)
		_GMNU_RebuildRequests(() => (SetTimer(Backstop, -(TEST_NATIVE_SETTLE_TIMEOUT_MS // 4)), Submenu.Show(10, 10),
			_GMNU_AwaitLaterTimer()))
		AssertEqual(0, Forced.Length, "the driver closes the stale menu, nobody else has to")
	} finally {
		SetTimer(Backstop, 0)
		Submenu.Delete()
	}
}
Test("Gestures availability: a stale submenu on screen is closed", _GMNU_StaleMenuCloses)





; =====================================
; =====================================
; ======= 4/ The Retired Notice =======
; =====================================
; =====================================

_GMNU_RetiredNoticeLog() {
	Records := [{ name: "gesture_conflict_dismissed.tap_3" }]
	Log := _GMNU_Logged(() => GestureSystemRetireDismissals((*) => Records, (*) => true))
	AssertContains(Log, "Removed 1 retired gesture notice", "a removal is logged")
	Log := _GMNU_Logged(() => GestureSystemRetireDismissals((*) => Records, (*) => false))
	AssertContains(Log, "'gesture_conflict_dismissed.tap_3' could not be removed", "a refusal names its entry")
	AssertFalse(InStr(Log, "retired gesture notice"), "and claims no removal")
}
_GMNU_RetiredNoticeUnlisted() {
	Outcome := Map()
	_GMNU_Logged(() => Outcome["removed"] := GestureSystemRetireDismissals(_GMNU_Refuse, (*) => true))
	AssertTrue(Outcome["removed"] is Integer, "an unreadable store is counted, not blank")
	AssertEqual(0, Outcome["removed"])
}
Test("Gestures availability: removing the retired notice entries is logged", _GMNU_RetiredNoticeLog)
Test("Gestures availability: an unlisted store removes nothing", _GMNU_RetiredNoticeUnlisted)
