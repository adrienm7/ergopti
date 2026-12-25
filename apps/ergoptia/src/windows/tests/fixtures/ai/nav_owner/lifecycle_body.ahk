; tests/fixtures/ai/nav_owner/lifecycle_body.ahk

; ==============================================================================
; MODULE: Navigation Owner Lifecycle Child
; DESCRIPTION:
; Runs the shipped navigation owner over recorded timers, messages and a port:
; what it holds before anything starts, what a start arms, what a refused start
; leaves, and what a stop takes away.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include %A_LineFile%\..\library_standins.ahk
#Include %A_LineFile%\..\layout_standins.ahk
; Read while the script loads, before any case.
global _LNGC_Rest := _LNGC_State()





; ========================
; ========================
; ======= 1/ State =======
; ========================
; ========================
; The owner's flags that are raised, by name, then its counters and what it holds.
_LNGC_State() {
	Raised := ""
	for Name in ["Started", "Quarantined", "Starting", "StartCancelled", "StartRollbackPending", "Stopping", "StopPending",
			"PendingStopRecovery", "LifecycleQuiesced", "LifecycleResuming", "ProfileEffectActive", "ShutdownFenced",
			"DrainActive", "ServiceArmed", "TerminalRouteRefreshing"]
		if _LLM_NavEventOwner%Name%
			Raised .= Name . " "
	Counts := ""
	for Name in ["NextStartTicket", "ActiveStartTicket", "NextToken", "ActiveProfileToken", "RuntimeEpoch", "Module",
			"LastQuarantineStopAttemptTick", "TerminalRouteGeneration", "TerminalRouteNextRecipe", "TerminalRouteNextLayout"]
		Counts .= _LLM_NavEventOwner%Name% . " "
	Held := ""
	for Name in ["Port", "ClaimedReceipt", "WakeFn", "ServiceFn", "CommittedPlan", "LifecycleResumePlan",
			"LifecycleResumePort", "TerminalRouteUnknown"]
		Held .= IsObject(_LLM_NavEventOwner%Name%) ? Name . " " : _LLM_NavEventOwner%Name%
	Sizes := ""
	for Name in ["Records", "ProfileOwners", "PendingRepaints", "RepaintFailures", "ProfileFailures", "Exports", "PreparedPlans",
			"ReportTimes", "TerminalRouteRecipes", "TerminalRouteModels"]
		Sizes .= _LLM_NavEventOwner%Name%.Count
	return Raised . "| " . Counts . "| " . Held . " | " . Sizes
}

_LNGC_AtRest() {
	_LOCH_Equal("| 0 0 0 0 0 0 0 0 0 1 | 00000000 | 0000000000", _LNGC_Rest, "nothing is started, held or counted")
	_LOCH_Equal("", _LLM_NavEventOwnerLastStartFailure)
	_LOCH_Equal(0x8057, _LLM_NavEventOwnerWakeMessage, "a private message wakes the drain")
	_LOCH_Equal(A_ScriptHwnd, _LLM_NavEventOwnerTerminalRouteOwner)
	_LOCH_Equal("1 1000 3 3", LLM_NAV_EVENT_OWNER_INPUT_LEVEL . " " . LLM_NAV_EVENT_OWNER_QUARANTINE_RETRY_MS . " "
		. LLM_NAV_EVENT_OWNER_REPAINT_MAX_ATTEMPTS . " " . LLM_NAV_EVENT_OWNER_PROFILE_MAX_ATTEMPTS)
	Parked := LLM_NAV_EVENT_OWNER_PARKED_CYCLE_ROUTES
	_LOCH_Equal(2, Parked.Length, "one route up and one down")
	for Index, Modifiers in [15, 14] {
		_LOCH_Equal(3, Parked[Index].Count)
		_LOCH_Equal(2, Parked[Index]["axis"], "a scan code"), _LOCH_Equal(256, Parked[Index]["code"], "no key makes extended zero")
		_LOCH_Equal(Modifiers, Parked[Index]["modifiers"], "the two stay distinct")
	}
	Coverage := LLM_NavEventOwner_TerminalRouteCoverage()
	_LOCH_Equal(6, Coverage.Count)
	for Name in ["generation", "layout_id", "registered", "cohort_complete", "transformed_output_enabled"]
		_LOCH_Equal(0, Coverage[Name], Name)
	_LOCH_Equal(1, Coverage["unconverted"].Length)
	_LOCH_Equal("unregistered terminal route cohorts", Coverage["unconverted"][1])
}
_LOCH_Case("rest", _LNGC_AtRest)

