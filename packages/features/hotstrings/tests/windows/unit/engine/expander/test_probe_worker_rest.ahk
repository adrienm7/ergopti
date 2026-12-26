; tests/unit/hotstrings/engine/expander/test_probe_worker_rest.ahk

; ==============================================================================
; MODULE: Probe Worker Back At Rest
; DESCRIPTION:
; Whatever ended the process that reads the focused field, the driver knows as
; little of it as when it started, and a message that points nowhere, or an
; answer that does not name its field, is refused.
; ==============================================================================

#Requires AutoHotkey v2.0





; ==================================
; ==================================
; ======= 1/ Nothing is left =======
; ==================================
; ==================================

; Runs Body over a controller, then holds Names equal to what a start has.
_HUR_Rests(Names, Body, Why) {
	Desk := _HUW_Desk()
	_HUW_With(Desk, () => Body.Call(Desk, Desk.State))
	for Name in StrSplit(Names, " ")
		AssertExact(Name . " " . _HUI_Join([_HUW_AtLoad.%Name%]), Name . " " . _HUI_Join([Desk.State.%Name%]), Why)
}

_HUR_AtRest() {
	Known := "handle worker_hwnd worker_process_handle start_deadline_fn"
	NoTimer(Desk, State) {
		Desk.TimerFails := true, Desk.Spawns := (Args*) => _HUW_Startable(Desk)
		UIASW_Start()
	}
	NeverReady(Desk, State) {
		_HUW_Started(Desk)
		AssertTrue(UIASW_OnStartDeadline(7))
	}
	Ready(Desk, State) {
		_HUW_Started(Desk)
		AssertEqual(1, UIASW_OnWorkerReady(42, 7, 0x4A, A_ScriptHwnd))
	}
	Late(Desk, State) {
		_HUW_Pending(Desk)
		AssertTrue(UIASW_Complete(3, 7, "timeout", Map(), true))
	}
	Stopped(Desk, State) {
		_HUW_Pending(Desk), State.start_deadline_fn := (*) => 0
		AssertTrue(UIASW_Stop())
	}
	Exited(Desk, State) {
		_HUW_Pending(Desk), State.start_deadline_fn := (*) => 0
		UIASW_OnWorkerExit(7, 1, "", "")
	}
	Followed(Desk, State) {
		UIASW_FollowCaret((*) => 0, 50)
		AssertTrue(UIASW_UnfollowCaret())
	}
	_HUR_Rests(Known, NoTimer, "no timer left for its start")
	_HUR_Rests(Known, NeverReady, "it never became ready")
	_HUR_Rests("start_deadline_fn start_failure_tick start_failures", Ready, "it became ready")
	_HUR_Rests("pending handle worker_hwnd worker_process_handle", Late, "its answer was late")
	_HUR_Rests("pending starting_generation start_failure_tick start_failures " . Known, Stopped, "the driver stopped it")
	_HUR_Rests("pending starting_generation " . Known, Exited, "it left by itself")
	_HUR_Rests("follow_fn", Followed, "nobody follows the caret any more")
}
Test("probe worker rest: nothing is kept of a worker that ended (probe-worker-rest)", _HUR_AtRest)

_HUR_OwedElsewhere() {
	Desk := _HUW_Desk()
	_HUW_With(Desk, Body)
	Body() {
		Desk.State.process_cleanup_debt.Push(9), Desk.Closes := false
		AssertExact("1", _HUW_Ask(UIASW_ReleaseProcessHandle, 0), "no handle to give back")
		AssertExact("", _HUW_Told(Desk), "the one still owed waits for its timer")
	}
}
Test("probe worker rest: giving back no handle asks nothing of the system (probe-worker-rest)", _HUR_OwedElsewhere)

; Another thread has paid the last debt and has not left yet.
_HUR_PaidElsewhere() {
	Desk := _HUW_Desk()
	_HUW_With(Desk, Body)
	Body() {
		for Kind in _HUW_Kinds() {
			Desk.State.%Kind.Busy% := true
			AssertExact("1", _HUW_Ask(Kind.Drain), "nothing is owed: a worker may start")
			AssertTrue(Desk.State.%Kind.Busy% == true, "that thread goes on")
			Desk.State.%Kind.Busy% := false
		}
		AssertExact("", _HUW_Told(Desk))
	}
}
Test("probe worker rest: a debt another thread has just paid delays no start (probe-worker-rest)", _HUR_PaidElsewhere)





; ===================================
; ===================================
; ======= 2/ Refused messages =======
; ===================================
; ===================================

; A message whose text is at an address nothing can be read from.
_HUR_Nowhere() {
	Desk := _HUW_Desk()
	_HUW_With(Desk, Body)
	Body() {
		global UIASW_CARET_PUSH_TAG
		_HUW_Pending(Desk)
		Message := Buffer(3 * A_PtrSize)
		for Tag in [0, UIASW_CARET_PUSH_TAG, 3] {
			NumPut("UPtr", Tag, "UPtr", 8, "Ptr", 5, Message)
			AssertExact("0", _HUW_Ask(UIASW_OnCopyData, 42, Message.Ptr, 0x4A, A_ScriptHwnd), "message " . Tag)
		}
		AssertExact("", _HUW_Told(Desk))
		AssertTrue(IsObject(Desk.State.pending), "the question is still asked")
	}
}
Test("probe worker rest: a message that points nowhere is refused (probe-worker-rest)", _HUR_Nowhere)

_HUR_Fields() {
	Largest := "9223372036854775807"
	Read := UIASW_ParsePayload("ok`n-5`n" . Largest . "`na")
	AssertExact("-5|" . Largest . "|Integer|Integer", _HUI_Join([Read["Hwnd"], Read["Control"], Type(Read["Hwnd"]), Type(Read["Control"])]))
	for Payload in ["ok`n1" . Largest . "`n2`na", "ok`n1`n2" . Largest . "`na", "ok`n0x10`n2`na", "ok`n1`n 2`na", "ok`n1.5`n2`na", " ok`n1`n2`na", "ok `n1`n2`na"]
		AssertExact("0", UIASW_ParsePayload(Payload) . "", "row " . A_Index)
}
Test("probe worker rest: an answer names its window and its control by number (probe-worker-rest)", _HUR_Fields)

_HUR_Blamed() {
	Blamed := ""
	try UIASW_FollowCaret((*) => 0, 0)
	catch ValueError as Err
		Blamed := Err.What
	AssertExact("UIASW_FollowCaret", Blamed)
}
Test("probe worker rest: a wrong interval names the subscription that was asked (probe-worker-rest)", _HUR_Blamed)
