; tests/unit/ai/navigation/test_accept_claim_dispatch.ahk

; ==============================================================================
; MODULE: Acceptance Claim and Dispatch
; DESCRIPTION:
; One accepted prediction is one claim: taken once, injected once, and released
; after the key's other callbacks have seen it. These cases drive the Tab, the
; validation chord and the external request through the same claim, with every
; key, timer and sender replaced by a recording port.
; ==============================================================================

#Requires AutoHotkey v2.0

; Shows an offer of three slots, the second one active, and returns its record.
_LACD_Show(Slots := unset, Active := 2) {
	global _Stub_LlmPresentedRecord, _Stub_LlmTooltipVisible, _Stub_LlmTooltipText
	Offer := IsSet(Slots) ? Slots : ["first", "second", "third"]
	Source := Map("hwnd", 101, "control", 102, "request_id", 10)
	_Stub_LlmPresentedRecord := {Kind: "prediction", Slots: Offer, ActiveIdx: Active,
		Lifecycle: {OfferId: 10, AcceptSource: Source, AppName: "fixture.exe", Slots: Offer.Clone(), Suggested: true, Outcome: ""},
		IsFinal: true, Generation: 1, ShownAt: A_TickCount}
	_Stub_LlmTooltipVisible := true, _Stub_LlmTooltipText := "second"
	return _Stub_LlmPresentedRecord
}

; Runs Body(State, Record, Inserted) over a shown offer, Inserted recording each
; text a deterministic insertion receives.
_LACD_Run(Body) {
	_LBF_Run(_Body)
	_Body(State) {
		State.Inserted := []
		State.Insert := (Text) => State.Inserted.Push(Text)
		Body.Call(State, _LACD_Show())
	}
}





; ====================================
; ====================================
; ======= 1/ Claiming an offer =======
; ====================================
; ====================================

_LACD_ClaimInsertsOnce() {
	_LACD_Run(_Body)
	_Body(State, Record) {
		global _LLM_AcceptInProgress, _Stub_LlmTooltipCalls
		Seen := {Claim: 0, Outcome: ""}
		Insert(Text) {
			State.Inserted.Push(Text)
			Seen.Claim := _LLM_AcceptInProgress, Seen.Outcome := Record.Lifecycle.Outcome
		}
		AssertEqual(1, _LLM_Accept_ClaimAndDispatch(LLM_Tooltip_GetAcceptSnapshot(), Insert))
		AssertEqual(1, State.Inserted.Length), AssertEqual("second", State.Inserted[1], "the active slot is inserted")
		AssertEqual(1, Seen.Claim, "under the claim"), AssertEqual("claimed", Seen.Outcome)
		AssertEqual("accepted", Record.Lifecycle.Outcome, "then the offer is accepted")
		AssertEqual(1, _Stub_LlmTooltipCalls.Length), AssertEqual(1, _Stub_LlmTooltipCalls[1].accepted, "and hidden as accepted")
		AssertEqual(0, _LLM_AcceptInProgress, "and the claim is free")
		AssertEqual(0, _LBF_Count(State, "SetTimer"), "at once: this insertion has no sender to wait for")
		Previous := Critical("Off")
		try {
			_LACD_Show()
			_LLM_Accept_ClaimAndDispatch(LLM_Tooltip_GetAcceptSnapshot(), State.Insert)
			AssertEqual(0, A_IsCritical, "the insertion and its caller run interruptible")
		} finally Critical(Previous)
	}
}
Test("LLM accept claim: a shown slot is claimed, inserted and retired once", _LACD_ClaimInsertsOnce)

