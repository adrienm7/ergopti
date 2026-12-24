; tests/unit/ai/nav_event_owner/test_stop_receipts.ahk

; ==============================================================================
; MODULE: LLM Navigation Owner — Stop Receipts
; DESCRIPTION:
; What a native stop receipt proves, which state each outcome leaves, and how the
; owner reports a failure and reaches its port.
; ==============================================================================

#Requires AutoHotkey v2.0





; ===================================================
; ===================================================
; ======= 1/ What an acknowledged stop leaves =======
; ===================================================
; ===================================================
; Every fact of a running owner that a proved stop must forget, by name.
_LNSR_Facts() {
	global _LLM_NavEventOwnerActiveStartTicket, _LLM_NavEventOwnerPort
	global _LLM_NavEventOwnerWakeFn, _LLM_NavEventOwnerServiceFn
	global _LLM_NavEventOwnerServiceArmed, _LLM_NavEventOwnerRecords
	global _LLM_NavEventOwnerProfileOwners, _LLM_NavEventOwnerActiveProfileToken
	global _LLM_NavEventOwnerShutdownFenced, _LLM_NavEventOwnerClaimedReceipt
	global _LLM_NavEventOwnerPendingRepaints, _LLM_NavEventOwnerRepaintFailures
	global _LLM_NavEventOwnerProfileFailures, _LLM_NavEventOwnerPreparedPlans
	global _LLM_NavEventOwnerCommittedPlan
	global _LLM_NavEventOwnerLastQuarantineStopAttemptTick
	return Map(
		"start ticket", &_LLM_NavEventOwnerActiveStartTicket,
		"port", &_LLM_NavEventOwnerPort,
		"wake callback", &_LLM_NavEventOwnerWakeFn,
		"service callback", &_LLM_NavEventOwnerServiceFn,
		"service timer", &_LLM_NavEventOwnerServiceArmed,
		"records", &_LLM_NavEventOwnerRecords,
		"profile owners", &_LLM_NavEventOwnerProfileOwners,
		"active profile", &_LLM_NavEventOwnerActiveProfileToken,
		"shutdown fence", &_LLM_NavEventOwnerShutdownFenced,
		"claimed receipt", &_LLM_NavEventOwnerClaimedReceipt,
		"pending repaints", &_LLM_NavEventOwnerPendingRepaints,
		"repaint failures", &_LLM_NavEventOwnerRepaintFailures,
		"profile failures", &_LLM_NavEventOwnerProfileFailures,
		"prepared plans", &_LLM_NavEventOwnerPreparedPlans,
		"committed plan", &_LLM_NavEventOwnerCommittedPlan,
		"quarantine attempt", &_LLM_NavEventOwnerLastQuarantineStopAttemptTick)
}

_LNSR_ResetCase(State) {
	global _LLM_NavEventOwnerRuntimeEpoch
	Woken := []
	Served := []
	Wake := (*) => (Woken.Push(1), 0)
	Service := (*) => Served.Push(1)
	Facts := _LNSR_Facts()
	for Name, Ref in Facts {
		if Name == "port"
			continue
		Current := %Ref%
		%Ref% := Current is Map ? Map(1, 1) : 9
	}
	%Facts["wake callback"]% := Wake
	%Facts["service callback"]% := Service
	OnMessage(0x8057, Wake)
	SetTimer(Service, 5)
	Flags := _LNAF_Fences()
	for Name in ["quarantined", "cancelled", "rollback", "stop_pending", "effect"]
		_LNAF_Raise(Name)
	Epoch := _LLM_NavEventOwnerRuntimeEpoch
	try {
		AssertEqual(true, LLM_NavEventOwner_Stop(), "the port acknowledges the stop")
		AssertEqual(1, State.StopCalls)
		for Name, Ref in Facts {
			Value := %Ref%
			AssertEqual(0, Value is Map ? Value.Count : Value,
				"a stopped owner forgets its " . Name)
		}
		for Name, Ref in Flags
			AssertEqual(false, %Ref%, "a stopped owner lowers its flag " . Name)
		AssertEqual(Epoch + 1, _LLM_NavEventOwnerRuntimeEpoch, "a stop is one new epoch")
		Served := []
		DllCall("SendMessageW", "Ptr", A_ScriptHwnd, "UInt", 0x8057,
			"Ptr", 0, "Ptr", 0, "Ptr")
		Sleep(30)
		AssertEqual(0, Woken.Length, "a stopped owner no longer hears its wake message")
		AssertEqual(0, Served.Length, "a stopped owner no longer runs its service timer")
	} finally {
		SetTimer(Service, 0)
		OnMessage(0x8057, Wake, 0)
	}
}

