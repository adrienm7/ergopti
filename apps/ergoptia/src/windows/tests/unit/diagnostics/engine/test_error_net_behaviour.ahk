; tests/unit/diagnostics/engine/test_error_net_behaviour.ahk

; ==============================================================================
; MODULE: Global Error Net Behaviour (Windows)
; DESCRIPTION:
; Fault descriptions, the benign UIA signature, the fatal input cleanup through
; its injected seams and the outcome of the crash-report worker.
; ==============================================================================

#Requires AutoHotkey v2.0





; =====================================
; =====================================
; ======= 1/ Describing a Fault =======
; =====================================
; =====================================

_ENB_Error(Extra := "", File := "C:\dir\mod.ahk", Line := 7, What := "Fn") {
	Err := ValueError("Bad thing.")
	Err.Extra := Extra, Err.File := File, Err.Line := Line, Err.What := What
	return Err
}

_ENB_Describe() {
	AssertEqual("5", ErrorNet_Describe(5))
	AssertEqual("oops", ErrorNet_Describe("oops"))
	AssertEqual("Bad thing. (var_x) at mod.ahk:7", ErrorNet_Describe(_ENB_Error("var_x")))
	AssertEqual("Bad thing. at mod.ahk:7", ErrorNet_Describe(_ENB_Error()))
	AssertEqual("Bad thing.", ErrorNet_Describe(_ENB_Error("", "")), "no source, no location")
	AssertEqual("Object", ErrorNet_Describe({}), "an object without a message is named by its type")
}
Test("error net: a fault is described with its extra and site", _ENB_Describe)

_ENB_SmokeLine() {
	Err := _ENB_Error()
	Err.Message := "two`r`nlines"
	AssertEqual("startup-smoke: uncaught ValueError during phase 'load' in Fn: two lines at mod.ahk:7",
		ErrorNet_StartupSmokeFatalLine(Err, "load"))
	AssertEqual("startup-smoke: uncaught ValueError during phase 'load': Bad thing.",
		ErrorNet_StartupSmokeFatalLine(_ENB_Error("", "", 0, ""), "load"))
	AssertEqual("startup-smoke: uncaught Integer during phase 'x': 3", ErrorNet_StartupSmokeFatalLine(3, "x"))
}
Test("error net: the startup smoke fault is one line", _ENB_SmokeLine)

_ENB_Template() {
	Template := _ErrorNet_UncaughtTemplate(_ENB_Error())
	AssertEqual("Uncaught ValueError in Fn (mod.ahk:7): {1}", Template)
	Braced := _ErrorNet_UncaughtTemplate(_ENB_Error("", "C:\d\{2}.ahk", 3, "a{1}b"))
	AssertEqual("Uncaught ValueError in a{1}b ({2}.ahk:3): payload", Format(Braced, "payload"),
		"braces of the site are literal text, only the message placeholder is filled")
}
Test("error net: the window signature holds the site, braces escaped", _ENB_Template)





; ==============================================
; ==============================================
; ======= 2/ Modifiers and Fatal Cleanup =======
; ==============================================
; ==============================================

_ENB_MenuMask() {
	AssertFalse(_ErrorNetReleaseNeedsMenuMask([]))
	AssertFalse(_ErrorNetReleaseNeedsMenuMask(["LControl", "RShift"]))
	for Key in ["LAlt", "RAlt", "LWin", "RWin"]
		AssertTrue(_ErrorNetReleaseNeedsMenuMask(["LShift", Key]), Key)
}
Test("error net: releasing Alt or Win needs the menu mask", _ENB_MenuMask)

_ENB_Orphan(Kind, Extra, What) {
	Err := Kind("Property ptr not found.")
	Err.Extra := Extra, Err.What := What
	return Err
}

