; tests/unit/ai/nav_event_owner/test_failure_reports.ahk

; ==============================================================================
; MODULE: LLM Navigation Owner — Failure Reports
; DESCRIPTION:
; How the owner describes and throttles a failure, and how it reaches its port and
; its receipt service.
; ==============================================================================

#Requires AutoHotkey v2.0





; ==================================================
; ==================================================
; ======= 1/ Failure reports and port access =======
; ==================================================
; ==================================================
_LNFR_ExceptionDetails() {
	Detail(Err) => _LLM_NavEventOwnerStopExceptionDetail(Err)
	Prefix := "stage=native_stop outcome=exception error_type="
	Coded := Error("secret")
	Coded.NativeStatus := 5
	Coded.NativeErrorCode := 6
	Textual := Error("secret")
	Textual.NativeStatus := "5"
	Textual.NativeErrorCode := "6"
	CodedOs := OSError(5)
	CodedOs.NativeErrorCode := 7
	TextualOs := OSError(5)
	TextualOs.NativeErrorCode := "7"
	for Row in [
		["secret", "String native_status=unavailable native_error=unavailable"],
		[{NativeStatus: 5, NativeErrorCode: 6},
			"Object native_status=unavailable native_error=unavailable"],
		[Error("secret"), "Error native_status=unavailable native_error=unavailable"],
		[Coded, "Error native_status=5 native_error=6"],
		[Textual, "Error native_status=unavailable native_error=unavailable"],
		[OSError(5), "OSError native_status=unavailable native_error=5"],
		[CodedOs, "OSError native_status=unavailable native_error=7"],
		[TextualOs, "OSError native_status=unavailable native_error=5"]]
		AssertEqual(Prefix . Row[2], Detail(Row[1]),
			"a stop exception is described by its type and codes alone")
}

Test("LLM nav event owner: a stop exception is described by type and codes",
	_LNFR_ExceptionDetails)

_LNFR_ThrottleCase(State) {
	global _LLM_NavEventOwnerReportTimes
	Reports(Before, Expected, Message) {
		global _LLM_NavEventOwnerReportTimes
		_LLM_NavEventOwnerReportTimes := Map("Repeated fault", Before)
		Lines := _LNSR_Captured((*) => _LLM_NavEventOwnerReport("Repeated fault..."))
		LoggerDebug("NavOwnerReportTest", "Between two reports.")
		AssertEqual(Expected ? 1 : 0, _LNSR_CountLines(Lines,
			"Keyboard arbiter failure: Repeated fault."), Message)
		AssertEqual(1, _LLM_NavEventOwnerReportTimes.Count,
			"trailing periods do not make another failure")
		if !Expected
			AssertEqual(Before, _LLM_NavEventOwnerReportTimes["Repeated fault"],
				"a suppressed report does not extend its own silence")
	}
	Reports(A_TickCount, false, "a failure is silent just after its report")
	Reports(A_TickCount - 50000, false, "a failure is silent for a minute")
	Reports(A_TickCount - 60000, true, "a failure is reported again after a minute")
	Reports(A_TickCount - 900000, true, "an old failure is reported again")
	Reports(A_TickCount + 100000, true, "a tick counter that wrapped does not silence it")
	_LNAF_ClearReports()
	Lines := _LNSR_Captured((*) => _LLM_NavEventOwnerReport("First fault"))
	AssertEqual(1, _LNSR_CountLines(Lines, "[KeyboardArbiter] Keyboard arbiter failure: First fault."),
		"a new failure is reported at once")
}

Test("LLM nav event owner: a repeated failure is reported once a minute",
	(*) => _LNAF_WithOwner(_LNFR_ThrottleCase))