_LACD_ClaimRefusals() {
	_LACD_Run(_Body)
	_Body(State, Record) {
		global _LLM_AcceptInProgress, _LLM_Bridge_Active
		Snapshot := LLM_Tooltip_GetAcceptSnapshot()
		Refused(Label, Presented, Generation := unset) {
			AssertEqual(0, _LLM_Accept_ClaimAndDispatch(Presented, State.Insert, Generation?), Label)
			AssertEqual(0, State.Inserted.Length, Label . ": nothing is inserted")
			AssertEqual("", Record.Lifecycle.Outcome, Label . ": the offer stays acceptable")
		}
		Refused("no offer", 0)
		_LLM_AcceptInProgress := true
		Refused("another claim", Snapshot)
		AssertEqual(1, _LLM_AcceptInProgress, "the other claim is left alone")
		_LLM_AcceptInProgress := false
		Refused("an older bridge", Snapshot, 29)
		_LLM_Bridge_Active := false
		Refused("a stopped bridge", Snapshot, 30)
		_LLM_Bridge_Active := true
		Suspend(true)
		Refused("a paused driver", Snapshot, 30)
		Suspend(false)
		Other := LLM_Tooltip_GetAcceptSnapshot()
		Other.ActiveIdx := 1
		Refused("a slot no longer active", Other)
		AssertEqual(0, _LLM_AcceptInProgress, "a refused offer leaves no claim behind")
		AssertEqual(1, _LLM_Accept_ClaimAndDispatch(Snapshot, State.Insert, 30), "the admitted request inserts")
		AssertEqual(1, State.Inserted.Length)
	}
}
Test("LLM accept claim: a stale, busy or paused claim inserts nothing", _LACD_ClaimRefusals)

_LACD_ClaimFailedInsertion() {
	_LACD_Run(_Body)
	_Body(State, Record) {
		global _LLM_AcceptInProgress, _Stub_LlmTooltipCalls
		AssertEqual("Error: insertion failed", _LBF_Raised(() => _LLM_Accept_ClaimAndDispatch(
			LLM_Tooltip_GetAcceptSnapshot(), (*) => _LBF_Throw("insertion failed"))), "the failure reaches the caller")
		AssertEqual("dismissed", Record.Lifecycle.Outcome, "nothing was accepted")
		AssertEqual(0, _Stub_LlmTooltipCalls[1].accepted, "the offer is hidden as refused")
		AssertEqual(0, _LLM_AcceptInProgress, "and the claim is free")
	}
}
Test("LLM accept claim: a failed insertion retires its offer as refused", _LACD_ClaimFailedInsertion)

_LACD_ProductionClaimWaitsForTheSender() {
	_LACD_Run(_Body)
	_Body(State, Record) {
		global _LLM_AcceptInProgress, _Stub_LlmTooltipCalls
		_LBF_Stub(State, "LLM_Bridge_OnAccept")
		AssertEqual(1, _LLM_Accept_ClaimAndDispatch(LLM_Tooltip_GetAcceptSnapshot()))
		Args := _LBF_Args(State, "LLM_Bridge_OnAccept")
		AssertEqual("second", Args[1]), AssertEqual(2, Args[4]), AssertEqual("third", Args[3][3])
		AssertEqual(101, Args[2]["hwnd"], "the output is admitted where the offer was shown"), AssertEqual(5, Args[2]["content_generation"])
		AssertTrue(Args[5] == Record && Args[6] == Record.Lifecycle, "for that very offer")
		AssertEqual(1, _LLM_AcceptInProgress, "the claim lasts until the sender completes")
		AssertEqual("claimed", Record.Lifecycle.Outcome), AssertEqual(0, _Stub_LlmTooltipCalls.Length, "which also hides the offer")
		AssertEqual(0, _LBF_Count(State, "SetTimer"))
		_LLM_AcceptInProgress := false
		Record := _LACD_Show()
		State.Answers["LLM_Bridge_OnAccept"] := (*) => _LBF_Throw("sender down")
		AssertEqual("Error: sender down", _LBF_Raised(() => _LLM_Accept_ClaimAndDispatch(LLM_Tooltip_GetAcceptSnapshot())))
		AssertEqual("dismissed", Record.Lifecycle.Outcome, "a sender that threw completes nothing")
		AssertEqual(1, _Stub_LlmTooltipCalls.Length), AssertEqual(0, _Stub_LlmTooltipCalls[1].accepted)
		AssertEqual(1, _LLM_AcceptInProgress, "the same key may not retry it")
		Release := _LBF_Args(State, "SetTimer")
		AssertEqual(-25, Release[2], "until its callbacks have passed")
		Previous := Critical("Off")
		try {
			Release[1].Call()
			AssertEqual(0, A_IsCritical, "releasing gives the thread back")
		} finally Critical(Previous)
		AssertEqual(0, _LLM_AcceptInProgress)
	}
}
Test("LLM accept claim: the claim lasts until the sender completes or fails", _LACD_ProductionClaimWaitsForTheSender)





; ==============================
; ==============================
; ======= 2/ The Tab key =======
; ==============================
; ==============================