_LNGC_Reported() {
	global _LNLB_Hooks := [], _LLM_NavEventOwnerReportTimes := Map()
	_LLM_NavEventOwnerReport("first."), _LLM_NavEventOwnerReport("first"), _LLM_NavEventOwnerReport("second")
	_LOCH_Equal("first. | second.", _LNGC_Told(), "one text is told once")
	for Age, Text in Map(59000, "", 60000, "first.") {
		_LLM_NavEventOwnerReportTimes["first"] := (A_TickCount - Age) & 0xFFFFFFFF
		_LLM_NavEventOwnerReport("first")
		_LOCH_Equal(Text, _LNGC_Told(), "after " . Age . " ms")
	}
	_LNLB_AssertHooks("an interruptible thread logs at once")
	_LNLB_Critical(() => _LLM_NavEventOwnerReport("later"))
	_LOCH_Equal("", _LNGC_Told(), "an uninterruptible thread does not log")
	Armed := _LNLB_Hooks[1]
	_LOCH_Equal(-1, Armed[3], "it logs as soon as it can")
	Armed[2].Call()
	_LOCH_Equal("later.", _LNGC_Told())
}
; The errors told since the last question, whatever the owner remembers of them.
_LNGC_Told() {
	Text := ""
	for Line in _LNLB.Journal
		if SubStr(Line, 1, 6) == "error "
			Text .= (Text == "" ? "" : " | ") . SubStr(Line, StrLen("error Keyboard arbiter failure: ") + 1)
	_LNLB.Journal := []
	return Text
}
_LOCH_Case("reported", _LNGC_Reported)





; =================================
; =================================
; ======= 2/ Start and stop =======
; =================================
; =================================
; A port whose start and stop answer ``Start`` and ``Stop``, and note their call.
_LNGC_Port(Start, Stop := 1) {
	return Map("start", (Args*) => (_LOCH_Note("start " . (Args[1] == A_ScriptHwnd) . " " . Args[2]), Start),
		"stop", (*) => (_LOCH_Note("stop"), Stop), "begin_swap", (*) => 1, "commit_swap", (*) => 1)
}

; The steps since the last question, without the counters a stop writes in the log.
_LNGC_Take() => RTrim(StrReplace(_LOCH_Take(), "ErgoptiNav_GetHookOrderStats | ErgoptiNav_GetKeyLedgerHealth"), " |")

global _LNGC_HEARD := ["message", 0x8057, _LLM_NavEventOwnerOnWake, 1]
global _LNGC_ARMED := ["timer", _LLM_NavEventOwnerService, "adapters/nav_event_owner_service_poll_ms"]
global _LNGC_DISARMED := ["timer", _LLM_NavEventOwnerService, 0]
global _LNGC_UNHEARD := ["message", 0x8057, _LLM_NavEventOwnerOnWake, 0]

_LNGC_Service() {
	global _LNLB_Hooks := [], _LLM_NavEventOwnerServiceArmed, _LLM_NavEventOwnerServiceFn
	_LLM_NavEventOwnerServiceArmed := true
	_LOCH_Equal(false, _LLM_NavEventOwnerSetServiceTimer(true), "no service to arm")
	_LOCH_Equal(false, _LLM_NavEventOwnerServiceArmed)
	_LOCH_Equal(true, _LLM_NavEventOwnerSetServiceTimer(false), "nothing to disarm")
	_LNLB_AssertHooks("without a service")
	_LLM_NavEventOwnerServiceFn := _LLM_NavEventOwnerService
	_LOCH_Equal(true, _LLM_NavEventOwnerSetServiceTimer(true))
	_LOCH_Equal(true, _LLM_NavEventOwnerServiceArmed)
	_LOCH_Equal(true, _LLM_NavEventOwnerSetServiceTimer(false))
	_LOCH_Equal(false, _LLM_NavEventOwnerServiceArmed)
	_LNLB_AssertHooks("armed then disarmed", _LNGC_ARMED, _LNGC_DISARMED)
	_LLM_NavEventOwnerServiceFn := 0
}
_LOCH_Case("service", _LNGC_Service)