_ENB_BenignUia() {
	Site := "UIA.IUIAutomationBase.Prototype.Release"
	AssertTrue(_IsBenignUiaOrphanedPatternError(_ENB_Orphan(PropertyError, "ptr", Site)))
	AssertFalse(_IsBenignUiaOrphanedPatternError(_ENB_Orphan(ValueError, "ptr", Site)))
	AssertFalse(_IsBenignUiaOrphanedPatternError(_ENB_Orphan(PropertyError, "hwnd", Site)))
	AssertFalse(_IsBenignUiaOrphanedPatternError(_ENB_Orphan(PropertyError, "ptr", "Other.Release")))
	AssertFalse(_IsBenignUiaOrphanedPatternError(_ENB_Orphan(PropertyError, "ptr", "x " . Site)),
		"the site must start with the vendor method")
}
Test("error net: only the exact orphaned UIA signature is benign", _ENB_BenignUia)

_ENB_Cleanup(Release, Sync) {
	global CapsWordEnabled, LayerEnabled, _TH_SyntheticHeldKeys, _TH_SyntheticReleasePendingKeys
	SavedCaps := CapsWordEnabled, SavedLayer := LayerEnabled
	HadHeld := IsSet(_TH_SyntheticHeldKeys), SavedHeld := HadHeld ? _TH_SyntheticHeldKeys : 0
	HadPending := IsSet(_TH_SyntheticReleasePendingKeys), SavedPending := HadPending ? _TH_SyntheticReleasePendingKeys : 0
	try {
		CapsWordEnabled := true, LayerEnabled := false
		_TH_SyntheticHeldKeys := Map("a", 1, "b", 1), _TH_SyntheticReleasePendingKeys := Map("c", 1)
		Result := _ErgoptiFatalInputCleanup(Release, Sync)
		AssertFalse(CapsWordEnabled)
		AssertFalse(LayerEnabled)
		Logged := ""
		for _, Entry in LoggerRingBufferSnapshot()
			Logged .= Entry . "`n"
		Result["log"] := SubStr(Logged, InStr(Logged, "Fatal input cleanup completed", , -1))
		return Result
	} finally {
		CapsWordEnabled := SavedCaps, LayerEnabled := SavedLayer
		_TH_SyntheticHeldKeys := HadHeld ? SavedHeld : unset
		_TH_SyntheticReleasePendingKeys := HadPending ? SavedPending : unset
	}
}

_ENB_Throw() {
	throw Error("refused")
}

_ENB_CleanupReceipts() {
	Calls := []
	Good := _ENB_Cleanup(() => (Calls.Push("release"), true), () => Calls.Push("led"))
	AssertTrue(Good["synthetic_released"])
	AssertTrue(Good["caps_led_synced"])
	AssertEqual(2, Calls.Length)
	AssertEqual("release", Calls[1], "keys are released before the LED is touched")
	AssertContains(Good["log"], "synthetic_state=available, synthetic_release=proven, active_keys=2, pending_keys=1, capsword_was_active=true, layer_was_active=false, caps_led_synced=true.")
	Refused := _ENB_Cleanup(() => false, _ENB_Throw)
	AssertFalse(Refused["synthetic_released"])
	AssertFalse(Refused["caps_led_synced"])
	AssertContains(Refused["log"], "synthetic_release=failed")
	Raised := _ENB_Cleanup(_ENB_Throw, () => 0)
	AssertFalse(Raised["synthetic_released"], "a raising release is not a proven release")
	AssertTrue(Raised["caps_led_synced"], "the LED is still synchronised")
}
Test("error net: fatal cleanup clears the modes and reports each receipt", _ENB_CleanupReceipts)