Test("LLM nav event owner: an acknowledged stop forgets every fact of the owner",
	(*) => _LNAF_WithOwner(_LNSR_ResetCase))

_LNSR_FenceCase(State) {
	global _LLM_NavEventOwnerStartCancelled, _LLM_NavEventOwnerStopping
	global _LLM_NavEventOwnerStarted, _LLM_NavEventOwnerRuntimeEpoch
	Epoch := _LLM_NavEventOwnerRuntimeEpoch
	Attempt(Name) {
		AssertEqual(false, LLM_NavEventOwner_Stop(), Name . ": the stop is refused")
		AssertEqual(0, State.StopCalls, Name . ": the hook is left to its transition")
		AssertEqual(Name == "starting", _LLM_NavEventOwnerStartCancelled,
			Name . ": only a start in flight is cancelled")
		AssertEqual(Name == "stopping", _LLM_NavEventOwnerStopping,
			Name . ": the refusal leaves the other transition its latch")
	}
	_LNAF_EachFence(["stopping", "refreshing", "starting"], Attempt)
	AssertEqual(true, _LLM_NavEventOwnerStarted)
	AssertEqual(Epoch, _LLM_NavEventOwnerRuntimeEpoch)
}

Test("LLM nav event owner: a stop never crosses another transition",
	(*) => _LNAF_WithOwner(_LNSR_FenceCase))

_LNSR_Captured(Run) {
	global _LOGGER_TEST_SINK, _LOGGER_ERROR_ENABLED, _LOGGER_DEBUG_ENABLED
	SavedSink := _LOGGER_TEST_SINK
	SavedError := _LOGGER_ERROR_ENABLED
	SavedDebug := _LOGGER_DEBUG_ENABLED
	Lines := []
	_LOGGER_ERROR_ENABLED := true
	_LOGGER_DEBUG_ENABLED := true
	LoggerSetTestSink((Line) => Lines.Push(Line))
	try Run.Call(Lines)
	finally {
		LoggerSetTestSink(SavedSink)
		_LOGGER_ERROR_ENABLED := SavedError
		_LOGGER_DEBUG_ENABLED := SavedDebug
	}
	return Lines
}

_LNSR_CountLines(Lines, Detail) {
	Count := 0
	for Line in Lines
		if InStr(Line, Detail, true)
			Count += 1
	return Count
}

_LNSR_FirstLine(Lines, Detail) {
	for Line in Lines
		if InStr(Line, Detail, true)
			return Line
	return ""
}

_LNSR_IdleCase(State) {
	global _LLM_NavEventOwnerPort, _LLM_NavEventOwnerModule
	; Announcing a stop reads the hook counters, which loads the native library.
	Resident := _LLM_NavEventOwnerModule
	_LLM_NavEventOwnerModule := 0
	try Lines := _LNSR_Captured((*) => AssertEqual(true, LLM_NavEventOwner_Stop(),
		"stopping an idle owner succeeds"))
	finally _LLM_NavEventOwnerModule := Resident
	AssertEqual("", _LNSR_FirstLine(Lines, "stage=native_stop"),
		"an idle owner has no native stop to announce")
	Lines := _LNSR_Captured((*) => AssertEqual(true, LLM_NavEventOwner_Stop()))
	AssertEqual(Resident ? 1 : 0, _LNSR_CountLines(Lines, "stage=native_stop outcome=stopped"),
		"a resident library is told to stop, whatever the owner believes")
	; A port that never acknowledged its start may still hold a hook.
	_LLM_NavEventOwnerPort := State.Port
	Lines := _LNSR_Captured((*) => AssertEqual(true, LLM_NavEventOwner_Stop()))
	AssertEqual(1, State.StopCalls, "an installed port is always told to stop")
	AssertEqual(1, _LNSR_CountLines(Lines, "stage=native_stop outcome=stopped"),
		"a native stop is announced once")
}

Test("LLM nav event owner: an idle owner stops without calling a hook",
	(*) => _LNAF_WithoutOwner(_LNSR_IdleCase))





; ====================================
; ====================================
; ======= 2/ The resume intent =======
; ====================================
; ====================================
_LNSR_IntentTable() {
	; Preserve, force, quiesced, and whether the lifecycle intent survives.
	for Row in [[false, false, false, false], [true, false, false, true],
		[false, false, true, true], [true, false, true, true],
		[true, true, false, false], [false, true, true, false],
		[true, true, true, false]]
		for HasIntent in [false, true]
			_LNAF_WithOwner(_LNSR_IntentCase.Bind(Row, HasIntent))
}