_LNGC_Started() {
	global _LNLB_Hooks := [], _LLM_NavEventOwnerQuarantined
	_LNLB_Loader(), _LOCH_Take()
	_LLM_NavEventOwnerQuarantined := true
	_LOCH_Equal(true, LLM_NavEventOwner_EnsureStarted(_LNGC_Port(1)), "started: " . _LLM_NavEventOwnerLastStartFailure)
	_LOCH_Equal("start 1 32855", _LNGC_Take())
	_LNLB_AssertHooks("a start listens then serves", _LNGC_HEARD, _LNGC_ARMED)
	Running := "Started ServiceArmed | 1 0 0 0 1 77 0 0 0 1 | Port 0WakeFn ServiceFn 0000 | "
	_LOCH_Equal(Running, SubStr(_LNGC_State(), 1, StrLen(Running)))
	_LOCH_Equal(true, LLM_NavEventOwner_EnsureStarted(), "a started owner is not started again")
	_LOCH_Equal("", _LNGC_Take())
	_LOCH_Equal(true, LLM_NavEventOwner_Stop())
	_LOCH_Equal("stop", _LNGC_Take())
	_LNLB_AssertHooks("a stop takes both away", _LNGC_DISARMED, _LNGC_UNHEARD)
	Stopped := "| 1 0 0 0 2 77 0 0 0 1 | 00000000 | 00000"
	_LOCH_Equal(Stopped, SubStr(_LNGC_State(), 1, StrLen(Stopped)))
}
_LOCH_Case("started", _LNGC_Started)

_LNGC_Refused() {
	global _LNLB_Hooks := [], _LLM_NavEventOwnerReportTimes := Map()
	_LNLB.Journal := []
	for Status in [0, "1", 2] {
		_LOCH_Equal(false, LLM_NavEventOwner_EnsureStarted(_LNGC_Port(Status)))
		_LOCH_Equal("start 1 32855 | stop", _LNGC_Take(), "an unproved start is stopped")
		_LOCH_Equal("Navigation event owner start was not acknowledged.", _LLM_NavEventOwnerLastStartFailure)
		_LNLB_AssertHooks("nothing is left armed", _LNGC_DISARMED, _LNGC_UNHEARD)
	}
	_LOCH_Equal("Navigation event owner start was not acknowledged.", _LNGC_Told())
	; A refused stop keeps the service, which asks for it again.
	_LOCH_Equal(false, LLM_NavEventOwner_EnsureStarted(_LNGC_Port(0, 0)))
	_LNLB_AssertHooks("the service stays", _LNGC_HEARD, _LNGC_ARMED)
	Quarantined := "Started Quarantined StartRollbackPending ServiceArmed | "
	_LOCH_Equal(Quarantined, SubStr(_LNGC_State(), 1, StrLen(Quarantined)))
	_LOCH_Equal(0, _LLM_NavEventOwnerActiveStartTicket)
	_LNGC_Take(), _LNGC_Told()
	_LLM_NavEventOwnerPort["stop"] := (*) => 1
	_LOCH_Equal(true, _LLM_NavEventOwnerRecoverStartRollback())
	_LNLB_AssertHooks("the later stop", _LNGC_DISARMED, _LNGC_UNHEARD)
	_LOCH_Equal("| ", SubStr(_LNGC_State(), 1, 2), "no flag is left")
}
_LOCH_Case("refused", _LNGC_Refused)