_LACD_TabReportsEveryRefusal() {
	_LACD_Run(_Body)
	_Body(State, Record) {
		global _LLM_AcceptInProgress, _Stub_LlmPresentedRecord
		_LBF_Stub(State, "LLM_Tooltip_ReportTabRefusal")
		Press(Provenance, Modifiers, Input) {
			State.Calls := []
			Accepted := LLM_Tooltip_TryAcceptTab(Provenance, Modifiers, Input, State.Insert)
			State.Reported := _LBF_Count(State, "LLM_Tooltip_ReportTabRefusal")
				? _LBF_Args(State, "LLM_Tooltip_ReportTabRefusal")[1] : "nothing"
			return Accepted
		}
		AssertEqual(0, Press(true, [], _LARG_Input("current_control", 103)))
		AssertEqual("the focus is not the control the prediction was rendered for", State.Reported)
		AssertEqual(0, Press(true, ["Ctrl"], _LARG_Input()))
		AssertEqual("the Tab declares modifiers", State.Reported)
		AssertEqual(0, Press(false, [], _LARG_Input())), AssertEqual("nothing", State.Reported, "a gesture's Tab is no refusal")
		_LLM_AcceptInProgress := true
		AssertEqual(1, Press(true, [], _LARG_Input()), "the same Tab joins its own claim")
		AssertEqual("nothing", State.Reported)
		AssertEqual(0, Press(true, [], _LARG_Input("ctrl_down", true)), "a chord does not")
		AssertEqual("another acceptance owns the claim", State.Reported)
		AssertEqual(0, Press(false, [], _LARG_Input())), AssertEqual("nothing", State.Reported)
		_LLM_AcceptInProgress := false
		AssertEqual(0, State.Inserted.Length, "no refused or joined Tab inserts")
		_LBF_Stub(State, "LLM_Tooltip_ClaimAcceptance")
		AssertEqual(0, Press(true, [], _LARG_Input()))
		AssertEqual("the shown prediction changed before its claim", State.Reported)
		_LBF_Unstub(State, "LLM_Tooltip_ClaimAcceptance")
		AssertEqual(1, Press(true, [], _LARG_Input())), AssertEqual("nothing", State.Reported)
		AssertEqual("second", State.Inserted[1])
		_Stub_LlmPresentedRecord := 0
		AssertEqual(0, Press(true, [], _LARG_Input()))
		AssertEqual("the shown prediction offers no acceptable snapshot", State.Reported)
		AssertEqual(1, State.Inserted.Length)
	}
}
Test("LLM accept Tab: the user is told which gate refused the key, and nothing else", _LACD_TabReportsEveryRefusal)

_LACD_TabReadsTheKeyboardItself() {
	_LACD_Run(_Body)
	_Body(State, Record) {
		_LBF_Stub(State, "_LLM_Accept_ReadInputSnapshot")
		State.Answers["_LLM_Accept_ReadInputSnapshot"] := _LARG_Input("shift_down", true)
		AssertEqual(0, LLM_Tooltip_TryAcceptTab(true, [], , State.Insert), "a Tab under Shift is not the bare Tab")
		State.Answers["_LLM_Accept_ReadInputSnapshot"] := _LARG_Input()
		Previous := Critical("Off")
		try {
			AssertEqual(1, LLM_Tooltip_TryAcceptTab(true, [], , State.Insert))
			AssertEqual(0, A_IsCritical, "the key's thread is given back")
		} finally Critical(Previous)
		AssertEqual(2, _LBF_Count(State, "_LLM_Accept_ReadInputSnapshot"))
		_LACD_Show()
		AssertEqual(1, LLM_Tooltip_TryAcceptTab(true, [], _LARG_Input(), State.Insert))
		AssertEqual(2, _LBF_Count(State, "_LLM_Accept_ReadInputSnapshot"), "a snapshot already taken is not taken again")
	}
}
Test("LLM accept Tab: without a snapshot the keyboard is read once", _LACD_TabReadsTheKeyboardItself)

