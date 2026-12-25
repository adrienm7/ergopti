; tests/unit/ai/nav_event_owner/test_start_publication.ahk

; ==============================================================================
; MODULE: LLM Navigation Owner — Start Publication
; DESCRIPTION:
; Which starts are admitted, what an acknowledged start publishes, and how a
; refused, invalidated or unpublishable start is rolled back.
; ==============================================================================

#Requires AutoHotkey v2.0





; ==================================================
; ==================================================
; ======= 1/ State of a freshly loaded owner =======
; ==================================================
; ==================================================
; Read while the script loads, before any test can start or stop the owner.
global _LNSP_AtLoad := _LNSP_LoadSnapshot()

_LNSP_LoadSnapshot() {
	global _LLM_NavEventOwnerNextStartTicket, _LLM_NavEventOwnerActiveStartTicket
	global _LLM_NavEventOwnerPort, _LLM_NavEventOwnerNextToken
	global _LLM_NavEventOwnerActiveProfileToken, _LLM_NavEventOwnerShutdownFenced
	global _LLM_NavEventOwnerClaimedReceipt, _LLM_NavEventOwnerWakeFn
	global _LLM_NavEventOwnerServiceFn, _LLM_NavEventOwnerServiceArmed
	global _LLM_NavEventOwnerModule, _LLM_NavEventOwnerCommittedPlan
	global _LLM_NavEventOwnerLifecycleResumePlan, _LLM_NavEventOwnerLifecycleResumePort
	global _LLM_NavEventOwnerRuntimeEpoch, _LLM_NavEventOwnerLastStartFailure
	global _LLM_NavEventOwnerLastQuarantineStopAttemptTick
	global _LLM_NavEventOwnerTerminalRouteOwner, _LLM_NavEventOwnerTerminalRouteGeneration
	global _LLM_NavEventOwnerTerminalRouteNextRecipe, _LLM_NavEventOwnerTerminalRouteNextLayout
	global _LLM_NavEventOwnerTerminalRouteUnknown, _LLM_NavEventOwnerTerminalRouteCoverage
	Raised := ""
	for Name, Ref in _LNAF_Fences()
		if %Ref%
			Raised .= Name . " "
	Zeroes := Map(
		"next start ticket", _LLM_NavEventOwnerNextStartTicket,
		"active start ticket", _LLM_NavEventOwnerActiveStartTicket,
		"port", _LLM_NavEventOwnerPort, "next token", _LLM_NavEventOwnerNextToken,
		"active profile token", _LLM_NavEventOwnerActiveProfileToken,
		"shutdown fence", _LLM_NavEventOwnerShutdownFenced,
		"claimed receipt", _LLM_NavEventOwnerClaimedReceipt,
		"wake callback", _LLM_NavEventOwnerWakeFn,
		"service callback", _LLM_NavEventOwnerServiceFn,
		"service timer", _LLM_NavEventOwnerServiceArmed,
		"module", _LLM_NavEventOwnerModule,
		"committed plan", _LLM_NavEventOwnerCommittedPlan,
		"resume plan", _LLM_NavEventOwnerLifecycleResumePlan,
		"resume port", _LLM_NavEventOwnerLifecycleResumePort,
		"runtime epoch", _LLM_NavEventOwnerRuntimeEpoch,
		"last quarantine attempt", _LLM_NavEventOwnerLastQuarantineStopAttemptTick,
		"route generation", _LLM_NavEventOwnerTerminalRouteGeneration,
		"next recipe", _LLM_NavEventOwnerTerminalRouteNextRecipe,
		"uncertain registration", _LLM_NavEventOwnerTerminalRouteUnknown)
	return {Raised: Raised, Zeroes: Zeroes,
		Failure: _LLM_NavEventOwnerLastStartFailure,
		RouteOwner: _LLM_NavEventOwnerTerminalRouteOwner,
		NextLayout: _LLM_NavEventOwnerTerminalRouteNextLayout,
		Coverage: _LLM_NavEventOwnerTerminalRouteCoverage}
}

