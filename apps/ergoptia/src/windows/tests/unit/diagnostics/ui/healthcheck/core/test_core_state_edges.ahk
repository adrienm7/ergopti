; tests/unit/diagnostics/ui/healthcheck/core/test_core_state_edges.ahk

; ==============================================================================
; MODULE: Diagnostics Core State Tests
; DESCRIPTION:
; The diagnostics owner before its first opening, its window control's refusals, the
; collection's own numbers and names, and the values it writes as JSON.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include %A_LineFile%\..\..\..\..\..\..\support\platform_child.ahk

_HCSX_Child() {
	PlatformChildExpect("healthcheck_core.ahk", "fresh", "<> 0 0 0 0 0", "1060 720 0 0 0 <> 0", "0 0 0 0 0 0")
	PlatformChildExpect("healthcheck_core.ahk", "early", "early 1 1")
}
Test("diagnostics core: nothing is counted, open or pending at first (core-fresh)", _HCSX_Child)





; =====================================
; =====================================
; ======= 1/ The Window Control =======
; =====================================
; =====================================

_HCSX_Control(MessageFn, ListenFn := (*) => 0, TimerFn := (*) => 0, Window := 1, Pid := 1) {
	return HealthCheckWindowControl(MessageFn, ListenFn, TimerFn, (*) => 0, (*) => true, Window, Pid, 1)
}
_HCSX_ControlRefusals() {
	Message := (*) => 0xC001
	AssertEqual("Diagnostics control requires its exact host window.",
		_LXO_Message(_HCSX_Control.Bind(Message, , , 0)))
	AssertEqual("Diagnostics control requires its own process lifetime.",
		_LXO_Message(_HCSX_Control.Bind(Message, , , , 0)))
	Invalid := _HCSX_Control((*) => 0xBFFF)
	AssertEqual("Diagnostics control returned an invalid registered message.", _LXO_Message(() => Invalid.Start()))
	AssertEqual("Diagnostics control cannot be initialized twice or after retirement.", _LXO_Message(() => Invalid.Start()))
	Timers := []
	Waiting := _HCSX_Control(Message, , (*) => Timers.Push(1))
	AssertEqual(0, Waiting.OnMessage(1, 1, 0, 1), "a control not started answers nobody")
	AssertEqual(0, Timers.Length)
	State := {}
	State.Control := _HCSX_Control(Message, (Id, Callback, Threads) => Threads && State.Control.Stop())
	AssertEqual("Diagnostics control was withdrawn during registration.", _LXO_Message(() => State.Control.Start()))
}
Test("diagnostics control: a refused control names its reason (core-control-refusals)", _HCSX_ControlRefusals)

_HCSX_ControlSaid() {
	global _HealthCheckWindowControl
	Control := _HCSX_Control((*) => 0xC001, , (Callback, Period) => Period && _CWRU_Throw("no timer"))
	Control.Start()
	AssertEqual(0, Control.OnMessage(1, 1, 0xC001, 1))
	AssertContains(_ENR_Logged(),
		"[DiagnosticsControl] Window request scheduling failed; callback retirement remains owned: no timer.")
	Saved := _HealthCheckWindowControl
	try {
		_HealthCheckWindowControl := 0
		HealthCheck_StartWindowControl()
		AssertContains(_ENR_Logged(), "[START] [DiagnosticsControl] Registering the diagnostics window control…")
		AssertContains(_ENR_Logged(), "[SUCCESS] [DiagnosticsControl] Diagnostics window control registered.")
		HealthCheck_StopWindowControl()
		AssertContains(_ENR_Logged(), "[DiagnosticsControl] Diagnostics window control retired.")
	} finally {
		HealthCheck_StopWindowControl()
		_HealthCheckWindowControl := Saved
	}
}
Test("diagnostics control: its life is in the log (core-control-said)", _LEX_Isolated.Bind(_HCSX_ControlSaid))





; =================================
; =================================
; ======= 2/ The Collection =======
; =================================
; =================================

_HCSX_Names() {
	Named := ""
	for Id in _HealthCheck_AdapterSpecs()
		Named .= Id . " "
	AssertEqual("clipboard file_system http_client keyboard_hook mouse_control network_info notifier process_lifecycle "
		. "secure_field_detector storage text_sender timer_scheduler tooltip_renderer tray_menu window_info window_manager ",
		Named)
	Config := HealthCheck_Config()
	AssertTrue(Config["redaction"].Has("secret_keys"))
	AssertContains(Config["raw_redaction"], '"secret_keys"')
	AssertContains(Config["templates"]["truncation_marker"], "[…]", "the shared texts keep their characters")
}
Test("diagnostics core: every adapter has its name (core-adapter-names)", _HCSX_Names)