; What happens while the native start runs decides whether it is published.
_LNGC_Invalidated() {
	global _LNLB_Hooks := [], _LLM_NavEventOwnerReportTimes
	Change := 0, Port := _LNGC_Port(1)
	Port["start"] := (*) => (Change.Call(), 1)
	for Name in ["StartRollbackPending", "Stopping", "StopPending", "PendingStopRecovery", "LifecycleQuiesced", "StartCancelled"]
		Refuse(Name, true)
	Refuse("Starting", false), Refuse("ActiveStartTicket", 99), Refuse("RuntimeEpoch", 77)
	Refuse(Name, Value) {
		_LNGC_Told()
		Change := _LNGC_Set.Bind(Name, Value)
		_LLM_NavEventOwnerReportTimes := Map()
		_LOCH_Equal(false, LLM_NavEventOwner_EnsureStarted(Port), Name)
		_LOCH_Equal("Navigation event owner startup was invalidated.", _LNGC_Told(), Name)
		for Hook in _LNLB_Hooks
			_LOCH_Equal(false, Hook[1] == "message" && Hook[4] == 1 && _LLM_NavEventOwnerStarted == false, Name . " is not listened to")
		_LNLB_Hooks := []
		_LNGC_Reset()
	}
}
_LNGC_Set(Name, Value) {
	global
	_LLM_NavEventOwner%Name% := Value
}
_LNGC_Reset() {
	for Name in ["Started", "Quarantined", "Starting", "StartCancelled", "StartRollbackPending", "Stopping", "StopPending",
			"PendingStopRecovery", "LifecycleQuiesced", "ServiceArmed"]
		_LNGC_Set(Name, false)
	for Name in ["ActiveStartTicket", "RuntimeEpoch", "Port", "WakeFn", "ServiceFn"]
		_LNGC_Set(Name, 0)
	_LNGC_Take()
}
_LOCH_Case("invalidated", _LNGC_Invalidated)

_LNGC_Quarantined() {
	global _LNLB_Hooks := []
	_LNGC_Reset()
	LLM_NavEventOwner_EnsureStarted(_LNGC_Port(1)), _LNGC_Take(), _LNLB_Hooks := []
	_LNLB_Critical(() => _LOCH_Equal(false, _LLM_NavEventOwnerQuarantine("lost")))
	_LOCH_Equal("", _LNGC_Take(), "an uninterruptible thread does not join the hook")
	_LOCH_Equal("Quarantined", RTrim(SubStr(_LNGC_State(), 1, 12)))
	_LOCH_Equal(_LLM_NavEventOwnerQuarantineNow, _LNLB_Hooks[2][2])
	_LOCH_Equal(-1, _LNLB_Hooks[2][3], "the stop comes as soon as it can")
	_LNLB_Hooks[2][2].Call(), _LNLB_Hooks := []
	_LOCH_Equal("stop", _LNGC_Take())
	_LOCH_Equal("| ", SubStr(_LNGC_State(), 1, 2), "a stopped owner is no longer quarantined")
	_LOCH_Equal(true, _LLM_NavEventOwnerQuarantineNow(), "nothing to stop")
	_LOCH_Equal("", _LNGC_Take())
}
_LOCH_Case("quarantined", _LNGC_Quarantined)

; Everything a start or a drain may leave raised, held or counted.
_LNGC_Fill() {
	for Name in ["Started", "Quarantined", "Starting", "StartCancelled", "StartRollbackPending", "StopPending",
			"ProfileEffectActive", "ShutdownFenced", "ServiceArmed"]
		_LNGC_Set(Name, true)
	for Name in ["ActiveStartTicket", "ActiveProfileToken", "LastQuarantineStopAttemptTick"]
		_LNGC_Set(Name, 7)
	for Name in ["Records", "ProfileOwners", "PendingRepaints", "RepaintFailures", "ProfileFailures", "PreparedPlans"]
		_LNGC_Set(Name, Map(1, 1))
	for Name in ["ClaimedReceipt", "CommittedPlan"]
		_LNGC_Set(Name, Map())
	return 1
}

