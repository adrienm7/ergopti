; tests/unit/metrics/engine/capture/test_collection.ahk

; ==============================================================================
; MODULE: Keystats Collection Pause And Session Reset
; DESCRIPTION:
; Replays _shared/tests/corpus/metrics/collection_session_vectors.json through
; the REAL typing hook (KL_Hook_OnChar) and the real pause/reset functions, then
; pins what the shared sequences cannot say: the pause is a state of its own,
; closing lifecycle rows survive it, and a reset closes the session only after
; the pending text is stored, refusing rather than discarding on failure.
; The Linux and macOS suites replay the same vectors.
; ==============================================================================

#Requires AutoHotkey v2.0





; ===============================
; ===============================
; ======= 1/ Test harness =======
; ===============================
; ===============================

; Runs Body on an initialised keystats with a clean typing buffer and a neutral
; focus, and restores every field it touched. The pause is cleared on the way in
; and out so no later test inherits it.
_KCT_WithKeystats(Body) {
	global _Stub_WpmPushCalls
	PrevInit    := Keystats.initialized
	PrevEvents  := Keystats.buffer_events
	PrevText    := Keystats.buffer_text
	PrevScalarFragment := Keystats.scalar_fragment
	PrevScalarHistory := Keystats.scalar_history
	PrevScalarEpoch := Keystats.scalar_epoch
	PrevFocus   := MetricsFocusCache.state
	PrevDisabledApps := MetricsFilters.disabled_apps
	PrevPrivateBrowsing := MetricsFilters.private_browsing
	PrevSecureField := MetricsFilters.secure_field
	PrevSystemAuth := MetricsFilters.system_auth
	PrevPause := KLCollection.suspended
	PrevWpm := _Stub_WpmPushCalls
	Keystats.initialized   := true
	Keystats.buffer_events := []
	Keystats.buffer_text   := ""
	Keystats.scalar_fragment := false
	Keystats.scalar_history := false
	Keystats.scalar_epoch += 1
	MetricsFocusCache.state := {
		valid: true,
		last_at: A_TickCount,
		hwnd: 1,
		process_name: "collection-pause-test.exe",
		title: "Collection pause test",
		class: "CollectionPauseTest",
		failure_reason: "",
		timed_out: false
	}
	MetricsFilters.disabled_apps := Map()
	MetricsFilters.private_browsing := false
	MetricsFilters.secure_field := false
	MetricsFilters.system_auth := false
	KLCollection.suspended := false
	_Stub_WpmPushCalls := []
	try {
		Body()
	} finally {
		Keystats.initialized   := PrevInit
		Keystats.buffer_events := PrevEvents
		Keystats.buffer_text   := PrevText
		Keystats.scalar_fragment := PrevScalarFragment
		Keystats.scalar_history := PrevScalarHistory
		Keystats.scalar_epoch := PrevScalarEpoch
		MetricsFocusCache.state := PrevFocus
		MetricsFilters.disabled_apps := PrevDisabledApps
		MetricsFilters.private_browsing := PrevPrivateBrowsing
		MetricsFilters.secure_field := PrevSecureField
		MetricsFilters.system_auth := PrevSystemAuth
		KLCollection.suspended := PrevPause
		_Stub_WpmPushCalls := PrevWpm
	}
}

; Applies one corpus operation. State carries the secure-field flag, which the
; typing hook reads through the filter port exactly as the production flag does.
_KCT_Apply(Op, State, Label) {
	global _Stub_WpmPushCalls
	Kind := Op["op"]
	if (Kind = "type") {
		Before := Keystats.buffer_events.Length
		KL_Hook_OnChar(0, "x", () => State.secure)
		Counted := Keystats.buffer_events.Length > Before
		if Op.Has("recorded")
			AssertEqual(Op["recorded"], Counted, Label . ": type recorded")
	} else if (Kind = "suspend") {
		KL_SuspendCollection(() => 0)
	} else if (Kind = "resume") {
		KL_ResumeCollection()
	} else if (Kind = "secure_on") {
		State.secure := true
	} else if (Kind = "secure_off") {
		State.secure := false
	} else if (Kind = "reset") {
		Applied := KL_ResetSession(() => true, (*) => true, () => _KCT_ClearWpm())
		AssertEqual(Op["reset_applied"], Applied ? true : false, Label . ": reset applied")
	} else {
		throw Error(Label . ": unknown operation " . Kind)
	}
	if Op.Has("suspended")
		AssertEqual(Op["suspended"], KL_IsCollectionSuspended(), Label . ": suspended")
	if Op.Has("session_keystrokes")
		AssertEqual(Op["session_keystrokes"], _Stub_WpmPushCalls.Length, Label . ": live session count")
}

