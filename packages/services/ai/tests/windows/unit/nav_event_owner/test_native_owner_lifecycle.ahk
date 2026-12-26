; tests/unit/ai/nav_event_owner/test_native_owner_lifecycle.ahk

; ==============================================================================
; MODULE: Native Owner Lifecycle
; DESCRIPTION:
; Admission of the native start, stop, capture and route registration, the
; counters a running owner exposes and the lookup of a typing-path export. The
; exports are fakes: no DLL is loaded and no hook is installed.
; ==============================================================================

#Requires AutoHotkey v2.0





; ================================
; ================================
; ======= 1/ Stop receipts =======
; ================================
; ================================
; Runs ``Body`` with a loaded-module sentinel and an empty report history.
_LNQL_Loaded(Body) {
	global _LLM_NavEventOwnerModule, _LLM_NavEventOwnerReportTimes
	SavedModule := _LLM_NavEventOwnerModule, SavedReports := _LLM_NavEventOwnerReportTimes
	try {
		_LLM_NavEventOwnerModule := 1
		_LLM_NavEventOwnerReportTimes := Map()
		Body.Call()
	} finally {
		_LLM_NavEventOwnerModule := SavedModule
		_LLM_NavEventOwnerReportTimes := SavedReports
	}
}

_LNQL_StopCase() {
	global _LLM_NavEventOwnerModule, _LLM_NavEventOwnerReportTimes
	State := {Status: 0}
	_LNQF_WithExport("ErgoptiNav_Stop", 0, State, Body)
	Body(Asked) {
		AssertEqual(1, _LLM_NavEventOwnerNativeStop(), "a joined hook stops")
		AssertEqual(1, State.Calls.Length)
		AssertEqual(1, _LLM_NavEventOwnerNativeStop(() => 0), "a scoped stop answers in its place")
		AssertEqual(1, State.Calls.Length, "a scoped stop replaces the plain call")
		State.Status := 9
		Reply := _LLM_NavEventOwnerNativeStop()
		AssertEqual(2, Reply.Count)
		AssertEqual(0, Reply["stopped"])
		AssertEqual(1, Reply["pending"])
		State.Status := 8
		_LNQF_AssertRefused("Navigation owner stop failed with status 8", _LLM_NavEventOwnerNativeStop)
		AssertEqual(0, _LLM_NavEventOwnerReportTimes.Count)
		_LLM_NavEventOwnerModule := 0
		AssertEqual(1, _LLM_NavEventOwnerNativeStop(), "an unloaded owner is stopped")
		AssertEqual(3, State.Calls.Length, "an unloaded owner is not called")
	}
}
Test("native owner lifecycle: a stop is acknowledged, pending or refused", () => _LNQL_Loaded(_LNQL_StopCase))

_LNQL_StopDiagnosticCase() {
	global _LLM_NavEventOwnerReportTimes
	State := {Status: 1460}
	Report := "Navigation owner stopped with a teardown diagnostic"
	_LNQF_WithExport("ErgoptiNav_GetLastOsError", 0, State, Body)
	Body(Asked) {
		AssertEqual(1, _LLM_NavEventOwnerNativeStop(() => 10), "a joined hook with a diagnostic is stopped")
		AssertEqual(Report . " (Win32 1460)", _LNAF_OnlyReport("a teardown diagnostic"))
		_LLM_NavEventOwnerReportTimes := Map(), State.Status := 0
		AssertEqual(1, _LLM_NavEventOwnerNativeStop(() => 10))
		AssertEqual(Report, _LNAF_OnlyReport("no Win32 error to name"))
	}
	_LLM_NavEventOwnerReportTimes := Map()
	_LNQF_WithExports(Map(), (Asked) => (
		AssertEqual(1, _LLM_NavEventOwnerNativeStop(() => 10), "an unreadable error does not undo the stop"),
		AssertEqual(Report, _LNAF_OnlyReport("an unreadable error"))))
}
Test("native owner lifecycle: a teardown diagnostic is reported, not fatal", () => _LNQL_Loaded(_LNQL_StopDiagnosticCase))