_LNSR_IntentCase(Row, HasIntent, State) {
	global _LLM_NavEventOwnerLifecycleResumePlan, _LLM_NavEventOwnerLifecycleResumePort
	global _LLM_NavEventOwnerLifecycleQuiesced
	Label := "preserve=" . Row[1] . " force=" . Row[2] . " quiesced=" . Row[3]
	Committed := _LNAF_CommitPlan(State)
	Earlier := _LNEO_Plan()
	EarlierPort := Map("earlier", true)
	if HasIntent {
		_LLM_NavEventOwnerLifecycleResumePlan := Earlier
		_LLM_NavEventOwnerLifecycleResumePort := EarlierPort
	}
	_LLM_NavEventOwnerLifecycleQuiesced := Row[3]
	AssertEqual(true, LLM_NavEventOwner_Stop(Row[1], Row[2]), Label)
	if !Row[4] {
		AssertEqual(0, _LLM_NavEventOwnerLifecycleResumePlan,
			Label . ": the lifecycle intent ends with the owner")
		AssertEqual(0, _LLM_NavEventOwnerLifecycleResumePort, Label)
		AssertEqual(false, _LLM_NavEventOwnerLifecycleQuiesced, Label)
		return
	}
	AssertEqual(ObjPtr(HasIntent ? Earlier : Committed),
		ObjPtr(_LLM_NavEventOwnerLifecycleResumePlan),
		Label . ": the first retained plan is the one to replay")
	AssertEqual(ObjPtr(HasIntent ? EarlierPort : State.Port),
		ObjPtr(_LLM_NavEventOwnerLifecycleResumePort),
		Label . ": the plan is replayed on its own port")
	AssertEqual(Row[3], _LLM_NavEventOwnerLifecycleQuiesced,
		Label . ": the pause fence outlives a preserving stop")
}

Test("LLM nav event owner: a stop keeps the resume intent only when asked",
	_LNSR_IntentTable)

_LNSR_NoPlanCase(State) {
	global _LLM_NavEventOwnerLifecycleResumePlan, _LLM_NavEventOwnerLifecycleResumePort
	AssertEqual(true, LLM_NavEventOwner_Stop(true))
	AssertEqual(0, _LLM_NavEventOwnerLifecycleResumePlan,
		"an owner without a committed plan has nothing to replay")
	AssertEqual(0, _LLM_NavEventOwnerLifecycleResumePort)
}

Test("LLM nav event owner: a preserving stop invents no plan",
	(*) => _LNAF_WithOwner(_LNSR_NoPlanCase))





; ========================================================
; ========================================================
; ======= 3/ Refused, pending and unreadable stops =======
; ========================================================
; ========================================================
_LNSR_ReceiptTable() {
	for Row in [
		["stopped", 1, ""], ["stopped", Map("stopped", true), ""],
		["stopped", Map("stopped", true, "pending", true), ""],
		["pending", Map("pending", true), ""],
		["pending", Map("stopped", false, "pending", true), ""],
		["refused", 0, "result_type=Integer result_code=0"],
		["refused", 2, "result_type=Integer result_code=2"],
		["refused", "1", "result_type=String result_code=unavailable"],
		["refused", 1.0, "result_type=Float result_code=unavailable"],
		["refused", Map(), "result_type=Map result_code=unavailable"],
		["refused", Map("stopped", false, "pending", false),
			"result_type=Map result_code=unavailable"]]
		_LNAF_WithOwner(_LNSR_ReceiptCase.Bind(Row*))
}

_LNSR_ReceiptCase(Outcome, Receipt, Detail, State) {
	global _LLM_NavEventOwnerStarted, _LLM_NavEventOwnerQuarantined
	global _LLM_NavEventOwnerStopPending, _LLM_NavEventOwnerStopping
	global _LLM_NavEventOwnerReportTimes, _LLM_NavEventOwnerRuntimeEpoch
	Label := Outcome . " " . _DescribeValue(Receipt)
	Epoch := _LLM_NavEventOwnerRuntimeEpoch
	Calls := _LNAF_Answer(State, "stop", Receipt)
	AssertEqual(Outcome == "stopped", LLM_NavEventOwner_Stop(), Label)
	AssertEqual(1, Calls.Length, Label)
	AssertEqual(false, _LLM_NavEventOwnerStopping, Label . ": the stop latch is released")
	AssertEqual(Outcome == "refused", _LLM_NavEventOwnerStarted,
		Label . ": only a refused stop keeps the owner published")
	AssertEqual(Outcome == "pending", _LLM_NavEventOwnerStopPending, Label)
	AssertEqual(Outcome == "pending", _LLM_NavEventOwnerQuarantined,
		Label . ": a draining hook is quarantined")
	AssertEqual(Outcome == "stopped" ? Epoch + 1 : Epoch,
		_LLM_NavEventOwnerRuntimeEpoch, Label . ": only a proved stop ends the epoch")
	if Detail == ""
		AssertEqual(0, _LLM_NavEventOwnerReportTimes.Count,
			Label . ": progress is not an error")
	else
		AssertEqual("stage=native_stop outcome=refused " . Detail,
			_LNAF_OnlyReport(Label))
}

