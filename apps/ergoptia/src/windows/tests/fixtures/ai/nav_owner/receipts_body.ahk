; tests/fixtures/ai/nav_owner/receipts_body.ahk

; ==============================================================================
; MODULE: Navigation Owner Receipts Child
; DESCRIPTION:
; Runs the shipped receipt drain with the tooltip and the profile menu as
; recording doubles: which one each receipt reaches by itself, what a pause in
; the middle of one keeps, and what the service does at each tick.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include %A_LineFile%\..\library_standins.ahk
#Include %A_LineFile%\..\layout_standins.ahk





; ==========================
; ==========================
; ======= 1/ Doubles =======
; ==========================
; ==========================
; What the tooltip and the menu do besides answering ``Answer``.
global _LNRC := {Answer: 1, During: (*) => 0}
_LNRC_Step(Text) {
	_LOCH_Note(Text)
	_LNRC.During.Call(Text)
	return _LNRC.Answer
}
_LLM_TooltipRenderOwnedNavigation(Record, Surface) => _LNRC_Step("render " . Record.Name . " " . Surface.Name . " " . Record.ActiveIdx)
LLM_Tooltip_HideExact(Record) => _LNRC_Step("hide " . Record.Name)
LLM_Tooltip_ScheduleSlotAcceptance(Record, Surface, Index) => _LNRC_Step("accept " . Record.Name . " " . Surface.Name . " " . Index)
LLM_Menu_SetProfile(Id) => _LNRC_Step("select " . Id)
_HSE_RetryTerminalReplay() => _LOCH_Note("replay")

; A started owner that shows a prediction of three slots under token 3 and holds
; two profiles under token 5, with ``Receipts`` queued.
_LNRC_Owner(Receipts*) {
	global _LNLB_Hooks := [], _LLM_NavEventOwnerStarted := true, _LLM_NavEventOwnerReportTimes := Map()
	global _LLM_NavEventOwnerClaimedReceipt := 0, _LLM_NavEventOwnerLifecycleQuiesced := false
	global _LLM_NavEventOwnerPendingRepaints := Map(), _LLM_NavEventOwnerRepaintFailures := Map()
	global _LLM_NavEventOwnerProfileOwners := Map(5, {Order: ["a", "b"], Active: true, Retired: false})
	global _LLM_NavEventOwnerRecords := Map(3, {Record: {Name: "record", Slots: [1, 2, 3], ActiveIdx: 1},
		Surface: {Name: "surface"}, Active: true, Retired: false, NativeDetached: false})
	global _LLM_NavEventOwnerPort := Map("poll", (*) => Receipts.Length ? Receipts.RemoveAt(1) : 0, "pending", (*) => 0,
		"complete", (Sequence, Token, Index) => (_LOCH_Note("complete " . Sequence . " " . Token . " " . Index), 1),
		"last_error", (*) => 0, "stop", (*) => (_LOCH_Note("stop"), 1), "start", (*) => 1, "begin_swap", (*) => 1, "commit_swap", (*) => 1)
	_LNRC.Answer := 1, _LNRC.During := (*) => 0, _LNLB.Journal := []
	_LOCH_Take()
}
_LNRC_Receipt(Action, Token, Index) => Map("action", Action, "seq", 8, "owner_token", Token, "owner_epoch", Token, "target_idx", Index)





; ===========================
; ===========================
; ======= 2/ Receipts =======
; ===========================
; ===========================
_LNRC_Reached() {
	for Action, Steps in Map(1, "complete 8 3 2 | render record surface 2", 2, "complete 8 3 2 | accept record surface 2 | render record surface 2",
			3, "select b | complete 8 5 2") {
		_LNRC_Owner(_LNRC_Receipt(Action, Action == 3 ? 5 : 3, 2))
		_LOCH_Equal(true, LLM_NavEventOwner_Drain(), "action " . Action)
		_LOCH_Equal(Steps, _LOCH_Take(), "action " . Action)
		_LOCH_Equal("", _LNLB_Errors())
	}
	for Name in ["seq", "owner_token", "target_idx"] {
		Receipt := _LNRC_Receipt(1, 3, 2), Receipt.Delete(Name)
		_LNRC_Owner(Receipt)
		LLM_NavEventOwner_Drain()
		_LOCH_Equal(Name == "seq" ? "complete 0 3 2 | render record surface 2" : "", _LOCH_Take(), "without " . Name)
	}
}
_LOCH_Case("reached", _LNRC_Reached)