; ============================
; ============================
; ======= 2/ Admission =======
; ============================
; ============================
_LNQL_FencedAdmissionCase() {
	global _LLM_NavEventOwnerStopping, _LLM_NavEventOwnerStopPending
	Start := _LLM_NavEventOwnerNativeStart.Bind(A_ScriptHwnd, 0x8057)
	Register := _LLM_NavEventOwnerNativeRegisterTerminalRoutes.Bind(1, 1, 1, Buffer(40, 0), 1, (*) => 0)
	SavedStopping := _LLM_NavEventOwnerStopping, SavedPending := _LLM_NavEventOwnerStopPending
	try {
		for Flags in [[true, false], [false, true]] {
			_LLM_NavEventOwnerStopping := Flags[1], _LLM_NavEventOwnerStopPending := Flags[2]
			_LNQF_AssertRefused("Native start cannot cross stop admission.", Start)
			_LNQF_AssertRefused("Native terminal registration cannot cross stop admission.", Register)
		}
	} finally _LLM_NavEventOwnerStopping := SavedStopping, _LLM_NavEventOwnerStopPending := SavedPending
	Foreign := (*) => 1
	_LNQF_WhileReplaced(_LLM_NavEventOwnerNativeEnsureLoaded, Foreign, () => (
		_LNQF_AssertRefused("The original native start constructor was withdrawn.", Start),
		_LNQF_AssertRefused("The original native registration constructor was withdrawn.", Register)))
	_LNQF_WhileReplaced(_LLM_NavEventOwnerNativeRequireOk, Foreign, () => (
		_LNQF_AssertRefused("Native start cannot cross private stop admission.", Start),
		_LNQF_AssertRefused("Native terminal registration cannot cross private stop admission.", Register)))
}
Test("native owner lifecycle: no start or registration crosses a stop", _LNQL_FencedAdmissionCase)

_LNQL_RegistrationCase() {
	Sent := []
	Operation(Args*) {
		Sent.Push(Args)
		return -11
	}
	Bytes := Buffer(80, 0)
	AssertEqual(-11, _LLM_NavEventOwnerNativeRegisterTerminalRoutes(1, 2, 3, Bytes, 2, Operation), "the status crosses")
	for Index, Value in [1, 2, 3, Bytes, 2]
		AssertEqual(Value, Sent[1][Index], "registration argument " . Index)
	AssertEqual(-11, _LLM_NavEventOwnerNativeRegisterTerminalRoutes(1, 1, 1, Buffer(0), 0, Operation), "an empty registry")
	for Args in [[0, 2, 3, Bytes, 2], [-1, 2, 3, Bytes, 2], ["1", 2, 3, Bytes, 2], [1, 0, 3, Bytes, 2],
			[1, "2", 3, Bytes, 2], [1, 2, 0, Bytes, 2], [1, 2, "3", Bytes, 2], [1, 2, 3, 80, 2], [1, 2, 3, Bytes, 1],
			[1, 2, 3, Buffer(79), 2], [1, 2, 3, Buffer(81), 2]] {
		Args.Push(Operation)
		_LNQF_AssertRefused("The terminal route native registration ABI is invalid.",
			_LLM_NavEventOwnerNativeRegisterTerminalRoutes.Bind(Args*), "registration arguments " . A_Index)
	}
	for Count in ["2", -1, 0x100000000]
		_LNQF_AssertRefused("The terminal route descriptor count is invalid.",
			_LLM_NavEventOwnerNativeRegisterTerminalRoutes.Bind(1, 2, 3, Bytes, Count, Operation))
	AssertEqual(2, Sent.Length, "no invalid registration reaches the native side")
}
Test("native owner lifecycle: a registration needs exact identities and bytes", _LNQL_RegistrationCase)