; The typing-speed readout the reset restarts; the stub records each push.
_KCT_ClearWpm() {
	global _Stub_WpmPushCalls
	_Stub_WpmPushCalls := []
}





; ============================================
; ============================================
; ======= 2/ Shared sequences replayed =======
; ============================================
; ============================================

_KCT_SharedSequences() {
	global _SharedDir
	Corpus := JsonParse(FileRead(_SharedDir . "\tests\corpus\metrics\collection_session_vectors.json", "UTF-8"))
	Assert(Corpus["vectors"].Length >= 8, "the shared sequences must be present")
	Replayed := 0
	for Vector in Corpus["vectors"] {
		State := { secure: false }
		_KCT_WithKeystats(_KCT_ReplayOne.Bind(Vector, State))
		Replayed += 1
	}
	AssertEqual(Corpus["vectors"].Length, Replayed, "every shared sequence is replayed")
}

_KCT_ReplayOne(Vector, State) {
	for Op in Vector["ops"]
		_KCT_Apply(Op, State, Vector["id"])
}
Test("keystats collection: the shared pause and reset sequences hold on Windows", _KCT_SharedSequences)





; ==============================
; ==============================
; ======= 3/ Pause rules =======
; ==============================
; ==============================

_KCT_PauseIsNotTheDriverPause() {
	_KCT_WithKeystats(Body)
	Body() {
		KL_SuspendCollection(() => 0)
		Assert(KL_IsCollectionSuspended(), "the user's pause is on")
		Assert(!A_IsSuspended, "and the driver is not suspended: hotkeys and hotstrings keep working")
	}
}
Test("keystats collection: the pause is a state of its own, apart from the driver pause", _KCT_PauseIsNotTheDriverPause)

_KCT_PausedChokepointKeepsClosingRows() {
	KLCollection.suspended := true
	try {
		Assert(KLCollection.Rejects("typing"), "typing rows are refused while paused")
		Assert(KLCollection.Rejects("shortcut"), "shortcut rows are refused while paused")
		Assert(KLCollection.Rejects("mouse_click"), "mouse rows are refused while paused")
		Assert(!KLCollection.Rejects("session_end"),
			"a session_end still closes a session opened before the pause")
		Assert(!KLCollection.Rejects("idle_end"), "an idle_end still closes its idle")
		Assert(!KLCollection.Rejects("system_event"), "lifecycle markers stay diagnosable")
	} finally {
		KLCollection.suspended := false
	}
}
Test("keystats collection: a pause refuses content rows but not the rows that close an interval",
	_KCT_PausedChokepointKeepsClosingRows)

_KCT_PauseStoresPendingTextFirst() {
	_KCT_WithKeystats(Body)
	Body() {
		Flushed := []
		KL_SuspendCollection(() => Flushed.Push(KLCollection.suspended))
		AssertEqual(1, Flushed.Length, "the pending text is flushed once")
		AssertEqual(false, Flushed[1], "and before the pause takes hold")
		KL_SuspendCollection(() => Flushed.Push("again"))
		AssertEqual(1, Flushed.Length, "a second pause is a no-op")
	}
}
Test("keystats collection: pausing stores the text already typed before it takes hold", _KCT_PauseStoresPendingTextFirst)

