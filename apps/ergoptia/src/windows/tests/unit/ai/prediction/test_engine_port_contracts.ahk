; apps/ergoptia/src/windows/tests/unit/ai/prediction/test_engine_port_contracts.ahk

; ==============================================================================
; MODULE: Prediction Engine Port Contracts (Windows)
; DESCRIPTION:
; The three ports of the prediction engine (ai/engine/prediction/ports.ahk):
; every method each of them requires, what an owner is refused for, the
; installation and its undoing, and the calls the default owners make.
;
; ROOT CAUSE ENCODED:
; A method missing from a port fails inside a timer thread or a network
; callback, long after the owner was installed. The contract names it at the
; installation, so it must list each method the engine calls.
; ==============================================================================

#Requires AutoHotkey v2.0





; ==================================
; ==================================
; ======= 1/ What Is Refused =======
; ==================================
; ==================================

; Port, contract name, required methods.
_LEPC_Contracts() {
	return [
		["timer", "TimerScheduler", ["After", "Cancel"]],
		["http", "HttpClient", ["Post", "Cancel"]],
		["tooltip", "TooltipRenderer", ["SetDisplayOpts", "Show", "ShowLoading", "IsVisible", "IsLoading",
			"PresentedToken", "Hide", "MarkChainStart", "MarkChainTiming"]],
	]
}

; An owner with every method of Methods but the ones at the skipped positions.
_LEPC_Owner(Methods, Skipped*) {
	Owner := {}
	for Index, Name in Methods {
		Kept := true
		for Position in Skipped
			Kept := Kept && Position != Index
		if Kept
			Owner.DefineProp(Name, { Call: (Args*) => 0 })
	}
	return Owner
}

; @returns {Error|String} The error Callback raises, "" when it raises none.
_LEPC_ErrorOf(Callback) {
	Raised := ""
	try
		Callback()
	catch as Err
		Raised := Err
	return Raised
}

_LEPC_EachMethodIsRequired() {
	for Contract in _LEPC_Contracts() {
		Port := Contract[1]
		Methods := Contract[3]
		Whole := _LEPC_Owner(Methods)
		AssertTrue(LLM_Engine_CheckPort(Port, Whole) == Whole, Port . ": a complete owner is handed back")
		for Index, Name in Methods {
			Refusal := _LEPC_ErrorOf(LLM_Engine_CheckPort.Bind(Port, _LEPC_Owner(Methods, Index)))
			AssertTrue(Refusal is TypeError, Port . ": an owner without " . Name . " is refused")
			AssertEqual(Contract[2] . " lacks: " . Name, Refusal.Message, Port . ": naming it")
		}
		Refusal := _LEPC_ErrorOf(LLM_Engine_CheckPort.Bind(Port, _LEPC_Owner(Methods, 1, 2)))
		AssertEqual(Contract[2] . " lacks: " . Methods[1] . ", " . Methods[2], Refusal.Message,
			Port . ": every missing method is named, in the contract's order")
		Refusal := _LEPC_ErrorOf(LLM_Engine_CheckPort.Bind(Port, "owner"))
		AssertTrue(Refusal is TypeError, Port . ": a value that is no object is refused")
		AssertEqual(Contract[2] . " must be an object.", Refusal.Message, Port . ": as such")
	}
}
Test("LLM engine ports: an owner needs each method of its contract", _LEPC_EachMethodIsRequired)

_LEPC_UnknownPorts() {
	Owner := _LEPC_Owner(["After", "Cancel"])
	for Check in [LLM_Engine_CheckPort, LLM_Engine_SetPort] {
		for Name in ["clock", "", 1] {
			Refusal := _LEPC_ErrorOf(Check.Bind(Name, Owner))
			AssertTrue(Refusal is ValueError, Check.Name . " <" . Name . ">: refused")
			AssertEqual("Unknown prediction engine port.", Refusal.Message, Check.Name . " <" . Name . ">: reason")
			AssertEqual(String(Name), Refusal.Extra, Check.Name . " <" . Name . ">: the name is given")
		}
	}
}
Test("LLM engine ports: an unknown port is refused by name", _LEPC_UnknownPorts)





; ===============================
; ===============================
; ======= 2/ Installation =======
; ===============================
; ===============================

_LEPC_Install() {
	First := _LEPC_Owner(["After", "Cancel"])
	Second := _LEPC_Owner(["After", "Cancel"])
	Default := _LLM_Engine_Port("timer")
	Previous := LLM_Engine_SetPort("timer", First)
	try {
		AssertEqual(0, Previous, "the default owner is announced as 0")
		AssertTrue(_LLM_Engine_Port("timer") == First, "the installed owner answers")
		AssertTrue(LLM_Engine_SetPort("timer", Second) == First, "a replacement hands back the one before")
		AssertTrue(_LLM_Engine_Port("timer") == Second, "and answers in its place")
		for Refused in [1, "", _LEPC_Owner(["After"])] {
			AssertTrue(_LEPC_ErrorOf(LLM_Engine_SetPort.Bind("timer", Refused)) is TypeError,
				"case " . A_Index . ": an owner outside the contract is refused")
			AssertTrue(_LLM_Engine_Port("timer") == Second, "case " . A_Index . ": and changes nothing")
		}
		AssertTrue(LLM_Engine_SetPort("timer", 0) == Second, "0 hands back the installed owner")
		AssertTrue(_LLM_Engine_Port("timer") == Default, "and puts the default back")
		AssertEqual(0, LLM_Engine_SetPort("timer", 0), "0 over the default changes nothing")
		AssertTrue(_LLM_Engine_Port("timer") == Default, "the default still answers")
	} finally LLM_Engine_SetPort("timer", Previous)
}
Test("LLM engine ports: an owner is installed, replaced and withdrawn whole", _LEPC_Install)