_LNQL_CaptureCase() {
	global _LLM_NavEventOwnerTerminalRouteRefreshing, _LLM_NavEventOwnerTerminalRouteUnknown
	SavedRefreshing := _LLM_NavEventOwnerTerminalRouteRefreshing, SavedUnknown := _LLM_NavEventOwnerTerminalRouteUnknown
	State := {Status: 0}
	try _LNQF_WithExport("ErgoptiNav_BeginTerminalCapture", 1, State, Body)
	finally {
		_LLM_NavEventOwnerTerminalRouteRefreshing := SavedRefreshing
		_LLM_NavEventOwnerTerminalRouteUnknown := SavedUnknown
	}
	Body(Asked) {
		Begin := _LLM_NavEventOwnerNativeBeginTerminalCapture.Bind(901)
		_LLM_NavEventOwnerTerminalRouteRefreshing := true, _LLM_NavEventOwnerTerminalRouteUnknown := 0
		AssertEqual(0, Begin(), "a registration in progress refuses")
		_LLM_NavEventOwnerTerminalRouteRefreshing := false, _LLM_NavEventOwnerTerminalRouteUnknown := Map()
		_LNQF_AssertRefused("Uncertain terminal registration retains its original native owner.", Begin)
		_LLM_NavEventOwnerTerminalRouteUnknown := 0
		AssertEqual(0, State.Calls.Length, "neither reaches the native side")
		AssertEqual(1, Begin(), "a free owner admits the capture")
		AssertEqual(901, State.Calls[1][1])
		State.Status := 5
		AssertEqual(0, Begin(), "a busy owner refuses")
		State.Status := 4
		_LNQF_AssertRefused("Terminal keyboard capture admission failed with status 4", Begin)
	}
}
Test("native owner lifecycle: a capture waits for a certain registration", _LNQL_CaptureCase)





; =================================
; =================================
; ======= 3/ Owner counters =======
; =================================
; =================================
_LNQL_HookOrderCase() {
	State := {Status: 0, Size: 0}
	State.Write := (Args) => (State.Size := NumGet(Args[1], 0, "UInt"), NumPut("UInt", 0x90000001, "UInt64", 0x200000002,
		"UInt64", 0x300000003, "UInt64", 0x400000004, "UInt64", 0x500000005, "UInt", 0x90000006, Args[1], 4))
	_LNQF_WithExport("ErgoptiNav_GetHookOrderStats", 1, State, Body)
	Body(Asked) {
		for Stats in [LLM_NavEventOwner_HookOrderStats(), LLM_NavEventOwner_HookHealth()] {
			AssertEqual(6, Stats.Count)
			for Name, Value in Map("timer_high_resolution", 0x90000001, "keys_seen", 0x200000002,
					"injected_armed", 0x300000003, "reinstalls", 0x400000004, "reinstall_failures", 0x500000005,
					"last_failure_error", 0x90000006)
				AssertEqual(Value, Stats[Name], Name)
		}
		AssertEqual(48, State.Size, "the struct announces its size")
		State.Status := 1
		_LNQF_AssertRefused("Navigation owner hook order stats failed with status 1", LLM_NavEventOwner_HookOrderStats)
	}
}
Test("native owner lifecycle: the hook-order counters keep their names", () => _LNQL_Loaded(_LNQL_HookOrderCase))

_LNQL_KeyPressCase() {
	State := {Status: 0, Size: 0}
	State.Write := (Args) => (State.Size := NumGet(Args[2], 0, "UInt"),
		NumPut("UInt", 0x90000005, "UInt64", 0x600000006, Args[2], 4))
	_LNQF_WithExport("ErgoptiNav_QueryKeyPress", 2, State, Body)
	Body(Asked) {
		Press := LLM_NavEventOwner_KeyPress(0x138)
		AssertEqual(0x90000005, Press.flags)
		AssertEqual(6, Press.sequence & 0xFFFFFFFF, "the press number follows the flags")
		AssertEqual(0x138, State.Calls[1][1] & 0xFFFF, "the extended scan code crosses")
		AssertEqual(24, State.Size, "the struct announces its size")
		Export := _LLM_NavEventOwnerNativeExport("ErgoptiNav_QueryKeyPress"), Lookups := Asked.Length
		AssertEqual(0x90000005, LLM_NavEventOwner_KeyPress(0x1D, Export).flags)
		AssertEqual(Lookups, Asked.Length, "a resolved query is not looked up again")
		State.Status := 3
		_LNQF_AssertRefused("Navigation owner key press query failed with status 3",
			LLM_NavEventOwner_KeyPress.Bind(0x138, Export))
	}
}
Test("native owner lifecycle: a key press is read through its resolved query", _LNQL_KeyPressCase)