_LACD_FireTab() {
	_LACD_Run(_Body)
	_Body(State, Record) {
		_LBF_Stub(State, "LLM_Menu_NavShiftTabTap", "LLM_Tooltip_TryAcceptTab", "TextPressKey")
		Tap := Map("kind", "tap_hold_tap", "key_id", "alt_gr")
		HeldFn := (*) => false
		State.Answers["LLM_Menu_NavShiftTabTap"] := true, State.Answers["LLM_Tooltip_TryAcceptTab"] := false
		AssertEqual(1, LLM_Tooltip_FireTabOrAccept([], Tap, HeldFn), "the Shift+Tab chord of a tapped Tab is consumed")
		AssertEqual("LLM_Menu_NavShiftTabTap", _LBF_Order(State)), AssertTrue(_LBF_Args(State, "LLM_Menu_NavShiftTabTap")[1] == HeldFn)
		State.Calls := []
		AssertEqual(0, LLM_Tooltip_FireTabOrAccept(["Shift"], false), "a gesture's Tab never navigates")
		AssertEqual("LLM_Tooltip_TryAcceptTab,TextPressKey", _LBF_Order(State), "a refused Tab is typed")
		Pressed := _LBF_Args(State, "TextPressKey")
		AssertEqual("Tab", Pressed[1]), AssertEqual("Shift", Pressed[2][1], "with its modifiers")
		AssertEqual(0, _LBF_Args(State, "LLM_Tooltip_TryAcceptTab")[1]), AssertEqual("Shift", _LBF_Args(State, "LLM_Tooltip_TryAcceptTab")[2][1])
		State.Calls := [], State.Answers["LLM_Menu_NavShiftTabTap"] := false, State.Answers["LLM_Tooltip_TryAcceptTab"] := true
		AssertEqual(1, LLM_Tooltip_FireTabOrAccept([], Tap))
		AssertEqual("LLM_Menu_NavShiftTabTap,LLM_Tooltip_TryAcceptTab", _LBF_Order(State), "an accepted Tab types nothing")
		AssertEqual(0, _LBF_Args(State, "LLM_Menu_NavShiftTabTap")[1], "the chord reads the keyboard itself")
		State.Calls := [], LLM_Tooltip_FireTabOrAccept()
		AssertEqual(0, _LBF_Args(State, "LLM_Tooltip_TryAcceptTab")[1], "a Tab nobody vouches for is not the user's")
		AssertEqual(0, _LBF_Args(State, "LLM_Tooltip_TryAcceptTab")[2].Length, "and declares no modifier")
	}
}
Test("LLM accept Tab: a Tab navigates, accepts or is typed, never two of them", _LACD_FireTab)





; =======================================
; =======================================
; ======= 3/ The validation chord =======
; =======================================
; =======================================

_LACD_ChordInsertsItsSlot() {
	_LACD_Run(_Body)
	_Body(State, Record) {
		_LBF_Stub(State, "_LLM_Accept_ReadInputSnapshot")
		State.Answers["_LLM_Accept_ReadInputSnapshot"] := _LARG_Input("tab_down", false, "alt_down", true)
		AssertEqual(0, LLM_Tooltip_TryAcceptSlot(Record, Record, 2, , State.Insert), "a held modifier is read and refuses")
		AssertEqual(0, LLM_Tooltip_TryAcceptSlot(Record, Record, 1, _LARG_Input(), State.Insert), "another slot is active")
		AssertEqual(1, _LBF_Count(State, "_LLM_Accept_ReadInputSnapshot"), "a given snapshot is not read again")
		AssertEqual(0, State.Inserted.Length)
		AssertEqual(1, LLM_Tooltip_TryAcceptSlot(Record, Record, 2, _LARG_Input("tab_down", false), State.Insert))
		AssertEqual("second", State.Inserted[1])
	}
}
Test("LLM accept chord: the released chord inserts its own slot", _LACD_ChordInsertsItsSlot)

