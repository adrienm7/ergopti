; tests/unit/layouts/engine/registry/test_layout_small_reports_behaviour.ahk

; ==============================================================================
; MODULE: Layout Watch Reports Behavior Tests
; DESCRIPTION:
; What a refused reload stage and an unreadable number-row state write to the
; log, and the timer behind the registry watch.
; ==============================================================================

#Requires AutoHotkey v2.0





; Runs Body() and returns the log lines holding Mark.
_LSR_Logged(Mark, Body) {
	Lines := []
	LoggerSetTestSink((Line) => InStr(Line, Mark) ? Lines.Push(Line) : 0)
	try Body.Call()
	finally LoggerClearTestSink()
	return Lines
}

_LSR_Stage() {
	Lines := _LSR_Logged("persist-marker-stage", () => LayoutPollStageRefused("persist-marker-stage", "C:\layouts\marker.toml"))
	AssertEqual(1, Lines.Length, "the refusal is logged once, without a notice")
	AssertContains(Lines[1], "C:\layouts\marker.toml")
}
Test("layout poll reports: a refused reload stage is logged with its path", _LSR_Stage)

_LSR_RowFailure() {
	global _DriverBootPhase
	Had := IsSet(_DriverBootPhase), Saved := Had ? _DriverBootPhase : ""
	try {
		_DriverBootPhase := "starting"
		AssertEqual(0, _LSR_Logged("row-marker", () => _NumberRowContainedFailure("row-marker early", Error("row-marker too soon"))).Length,
			"the first pump reads state that does not exist yet")
		_DriverBootPhase := "ready"
		Lines := _LSR_Logged("row-marker", () => _NumberRowContainedFailure("row-marker state", Error("row-marker broke")))
		AssertEqual(1, Lines.Length, "once ready, a failure is a bug to report")
		AssertContains(Lines[1], "row-marker state")
		AssertContains(Lines[1], "row-marker broke")
	} finally _DriverBootPhase := Had ? Saved : unset
}
Test("number row reports: an unreadable state is logged only once the driver is ready", _LSR_RowFailure)

; Waits until Count() reaches Wanted, or the native settle bound ends a hang.
_LSR_Settle(Count, Wanted) {
	Started := A_TickCount
	while Count.Call() < Wanted && A_TickCount - Started < TEST_NATIVE_SETTLE_TIMEOUT_MS
		Sleep(10)
	AssertTrue(Count.Call() >= Wanted, "the timer fired " . Count.Call() . " time(s)")
}

_LSR_Schedule() {
	Ticks := 0, Witness := 0
	Tick() {
		Ticks += 1
	}
	Other() {
		Witness += 1
	}
	_LayoutRegistryWatchSchedule(Tick, 15)
	try _LSR_Settle(() => Ticks, 2)
	finally _LayoutRegistryWatchSchedule(Tick, 0)
	Stopped := Ticks
	; A second timer of the same period shows that time enough to tick has passed.
	SetTimer(Other, 15)
	try _LSR_Settle(() => Witness, 4)
	finally SetTimer(Other, 0)
	AssertEqual(Stopped, Ticks, "a period of zero ends the poll")
}
Test("layout registry watch behavior: its poll repeats until it is canceled", _LSR_Schedule)