_LNRC_Hidden() {
	_LNRC_Owner(_LNRC_Receipt(1, 3, 2))
	_LNRC.Answer := 0
	Loop 3
		LLM_NavEventOwner_Drain()
	_LOCH_Equal("complete 8 3 2 | render record surface 2 | render record surface 2 | render record surface 2 | hide record", _LOCH_Take())
	_LOCH_Equal("Navigation receipt repaint retry budget was exhausted; hiding its exact tooltip owner. | "
		. "Navigation repaint degradation was not acknowledged.", _LNLB_Errors())
	_LOCH_Equal("0 0", _LLM_NavEventOwnerPendingRepaints.Count . " " . _LLM_NavEventOwnerRepaintFailures.Count, "nothing is owed")
	; Another key between two tries does not give a dead tooltip more of them.
	_LNRC_Owner(_LNRC_Receipt(1, 3, 2))
	_LNRC.Answer := 0, LLM_NavEventOwner_Drain(), LLM_NavEventOwner_Drain()
	Later := [_LNRC_Receipt(1, 3, 3)], _LLM_NavEventOwnerPort["poll"] := (*) => Later.Length ? Later.RemoveAt(1) : 0
	_LOCH_Take(), LLM_NavEventOwner_Drain()
	_LOCH_Equal("complete 8 3 3 | render record surface 3 | hide record", _LOCH_Take())
	_LNRC_Owner(_LNRC_Receipt(1, 3, 2))
	_LNRC.During := _LNRC_Lost, LLM_NavEventOwner_Drain()
	_LOCH_Equal("Navigation receipt repaint failed: the menu is lost.", _LNLB_Errors())
	_LNRC_Owner(_LNRC_Receipt(3, 5, 1))
	_LNRC.Answer := 0, LLM_NavEventOwner_Drain()
	_LOCH_Equal("Profile hotkey selection was refused.", _LNLB_Errors())
	_LNRC.During := _LNRC_Lost, _LOCH_Take(), LLM_NavEventOwner_Drain()
	_LOCH_Equal("Profile hotkey selection raised an error: the menu is lost.", _LNLB_Errors())
	_LOCH_Equal("select a", _LOCH_Take(), "a refused selection keeps its receipt")
}
_LNRC_Lost(*) {
	throw Error("the menu is lost")
}
_LOCH_Case("hidden", _LNRC_Hidden)

; A pause that lands during the effect keeps the receipt, never the effect twice.
_LNRC_PausedIn() {
	global _LLM_NavEventOwnerLifecycleQuiesced
	for Kind in ["suspend", "quiesce"] {
		_LNRC_Owner(_LNRC_Receipt(3, 5, 1))
		_LNRC.During := _LNRC_Pause.Bind(Kind)
		LLM_NavEventOwner_Drain()
		Suspend(0), _LLM_NavEventOwnerLifecycleQuiesced := false
		_LOCH_Equal("select a", _LOCH_Take(), Kind . ": nothing is acknowledged under a pause")
		_LNRC.During := (*) => 0
		LLM_NavEventOwner_Drain()
		_LOCH_Equal("complete 8 5 1", _LOCH_Take(), Kind . ": the profile is not selected again")
		_LNRC_Owner(_LNRC_Receipt(1, 3, 2))
		_LLM_NavEventOwnerRecords[4] := {Record: {Name: "second", Slots: [1], ActiveIdx: 1}, Surface: {Name: "s"}, Active: true, Retired: false}
		_LLM_NavEventOwnerPendingRepaints[4] := _LLM_NavEventOwnerRecords[4], _LLM_NavEventOwnerRepaintFailures[4] := 0
		_LNRC.During := _LNRC_Pause.Bind(Kind)
		LLM_NavEventOwner_Drain()
		Suspend(0), _LLM_NavEventOwnerLifecycleQuiesced := false
		_LOCH_Equal("complete 8 3 2 | render record surface 2", _LOCH_Take(), Kind . ": no second tooltip is drawn")
		_LOCH_Equal(1, _LLM_NavEventOwnerPendingRepaints.Count, "the second one is owed")
		_LNRC_Owner(_LNRC_Receipt(2, 3, 2))
		_LNRC.During := _LNRC_Pause.Bind(Kind)
		LLM_NavEventOwner_Drain()
		Suspend(0), _LLM_NavEventOwnerLifecycleQuiesced := false
		_LOCH_Equal("complete 8 3 2 | accept record surface 2", _LOCH_Take(), Kind . ": no tooltip is drawn under a pause")
	}
}
_LNRC_Pause(Kind, *) {
	global _LLM_NavEventOwnerLifecycleQuiesced
	if Kind == "suspend"
		Suspend(1)
	else
		_LLM_NavEventOwnerLifecycleQuiesced := true
}
_LOCH_Case("paused", _LNRC_PausedIn)