_LNGC_Cleared() {
	global _LNLB_Hooks := []
	Port := Map("stop", (*) => _LNGC_Fill()), Plan := ["plan"], Kept := Map()
	for Row in [[[], false, false], [[true], false, true], [[], true, true], [[true, true], true, false], [[false, true], false, false]] {
		_LNGC_Set("Port", Port), _LNGC_Set("RuntimeEpoch", 4), _LNGC_Set("NextStartTicket", 0)
		_LNGC_Set("LifecycleResumePlan", Plan), _LNGC_Set("LifecycleResumePort", Kept), _LNGC_Set("LifecycleQuiesced", Row[2])
		_LOCH_Equal(true, LLM_NavEventOwner_Stop(Row[1]*))
		Expected := (Row[2] && Row[3] ? "LifecycleQuiesced " : "") . "| 0 0 0 0 5 77 0 0 0 1 | "
			. (Row[3] ? "00000LifecycleResumePlan LifecycleResumePort 0" : "00000000") . " | 00000"
		_LOCH_Equal(Expected, SubStr(_LNGC_State(), 1, StrLen(Expected)), "row " . A_Index)
		_LOCH_Equal(0, _LLM_NavEventOwnerPreparedPlans.Count, "no plan is left prepared")
	}
	_LNGC_Set("LifecycleResumePlan", 0), _LNGC_Set("LifecycleResumePort", 0), _LNGC_Set("LifecycleQuiesced", false)
	_LNGC_Take()
}
_LOCH_Case("cleared", _LNGC_Cleared)

_LNGC_RolledBack() {
	global _LNLB_Hooks := []
	Flags := () => SubStr(_LNGC_State(), 1, InStr(_LNGC_State(), "|") - 1)
	for Ticket, Left in Map(5, "", 6, "Starting StartCancelled ") {
		_LNGC_Reset()
		_LNGC_Set("Port", Map("stop", (*) => 0)), _LNGC_Set("Starting", true), _LNGC_Set("StartCancelled", true)
		_LNGC_Set("ActiveStartTicket", 5)
		_LOCH_Equal(false, _LLM_NavEventOwnerRollbackStart(Ticket, "lost"))
		_LOCH_Equal("Started Quarantined " . Left . "StartRollbackPending ServiceArmed ", Flags(), "ticket " . Ticket . ": a start that still runs is cancelled")
		_LOCH_Equal(Left == "" ? 0 : 5, _LLM_NavEventOwnerActiveStartTicket, "only its own start is ended")
	}
	for Preserve, Kept in Map(0, 0, 1, 1) {
		_LNGC_Reset()
		_LNGC_Set("Port", Map("stop", (*) => 1)), _LNGC_Set("LifecycleResumePlan", ["plan"])
		_LLM_NavEventOwnerRollbackStart(1, "lost", (Preserve ? [true] : [])*)
		_LOCH_Equal(Kept, IsObject(_LLM_NavEventOwnerLifecycleResumePlan), "the plan to resume")
	}
	_LNGC_Set("LifecycleResumePlan", 0), _LNGC_Reset()
}
_LOCH_Case("rolledback", _LNGC_RolledBack)

; A port that changes the owner when its stop is looked up.
class _LNGC_Changing extends Map {
	Get(Name, Fallback := 0) {
		if Name == "stop"
			this.Hook.Call()
		return super.Get(Name, Fallback)
	}
}
_LNGC_Withdrawn() {
	global _LNLB_Hooks := []
	for Target in [_LLM_NavEventOwnerNativeRequireOk, _LLM_NavEventOwnerNativeStop]
		for Custom in [true, false] {
			_LNGC_Reset()
			Port := _LNGC_Changing(), Called := []
			if Custom
				Port["stop"] := _LNGC_StopNoted
			Port.Hook := _LNGC_Replace.Bind(Target, Called)
			_LNGC_Set("Port", Port)
			_LOCH_Equal(false, LLM_NavEventOwner_Stop(), Target.Name . " custom " . Custom)
			Target.DeleteProp("Call")
			_LOCH_Equal(0, Called.Length, "a withdrawn helper does not run")
			_LOCH_Equal("", _LNGC_Take(), "nothing is stopped")
			_LOCH_Equal(false, _LLM_NavEventOwnerStopping, "a later stop may try again")
		}
	_LNGC_Reset()
	_LOCH_Equal(true, LLM_NavEventOwner_Stop())
}
_LNGC_StopNoted(*) {
	_LOCH_Note("stop")
	return 1
}
_LNGC_Replace(Target, Called, *) => Target.DefineProp("Call", {Call: (*) => (Called.Push(1), 1)})
_LOCH_Case("withdrawn", _LNGC_Withdrawn)