_LNSP_LoadedOwnerIsIdle() {
	global _LNSP_AtLoad, LLM_NAV_EVENT_OWNER_PARKED_CYCLE_ROUTES
	AssertEqual("", _LNSP_AtLoad.Raised, "no lifecycle flag is raised by loading")
	for Name, Value in _LNSP_AtLoad.Zeroes {
		AssertTrue(Value is Integer, "a loaded owner has no " . Name)
		AssertEqual(0, Value, "a loaded owner has no " . Name)
	}
	AssertEqual("", _LNSP_AtLoad.Failure, "no start has failed yet")
	AssertEqual(A_ScriptHwnd, _LNSP_AtLoad.RouteOwner,
		"the script window owns the terminal routes")
	AssertEqual(1, _LNSP_AtLoad.NextLayout, "layout zero stays the unregistered one")
	Coverage := _LNSP_AtLoad.Coverage
	AssertEqual(6, Coverage.Count, "coverage states exactly six facts")
	for Name in ["generation", "layout_id", "registered", "cohort_complete",
		"transformed_output_enabled"]
		AssertEqual(0, Coverage[Name], "nothing is registered at load: " . Name)
	AssertEqual(1, Coverage["unconverted"].Length)
	AssertEqual("unregistered terminal route cohorts", Coverage["unconverted"][1])

	; NavPlanIsValid wants two distinct routes on extended scan code zero.
	AssertEqual(2, LLM_NAV_EVENT_OWNER_PARKED_CYCLE_ROUTES.Length)
	for Index, Modifiers in [15, 14] {
		Route := LLM_NAV_EVENT_OWNER_PARKED_CYCLE_ROUTES[Index]
		AssertEqual(3, Route.Count)
		AssertEqual(2, Route["axis"], "a parked route is a scan-code route")
		AssertEqual(256, Route["code"], "a parked route is extended scan code zero")
		AssertEqual(Modifiers, Route["modifiers"])
	}
}

Test("LLM nav event owner: loading the adapter starts nothing",
	_LNSP_LoadedOwnerIsIdle)





; ======================================================
; ======================================================
; ======= 2/ Start admission and acknowledgement =======
; ======================================================
; ======================================================
_LNSP_AdmissionCase(State) {
	Attempt(Allow, Name) {
		AssertEqual(false, LLM_NavEventOwner_EnsureStarted(State.Port, Allow),
			Name . ": a fenced start is refused")
		AssertEqual(0, State.StartCalls.Length,
			Name . ": a fenced start must not install the hook")
		AssertEqual(0, State.StopCalls, Name . ": a fenced start has nothing to undo")
	}
	_LNAF_EachFence(["suspended", "starting", "rollback", "stopping",
		"stop_pending", "recovery", "quiesced"], Attempt.Bind(false))
	_LNAF_EachFence(["suspended", "starting", "rollback", "stopping",
		"stop_pending"], Attempt.Bind(true))
}

Test("LLM nav event owner: every lifecycle fence refuses a start before the hook",
	(*) => _LNAF_WithoutOwner(_LNSP_AdmissionCase))

_LNSP_ReplayCase(State) {
	global _LLM_NavEventOwnerLifecycleQuiesced
	Started := 0
	Attempt(Name) {
		AssertEqual(true, LLM_NavEventOwner_EnsureStarted(State.Port, true),
			Name . ": the lifecycle replay may start under its own fence")
		Started += 1
		AssertEqual(Started, State.StartCalls.Length)
		AssertEqual(1, _LLM_NavEventOwnerServiceArmed)
		AssertTrue(LLM_NavEventOwner_Stop(false, true))
	}
	_LNAF_EachFence(["recovery", "quiesced"], Attempt)
	AssertEqual(2, Started)
}

Test("LLM nav event owner: a lifecycle replay starts under its own fence",
	(*) => _LNAF_WithoutOwner(_LNSP_ReplayCase))