_LNFR_CriticalReportCase(State) {
	Lines := _LNSR_Captured(Run.Bind())
	Run(Lines) {
		PreviousCritical := Critical("On")
		try {
			_LLM_NavEventOwnerReport("Critical fault")
			AssertEqual(0, _LNSR_CountLines(Lines, "Critical fault"),
				"a critical thread must not wait for the log")
		} finally Critical(PreviousCritical)
		Started := A_TickCount
		while _LNSR_CountLines(Lines, "Critical fault") == 0
				&& !TickExpired(Started, TEST_NATIVE_SETTLE_TIMEOUT_MS)
			Sleep(5)
		LoggerDebug("NavOwnerReportTest", "After the deferred report.")
		Sleep(40)  ; host-bound: a run that must not come has no event to wait for
		AssertEqual(1, _LNSR_CountLines(Lines, "Critical fault"),
			"the deferred report is written exactly once")
	}
}

Test("LLM nav event owner: a failure under Critical is logged after it",
	(*) => _LNAF_WithOwner(_LNFR_CriticalReportCase))

_LNFR_PortCase(State) {
	global _LLM_NavEventOwnerPort
	Known := (*) => "known"
	Installed := _LLM_NavEventOwnerPort
	try {
		_LLM_NavEventOwnerPort := Map("known", Known, "value", 5)
		AssertEqual(ObjPtr(Known), ObjPtr(_LLM_NavEventOwnerPortFn("known")),
			"the installed port answers by default")
		for Name in ["value", "missing"]
			AssertEqual(0, _LLM_NavEventOwnerPortFn(Name), "only a callable is a port entry")
		AssertEqual(0, _LLM_NavEventOwnerPortFn("known", Map()),
			"an explicit port hides the installed one")
		AssertEqual("known", _LLM_NavEventOwnerCall("known", (Args*) => Args.Length, 1, 2))
		AssertEqual(2, _LLM_NavEventOwnerCall("missing", (Args*) => Args.Length, 1, 2),
			"a missing entry falls back to the native one with every argument")
		_LLM_NavEventOwnerPort := 0
		AssertEqual(0, _LLM_NavEventOwnerPortFn("known"), "no port has no entry")
		AssertEqual(ObjPtr(Known),
			ObjPtr(_LLM_NavEventOwnerPortFn("known", Map("known", Known))),
			"an explicit port needs no installed one")
	} finally _LLM_NavEventOwnerPort := Installed
}

Test("LLM nav event owner: a port entry is a callable of the explicit or installed port",
	(*) => _LNAF_WithOwner(_LNFR_PortCase))

_LNFR_TimerCase(State) {
	global _LLM_NavEventOwnerServiceFn, _LLM_NavEventOwnerServiceArmed
	Ran := []
	Service := (*) => Ran.Push(1)
	Installed := _LLM_NavEventOwnerServiceFn
	try {
		_LLM_NavEventOwnerServiceFn := Service
		AssertEqual(true, _LLM_NavEventOwnerSetServiceTimer(true))
		AssertEqual(true, _LLM_NavEventOwnerServiceArmed)
		Started := A_TickCount
		while Ran.Length == 0 && !TickExpired(Started, TEST_NATIVE_SETTLE_TIMEOUT_MS)
			Sleep(5)
		AssertTrue(Ran.Length > 0, "an armed service runs")
		AssertEqual(true, _LLM_NavEventOwnerSetServiceTimer(false))
		AssertEqual(false, _LLM_NavEventOwnerServiceArmed)
		Ran := []
		Sleep(150)  ; host-bound: a run that must not come has no event to wait for
		AssertEqual(0, Ran.Length, "a disarmed service no longer runs")
		_LLM_NavEventOwnerServiceFn := 0
		_LLM_NavEventOwnerServiceArmed := true
		AssertEqual(false, _LLM_NavEventOwnerSetServiceTimer(true),
			"a missing service cannot be armed")
		AssertEqual(false, _LLM_NavEventOwnerServiceArmed)
		AssertEqual(true, _LLM_NavEventOwnerSetServiceTimer(false),
			"a missing service is already disarmed")
	} finally {
		SetTimer(Service, 0)
		_LLM_NavEventOwnerServiceFn := Installed
	}
}

Test("LLM nav event owner: the receipt service runs only while it is armed",
	(*) => _LNAF_WithOwner(_LNFR_TimerCase))