; ========================
; ========================
; ======= 3/ Plans =======
; ========================
; ========================
; A running owner whose plan 4 is committed by ``Commit``.
_LNGC_Planned(Commit) {
	Port := _LNGC_Port(1)
	Port["prepare_plan"] := (*) => 4, Port["commit_plan"] := Commit, Port["suspend"] := (*) => 1
	_LNGC_Reset()
	_LNGC_Set("LifecycleResumePlan", 0), _LNGC_Set("LifecycleResumePort", 0)
	return Port
}

; Another transition takes the intent while the plan is being committed.
_LNGC_Taken(Status, *) {
	_LNGC_Set("LifecycleResumePlan", ["other"]), _LNGC_Set("LifecycleResumePort", Map())
	return Status
}

_LNGC_Replayed() {
	global _LNLB_Hooks := []
	Plan := ["plan"], Seen := 0, Port := _LNGC_Planned((*) => (Seen := _LLM_NavEventOwnerLifecycleResumePort, 1))
	_LOCH_Equal(true, _LLM_NavEventOwnerRestartLifecyclePlan(Plan, Port))
	_LOCH_Equal(true, Seen == Port, "the intent is published before the plan is committed")
	_LOCH_Equal("0 0", _LLM_NavEventOwnerLifecycleResumePlan . " " . _LLM_NavEventOwnerLifecycleResumePort, "a proved replay owes nothing")
	_LOCH_Equal(true, _LLM_NavEventOwnerCommittedPlan == Plan)
	for Status in [1, 0] {
		Port := _LNGC_Planned(_LNGC_Taken.Bind(Status))
		_LOCH_Equal(false, _LLM_NavEventOwnerRestartLifecyclePlan(Plan, Port), "status " . Status)
		_LOCH_Equal(true, _LLM_NavEventOwnerLifecycleResumePlan == Plan, "its plan is owed again")
		_LOCH_Equal(true, _LLM_NavEventOwnerLifecycleResumePort == Port, "with its port")
		_LOCH_Equal(false, _LLM_NavEventOwnerStarted, "no unproved hook keeps running")
	}
	_LNGC_Planned(0)
}
_LOCH_Case("replayed", _LNGC_Replayed)

_LNGC_Committed() {
	global _LNLB_Hooks := []
	for Resuming, Committed in Map(0, false, 1, true) {
		Port := _LNGC_Planned((*) => 1)
		Generation := LLM_NavEventOwner_PreparePlan(["plan"], Port)
		_LNGC_Set("LifecycleQuiesced", true)
		_LOCH_Equal(Committed, LLM_NavEventOwner_CommitPlan(Generation, (Resuming ? [true] : [])*), "only a resume commits under a pause")
	}
	_LNGC_Planned(0)
}
_LOCH_Case("committed", _LNGC_Committed)

; A start that answers while the owner is no longer the started one prepares nothing.
_LNGC_Unstarted() {
	Port := _LNGC_Planned((*) => 1)
	Port["prepare_plan"] := (*) => (_LOCH_Note("prepare"), 4)
	_LNGC_Set("Port", Port)
	_LNLB_Replaced(LLM_NavEventOwner_EnsureStarted, () => (
		_LOCH_Equal(0, LLM_NavEventOwner_PreparePlan(["plan"], Port), "no plan"),
		_LOCH_Equal(0, _LNGC_BeginProfiles(Port), "no profile swap")))
	_LOCH_Equal("", _LNGC_Take(), "neither reaches the hook")
	_LNGC_Planned(0)
}
_LOCH_Case("unstarted", _LNGC_Unstarted)