; Runs a collection whose collectors answer their fallback, on the given clock.
_HCSX_Collection(Ticks) {
	Seen := [], Clock := Ticks.Clone()
	Collect(Self, Name, Collector, Fallback, Timings := 0) {
		Seen.Push(Name . (Fallback.Has("items") ? "+" : ""))
		return Fallback
	}
	Now(*) => Clock.Length > 1 ? Clock.RemoveAt(1) : Clock[1]
	Snapshot := _LXO_With(_HealthCheck_Collect, Collect, () => _LXO_With(_HealthCheck_NowMs, Now, HealthCheck_Run))
	return { Snapshot: Snapshot, Names: _HC_Join(Seen, " ") }
}
_HCSX_Run() {
	Made := _HCSX_Collection([1000, 1012.34])
	AssertEqual("paths versions hardware system input features+ platform_coverage+ ai peripherals+ issues developer", Made.Names)
	AssertEqual(12.3, Made.Snapshot["sections"]["developer"]["phase_a_ms"])
	AssertContains(_ENR_Logged(), "[SUCCESS] [Healthcheck] Diagnostics collected in 12.3")
	Budget := HealthCheck_Config()["schema"]["phase_a_budget_ms"]
	_HCSX_Collection([1000, 1000 + Budget])
	AssertEqual(1, _ENR_Count(_ENR_Logged(), "The synchronous diagnostics took"), "exactly the budget is within it")
	AssertEqual("Extensive diagnostics require a Boolean selection.", _LXO_Message(HealthCheck_Run.Bind(false, 5)))
}
Test("diagnostics core: each collector is asked by its name and timed (core-run)", _LEX_Isolated.Bind(_HCSX_Run))

_HCSX_Uptime() {
	global _HealthCheckStartMs, LOGGER_MIN_LEVEL
	Saved := _HealthCheckStartMs, Level := LOGGER_MIN_LEVEL
	try {
		_HealthCheckStartMs := A_TickCount - 10000100
		AssertEqual(10000, HealthCheck_Run()["sections"]["system"]["uptime"], "in whole seconds")
		LOGGER_MIN_LEVEL := unset
		AssertFalse(_HealthCheck_Developer().Has("detailed_log"), "a level that is not set yet is not told")
	} finally _HealthCheckStartMs := Saved, LOGGER_MIN_LEVEL := Level
	Clock() {
		DllCall("QueryPerformanceFrequency", "Int64*", &Frequency := 0)
		DllCall("QueryPerformanceCounter", "Int64*", &Counter := 0)
		return Counter / Frequency * 1000
	}
	Before := Clock(), Now := _HealthCheck_NowMs(), After := Clock()
	AssertTrue(Before <= Now && Now <= After, "milliseconds of the machine's own clock")
}
Test("diagnostics core: times are in the machine's own units (core-times)", _HCSX_Uptime)

_HCSX_Collectors() {
	global LOGGER_MIN_LEVEL
	Level := LOGGER_MIN_LEVEL
	LOGGER_MIN_LEVEL := "TRACE", _LoggerRefreshFastFlags()
	try {
		_HealthCheck_Collect("probe", () => 1, 0)
		_LXO_With(_HealthCheck_RecentIssues, _CWRU_Throw.Bind("no file"), _HealthCheck_Issues)
	} finally LOGGER_MIN_LEVEL := Level, _LoggerRefreshFastFlags()
	Logged := _ENR_Logged()
	AssertContains(Logged, "Collecting 'probe'…")
	AssertContains(Logged, "Collected 'probe'.")
	AssertContains(Logged, "Collector 'recent_issues' failed, field degraded: no file.")
	AssertEqual("; slowest: a=2.0 ms", _HealthCheck_SlowestCollectors([Map("name", "a", "ms", 2)], 3))
	AssertEqual("", _HealthCheck_SlowestCollectors([], 3))
}
Test("diagnostics core: a collector is traced and the slowest named (core-collectors)",
	_LEX_Isolated.Bind(_HCSX_Collectors))

_HCSX_Fields() {
	Schema := Map("sections", [])
	Check(Sections) => HealthCheck_CheckFields(Map("driver", "windows", "sections", Sections), Schema)
	AssertEqual("a|b|", _CWL_Join(Check(Map("a", 1, "b", 2))["undeclared"]))
	AssertEqual("mutated|", _CWL_Join(Check(Map("mutated", 1))["undeclared"]))
	AssertEqual(0, Check(Map())["missing"].Length)
}
Test("diagnostics core: each undeclared section is told apart (core-fields)", _HCSX_Fields)

class _HCSX_Printable {
	ToString() => 'p"q'
}
_HCSX_Json() {
	AssertEqual('["p\"q",1,"2",{"k":"v"}]', _HC_ValueToJson([_HCSX_Printable(), 1, "2", Map("k", "v")]))
	AssertEqual("null", _HC_ValueToJson(JSON_NULL))
}
Test("diagnostics core: a value is written as the page reads it (core-json)", _HCSX_Json)