_KCT_CaptureSourcesStaySilentWhilePaused() {
	_KCT_WithKeystats(Body)
	Body() {
		KLCollection.suspended := true
		Assert(KL_CaptureHeld(), "capture sources are held while paused")
		KLCollection.suspended := false
		AssertEqual(A_IsSuspended ? true : false, KL_CaptureHeld(), "and released when the pause ends")
		Before := Keystats.buffer_events.Length
		KLCollection.suspended := true
		KL_Hook_OnKeyDown(0, 0x41, 0x1E)
		AssertEqual(Before, Keystats.buffer_events.Length, "a key press is not captured while paused")
	}
}
Test("keystats collection: the typing hook captures nothing while paused", _KCT_CaptureSourcesStaySilentWhilePaused)





; ================================
; ================================
; ======= 4/ Session reset =======
; ================================
; ================================

_KCT_ResetClosesAnActiveSessionAfterFlushing() {
	_KCT_WithKeystats(Body)
	Body() {
		PrevActive := KLWatch.is_session_active
		PrevTick := KLHook.last_tick
		PrevAuthorized := KLWatch.last_authorized_tick
		Order := []
		Seen := []
		try {
			KLWatch.is_session_active := true
			KLHook.last_tick := 1234
			KLWatch.last_authorized_tick := 1000
			Applied := KL_ResetSession(() => (Order.Push("flush"), true),
				(Last, Now) => (Order.Push("close"), Seen.Push(Last), true),
				() => Order.Push("wpm"))
		} finally {
			KLWatch.is_session_active := PrevActive
			KLHook.last_tick := PrevTick
			KLWatch.last_authorized_tick := PrevAuthorized
		}
		Assert(Applied, "the reset is applied")
		AssertEqual("flush,close,wpm", _KCT_Join(Order), "the text is stored, then the session closes, then the figures restart")
		AssertEqual(1234, Seen[1], "the session ends at the last keystroke, as the idle timeout would end it")
	}
}
Test("keystats collection: a reset stores the text, closes the session, then restarts the figures",
	_KCT_ResetClosesAnActiveSessionAfterFlushing)

_KCT_ResetWithoutASessionClosesNothing() {
	_KCT_WithKeystats(Body)
	Body() {
		PrevActive := KLWatch.is_session_active
		Closed := []
		try {
			KLWatch.is_session_active := false
			Applied := KL_ResetSession(() => true, (*) => Closed.Push(1), () => 0)
		} finally KLWatch.is_session_active := PrevActive
		Assert(Applied, "a reset with no open session still restarts the figures")
		AssertEqual(0, Closed.Length, "and writes no session_end for a session that never started")
	}
}
Test("keystats collection: a reset with no open session writes no session_end", _KCT_ResetWithoutASessionClosesNothing)

_KCT_ResetRefusesRatherThanDiscards() {
	_KCT_WithKeystats(Body)
	Body() {
		PrevActive := KLWatch.is_session_active
		Restarted := []
		try {
			KLWatch.is_session_active := true
			Refused := !KL_ResetSession(() => true, (*) => false, () => Restarted.Push(1))
		} finally KLWatch.is_session_active := PrevActive
		Assert(Refused, "a refused session close refuses the reset")
		AssertEqual(0, Restarted.Length, "and leaves the live figures alone, so nothing is lost")
		Keystats.initialized := false
		Assert(!KL_ResetSession(() => true, (*) => true, () => 0), "a reset with metrics not running is refused")
	}
}
Test("keystats collection: a reset that cannot close the session is refused, not forced", _KCT_ResetRefusesRatherThanDiscards)

_KCT_Join(Items) {
	Out := ""
	for Item in Items
		Out .= (Out = "" ? "" : ",") . Item
	return Out
}


_KCT_ResetRefusesUnacceptedFlush(Mode) {
	_KCT_WithKeystats(_KCT_ResetFlushCase.Bind(Mode))
}

_KCT_RefuseResetFlush(State) {
	if State.Mode = "throw" && !State.Accepted
		throw Error("injected pending-text flush failure")
	return State.Accepted
}