_LNSP_PublicationCase(State) {
	global _LLM_NavEventOwnerNextStartTicket, _LLM_NavEventOwnerActiveStartTicket
	global _LLM_NavEventOwnerStarting, _LLM_NavEventOwnerStarted
	global _LLM_NavEventOwnerStartCancelled, _LLM_NavEventOwnerRuntimeEpoch
	global _LLM_NavEventOwnerLastStartFailure, _LLM_NavEventOwnerPort
	global _LLM_NavEventOwnerServiceArmed, _LLM_NavEventOwnerReportTimes
	global _LLM_NavEventOwnerQuarantined
	Seen := []
	State.Port["start"] := (Hwnd, WakeMessage) => (Seen.Push([Hwnd, WakeMessage,
		_LLM_NavEventOwnerStarting, _LLM_NavEventOwnerActiveStartTicket,
		_LLM_NavEventOwnerStartCancelled, _LLM_NavEventOwnerStarted]), 1)
	Ticket := _LLM_NavEventOwnerNextStartTicket
	Epoch := _LLM_NavEventOwnerRuntimeEpoch
	_LLM_NavEventOwnerStartCancelled := true
	_LLM_NavEventOwnerLastStartFailure := "an earlier failure"
	AssertEqual(true, LLM_NavEventOwner_EnsureStarted(State.Port),
		"an acknowledged start publishes the owner")
	AssertEqual(1, Seen.Length)
	Row := Seen[1]
	AssertEqual(A_ScriptHwnd, Row[1], "the hook wakes the script window")
	AssertEqual(0x8057, Row[2], "the hook wakes it with the message of the owner")
	AssertEqual(true, Row[3], "the start is announced while the hook installs")
	AssertEqual(Ticket + 1, Row[4], "each start owns the next ticket")
	AssertEqual(false, Row[5], "an earlier cancellation does not cancel this start")
	AssertEqual(false, Row[6], "nothing is published before the acknowledgement")
	AssertEqual(false, _LLM_NavEventOwnerStarting)
	AssertEqual(0, _LLM_NavEventOwnerActiveStartTicket)
	AssertEqual(Epoch + 1, _LLM_NavEventOwnerRuntimeEpoch, "a start is one new epoch")
	AssertEqual("", _LLM_NavEventOwnerLastStartFailure, "a success clears the failure")
	AssertEqual(false, _LLM_NavEventOwnerQuarantined, "a proved start is trusted")
	AssertEqual(true, _LLM_NavEventOwnerServiceArmed, "the receipt service runs")
	AssertEqual(0, _LLM_NavEventOwnerReportTimes.Count, "a clean start reports nothing")
	AssertEqual(1, State.BeginCalls.Length, "the current surface is published once")

	AssertEqual(true, LLM_NavEventOwner_EnsureStarted(Map("start", (*) => 1)),
		"a running owner is already started")
	AssertEqual(ObjPtr(State.Port), ObjPtr(_LLM_NavEventOwnerPort),
		"a running owner keeps its port")
	AssertEqual(1, Seen.Length)
	_LNAF_EachFence(["recovery", "quiesced", "suspended"], (Name) => AssertEqual(false,
		LLM_NavEventOwner_EnsureStarted(State.Port),
		Name . ": even a running owner is refused under a fence"))
}

Test("LLM nav event owner: an acknowledged start publishes one clean epoch",
	(*) => _LNAF_WithoutOwner(_LNSP_PublicationCase))

_LNSP_InstalledPortCase(State) {
	global _LLM_NavEventOwnerPort
	_LLM_NavEventOwnerPort := State.Port
	AssertEqual(true, LLM_NavEventOwner_EnsureStarted(),
		"a start without a port uses the installed one")
	AssertEqual(1, State.StartCalls.Length)
	AssertEqual(ObjPtr(State.Port), ObjPtr(_LLM_NavEventOwnerPort))
}

Test("LLM nav event owner: a start without a port keeps the installed one",
	(*) => _LNAF_WithoutOwner(_LNSP_InstalledPortCase))

_LNSP_TicketCase(State) {
	global _LLM_NavEventOwnerNextStartTicket
	for Before in [-1, -9, 0x7FFFFFFFFFFFFFFF] {
		_LLM_NavEventOwnerNextStartTicket := Before
		AssertTrue(LLM_NavEventOwner_EnsureStarted(State.Port))
		AssertEqual(1, _LLM_NavEventOwnerNextStartTicket,
			"a ticket that is not positive restarts at one")
		AssertTrue(LLM_NavEventOwner_Stop())
	}
	_LLM_NavEventOwnerNextStartTicket := 0
}

Test("LLM nav event owner: a start ticket stays positive when its counter wraps",
	(*) => _LNAF_WithoutOwner(_LNSP_TicketCase))

_LNSP_WakeCase(State) {
	SendWake() => DllCall("SendMessageW", "Ptr", A_ScriptHwnd,
		"UInt", 0x8057, "Ptr", 0, "Ptr", 0, "Ptr")
	SendWake()
	AssertEqual(0, State.PollCalls, "a stopped owner ignores its wake message")
	AssertTrue(LLM_NavEventOwner_EnsureStarted(State.Port))
	_LLM_NavEventOwnerSetServiceTimer(false)
	Before := State.PollCalls
	AssertEqual(0, SendWake(), "a handled wake message answers zero")
	AssertEqual(Before + 1, State.PollCalls, "a wake message polls the receipts once")
	AssertTrue(LLM_NavEventOwner_Stop())
	SendWake()
	AssertEqual(Before + 1, State.PollCalls, "a stopped owner no longer listens")
}