_LACD_ChordScheduling() {
	_LACD_Run(_Body)
	_Body(State, Record) {
		global _LLM_SlotAccept_Generation
		_LBF_Stub(State, "TimingsGet", "_LLM_SlotAccept_Tick")
		State.Answers["TimingsGet"] := (Section, Key) => Map("llm.val_chord_release_poll_ms", 21,
			"llm.val_chord_insert_delay_ms", 51, "llm.val_chord_release_timeout_ms", 5001)[Section . "." . Key]
		for Row in [[0, {}, 1], [{}, 0, 1], [{}, {}, 0], [{}, {}, -1], [{}, {}, "1"]]
			AssertEqual(0, LLM_Tooltip_ScheduleSlotAcceptance(Row*), "case " . A_Index)
		AssertEqual(20, _LLM_SlotAccept_Generation, "a refused chord retires nothing")
		AssertEqual("", _LBF_Order(State))
		Surface := {}, Before := A_TickCount
		Previous := Critical("Off")
		try {
			AssertEqual(1, LLM_Tooltip_ScheduleSlotAcceptance(Record, Surface, 1))
			AssertEqual(0, A_IsCritical)
		} finally Critical(Previous)
		AssertEqual(21, _LLM_SlotAccept_Generation, "the newest chord is the only one")
		Timer := _LBF_Args(State, "SetTimer")
		AssertEqual(-21, Timer[2], "its release is looked for once per poll")
		Timer[1].Call()
		Armed := _LBF_Args(State, "_LLM_SlotAccept_Tick")[1]
		AssertEqual(21, Armed["generation"]), AssertTrue(Armed["record"] == Record && Armed["surface"] == Surface)
		AssertEqual(1, Armed["slot"]), AssertEqual(21, Armed["poll_ms"]), AssertEqual(51, Armed["delay_ms"])
		AssertEqual(5001, Armed["timeout_ms"]), AssertTrue(Armed["started_at"] >= Before && Armed["started_at"] <= A_TickCount)
	}
}
Test("LLM accept chord: only a valid chord arms the wait, the newest one alone", _LACD_ChordScheduling)

_LACD_ChordState(Changes*) {
	State := Map("generation", 20, "record", {}, "surface", {}, "slot", 2, "poll_ms", 21, "delay_ms", 51,
		"started_at", A_TickCount, "timeout_ms", 600000)
	loop Changes.Length // 2
		State[Changes[A_Index * 2 - 1]] := Changes[A_Index * 2]
	return State
}

_LACD_ChordStepTable() {
	Step(Generation, Down, Now) => _LLM_SlotAccept_Step(_LACD_ChordState("started_at", 1000, "timeout_ms", 500), Generation, Down, Now)
	AssertEqual("wait", Step(20, true, 1000), "a held modifier is waited for")
	AssertEqual("insert", Step(20, false, 1000), "a released chord inserts")
	AssertEqual("insert", Step(20, false, 1499), "to the last millisecond"), AssertEqual("wait", Step(20, true, 1499))
	AssertEqual("drop", Step(20, false, 1500), "then the chord expires"), AssertEqual("drop", Step(20, true, 1500))
	AssertEqual("drop", Step(21, false, 1000), "a newer chord replaces it")
	AssertEqual("drop", _LLM_SlotAccept_Step(0, 20, false, 1000), "no chord")
}
Test("LLM accept chord: a chord waits, inserts or expires", _LACD_ChordStepTable)

_LACD_ChordTicks() {
	_LACD_Run(_Body)
	_Body(State, Record) {
		_LBF_Stub(State, "_LLM_Accept_ReadInputSnapshot", "_LLM_SlotAccept_Insert")
		Tick(Chord, Input) {
			State.Calls := [], State.Answers["_LLM_Accept_ReadInputSnapshot"] := Input
			_LLM_SlotAccept_Tick(Chord)
			return _LBF_Count(State, "SetTimer") ? _LBF_Args(State, "SetTimer")[2] : 0
		}
		Chord := _LACD_ChordState()
		AssertEqual(-21, Tick(Chord, _LARG_Input("alt_down", true)), "a held modifier is polled again")
		AssertEqual(-21, Tick(Chord, (*) => _LBF_Throw("keyboard unreadable")), "so is an unreadable one")
		Again := _LBF_Args(State, "SetTimer")[1]
		State.Calls := [], State.Answers["_LLM_Accept_ReadInputSnapshot"] := _LARG_Input()
		Again.Call()
		AssertEqual(-51, _LBF_Args(State, "SetTimer")[2], "a released chord inserts after its delay")
		_LBF_Args(State, "SetTimer")[1].Call()
		AssertTrue(_LBF_Args(State, "_LLM_SlotAccept_Insert")[1] == Chord, "the same chord")
		AssertEqual(0, _LBF_Count(State, "LoggerWarn"))
		AssertEqual(0, Tick(_LACD_ChordState("timeout_ms", 0), _LARG_Input()), "an expired chord arms nothing")
		AssertEqual("Validation chord expired before prediction 2 could be inserted.", _LBF_Line(State, "LoggerWarn"))
		AssertEqual(0, Tick(_LACD_ChordState("generation", 19), _LARG_Input()), "nor does a replaced one")
		AssertEqual(0, _LBF_Count(State, "LoggerWarn"), "which is no failure to tell")
		AssertEqual(0, Tick(0, _LARG_Input())), AssertEqual(0, _LBF_Count(State, "LoggerWarn"))
	}
}
Test("LLM accept chord: each poll waits, inserts later or says the chord expired", _LACD_ChordTicks)