; A pause lands while the plan is committed, and the hook cannot be stopped.
_LNGC_Paused() {
	global _LNLB_Hooks := []
	Stop := LLM_NavEventOwner_Stop
	for Boundary, Suspended in Map(1, true, 0, false) {
		Port := _LNGC_Planned((*) => (Suspend(1), 1))
		Port["suspend"] := _LNGC_Answer.Bind(Boundary), Port["stop"] := (*) => 0
		Generation := LLM_NavEventOwner_PreparePlan(["plan"], Port)
		_LNLB_Hooks := []
		Stop.DefineProp("Call", {Call: _LNGC_Lost})
		_LOCH_Equal(false, LLM_NavEventOwner_CommitPlan(Generation))
		Paused := A_IsSuspended
		Suspend(0)
		_LOCH_Equal(Suspended, Paused == 1, "boundary " . Boundary)
		_LOCH_Equal(true, _LLM_NavEventOwnerLifecycleQuiesced)
		_LOCH_Equal(true, _LLM_NavEventOwnerLifecycleResumePlan is Array, "the acknowledged plan is owed")
		_LOCH_Equal(true, _LLM_NavEventOwnerLifecycleResumePort == Port)
		_LOCH_Equal(!Suspended, _LLM_NavEventOwnerQuarantined != 0, "an unproved boundary is quarantined")
		_LOCH_Equal(!Suspended, _LLM_NavEventOwnerServiceArmed != 0, "a safe one needs no service")
	}
	_LNGC_Planned(0)
}
_LNGC_Answer(Value, *) => Value
; Raises once: the next stop is the shipped one.
_LNGC_Lost(Stop, *) {
	Stop.DeleteProp("Call")
	throw Error("the hook is lost")
}
_LOCH_Case("paused", _LNGC_Paused)

; A profile swap over nine keys, whose begin answers ``Mask`` as the pending keys.
_LNGC_BeginProfiles(Port, Mask := 0) {
	Plan := []
	Loop 9
		Plan.Push(Map("profile_idx", A_Index, "physical_id", "key" . A_Index))
	Port["begin_profile_swap"] := (Args*) => (_LOCH_Note("begin " . Args[1] . " " . Args[3] . " " . Args[4]), Map("ticket", 5, "pending_mask", Mask))
	Port["abort_profile_swap"] := (Ticket) => (_LOCH_Note("abort " . Ticket), 1)
	return LLM_NavEventOwner_BeginProfileSwap(Plan, ["a", "b"], 1, ["a", "b"], Port)
}

_LNGC_Profiled() {
	global _LNLB_Hooks := [], _LLM_NavEventOwnerReportTimes
	Port := _LNGC_Planned((*) => 1)
	_LNGC_Set("NextToken", 0), _LNGC_Set("ProfileOwners", Map())
	Transaction := _LNGC_BeginProfiles(Port)
	_LOCH_Equal("start 1 32855 | begin 0 1 2", _LNGC_Take())
	_LOCH_Equal(1, _LLM_NavEventOwnerProfileOwners.Count, "the first owner is kept")
	_LOCH_Equal(2, _LLM_NavEventOwnerProfileOwners[1].Order.Length)
	_LOCH_Equal("5 0 1", Transaction["ticket"] . " " . Transaction["old_token"] . " " . Transaction["new_token"])
	for Mask in [-1, 0x200, "1"] {
		_LNLB.Journal := [], _LLM_NavEventOwnerReportTimes := Map()
		_LOCH_Equal(0, _LNGC_BeginProfiles(Port, Mask), "mask <" . Mask . ">")
		_LOCH_Equal("begin 0 " . (A_Index + 1) . " 2 | abort 5", _LNGC_Take(), "its ticket is given back")
		_LOCH_Equal("Profile hotkey owner preparation returned an invalid pending mask.", _LNGC_Told())
		_LOCH_Equal(1, _LLM_NavEventOwnerProfileOwners.Count, "no owner is added")
	}
	_LNGC_Set("LifecycleQuiesced", true)
	_LOCH_Equal(0, _LNGC_BeginProfiles(Port), "nor does a paused one")
	_LNGC_Set("LifecycleQuiesced", false), _LNGC_Set("Quarantined", true)
	_LOCH_Equal(0, _LNGC_BeginProfiles(Port), "a quarantined owner begins nothing")
	_LOCH_Equal("", _LNGC_Take())
	_LNGC_Planned(0), _LNGC_Set("ProfileOwners", Map())
}
_LOCH_Case("profiled", _LNGC_Profiled)

_LOCH_RunAll()