Test("LLM nav event owner: the wake message reaches the owner only while it runs",
	(*) => _LNAF_WithoutOwner(_LNSP_WakeCase))





; =================================================
; =================================================
; ======= 3/ Refused and invalidated starts =======
; =================================================
; =================================================
_LNSP_RefusalTable() {
	Refused := "Navigation event owner start was not acknowledged"
	Rows := [[Error("hook denied"), "Navigation event owner failed to start: hook denied"]]
	for Answer in _LNAF_NotAcks()
		Rows.Push([Answer, Refused])
	for Row in Rows
		_LNAF_WithoutOwner(_LNSP_RefusalCase.Bind(Row[1], Row[2]))
}

_LNSP_RefusalCase(Answer, Expected, State) {
	global _LLM_NavEventOwnerLastStartFailure, _LLM_NavEventOwnerStarted
	global _LLM_NavEventOwnerStarting, _LLM_NavEventOwnerStartRollbackPending
	global _LLM_NavEventOwnerQuarantined
	Calls := _LNAF_Answer(State, "start", Answer)
	AssertEqual(false, LLM_NavEventOwner_EnsureStarted(State.Port),
		"only the integer one acknowledges a start")
	AssertEqual(1, Calls.Length)
	AssertEqual(1, State.StopCalls, "a refused start is rolled back natively")
	AssertEqual(0, State.BeginCalls.Length, "a refused start publishes no surface")
	AssertEqual(Expected . ".", _LLM_NavEventOwnerLastStartFailure)
	AssertEqual(Expected, _LNAF_OnlyReport("the refusal is named"))
	AssertFalse(_LLM_NavEventOwnerStarted || _LLM_NavEventOwnerStarting
		|| _LLM_NavEventOwnerStartRollbackPending || _LLM_NavEventOwnerQuarantined,
		"an acknowledged rollback leaves an idle owner")
}

Test("LLM nav event owner: only the integer one acknowledges a start",
	_LNSP_RefusalTable)

_LNSP_Invalidate(Name) {
	global _LLM_NavEventOwnerRuntimeEpoch, _LLM_NavEventOwnerActiveStartTicket
	if Name == "epoch"
		_LLM_NavEventOwnerRuntimeEpoch += 1
	else if Name == "ticket"
		_LLM_NavEventOwnerActiveStartTicket += 1
	else if Name != ""
		_LNAF_Raise(Name)
	return 1
}

; ``Stage`` is the port call during which the other transition happens.
_LNSP_InvalidationCase(Stage, Name, Allow, Expected, State) {
	global _LLM_NavEventOwnerLastStartFailure, _LLM_NavEventOwnerRuntimeEpoch
	Label := Stage . "/" . Name . "/" . Allow
	State.Port[Stage] := (*) => _LNSP_Invalidate(Name)
	_LLM_NavEventOwnerLastStartFailure := "an earlier failure"
	try {
		AssertEqual(Expected, LLM_NavEventOwner_EnsureStarted(State.Port, Allow),
			Label . ": outcome of a start another transition crossed")
		if Expected
			return
		AssertEqual("an earlier failure", _LLM_NavEventOwnerLastStartFailure,
			Label . ": an invalidated start is no start failure")
		_LNAF_AssertReported("Navigation event owner startup was invalidated",
			Label . ": the invalidation is named")
		AssertEqual(Stage == "start" ? 0 : 1, State.BeginCalls.Length,
			Label . ": an invalidated acknowledgement publishes no surface")
	} finally {
		_LNAF_LowerAll()
		LLM_NavEventOwner_Stop(false, true)
		_LNAF_ClearReports()
	}
}

_LNSP_InvalidationTable() {
	for Stage in ["start", "commit_swap"] {
		for Name in ["suspended", "!starting", "ticket", "cancelled", "rollback",
			"stopping", "stop_pending", "recovery", "quiesced", "epoch"] {
			_LNAF_WithoutOwner(_LNSP_InvalidationCase.Bind(Stage, Name, false, false))
			OwnFence := Name == "recovery" || Name == "quiesced"
			_LNAF_WithoutOwner(_LNSP_InvalidationCase.Bind(Stage, Name, true, OwnFence))
		}
	}
}