_LACD_ChordInsertion() {
	_LACD_Run(_Body)
	_Body(State, Record) {
		_LBF_Stub(State, "LLM_Tooltip_TryAcceptSlot", "_LLM_Accept_ReadInputSnapshot")
		State.Answers["_LLM_Accept_ReadInputSnapshot"] := _LARG_Input("tab_down", false)
		State.Answers["LLM_Tooltip_TryAcceptSlot"] := true
		_LLM_SlotAccept_Insert(_LACD_ChordState("generation", 19))
		AssertEqual("", _LBF_Order(State), "a replaced chord does nothing")
		Chord := _LACD_ChordState("record", Record, "surface", Record)
		_LLM_SlotAccept_Insert(Chord)
		AssertEqual("LLM_Tooltip_TryAcceptSlot,LLM_Engine_CancelTimer", _LBF_Order(State), "an insertion ends the pending request")
		Args := _LBF_Args(State, "LLM_Tooltip_TryAcceptSlot")
		AssertTrue(Args[1] == Record && Args[2] == Record), AssertEqual(2, Args[3])
		State.Calls := [], State.Answers["LLM_Tooltip_TryAcceptSlot"] := false
		_LLM_SlotAccept_Insert(Chord)
		AssertEqual(0, _LBF_Count(State, "LLM_Engine_CancelTimer"))
		AssertEqual("Validation chord did not insert prediction 2: another acceptance owned the claim.", _LBF_Line(State, "LoggerWarn"))
		Chord["slot"] := 3
		_LLM_SlotAccept_Insert(Chord)
		AssertEqual("Validation chord did not insert prediction 3: the chosen slot is not the active one.", _LBF_Line(State, "LoggerWarn", 2))
	}
}
Test("LLM accept chord: a chord that typed nothing says why", _LACD_ChordInsertion)





; =======================================
; =======================================
; ======= 4/ The external request =======
; =======================================
; =======================================

_LACD_RequestInsertsItsRender() {
	_LACD_Run(_Body)
	_Body(State, Record) {
		global _LLM_AcceptInProgress
		_LBF_Stub(State, "_LLM_Accept_ReadInputSnapshot")
		State.Answers["_LLM_Accept_ReadInputSnapshot"] := _LARG_Input("win_down", true)
		Snapshot := LLM_Tooltip_GetAcceptSnapshot()
		Refused(Gate, Input := unset, Expected := unset, Generation := unset) {
			State.Calls := []
			AssertEqual(0, LLM_Tooltip_TryAcceptAutomation(Input?, State.Insert, Expected?, Generation?), Gate)
			AssertEqual("Automation request did not insert the prediction: " . Gate . ".", _LBF_Line(State, "LoggerWarn"))
			AssertEqual(0, State.Inserted.Length)
		}
		Refused("a modifier is physically held")
		AssertEqual(1, _LBF_Count(State, "_LLM_Accept_ReadInputSnapshot"), "without a snapshot the keyboard is read")
		Refused("the focus is not the control the prediction was rendered for", _LARG_Input("current_hwnd", 100))
		Replaced := "another prediction replaced the automation request's render"
		for Name, Value in Map("Record", {}, "Surface", {}, "ActiveIdx", 1, "Text", "first") {
			Other := LLM_Tooltip_GetAcceptSnapshot()
			Other.%Name% := Value
			Refused(Replaced, _LARG_Input(), Other)
		}
		Refused(Replaced, _LARG_Input(), 0)
		Refused("another acceptance owned the claim", _LARG_Input(), Snapshot, 29)
		State.Calls := []
		AssertEqual(1, LLM_Tooltip_TryAcceptAutomation(_LARG_Input(), State.Insert, Snapshot, 30))
		AssertEqual("second", State.Inserted[1]), AssertEqual(0, _LBF_Count(State, "LoggerWarn"))
		State.Inserted := []
		_LBF_Write("_Stub_LlmPresentedRecord", {Known: true, Value: 0})
		Refused("no prediction offers an acceptable snapshot", _LARG_Input())
		Refused(Replaced, _LARG_Input(), Snapshot)
	}
}
Test("LLM accept request: it inserts the exact render it named, or says why not", _LACD_RequestInsertsItsRender)