; ==========================
; ==========================
; ======= 3/ Service =======
; ==========================
; ==========================
_LNRC_Served() {
	global _LLM_NavEventOwnerStarted, _LLM_NavEventOwnerQuarantined
	global _LLM_NavEventOwnerLifecycleResumePlan, _LLM_NavEventOwnerLifecycleResumePort
	_LNRC_Owner(_LNRC_Receipt(1, 3, 2))
	_LOCH_Equal(0, _LLM_NavEventOwnerOnWake(1, 2, 3, 4), "a wake is answered")
	_LOCH_Equal("replay | complete 8 3 2 | render record surface 2", _LOCH_Take())
	for Code, Told in Map(5, "Navigation event owner reported Win32 5", -1, "Navigation event owner health query was not acknowledged",
			"0", "Navigation event owner health query was not acknowledged") {
		_LNRC_Owner()
		_LLM_NavEventOwnerPort["last_error"] := _LNRC_Code.Bind(Code)
		_LLM_NavEventOwnerService()
		_LOCH_Equal("replay | stop", SubStr(_LOCH_Take(), 1, 13), "a faulty hook is stopped")
		_LOCH_Equal(Told . "; restarting its exact plan.", _LNLB_Errors(), "code <" . Code . ">")
		_LOCH_Equal(false, _LLM_NavEventOwnerQuarantined)
	}
	; The hook's answer may come after another transition took the owner.
	for Name in ["Starting", "Stopping", "StopPending", "PendingStopRecovery", "Quarantined"] {
		_LNRC_Owner()
		_LLM_NavEventOwnerPort["last_error"] := _LNRC_Taken.Bind(Name, true)
		_LLM_NavEventOwnerCheckNativeHealth()
		_LNRC_Set(Name, false)
		_LOCH_Equal("", _LOCH_Take() . _LNLB_Errors(), Name . ": a late fault stops nothing")
		_LOCH_Equal(true, _LLM_NavEventOwnerStarted, Name)
	}
	Epoch := _LLM_NavEventOwnerRuntimeEpoch
	_LNRC_Owner(), _LLM_NavEventOwnerPort["last_error"] := _LNRC_Taken.Bind("RuntimeEpoch", 99)
	_LLM_NavEventOwnerCheckNativeHealth()
	_LNRC_Set("RuntimeEpoch", Epoch)
	_LOCH_Equal("", _LOCH_Take(), "nor does the fault of an earlier lifetime")
	; A fault without a committed plan keeps the intent an earlier stop left.
	_LNRC_Owner()
	_LLM_NavEventOwnerLifecycleResumePlan := ["older"], _LLM_NavEventOwnerLifecycleResumePort := _LLM_NavEventOwnerPort
	_LLM_NavEventOwnerPort["last_error"] := _LNRC_Code.Bind(5)
	_LLM_NavEventOwnerPort["prepare_plan"] := (Plan) => (_LOCH_Note("prepare " . Plan[1]), 0)
	_LLM_NavEventOwnerService()
	_LOCH_Equal(true, InStr(_LOCH_Take(), "prepare older") > 0, "the older plan is asked for again")
	_LLM_NavEventOwnerLifecycleResumePlan := 0, _LLM_NavEventOwnerLifecycleResumePort := 0
	_LNRC_Owner(_LNRC_Receipt(1, 3, 2))
	_LLM_NavEventOwnerQuarantined := false
	_LLM_NavEventOwnerStarted := false
	_LLM_NavEventOwnerService()
	_LOCH_Equal("replay", _LOCH_Take(), "a stopped owner drains nothing")
	_LOCH_Equal(true, LLM_NavEventOwner_ScheduleDrain())
	_LOCH_Equal(1, _LNLB_Hooks.Length)
	_LOCH_Equal(-1, _LNLB_Hooks[1][3], "the drain comes as soon as it can")
	_LLM_NavEventOwnerStarted := true
	_LNLB_Hooks[1][2].Call()
	_LOCH_Equal("complete 8 3 2 | render record surface 2", _LOCH_Take())
}
_LNRC_Set(Name, Value) {
	global
	_LLM_NavEventOwner%Name% := Value
}
_LNRC_Taken(Name, Value, *) {
	_LNRC_Set(Name, Value)
	return 5
}
_LNRC_Code(Code, *) {
	if Code == -1
		throw Error("unreadable")
	return Code
}
_LOCH_Case("served", _LNRC_Served)

_LOCH_RunAll()