_ENB_BenignIsHandledWithoutReport() {
	global _DriverBootPhase
	HadPhase := IsSet(_DriverBootPhase), SavedPhase := HadPhase ? _DriverBootPhase : ""
	try {
		_DriverBootPhase := "ready"
		Err := _ENB_Orphan(PropertyError, "ptr", "UIA.IUIAutomationBase.Prototype.Release")
		Err.Message := "benign-behaviour-marker"
		AssertEqual(true, ErgoptiGlobalErrorHandler(Err, "Exit"))
		Logged := ""
		for _, Entry in LoggerRingBufferSnapshot()
			Logged .= Entry . "`n"
		AssertContains(Logged, "Benign UIA orphaned-pattern PropertyError suppressed: benign-behaviour-marker.")
		AssertFalse(InStr(Logged, "Uncaught PropertyError in UIA.IUIAutomationBase.Prototype.Release ("),
			"a benign fault is never logged as an error")
	} finally {
		_DriverBootPhase := HadPhase ? SavedPhase : unset
	}
}
Test("error net: the benign UIA fault is only warned about", _ENB_BenignIsHandledWithoutReport)





; ======================================
; ======================================
; ======= 3/ The Deferred Report =======
; ======================================
; ======================================

_ENB_CheapSnapshot() {
	global _HealthCheckStartMs, _HealthCheckWarnCount, _HealthCheckErrCount
	SavedStart := _HealthCheckStartMs, SavedWarn := _HealthCheckWarnCount, SavedErr := _HealthCheckErrCount
	try {
		_HealthCheckStartMs := A_TickCount - 5500, _HealthCheckWarnCount := 3, _HealthCheckErrCount := 4
		Err := _ENB_Error("extra-x")
		Snapshot := _CrashReport_CheapSnapshot(Err)
		for Key, Value in Map("driver", "autohotkey", "error_type", "ValueError", "error_msg", "Bad thing.",
				"error_extra", "extra-x", "error_what", "Fn", "error_file", "C:\dir\mod.ahk", "error_line", "7",
				"uptime_sec", "5", "session_warnings", "3", "session_errors", "4", "stuck_modifiers", "none",
				"script_dir", A_ScriptDir, "_transport_script_dir", A_ScriptDir,
				"_transport_reports_dir", LoggerCrashReportsDir())
			AssertEqual(Value, Snapshot[Key], Key)
	} finally {
		_HealthCheckStartMs := SavedStart, _HealthCheckWarnCount := SavedWarn, _HealthCheckErrCount := SavedErr
	}
}
Test("error net: the worker snapshot carries the fault and the session counters", _ENB_CheapSnapshot)

_ENB_WorkerDone(ExitCode, Stdout, Stderr, &Released, &Shown) {
	global _NotifierDisplaySink, _LogsDir
	SavedSink := IsSet(_NotifierDisplaySink) ? _NotifierDisplaySink : 0
	SavedLogs := _LogsDir
	Released := 0, Notices := []
	Release := () => Released += 1
	try {
		_LogsDir := A_Temp . "\diag_enb_logs_" . A_TickCount . "\"
		NotifierSetDisplaySink((Message, Title, Flag) => (Notices.Push(Message), 1))
		_CrashReport_WorkerDone(Release, ExitCode, Stdout, Stderr)
	} finally {
		NotifierSetDisplaySink(SavedSink)
		_LogsDir := SavedLogs
	}
	Shown := ""
	for _, Notice in Notices
		Shown .= Notice . ";"
}

_ENB_Releases(ReleaseCount) {
	return ReleaseCount
}

_ENB_WorkerOutcomes() {
	_ENB_WorkerDone(0, "noise`nOK:C:\r\one.json`n", "", &Released, &Shown)
	AssertEqual("C:\r\one.json;", Shown, "the saved path is announced")
	AssertEqual(0, Released, "a saved report keeps its throttle")
	_ENB_WorkerDone(0, "", "OK:C:\r\two.json", &Released, &Shown)
	AssertEqual("C:\r\two.json;", Shown)
	for Row in [[1, "OK:C:\r\one.json"], [0, "done"], [0, "NOTOK:x"], [0, "OK:"]] {
		_ENB_WorkerDone(Row[1], Row[2], "", &Released, &Shown)
		AssertEqual("", Shown, "no report, no notice: " . Row[2])
		AssertEqual(1, Released, "a report that was not written releases its throttle: " . Row[2])
	}
}
Test("error net: only an acknowledged worker report keeps the throttle", _ENB_WorkerOutcomes)