_KCT_CommitResetClose(Closed, *) {
	Closed.Push(1)
	KLWatch.is_session_active := false
	return true
}

_KCT_ResetFlushCase(Mode) {
	global _Stub_FlushBufferDeferred, _Stub_FlushBufferCalls, _Stub_FlushBufferMutates
	PrevActive := KLWatch.is_session_active
	PrevDeferred := _Stub_FlushBufferDeferred
	PrevFlushCalls := _Stub_FlushBufferCalls
	PrevFlushMutates := _Stub_FlushBufferMutates
	Closed := []
	Restarted := []
	try {
		KLWatch.is_session_active := true
		Keystats.buffer_events := [["a", 10, Map()]]
		Keystats.buffer_text := "retained"
		Events := Keystats.buffer_events
		FlushState := {Mode: Mode, Accepted: false}
		FlushFn := Mode = "default" ? 0 : _KCT_RefuseResetFlush.Bind(FlushState)
		_Stub_FlushBufferDeferred := Mode = "default"
		_Stub_FlushBufferMutates := false
		Applied := KL_ResetSession(FlushFn,
			_KCT_CommitResetClose.Bind(Closed), () => Restarted.Push(1))
		AssertFalse(Applied, "a refused flush cannot report a completed session reset")
		AssertEqual(0, Closed.Length, "the session cannot close before its text is accepted")
		AssertEqual(0, Restarted.Length, "a refused flush leaves the live typing figures unchanged")
		AssertTrue(KLWatch.is_session_active, "the current session remains active for retry")
		AssertEqual("retained", Keystats.buffer_text)
		AssertEqual(ObjPtr(Events), ObjPtr(Keystats.buffer_events),
			"a refused flush keeps the exact unaccepted input buffer")
		FlushState.Accepted := true
		_Stub_FlushBufferDeferred := false
		AssertTrue(KL_ResetSession(FlushFn,
			_KCT_CommitResetClose.Bind(Closed), () => Restarted.Push(1)),
			"a later accepted flush must allow the same reset to complete")
		AssertEqual(1, Closed.Length, "the successful retry closes the session once")
		AssertEqual(1, Restarted.Length, "the successful retry restarts the figures once")
		AssertFalse(KLWatch.is_session_active)
	} finally {
		KLWatch.is_session_active := PrevActive
		_Stub_FlushBufferDeferred := PrevDeferred
		_Stub_FlushBufferCalls := PrevFlushCalls
		_Stub_FlushBufferMutates := PrevFlushMutates
	}
}
for _KCT_FlushMode in ["default", "false", "throw"]
	Test("keystats collection: reset refuses unaccepted flush " . _KCT_FlushMode
		. " (reset-flush-refusal)", _KCT_ResetRefusesUnacceptedFlush.Bind(_KCT_FlushMode))


_KCSP_ChildSource() {
	global _DriverDir
	Source := "#Requires AutoHotkey v2.0`n#NoTrayIcon`n#SingleInstance Off`n#Warn All, StdOut`n#Warn VarUnset, Off`n"
	for Symbol in ["MF_ShouldFilter", "WallClockTimestamp", "KL_CaptureHeld", "KL_Sensors_Tick"] {
		Owner := _DriverProductionFileForSymbol(Symbol, _DriverDir)
		AssertTrue(Owner != "", "The child requires the unique actual owner of " . Symbol)
		Source .= "#Include " . Owner . "`n"
	}
	StateOwner := _DriverProductionFileForSymbol("KL_AppendLog", _DriverDir)
	StateSource := FileRead(StateOwner, "UTF-8")
	AssertTrue(RegExMatch(StateSource, "ms)^class Keystats \{.*?^\}", &StateClass) > 0,
		"The genuine state class must own the actual publication queue")
	; The constants class, wherever it lives (never a sibling of the state file).
	Source .= "#Include " . _DriverProductionFileForClass("KeystatsConst") . "`n" . StateClass[0] . "`n"
	for Symbol in ["KL_LogSystemEvent", "KL_AppendLog", "KL_AssignStableEventId",
		"KL_AllocEventId", "KL_RecordPrivacyHit", "KL_NowTimestamp"] {
		Body := _DriverFuncBody(Symbol)
		AssertTrue(Body != "", "Every exercised real publication function must have a body: " . Symbol)
		Source .= Body . "`n"
	}
	return Source . "#Include " . _DriverDir . "\tests\fixtures\sensor_collection_pause_owner_body.ahk`n"
}