Test("LLM nav event owner: a stop receipt is stopped, pending or refused",
	_LNSR_ReceiptTable)

_LNSR_ThrowingStopCase(State) {
	global _LLM_NavEventOwnerStarted, _LLM_NavEventOwnerStopping
	Unreadable := Map()
	Unreadable.DefineProp("Get", {Call: (*) => _LNAF_Give(Error("unreadable"))})
	for Receipt in [Error("lost"), Unreadable] {
		_LNAF_ClearReports()
		_LNAF_Answer(State, "stop", Receipt)
		AssertEqual(false, LLM_NavEventOwner_Stop(), "an unreadable stop proves nothing")
		AssertEqual(false, _LLM_NavEventOwnerStopping, "a later stop stays possible")
		AssertEqual(true, _LLM_NavEventOwnerStarted, "the owner stays published")
		AssertEqual("stage=native_stop outcome=exception error_type=Error "
			. "native_status=unavailable native_error=unavailable",
			_LNAF_OnlyReport("the exception is named without its text"))
	}
}

Test("LLM nav event owner: a stop that throws keeps its owner",
	(*) => _LNAF_WithOwner(_LNSR_ThrowingStopCase))

_LNSR_ReplacedLoaderCase(State) {
	global _LLM_NavEventOwnerStarted, _LLM_NavEventOwnerStopping
	Loader := _LLM_NavEventOwnerNativeEnsureLoaded
	Replace() => Loader.DefineProp("Call", {Call: (*) => 1})
	Diagnostic := "stage=native_stop outcome=exception error_type=Error "
		. "native_status=unavailable native_error=unavailable"
	Replace()
	try AssertEqual(false, LLM_NavEventOwner_Stop(), "a replaced loader cannot open a stop")
	finally Loader.DeleteProp("Call")
	AssertEqual(0, State.StopCalls, "nothing native runs without the original loader")
	AssertEqual(false, _LLM_NavEventOwnerStopping, "the refused stop frees its latch")
	AssertEqual(Diagnostic, _LNAF_OnlyReport("the replaced loader is named"))
	_LNAF_ClearReports()
	State.Port["stop"] := (*) => (Replace(), 1)
	try AssertEqual(false, LLM_NavEventOwner_Stop(),
		"a loader replaced during the stop cannot settle it")
	finally Loader.DeleteProp("Call")
	AssertEqual(true, _LLM_NavEventOwnerStarted, "an unsettled stop keeps its owner")
	AssertEqual(false, _LLM_NavEventOwnerStopping)
	AssertEqual(Diagnostic, _LNAF_OnlyReport("the replaced loader is named"))
}

Test("LLM nav event owner: a stop settles only through the original native loader",
	(*) => _LNAF_WithOwner(_LNSR_ReplacedLoaderCase))

_LNSR_PendingLogCase(State) {
	Lines := _LNSR_Captured(Run)
	Run(*) {
		_LNAF_Answer(State, "stop", Map("pending", true))
		AssertEqual(false, LLM_NavEventOwner_Stop())
		LoggerDebug("NavOwnerStopTest", "Between two pending stops.")
		AssertEqual(false, LLM_NavEventOwner_Stop())
	}
	AssertEqual(1, _LNSR_CountLines(Lines, "stage=native_stop outcome=pending"),
		"a stop that stays pending is announced once")
}

Test("LLM nav event owner: a pending stop is announced once",
	(*) => _LNAF_WithOwner(_LNSR_PendingLogCase))





; ==================================================
; ==================================================
; ======= 4/ Failure reports and port access =======
; ==================================================
; ==================================================
_LNSR_ExceptionDetails() {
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
	_LNSR_ExceptionDetails)

_LNSR_ThrottleCase(State) {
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
	(*) => _LNAF_WithOwner(_LNSR_ThrottleCase))

_LNSR_CriticalReportCase(State) {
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
		Sleep(40)
		AssertEqual(1, _LNSR_CountLines(Lines, "Critical fault"),
			"the deferred report is written exactly once")
	}
}

Test("LLM nav event owner: a failure under Critical is logged after it",
	(*) => _LNAF_WithOwner(_LNSR_CriticalReportCase))

_LNSR_PortCase(State) {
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
	(*) => _LNAF_WithOwner(_LNSR_PortCase))

_LNSR_TimerCase(State) {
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
		Sleep(150)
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
	(*) => _LNAF_WithOwner(_LNSR_TimerCase))