Test("LLM nav event owner: a transition that crosses a start invalidates it",
	_LNSP_InvalidationTable)

_LNSP_PublicationFailure(Prepare, Expected, State) {
	global _LLM_NavEventOwnerLastStartFailure, _LLM_NavEventOwnerStarted
	Prepare.Call(State)
	AssertEqual(false, LLM_NavEventOwner_EnsureStarted(State.Port),
		"a start that cannot publish its surfaces fails")
	Detail := "Navigation event owner startup publication failed: " . Expected
	AssertEqual(Detail . ".", _LLM_NavEventOwnerLastStartFailure)
	_LNAF_AssertReported(Detail, "the failed publication is named")
	AssertEqual(1, State.StopCalls, "the acknowledged hook is rolled back once")
	AssertEqual(false, _LLM_NavEventOwnerStarted)
}

; A native profile owner without its menu cannot be published again.
_LNSP_LoseProfileMenu(State) {
	global _LLM_Menu, _LLM_Menu_ProfileHotkeyOwner
	_LLM_Menu := 0
	_LLM_Menu_ProfileHotkeyOwner := Map("native", true)
}

_LNSP_PublicationFailures() {
	global _LLM_Menu, _LLM_Menu_ProfileHotkeyOwner
	_LNAF_WithoutOwner(_LNSP_PublicationFailure.Bind(
		(State) => State.BeginMode := "refuse",
		"Navigation owner rejected the current surface"))
	SavedMenu := _LLM_Menu
	SavedOwner := _LLM_Menu_ProfileHotkeyOwner
	try {
		_LNAF_WithoutOwner(_LNSP_PublicationFailure.Bind(_LNSP_LoseProfileMenu,
			"Navigation owner rejected the current profile surface"))
	} finally {
		_LLM_Menu := SavedMenu
		_LLM_Menu_ProfileHotkeyOwner := SavedOwner
	}
}

Test("LLM nav event owner: a start that cannot publish its surfaces is rolled back",
	_LNSP_PublicationFailures)

_LNSP_WithdrawnEpochCase(State) {
	global _LLM_NavEventOwnerLastStartFailure
	Loader := _LLM_NavEventOwnerNativeEnsureLoaded
	State.Port["start"] := (*) => (Loader.DefineProp("Call", {Call: (*) => 0}), 1)
	try AssertEqual(false, LLM_NavEventOwner_EnsureStarted(State.Port),
		"a start whose native loader was replaced cannot publish")
	finally Loader.DeleteProp("Call")
	AssertEqual("Navigation event owner startup publication failed: "
		. "The original start epoch owner was withdrawn..",
		_LLM_NavEventOwnerLastStartFailure)
	AssertEqual(0, State.StopCalls, "a replaced loader cannot prove a native stop")
}

Test("LLM nav event owner: a replaced native loader cannot publish a start",
	(*) => _LNAF_WithoutOwner(_LNSP_WithdrawnEpochCase))





; ===========================
; ===========================
; ======= 4/ Rollback =======
; ===========================
; ===========================
_LNSP_RefusedRollbackCase(State) {
	global _LLM_NavEventOwnerStarted, _LLM_NavEventOwnerQuarantined
	global _LLM_NavEventOwnerStarting, _LLM_NavEventOwnerStartRollbackPending
	global _LLM_NavEventOwnerActiveStartTicket, _LLM_NavEventOwnerServiceArmed
	global _LLM_NavEventOwnerServiceFn, _LLM_NavEventOwnerStartCancelled
	State.StartMode := "refuse"
	State.StopMode := "refuse"
	AssertEqual(false, LLM_NavEventOwner_EnsureStarted(State.Port))
	try {
		AssertEqual(true, _LLM_NavEventOwnerStartRollbackPending,
			"an unproved rollback stays owed")
		AssertEqual(true, _LLM_NavEventOwnerStarted, "the hook may still be there")
		AssertEqual(true, _LLM_NavEventOwnerQuarantined, "and it is no longer trusted")
		AssertEqual(false, _LLM_NavEventOwnerStarting)
		AssertEqual(false, _LLM_NavEventOwnerStartCancelled, "nothing cancelled this start")
		AssertEqual(0, _LLM_NavEventOwnerActiveStartTicket)
		AssertEqual(true, _LLM_NavEventOwnerServiceArmed,
			"the service that retries the rollback runs")
		SetTimer(_LLM_NavEventOwnerServiceFn, 0)
		Before := State.StopCalls
		DllCall("SendMessageW", "Ptr", A_ScriptHwnd, "UInt", 0x8057,
			"Ptr", 0, "Ptr", 0, "Ptr")
		AssertEqual(Before + 1, State.StopCalls, "a wake message retries the rollback")
		State.StopMode := "accept"
		_LLM_NavEventOwnerService()
		AssertFalse(_LLM_NavEventOwnerStartRollbackPending || _LLM_NavEventOwnerStarted
			|| _LLM_NavEventOwnerQuarantined, "the acknowledged retry ends the debt")
	} finally {
		if IsObject(_LLM_NavEventOwnerServiceFn)
			SetTimer(_LLM_NavEventOwnerServiceFn, 0)
	}
}