; =====================================
; =====================================
; ======= 3/ The Default Owners =======
; =====================================
; =====================================

; Runs Body with the function Target replaced by a recorder that returns
; Answer; returns the argument lists it was called with.
_LEPC_Recorded(Target, Answer, Body) {
	Calls := []
	AssertFalse(Target.HasOwnProp("Call"), Target.Name . " must be the real one before the fixture")
	Target.DefineProp("Call", { Call: (Self, Args*) => (Calls.Push(Args), Answer) })
	try
		Body()
	finally
		Target.DeleteProp("Call")
	return Calls
}

_LEPC_AssertArgs(Expected, Actual, Message) {
	AssertEqual(1, Actual.Length, Message . ": one call")
	AssertEqual(Expected.Length, Actual[1].Length, Message . ": argument count")
	for Index, Value in Expected
		AssertEqual(Value, Actual[1][Index], Message . ": argument " . Index)
}

; SetTimer reads a negative period as "once", and 0 as "delete".
_LEPC_NativeTimer() {
	Owner := LLM_ENGINE_DEFAULT_PORTS["timer"]
	Callback := () => 0
	_LEPC_AssertArgs([Callback, -250], _LEPC_Recorded(SetTimer, "", () => Owner.After(Callback, 250)),
		"After fires once, after the delay")
	_LEPC_AssertArgs([Callback, 0], _LEPC_Recorded(SetTimer, "", () => Owner.Cancel(Callback)),
		"Cancel deletes the timer")
}
Test("LLM engine ports: the default timer fires once and cancels", _LEPC_NativeTimer)

_LEPC_RemoteHttp() {
	Owner := LLM_ENGINE_DEFAULT_PORTS["http"]
	OnSuccess := (*) => 0
	OnFail := (*) => 0
	Current := () => true
	Entry := Map("Id", "a")
	Ids := []
	_LEPC_AssertArgs([Entry, "system", "context", 0.3, OnSuccess, OnFail, "tail", 64, "kind", 900, Current],
		_LEPC_Recorded(LLM_RemoteGenerate_Async, 41, () => Ids.Push(Owner.Post(Entry, "system", "context", 0.3,
			OnSuccess, OnFail, "tail", 64, "kind", 900, Current))), "Post hands every argument over")
	_LEPC_AssertArgs([Entry, "system", "context", 0.3, OnSuccess, OnFail, "", "", "", 0, 0],
		_LEPC_Recorded(LLM_RemoteGenerate_Async, 42, () => Ids.Push(Owner.Post(Entry, "system", "context", 0.3,
			OnSuccess, OnFail))), "Post without its optional arguments")
	AssertEqual(41, Ids[1], "the request id is handed back")
	AssertEqual(42, Ids[2], "for the short call too")
	_LEPC_AssertArgs(["api_test"], _LEPC_Recorded(LLM_RemoteCancelAllAsync, 1, () => Owner.Cancel("api_test")),
		"Cancel spares the kind it is given")
	_LEPC_AssertArgs([""], _LEPC_Recorded(LLM_RemoteCancelAllAsync, 1, () => Owner.Cancel()),
		"Cancel spares none by default")
}
Test("LLM engine ports: the default client sends and cancels remote requests", _LEPC_RemoteHttp)

_LEPC_Tooltip() {
	Owner := LLM_ENGINE_DEFAULT_PORTS["tooltip"]
	Opts := Map("info_parts", [])
	Slots := ["a", "b"]
	Meta := Map("app_name", "x")
	Token := {}
	Answers := []
	_LEPC_AssertArgs([Opts], _LEPC_Recorded(LLM_Tooltip_SetDisplayOpts, 1, () => Owner.SetDisplayOpts(Opts)),
		"SetDisplayOpts")
	_LEPC_AssertArgs([Slots, 2, true, Meta],
		_LEPC_Recorded(LLM_Tooltip_Show, 9, () => Answers.Push(Owner.Show(Slots, 2, true, Meta))), "Show")
	_LEPC_AssertArgs([Meta], _LEPC_Recorded(LLM_Tooltip_ShowLoading, 1, () => Owner.ShowLoading(Meta)), "ShowLoading")
	_LEPC_AssertArgs([], _LEPC_Recorded(LLM_Tooltip_IsVisible, 8, () => Answers.Push(Owner.IsVisible())), "IsVisible")
	_LEPC_AssertArgs([], _LEPC_Recorded(LLM_Tooltip_IsLoading, 7, () => Answers.Push(Owner.IsLoading())), "IsLoading")
	_LEPC_AssertArgs([],
		_LEPC_Recorded(LLM_Tooltip_GetPresentedToken, Token, () => Answers.Push(Owner.PresentedToken())),
		"PresentedToken")
	_LEPC_AssertArgs([Token], _LEPC_Recorded(LLM_Tooltip_HideExact, 6, () => Answers.Push(Owner.Hide(Token))), "Hide")
	for Index, Expected in [9, 8, 7, Token, 6]
		AssertEqual(Expected, Answers[Index], "answer " . Index . " is handed back")
}
Test("LLM engine ports: the default renderer drives the prediction tooltip", _LEPC_Tooltip)