_LACD_QueuedRequest() {
	_LACD_Run(_Body)
	_Body(State, Record) {
		global _LLM_Automation_Pending, _LLM_Bridge_Active, _LLM_Automation_Generation
		_LBF_Stub(State, "LLM_Tooltip_TryAcceptAutomation")
		State.Answers["LLM_Tooltip_TryAcceptAutomation"] := true
		Queue(Changes := unset) {
			Request := {Presented: LLM_Tooltip_GetAcceptSnapshot(), Generation: 30, Cancelled: false, Callback: () => 0}
			if IsSet(Changes)
				for Name, Value in Changes.OwnProps()
					Request.%Name% := Value
			_LLM_Automation_Pending := Request, State.Calls := []
			return Request
		}
		Request := Queue()
		for Other in [0, {Presented: 0, Generation: 30, Cancelled: false, Callback: 0}]
			AssertEqual(0, _LLM_Automation_Accept(Other), "a request that is not the pending one")
		AssertTrue(_LLM_Automation_Pending == Request, "which stays pending")
		_LLM_Automation_Pending := 0
		AssertEqual(0, _LLM_Automation_Accept(Request), "nothing pending")
		for Changes in [{Cancelled: true}, {Generation: 29}] {
			Request := Queue(Changes)
			AssertEqual(0, _LLM_Automation_Accept(Request), "a cancelled or older request")
			AssertEqual(0, _LLM_Automation_Pending, "is consumed"), AssertEqual(0, Request.Callback)
		}
		Request := Queue(), _LLM_Bridge_Active := false
		AssertEqual(0, _LLM_Automation_Accept(Request), "a stopped bridge"), _LLM_Bridge_Active := true
		Request := Queue(), Suspend(true)
		AssertEqual(0, _LLM_Automation_Accept(Request), "a pause"), Suspend(false)
		AssertEqual(0, _LBF_Count(State, "LLM_Tooltip_TryAcceptAutomation"), "none of them reaches the offer")
		Request := Queue()
		Previous := Critical("Off")
		try {
			AssertEqual(1, _LLM_Automation_Accept(Request)), AssertEqual(0, A_IsCritical)
		} finally Critical(Previous)
		AssertEqual("LLM_Tooltip_TryAcceptAutomation,LLM_Engine_CancelTimer", _LBF_Order(State), "an insertion ends the pending request")
		Args := _LBF_Args(State, "LLM_Tooltip_TryAcceptAutomation")
		AssertFalse(Args.Has(1) || Args.Has(2), "the keyboard and the sender are the real ones")
		AssertTrue(Args[3] == Request.Presented), AssertEqual(30, Args[4])
		AssertEqual(0, _LLM_Automation_Pending), AssertEqual(0, Request.Callback)
		Input := _LARG_Input()
		AssertEqual(1, _LLM_Automation_Accept(Queue(), Input, State.Insert))
		Args := _LBF_Args(State, "LLM_Tooltip_TryAcceptAutomation")
		AssertTrue(Args[1] == Input && Args[2] == State.Insert)
		AssertEqual(0, _LBF_Count(State, "LLM_Engine_CancelTimer"), "a deterministic insertion leaves the engine alone")
		State.Answers["LLM_Tooltip_TryAcceptAutomation"] := false
		AssertEqual(0, _LLM_Automation_Accept(Queue())), AssertEqual(0, _LBF_Count(State, "LLM_Engine_CancelTimer"))
		State.Answers["LLM_Tooltip_TryAcceptAutomation"] := (*) => (_LLM_Automation_Generation := 31, true)
		AssertEqual(1, _LLM_Automation_Accept(Queue()))
		AssertEqual(0, _LBF_Count(State, "LLM_Engine_CancelTimer"), "a bridge restarted meanwhile keeps its own request")
		_LLM_Automation_Generation := 30
		State.Answers["LLM_Tooltip_TryAcceptAutomation"] := (*) => (_LLM_Bridge_Active := false, true)
		AssertEqual(1, _LLM_Automation_Accept(Queue()))
		AssertEqual(0, _LBF_Count(State, "LLM_Engine_CancelTimer"), "a bridge stopped meanwhile has none")
	}
}
Test("LLM accept request: a queued request runs once, for the bridge that took it", _LACD_QueuedRequest)