_LNQL_LedgerCase() {
	State := {Status: 0, Write: (Args) => (NumPut("UInt", 1, Args[1]), NumPut("Int64", 0x700000007, Args[2]))}
	_LNQF_WithExport("ErgoptiNav_GetKeyLedgerHealth", 2, State, Body)
	Body(Asked) {
		Health := LLM_NavEventOwner_KeyLedgerHealth()
		AssertEqual(2, Health.Count)
		AssertEqual(1, Health["desktop_watch"])
		AssertEqual(0x700000007, Health["resets"])
		State.DeleteProp("Write")
		Health := LLM_NavEventOwner_KeyLedgerHealth()
		AssertEqual(0, Health["desktop_watch"] + Health["resets"], "nothing written is nothing watched")
		State.Status := 2
		_LNQF_AssertRefused("Navigation owner key ledger health failed with status 2", LLM_NavEventOwner_KeyLedgerHealth)
	}
}
Test("native owner lifecycle: the ledger health keeps its two counts", _LNQL_LedgerCase)

_LNQL_LastFailureCase() {
	global _LLM_NavEventOwnerLastStartFailure
	Saved := _LLM_NavEventOwnerLastStartFailure
	try {
		_LLM_NavEventOwnerLastStartFailure := "the hook was refused"
		AssertEqual("the hook was refused", LLM_NavEventOwner_LastStartFailure())
	} finally _LLM_NavEventOwnerLastStartFailure := Saved
}
Test("native owner lifecycle: the last start failure is the one on record", _LNQL_LastFailureCase)





; ==================================
; ==================================
; ======= 4/ Session records =======
; ==================================
; ==================================
; The lines ``Fn`` logs, whatever level the suite runs at.
_LNQL_Logged(Fn) {
	global _LOGGER_TEST_SINK, _LOGGER_DEBUG_ENABLED, _LOGGER_WARN_ENABLED
	Saved := [_LOGGER_TEST_SINK, _LOGGER_DEBUG_ENABLED, _LOGGER_WARN_ENABLED]
	Lines := ""
	_LOGGER_DEBUG_ENABLED := true, _LOGGER_WARN_ENABLED := true
	LoggerSetTestSink((Line) => Lines .= Line . "`n")
	try {
		; A line of its own, so the logger's repeat suppression never hides the case.
		LoggerDebug("NativeOwnerLifecycle", "New case {1}.", A_TickCount . "-" . Random(1, 1000000))
		Fn.Call()
	} finally {
		LoggerSetTestSink(Saved[1])
		_LOGGER_DEBUG_ENABLED := Saved[2], _LOGGER_WARN_ENABLED := Saved[3]
	}
	return Lines
}

_LNQL_DesktopWatchCase() {
	State := {Status: 0, Watching: 1}
	State.Write := (Args) => NumPut("UInt", State.Watching, Args[1])
	_LNQF_WithExport("ErgoptiNav_GetKeyLedgerHealth", 2, State, Body)
	Body(Asked) {
		Lines := _LNQL_Logged(_LLM_NavEventOwnerLogDesktopWatch)
		AssertContains(Lines, "stage=key_ledger desktop_watch=1.")
		AssertFalse(InStr(Lines, "WARN"), "an armed watch is no warning")
		State.Watching := 0
		Lines := _LNQL_Logged(_LLM_NavEventOwnerLogDesktopWatch)
		AssertContains(Lines, "desktop_watch=0: a release missed")
		AssertContains(Lines, "WARN")
		State.Status := 7
		AssertContains(_LNQL_Logged(_LLM_NavEventOwnerLogDesktopWatch),
			"outcome=unreadable detail=Navigation owner key ledger health failed with status 7")
	}
}
Test("native owner lifecycle: a running owner reports its desktop watch", _LNQL_DesktopWatchCase)