_KCSP_Complete(State, Code, Output, ErrorText) {
	State.Code := Code, State.Output := Output, State.ErrorText := ErrorText
	State.Calls += 1
}

_KCSP_Case(Mode) {
	static RetirementDebt := 0
	AssertFalse(IsObject(RetirementDebt), "An unresolved old child cannot be replaced")
	Directory := A_Temp . "\ergopti_sensor_pause_" . A_ScriptHwnd . "_" . A_TickCount . "_" . Random(1000, 999999)
	FSCreateDirectoryExclusiveStrict(Directory)
	Script := Directory . "\subject.ahk"
	State := {Calls: 0, Code: -1, Output: "", ErrorText: ""}, Handle := 0, Primary := 0, Retired := false
	AtDeadline := 0, ExportFailure := 0
	PreviousCritical := Critical("Off")
	try {
		AssertTrue(FSWriteCreateDurable(Script, Chr(0xFEFF) . _KCSP_ChildSource()) != 0)
		Handle := ShellRunner_SpawnTreeOwned(A_AhkPath,
			["/ErrorStdOut=UTF-8", Script, Mode, Directory], _KCSP_Complete.Bind(State))
		AssertTrue(Handle.start(), "The real private child must start")
		Started := A_TickCount
		while State.Calls == 0 && TickElapsed(Started) < 15000 {
			_SR_TreePoll()
			Sleep(10)
		}
		AtDeadline := {Calls: State.Calls, Code: State.Code, Output: State.Output, ErrorText: State.ErrorText}
		if State.Calls == 0
			Primary := Error("The exact sensor-collection child did not settle within its 15000 ms deadline.")
	} catch Any as Failure {
		Primary := Failure
	} finally {
		try {
			if IsObject(Handle) && State.Calls == 0
				Handle.requestTerminate()
			Receipt := IsObject(Handle) ? Handle.terminate() : 1
			Retired := (Receipt is Integer) && Receipt == 1
			if Retired
				DirDelete(Directory, true)
		} catch Any as Failure {
			if !IsObject(Primary)
				Primary := Failure
		} finally {
			if IsObject(Handle) && !Retired
				RetirementDebt := {Handle: Handle, Directory: Directory}
			Critical(PreviousCritical)
		}
	}
	try {
		if State.Calls == 1 {
			; The tree adapter combines its native stdout/stderr captures. This is
			; not an independently measured stderr channel.
			for Line in StrSplit(State.Output, "`n", "`r")
				if Line != ""
					_TestPrint("# sensor-collection-child " . Line)
		}
	} catch Any as Failure
		ExportFailure := Failure
	if IsObject(Primary)
		throw Primary
	AssertTrue(Retired)
	AssertEqual(1, AtDeadline.Calls)
	AssertEqual("", AtDeadline.ErrorText, AtDeadline.Output)
	AssertEqual(0, AtDeadline.Code, AtDeadline.Output)
	AssertContains(AtDeadline.Output, "PASS sensor-owner " . Mode)
	if IsObject(ExportFailure)
		throw ExportFailure
}

for _KCSP_Mode in ["collection", "driver"]
	Test("keystats sensors: actual " . _KCSP_Mode . " pause silences native publication (sensor-collection-pause)",
		_KCSP_Case.Bind(_KCSP_Mode))

for _KCSP_PowerMode in ["power-unknown", "power-ac", "power-dc", "power-battery-unknown"]
	Test("keystats sensor power: " . _KCSP_PowerMode . " preserves unknown status (sensor-power-unknown)", _KCSP_Case.Bind(_KCSP_PowerMode))