Test("LLM nav event owner: an unproved start rollback is retried by the service",
	(*) => _LNAF_WithoutOwner(_LNSP_RefusedRollbackCase))

_LNSP_IntentCase(Allow, State) {
	global _LLM_NavEventOwnerLifecycleResumePlan, _LLM_NavEventOwnerLifecycleResumePort
	Plan := _LNEO_Plan()
	_LLM_NavEventOwnerLifecycleResumePlan := Plan
	_LLM_NavEventOwnerLifecycleResumePort := State.Port
	State.StartMode := "refuse"
	AssertFalse(LLM_NavEventOwner_EnsureStarted(State.Port, Allow))
	if Allow {
		AssertEqual(ObjPtr(Plan), ObjPtr(_LLM_NavEventOwnerLifecycleResumePlan),
			"a failed replay keeps the exact plan to retry")
		AssertEqual(ObjPtr(State.Port), ObjPtr(_LLM_NavEventOwnerLifecycleResumePort))
	} else {
		AssertEqual(0, _LLM_NavEventOwnerLifecycleResumePlan,
			"an ordinary failed start leaves no plan to replay")
		AssertEqual(0, _LLM_NavEventOwnerLifecycleResumePort)
	}
}

_LNSP_IntentTable() {
	for Allow in [true, false]
		_LNAF_WithoutOwner(_LNSP_IntentCase.Bind(Allow))
}

Test("LLM nav event owner: only a failed replay keeps its resume plan",
	_LNSP_IntentTable)

_LNSP_StaleRollbackCase(State) {
	global _LLM_NavEventOwnerStarting, _LLM_NavEventOwnerActiveStartTicket
	global _LLM_NavEventOwnerStartCancelled, _LLM_NavEventOwnerWakeFn
	global _LLM_NavEventOwnerServiceFn, _LLM_NavEventOwnerStartRollbackPending
	Wake := (*) => 0
	Service := (*) => 0
	_LLM_NavEventOwnerWakeFn := Wake
	_LLM_NavEventOwnerServiceFn := Service
	_LLM_NavEventOwnerStarting := true
	_LLM_NavEventOwnerActiveStartTicket := 8
	try {
		AssertEqual(false, _LLM_NavEventOwnerRollbackStart(7, "Stale start."))
		AssertEqual(8, _LLM_NavEventOwnerActiveStartTicket,
			"a stale rollback cannot end the start that replaced it")
		AssertEqual(true, _LLM_NavEventOwnerStarting)
		AssertEqual(true, _LLM_NavEventOwnerStartCancelled,
			"its stop cancels the start in flight")
		AssertEqual(true, _LLM_NavEventOwnerStartRollbackPending)
		AssertEqual(ObjPtr(Wake), ObjPtr(_LLM_NavEventOwnerWakeFn),
			"a rollback keeps the callbacks already connected")
		AssertEqual(ObjPtr(Service), ObjPtr(_LLM_NavEventOwnerServiceFn))
		AssertEqual("Stale start", _LNAF_OnlyReport("the rollback names its failure"))
	} finally {
		_LLM_NavEventOwnerSetServiceTimer(false)
		OnMessage(0x8057, Wake, 0)
	}
}

Test("LLM nav event owner: a stale rollback leaves the newer start in place",
	(*) => _LNAF_WithoutOwner(_LNSP_StaleRollbackCase))