_LNQL_SessionRecordCase() {
	Stats(Target) {
		NumPut("UInt", 1, "UInt64", 2, "UInt64", 3, "UInt64", 4, "UInt64", 5, "UInt", 6, Target, 4)
		return 0
	}
	Health := (Watching, Resets) => (NumPut("Int64", 9, Resets), 0)
	Unreadable := (Args*) => 7
	_LNQF_WithExports(Map("ErgoptiNav_GetHookOrderStats", [1, Stats], "ErgoptiNav_GetKeyLedgerHealth", [2, Health]),
		(Asked) => (Lines := _LNQL_Logged(_LLM_NavEventOwnerLogHookOrder),
			AssertContains(Lines, "stage=key_ledger resets=9."),
			AssertContains(Lines, "stage=hook_order keys=2 injected_armed=3 reinstalls=4 failures=5 last_error=6 hires=1.")))
	_LNQF_WithExports(Map("ErgoptiNav_GetHookOrderStats", [1, Unreadable], "ErgoptiNav_GetKeyLedgerHealth", [2, Health]),
		(Asked) => (Lines := _LNQL_Logged(_LLM_NavEventOwnerLogHookOrder),
			AssertContains(Lines, "stage=hook_order outcome=unreadable detail=Navigation owner hook order stats failed with status 7"),
			AssertFalse(InStr(Lines, "resets="), "an unreadable owner has no session record")))
	_LNQF_WithExports(Map("ErgoptiNav_GetHookOrderStats", [1, Stats], "ErgoptiNav_GetKeyLedgerHealth", [2, Unreadable]),
		(Asked) => (Lines := _LNQL_Logged(_LLM_NavEventOwnerLogHookOrder),
			AssertContains(Lines, "stage=key_ledger outcome=unreadable detail=Navigation owner key ledger health"),
			AssertContains(Lines, "stage=hook_order keys=2")))
}
Test("native owner lifecycle: one session record holds the counters", _LNQL_SessionRecordCase)





; =====================================
; =====================================
; ======= 5/ Typing-path lookup =======
; =====================================
; =====================================
_LNQL_TypingExportCase() {
	global _LLM_NavEventOwnerModule, _LLM_NavEventOwnerExports
	SavedModule := _LLM_NavEventOwnerModule, SavedExports := _LLM_NavEventOwnerExports
	Name := "Test_TypingExport", Asked := []
	Loader(Owner, Wanted) {
		Asked.Push(Wanted)
		return _LLM_NavEventOwnerExports[Wanted]
	}
	Lookup := _LLM_NavEventOwnerNativeTypingExport.Bind(Name)
	try {
		_LLM_NavEventOwnerModule := 1, _LLM_NavEventOwnerExports := Map(Name, 111)
		_LNQF_WhileReplaced(_LLM_NavEventOwnerNativeExport, Loader, Body)
	} finally _LLM_NavEventOwnerModule := SavedModule, _LLM_NavEventOwnerExports := SavedExports
	Body() {
		AssertEqual(111, Lookup(), "the loader proves the first address")
		AssertEqual(111, Lookup())
		AssertEqual(1, Asked.Length, "a proved address is not proved again")
		AssertEqual(Name, Asked[1])
		_LLM_NavEventOwnerModule := 2
		AssertEqual(111, Lookup()), AssertEqual(2, Asked.Length, "another module is proved again")
		_LLM_NavEventOwnerExports := Map(Name, 111)
		AssertEqual(111, Lookup()), AssertEqual(3, Asked.Length, "another table is proved again")
		_LLM_NavEventOwnerExports[Name] := 222
		AssertEqual(222, Lookup()), AssertEqual(4, Asked.Length, "another address is proved again")
		AssertEqual(222, Lookup()), AssertEqual(4, Asked.Length, "the new proof is kept")
		_LLM_NavEventOwnerExports.Delete(Name)
		AssertThrows(Lookup, "a withdrawn export goes back to the loader")
		AssertEqual(5, Asked.Length)
		_LLM_NavEventOwnerExports[Name] := 222
		AssertEqual(222, Lookup()), AssertEqual(6, Asked.Length, "a refused proof is forgotten")
	}
}
Test("native owner lifecycle: a typing export is proved once per image", _LNQL_TypingExportCase)
