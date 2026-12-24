; tests/unit/ai/prediction/test_bridge_typing_source.ahk

; ==============================================================================
; MODULE: LLM Bridge Typing Source and Privacy
; DESCRIPTION:
; A rolling AI context belongs to one window, one control and one field. These
; cases check who may keep feeding a context, what a focus change drops, what a
; privacy probe reads and records, and which of its verdicts admit the text.
;
; FEATURES & RATIONALE:
; 1. The bridge fixture (_LBF_) lives here and serves the other bridge files: it
;    states every global the bridge reads, replaces its collaborators with
;    recording ports, and gives all of it back whatever the case did.
; 2. No native focus, timer, key or process is reached: each port answers what
;    the case states.
; ==============================================================================

#Requires AutoHotkey v2.0





; =================================
; =================================
; ======= 1/ Bridge fixture =======
; =================================
; =================================

; Two tooltip facades the headless runner leaves out with their window
; (core/ui/ui/tooltip/tooltip_llm.ahk): no prediction is drawn here, so none is
; inside its minimum display and no chain is timed, until a case says so.
LLM_Tooltip_InGracePeriod() {
	return false
}
LLM_Tooltip_MarkChainTimingOnly(NowTick) {
}

; What the bridge declares before anything runs, read at load, ahead of any test.
global _LBF_BOOT := Map(
	"buffer", _LLM_Bridge_Buffer, "generation", _LLM_Bridge_ContentGeneration,
	"active", _LLM_Bridge_Active, "observer", _LLM_Bridge_PrefixObserver,
	"source", _LLM_Bridge_BufferSource, "agent_safe", _LLM_Bridge_BufferAgentSafe,
	"agent_source", _LLM_Bridge_AgentBufferSource,
	"agent_generation", _LLM_Bridge_AgentContentGeneration,
	"app_cache", _LLM_Bridge_PrivacyAppCache, "agent_buffer", _LLM_Bridge_AgentBuffer,
	"agent_feeding", _LLM_Bridge_AgentFeeding, "error_tick", _LLM_Bridge_AgentFeedErrorTick,
	"char_fn", _LLM_Bridge_DispatcherCharFn, "key_fn", _LLM_Bridge_DispatcherKeyFn,
	"log_tick", _LLM_Bridge_LastLogTick, "claim", _LLM_AcceptInProgress,
	"armed", _LLM_PointerWatch_Armed, "cleanup", _LLM_PointerWatch_CleanupPending,
	"slot_generation", _LLM_SlotAccept_Generation)

; Every global a bridge case may change.
global _LBF_GLOBALS := ["_LLM_Bridge_Buffer", "_LLM_Bridge_ContentGeneration", "_LLM_Bridge_Active",
	"_LLM_Bridge_PrefixObserver", "_LLM_Bridge_BufferSource", "_LLM_Bridge_BufferAgentSafe",
	"_LLM_Bridge_AgentBufferSource", "_LLM_Bridge_AgentContentGeneration", "_LLM_Bridge_PrivacyAppCache",
	"_LLM_Bridge_AgentBuffer", "_LLM_Bridge_AgentFeeding", "_LLM_Bridge_AgentFeedErrorTick",
	"_LLM_Bridge_DispatcherCharFn", "_LLM_Bridge_DispatcherKeyFn", "_LLM_Bridge_LastLogTick",
	"_LLM_Bridge_ReadLiveFocus", "_LLM_AcceptInProgress", "_LLM_SlotAccept_Generation",
	"_LLM_PointerWatch_Armed", "_LLM_PointerWatch_CleanupPending", "_LLM_PointerWatch_LastX",
	"_LLM_PointerWatch_LastY", "_LLM_PointerWatch_MoveFn", "_LLM_PointerWatch_ActivityFn",
	"_LLM_Automation_Generation", "_LLM_Automation_Pending", "_LLM_Automation_Listening",
	"_LLM_Engine", "_LLM_Menu", "SFD_FIELD_CACHE", "SFD_FIELD_CACHE_TTL_MS",
	"LLM_BRIDGE_BUFFER_MAX_CHARS", "_PrefixDeferredGeneration", "_PrefixInputContextGeneration",
	"_PrefixInputHook", "_KS_PhysicalInputGeneration", "_TapHoldTapInDispatch",
	"_Stub_LlmTooltipCalls", "_Stub_LlmTooltipVisible", "_Stub_LlmTooltipLoading",
	"_Stub_LlmTooltipText", "_Stub_LlmPresentedRecord", "_Stub_WpmPushCalls", "_Stub_WpmRetractCalls"]

; The collaborators every bridge case replaces.
global _LBF_PORTS := ["SFD_EnsureFocusTracking", "SFD_IsSecureField", "_LLM_Engine_AppNameForAcceptSource",
	"LLM_Agent_WatchesTyping", "LLM_Agent_Setting", "LLM_Agent_OnTyping", "LLM_Agent_InvalidateTyping",
	"LLM_Engine_CancelTimer", "LLM_Engine_OnKeystroke", "LLM_Engine_StartTimer", "LLM_Engine_CancelInflight",
	"LLM_Engine_StopGeneration", "LLM_Engine_IsBusy", "TimerSetCallback", "SetTimer",
	"LoggerDebug", "LoggerInfo", "LoggerWarn", "LoggerError"]

; Reads a global by name, or tells that it holds nothing.
_LBF_Read(Name) {
	global
	if !IsSet(%Name%)
		return {Known: false, Value: 0}
	return {Known: true, Value: %Name%}
}

_LBF_Write(Name, Held) {
	global
	if Held.Known
		%Name% := Held.Value
	else
		%Name% := unset
}

; Records one call and gives the answer the case stated for it.
_LBF_Answer(State, Name, Self, Args*) {
	State.Calls.Push({Name: Name, Args: Args})
	Answer := State.Answers.Get(Name, "")
	return HasMethod(Answer, "Call") ? Answer.Call(Args*) : Answer
}

; Replaces more functions by recording ports, until the case ends.
_LBF_Stub(State, Names*) {
	for Name in Names {
		Fn := %Name%
		if Fn.HasOwnProp("Call")
			throw Error("The bridge fixture cannot adopt another observer of " . Name . ".")
		Fn.DefineProp("Call", {Call: _LBF_Answer.Bind(State, Name)})
		State.Installed.Push(Fn)
	}
}

; Replaces one function that answers through a reference: a recording port would
; keep the value and lose the variable. Port receives the function first.
_LBF_StubDirect(State, Name, Port) {
	Fn := %Name%
	if Fn.HasOwnProp("Call")
		throw Error("The bridge fixture cannot adopt another observer of " . Name . ".")
	Fn.DefineProp("Call", {Call: Port})
	State.Installed.Push(Fn)
}

; Gives a replaced function its own body back before the case ends.
_LBF_Unstub(State, Name) {
	Fn := %Name%
	Fn.DeleteProp("Call")
	for Index, Installed in State.Installed {
		if Installed == Fn {
			State.Installed.RemoveAt(Index)
			return
		}
	}
	throw Error("The bridge fixture never replaced " . Name . ".")
}

; How many times a port was called.
_LBF_Count(State, Name) {
	Count := 0
	for Call in State.Calls
		Count += Call.Name == Name ? 1 : 0
	return Count
}

; The arguments of the Nth call of a port.
_LBF_Args(State, Name, Nth := 1) {
	for Call in State.Calls {
		if Call.Name == Name && --Nth == 0
			return Call.Args
	}
	throw Error("The bridge never made that call to " . Name . ".")
}

; The recorded calls in order, restricted to Names when some are given.
_LBF_Order(State, Names*) {
	Wanted := Map()
	for Name in Names
		Wanted[Name] := true
	Order := ""
	for Call in State.Calls {
		if !Names.Length || Wanted.Has(Call.Name)
			Order .= (Order == "" ? "" : ",") . Call.Name
	}
	return Order
}

; The text of the Nth line a logger port received, its arguments filled in.
_LBF_Line(State, Level, Nth := 1) {
	Args := _LBF_Args(State, Level, Nth).Clone()
	Args.RemoveAt(1)
	return Format(Args*)
}

; The message of the error Fn raises, "" when it raises none.
_LBF_Raised(Fn) {
	Message := ""
	try Fn.Call()
	catch as Err
		Message := Type(Err) . ": " . Err.Message
	return Message
}

; Whether Fn gives the thread its interruptibility back.
_LBF_AssertInterruptible(Fn, Message) {
	Previous := Critical("Off")
	try {
		Fn.Call()
		AssertEqual(0, A_IsCritical, Message)
	} finally Critical(Previous)
}

; The source a context of the fixture belongs to.
_LBF_Source(Changes*) {
	Source := Map("hwnd", 101, "control", 102, "typing_epoch", 3,
		"input_focus_generation", 47, "input_element_id", "fixture:field")
	loop Changes.Length // 2
		Source[Changes[A_Index * 2 - 1]] := Changes[A_Index * 2]
	return Source
}

; Runs Body(State) on an active bridge that owns one ordinary field.
_LBF_Run(Body) {
	global _LBF_GLOBALS, _LBF_PORTS
	AssertFalse(A_IsSuspended, "a bridge case starts on a running driver")
	Saved := Map()
	for Name in _LBF_GLOBALS
		Saved[Name] := _LBF_Read(Name)
	State := {Calls: [], Answers: Map(), Installed: [], Focus: Map("hwnd", 101, "control", 102)}
	State.Answers["LLM_Agent_WatchesTyping"] := false
	State.Answers["LLM_Agent_Setting"] := (*) => []
	State.Answers["SFD_IsSecureField"] := false
	State.Answers["_LLM_Engine_AppNameForAcceptSource"] := "fixture.exe"
	State.Answers["LLM_Engine_IsBusy"] := false
	State.Answers["LLM_Engine_StartTimer"] := true
	PreviousCritical := Critical("On")
	try {
		_LBF_State(State)
		_LBF_Stub(State, _LBF_PORTS*)
		Body.Call(State)
	} finally {
		if A_IsSuspended
			Suspend(false)
		for Fn in State.Installed
			Fn.DeleteProp("Call")
		for Name in _LBF_GLOBALS
			_LBF_Write(Name, Saved[Name])
		Critical(PreviousCritical)
	}
}

; The state every case starts from: values no default could be taken for.
_LBF_State(State) {
	global
	_LLM_Bridge_Buffer := "", _LLM_Bridge_ContentGeneration := 5, _LLM_Bridge_Active := true
	_LLM_Bridge_PrefixObserver := 0, _LLM_Bridge_BufferAgentSafe := true
	_LLM_Bridge_BufferSource := _LBF_Source(), _LLM_Bridge_AgentBufferSource := _LBF_Source()
	_LLM_Bridge_AgentContentGeneration := 7, _LLM_Bridge_PrivacyAppCache := 0
	_LLM_Bridge_AgentBuffer := "", _LLM_Bridge_AgentFeeding := false, _LLM_Bridge_AgentFeedErrorTick := 0
	_LLM_Bridge_DispatcherCharFn := 0, _LLM_Bridge_DispatcherKeyFn := 0, _LLM_Bridge_LastLogTick := 0
	_LLM_Bridge_ReadLiveFocus := () => State.Focus.Clone()
	_LLM_AcceptInProgress := false, _LLM_SlotAccept_Generation := 20
	_LLM_PointerWatch_Armed := false, _LLM_PointerWatch_CleanupPending := false
	_LLM_PointerWatch_LastX := unset, _LLM_PointerWatch_LastY := unset
	_LLM_PointerWatch_MoveFn := unset, _LLM_PointerWatch_ActivityFn := unset
	_LLM_Automation_Generation := 30, _LLM_Automation_Pending := 0, _LLM_Automation_Listening := false
	_LLM_Engine := Map("enabled", true, "request_id", 10, "last_buffer", "seed",
		"active_request_signature", "signature", "disable_password_fields", true,
		"disabled_apps", [], "after_hotstring", true, "while_hotstring_tooltip", "wait",
		"reset_on_nav", false, "timer_active", false, "pending_timer", "")
	_LLM_Menu := Map()
	SFD_FIELD_CACHE := Map("hwnd", 102, "secure", false, "at", A_TickCount,
		"element_id", "fixture:field", "focus_generation", 47, "verdict_generation", 47,
		"current_element_id", "fixture:field", "focus_hook", 0, "focus_callback", 0,
		"focus_tracking_active", true, "pending_hwnd", 0, "pending_generation", 0)
	SFD_FIELD_CACHE_TTL_MS := 600000
	_PrefixDeferredGeneration := 3, _PrefixInputContextGeneration := 13, _PrefixInputHook := 0
	_KS_PhysicalInputGeneration := 11, _TapHoldTapInDispatch := ""
	_Stub_LlmTooltipCalls := [], _Stub_LlmTooltipVisible := false, _Stub_LlmTooltipLoading := false
	_Stub_LlmTooltipText := "", _Stub_LlmPresentedRecord := 0
	_Stub_WpmPushCalls := [], _Stub_WpmRetractCalls := []
}





; ==================================
; ==================================
; ======= 2/ Before anything =======
; ==================================
; ==================================

_LBF_BootState() {
	global _LBF_BOOT, LLM_BRIDGE_BUFFER_MAX_CHARS, _LLM_BRIDGE_AGENT_FEED_ERROR_THROTTLE_MS
	global _LLM_ACCEPT_CLAIM_RELEASE_DELAY_MS, _LLM_POINTER_POLL_MS, _LLM_HOTSTRING_CHAIN_OFFSET_SEC
	global _LLM_INFINITE_TOOLTIP_SEC, _LLM_MIN_TOOLTIP_DURATION_SEC
	for Name in ["buffer", "agent_buffer"]
		AssertEqual("", _LBF_BOOT[Name], Name . " starts empty")
	for Name in ["generation", "active", "observer", "source", "agent_source", "agent_generation",
		"app_cache", "agent_feeding", "error_tick", "char_fn", "key_fn", "log_tick", "claim",
		"armed", "cleanup", "slot_generation"]
		AssertEqual(0, _LBF_BOOT[Name], Name . " starts at nothing")
	AssertEqual(1, _LBF_BOOT["agent_safe"], "an empty context holds nothing the agent may not read")
	AssertEqual(10000, LLM_BRIDGE_BUFFER_MAX_CHARS, "the context covers the longest ctx_chars setting")
	AssertEqual(60000, _LLM_BRIDGE_AGENT_FEED_ERROR_THROTTLE_MS, "one observer error a minute")
	AssertEqual(25, _LLM_ACCEPT_CLAIM_RELEASE_DELAY_MS, "the claim outlives its own key's callbacks")
	AssertEqual(50, _LLM_POINTER_POLL_MS, "the pointer is sampled twenty times a second")
	AssertEqual(0.05, _LLM_HOTSTRING_CHAIN_OFFSET_SEC, "the chain follows the tooltip by 50 ms")
	AssertEqual(86400, _LLM_INFINITE_TOOLTIP_SEC, "a tooltip without a duration lasts a day")
	AssertEqual(0.05, _LLM_MIN_TOOLTIP_DURATION_SEC, "no tooltip lasts less than 50 ms")
}
Test("LLM bridge: it loads stopped, empty and with its documented limits", _LBF_BootState)





; =====================================
; =====================================
; ======= 3/ Who owns a context =======
; =====================================
; =====================================

_LBF_SameSourceTable() {
	Full := Map("hwnd", 101, "control", 102)
	for Row in [
		["the same target", Full, Full.Clone(), true],
		["the smallest handles", Map("hwnd", 1, "control", 1), Map("hwnd", 1, "control", 1), true],
		["another window", Full, Map("hwnd", 100, "control", 102), false],
		["another control", Full, Map("hwnd", 101, "control", 103), false],
		["no window on either side", Map("hwnd", 0, "control", 102), Map("hwnd", 0, "control", 102), false],
		["no control on either side", Map("hwnd", 101, "control", 0), Map("hwnd", 101, "control", 0), false],
		["window unknown on both sides", Map("control", 102), Map("control", 102), false],
		["control unknown on both sides", Map("hwnd", 101), Map("hwnd", 101), false],
		["window unknown in the second", Map("hwnd", 1, "control", 102), Map("control", 102), false],
		["control unknown in the second", Map("hwnd", 101, "control", 1), Map("hwnd", 101), false],
		["no first source", 0, Full, false],
		["no second source", Full, 0, false],
		["no source at all", "", "", false]]
		AssertEqual(Row[4], _LLM_Bridge_SameTypingSource(Row[2], Row[3]) ? true : false, Row[1])
}
Test("LLM bridge source: only two known and equal targets are one source", _LBF_SameSourceTable)

_LBF_FieldTable() {
	_LBF_Run(_Body)
	_Body(State) {
		global SFD_FIELD_CACHE
		AssertTrue(_LLM_Bridge_TypingFieldCurrent(_LBF_Source()), "the focused field is current")
		AssertFalse(_LLM_Bridge_TypingFieldCurrent(0), "no source has no field")
		AssertFalse(_LLM_Bridge_TypingFieldCurrent(_LBF_Source("input_focus_generation", 46)), "a focus change ends the field")
		AssertFalse(_LLM_Bridge_TypingFieldCurrent(_LBF_Source("input_element_id", "fixture:other")), "another element is another field")
		Bare := Map("input_focus_generation", 47)
		AssertFalse(_LLM_Bridge_TypingFieldCurrent(Bare), "an unnamed element is not the named one")
		SFD_FIELD_CACHE["current_element_id"] := ""
		AssertTrue(_LLM_Bridge_TypingFieldCurrent(Bare), "a field no reader named matches a source without a name")
		for Generation in [1, -2] {
			SFD_FIELD_CACHE["focus_generation"] := Generation
			AssertFalse(_LLM_Bridge_TypingFieldCurrent(Map()), "a source without a focus generation is never current")
		}
	}
}
Test("LLM bridge source: a field is its focus generation and its element", _LBF_FieldTable)

_LBF_BindKeepsTheOwnedContext() {
	_LBF_Run(_Body)
	_Body(State) {
		global _LLM_Bridge_Buffer, _LLM_Bridge_ContentGeneration, _LLM_Bridge_BufferSource, _LLM_Engine
		global _LLM_Bridge_Active, _LLM_Bridge_AgentBuffer, _LLM_Bridge_AgentBufferSource
		global _LLM_Bridge_AgentContentGeneration
		_LLM_Bridge_Buffer := "kept"
		Owned := _LLM_Bridge_BufferSource
		AssertTrue(_LLM_Bridge_BindTypingSource(State.Focus, true) == Owned, "the same field keeps its owner")
		AssertEqual("kept", _LLM_Bridge_Buffer, "and its context")
		AssertEqual(5, _LLM_Bridge_ContentGeneration, "without a new content generation")
		AssertEqual("seed", _LLM_Engine["last_buffer"], "nor a word to the engine")
		_LLM_Bridge_AgentBuffer := "agent"
		AssertFalse(_LLM_Bridge_BindTypingSource(State.Focus, false), "the agent feed owns nothing while predictions run")
		_LLM_Bridge_Active := false
		AssertFalse(_LLM_Bridge_BindTypingSource(State.Focus, true), "a stopped bridge owns no prediction context")
		AssertEqual("kept", _LLM_Bridge_Buffer, "a refused binding edits nothing")
		AssertTrue(_LLM_Bridge_BindTypingSource(State.Focus, false) == _LLM_Bridge_AgentBufferSource, "the stopped bridge serves the agent")
		AssertEqual("agent", _LLM_Bridge_AgentBuffer, "whose context stays")
		AssertEqual(7, _LLM_Bridge_AgentContentGeneration, "at its generation")
		Suspend(true)
		AssertFalse(_LLM_Bridge_BindTypingSource(State.Focus, false), "a paused driver binds nothing")
		Suspend(false)
		_LBF_AssertInterruptible(() => _LLM_Bridge_BindTypingSource(State.Focus, false), "binding gives the thread back")
	}
}
Test("LLM bridge source: the same field keeps its context, a refused binding edits nothing", _LBF_BindKeepsTheOwnedContext)

; Each way a context can stop belonging to the live field.
_LBF_Departures() {
	return Map(
		"another window", (State) => State.Focus["hwnd"] := 100,
		"another control", (State) => State.Focus["control"] := 103,
		"a new input epoch", (State) => _LBF_Write("_PrefixDeferredGeneration", {Known: true, Value: 4}),
		"a focus change", (State) => _LBF_Read("SFD_FIELD_CACHE").Value["focus_generation"] := 48,
		"another element", (State) => _LBF_Read("SFD_FIELD_CACHE").Value["current_element_id"] := "fixture:next")
}

_LBF_BindDropsTheOldContext() {
	for Label, Leave in _LBF_Departures()
		for Active in [true, false]
			_LBF_Run(_Body.Bind(Label, Leave, Active))
	_Body(Label, Leave, Active, State) {
		global _LLM_Bridge_Buffer, _LLM_Bridge_ContentGeneration, _LLM_Bridge_BufferSource, _LLM_Engine
		global _LLM_Bridge_Active, _LLM_Bridge_AgentBuffer, _LLM_Bridge_AgentBufferSource
		global _LLM_Bridge_AgentContentGeneration, _PrefixDeferredGeneration, SFD_FIELD_CACHE
		_LLM_Bridge_Active := Active
		_LLM_Bridge_Buffer := "secret", _LLM_Bridge_AgentBuffer := "secret"
		OldPrediction := _LLM_Bridge_BufferSource, OldAgent := _LLM_Bridge_AgentBufferSource
		Leave.Call(State)
		Bound := _LLM_Bridge_BindTypingSource(State.Focus, Active)
		AssertEqual(Active ? "" : "secret", _LLM_Bridge_Buffer, Label . ": prediction context")
		AssertEqual(Active ? "secret" : "", _LLM_Bridge_AgentBuffer, Label . ": agent context")
		AssertEqual(Active ? 6 : 5, _LLM_Bridge_ContentGeneration, Label . ": prediction generation")
		AssertEqual(Active ? 7 : 8, _LLM_Bridge_AgentContentGeneration, Label . ": agent generation")
		AssertEqual(Active ? "" : "seed", _LLM_Engine["last_buffer"], Label . ": the engine forgets the old text")
		AssertTrue(Bound == (Active ? _LLM_Bridge_BufferSource : _LLM_Bridge_AgentBufferSource), Label . ": the new owner is published")
		AssertTrue((Active ? OldAgent : OldPrediction) == (Active ? _LLM_Bridge_AgentBufferSource : _LLM_Bridge_BufferSource), Label . ": the other context keeps its owner")
		AssertEqual(State.Focus["hwnd"], Bound["hwnd"], Label), AssertEqual(State.Focus["control"], Bound["control"], Label)
		AssertEqual(_PrefixDeferredGeneration, Bound["typing_epoch"], Label . ": the owner carries the epoch")
		AssertEqual(SFD_FIELD_CACHE["focus_generation"], Bound["input_focus_generation"], Label . ": and the focus generation")
		AssertEqual(SFD_FIELD_CACHE["current_element_id"], Bound["input_element_id"], Label . ": and the element")
		AssertEqual(2, State.Focus.Count, Label . ": the caller's receipt is left alone")
	}
}
Test("LLM bridge source: leaving the field starts an empty context under a new owner", _LBF_BindDropsTheOldContext)

_LBF_BindRefusesAnUnknownTarget() {
	for Active in [true, false]
		_LBF_Run(_Body.Bind(Active))
	_Body(Active, State) {
		global _LLM_Bridge_Active, _LLM_Bridge_Buffer, _LLM_Bridge_AgentBuffer, _LLM_Bridge_AgentBufferSource
		global _LLM_Bridge_BufferSource, _LLM_Bridge_AgentContentGeneration, _PrefixDeferredGeneration
		_LLM_Bridge_Active := Active
		_LLM_Bridge_Buffer := "secret", _LLM_Bridge_AgentBuffer := "secret"
		AssertEqual(0, _LLM_Bridge_BindTypingSource(Map("hwnd", 101, "control", 0), Active), "no control, no owner")
		AssertEqual("", Active ? _LLM_Bridge_Buffer : _LLM_Bridge_AgentBuffer, "the context left behind is dropped all the same")
		if !Active {
			AssertEqual(0, _LLM_Bridge_AgentBufferSource, "the agent context has no owner any more")
			AssertEqual(8, _LLM_Bridge_AgentContentGeneration, "and its readers are retired")
		}
		; A context whose owner carries no epoch was never bound: it is not reused.
		for Epoch in [1, -2] {
			Orphan := _LBF_Source()
			Orphan.Delete("typing_epoch")
			_LLM_Bridge_BufferSource := Orphan, _LLM_Bridge_AgentBufferSource := Orphan
			_PrefixDeferredGeneration := Epoch
			Bound := _LLM_Bridge_BindTypingSource(State.Focus, Active)
			AssertFalse(Bound == Orphan, "an owner without an epoch is replaced")
			AssertEqual(Epoch, Bound["typing_epoch"])
		}
	}
}
Test("LLM bridge source: an unknown target owns nothing and still drops the old text", _LBF_BindRefusesAnUnknownTarget)





; ==========================================
; ==========================================
; ======= 4/ Is a typed text current =======
; ==========================================
; ==========================================

_LBF_StateCurrentTable() {
	for Active in [true, false] {
		_LBF_Run(_Current.Bind(Active, "untouched", (*) => 0, true))
		_LBF_Run(_Current.Bind(Active, "paused", (*) => Suspend(true), false))
		_LBF_Run(_Current.Bind(Active, "bridge switched", _Switch, false))
		_LBF_Run(_Current.Bind(Active, "context taken by another control", _Reown, false))
		_LBF_Run(_Current.Bind(Active, "text edited", _Edit, false))
		for Label, Leave in _LBF_Departures()
			_LBF_Run(_Current.Bind(Active, Label, Leave, Label == "another window" || Label == "another control"))
	}
	_Switch(State) {
		global _LLM_Bridge_Active := !_LLM_Bridge_Active
	}
	_Edit(State) {
		global _LLM_Bridge_ContentGeneration, _LLM_Bridge_AgentContentGeneration, _LLM_Bridge_Active
		if _LLM_Bridge_Active
			_LLM_Bridge_ContentGeneration += 1
		else
			_LLM_Bridge_AgentContentGeneration += 1
	}
	_Reown(State) {
		global _LLM_Bridge_BufferSource, _LLM_Bridge_AgentBufferSource
		_LLM_Bridge_BufferSource := _LBF_Source("control", 103), _LLM_Bridge_AgentBufferSource := _LBF_Source("control", 103)
	}
	_Current(Active, Label, Change, Expected, State) {
		global _LLM_Bridge_Active, _PrefixDeferredGeneration
		_LLM_Bridge_Active := Active
		Generation := Active ? 5 : 7
		Change.Call(State)
		AssertEqual(Expected, _LLM_Bridge_TypingStateCurrent(_LBF_Source(), Active, Generation) ? true : false,
			Label . ", active " . Active . ": the RAM state")
		if Label != "untouched"
			return
		AssertFalse(_LLM_Bridge_TypingStateCurrent(_LBF_Source(), Active, Generation + 1), "a newer text is not this one")
		Bare := _LBF_Source()
		Bare.Delete("typing_epoch")
		for Epoch in [1, -2] {
			_PrefixDeferredGeneration := Epoch
			AssertFalse(_LLM_Bridge_TypingStateCurrent(Bare, Active, Generation), "a source without an epoch is never current")
		}
	}
}
Test("LLM bridge source: every owner change retires the text already read", _LBF_StateCurrentTable)

_LBF_SourceCurrentReadsFocusOnce() {
	_LBF_Run(_Body)
	_Body(State) {
		global _LLM_Bridge_ReadLiveFocus, _LLM_Bridge_ContentGeneration
		Probe := {Focus: 0, Guard: 0}
		_LLM_Bridge_ReadLiveFocus := () => (Probe.Focus += 1, State.Focus.Clone())
		Current := (Fn := unset) => _LLM_Bridge_TypingSourceCurrent(_LBF_Source(), true, 5, Fn?)
		AssertTrue(Current.Call(), "the focused field is current without a guard")
		AssertTrue(Current.Call(() => (Probe.Guard += 1, true)), "and with a guard that agrees")
		AssertEqual(2, Probe.Guard, "the guard is asked before and after the native read")
		AssertEqual(2, Probe.Focus, "one native read each")
		AssertFalse(Current.Call(() => false), "a refused guard refuses")
		AssertEqual(2, Probe.Focus, "without a native read")
		AssertFalse(Current.Call(() => (Probe.Guard += 1) == 3), "a guard retired during the read refuses")
		AssertFalse(Current.Call(() => (Probe.Guard += 1, _LLM_Bridge_ContentGeneration := Probe.Guard == 6 ? 6 : 5, true)),
			"a guard that lets a newer text in refuses the older one")
		_LLM_Bridge_ContentGeneration := 5
		State.Focus["control"] := 103
		AssertFalse(Current.Call(), "the focus moved to another control")
		State.Focus["control"] := 102
		_LLM_Bridge_ReadLiveFocus := () => (_LLM_Bridge_ContentGeneration := 6, State.Focus.Clone())
		AssertFalse(Current.Call(), "text typed during the native read retires the older one")
	}
}
Test("LLM bridge source: the native focus is read once, between two checks", _LBF_SourceCurrentReadsFocusOnce)





; ===========================================
; ===========================================
; ======= 5/ The cached field verdict =======
; ===========================================
; ===========================================

_LBF_CachedVerdictTable() {
	_LBF_Run(_Body)
	_Body(State) {
		global SFD_FIELD_CACHE
		Fresh(Extra*) {
			Focus := Map("hwnd", 101, "control", 102)
			loop Extra.Length // 2
				Focus[Extra[A_Index * 2 - 1]] := Extra[A_Index * 2]
			return Focus
		}
		Verdict(Focus := unset) => _LLM_Bridge_CachedTypingSecure(_LBF_Source(), Focus?) ? true : false
		AssertFalse(Verdict(), "a field read as ordinary is ordinary")
		AssertFalse(Verdict(Fresh()), "a focus receipt without a native answer adds nothing")
		AssertTrue(_LLM_Bridge_CachedTypingSecure(_LBF_Source("input_focus_generation", 46)), "a field left behind is private")
		AssertTrue(Verdict(Map("hwnd", 101, "control", 103)), "another control says nothing of this one")
		AssertFalse(Verdict(Fresh("NativeConclusive", 1, "NativeSecure", 0)), "the native read finds an ordinary field")
		AssertTrue(Verdict(Fresh("NativeConclusive", 1, "NativeSecure", 1)), "the native read finds a password field")
		for Row in [["1", 0], [2, 0], ["", 0], [1, "0"], [1, 2], [0, 2], [0, "0"]]
			AssertTrue(Verdict(Fresh("NativeConclusive", Row[1], "NativeSecure", Row[2])), "a malformed native answer is private")
		AssertTrue(Verdict(Fresh("NativeConclusive", 1)), "half a native answer is private")
		AssertTrue(Verdict(Fresh("NativeSecure", 0)), "either half")
		AssertFalse(Verdict(Fresh("NativeConclusive", 0, "NativeSecure", 1)), "an undecided read leaves the exact field verdict")
		AssertFalse(Verdict(Fresh("NativeConclusive", 0, "NativeSecure", 0)), "whatever it guessed")
		SFD_FIELD_CACHE["secure"] := true
		AssertTrue(Verdict(), "a field read as a password is private")
		AssertFalse(Verdict(Fresh("NativeConclusive", 1, "NativeSecure", 0)), "until the native read decides otherwise")
		SFD_FIELD_CACHE["secure"] := false, SFD_FIELD_CACHE["at"] := 0
		_LBF_Write("SFD_FIELD_CACHE_TTL_MS", {Known: true, Value: 0})
		AssertTrue(Verdict(), "an expired verdict is unknown, and unknown is private")
		_LBF_Write("SFD_FIELD_CACHE_TTL_MS", {Known: true, Value: 600000})
		SFD_FIELD_CACHE["at"] := A_TickCount
		SFD_FIELD_CACHE["element_id"] := "hwnd:102", SFD_FIELD_CACHE["current_element_id"] := "hwnd:102"
		Native := _LBF_Source("input_element_id", "hwnd:102")
		AssertFalse(_LLM_Bridge_CachedTypingSecure(Native), "a cached native verdict serves a read that says nothing")
		AssertTrue(_LLM_Bridge_CachedTypingSecure(Native, Fresh("NativeConclusive", 0, "NativeSecure", 1)), "an undecided native read revokes the older native verdict")
		SFD_FIELD_CACHE["element_id"] := "", SFD_FIELD_CACHE["current_element_id"] := ""
		Unnamed := _LBF_Source()
		Unnamed.Delete("input_element_id")
		AssertTrue(_LLM_Bridge_CachedTypingSecure(Unnamed), "a field no reader named has no verdict")
	}
}
Test("LLM bridge privacy: a field is ordinary only on an exact verdict", _LBF_CachedVerdictTable)





; ===================================
; ===================================
; ======= 6/ Privacy receipts =======
; ===================================
; ===================================

_LBF_ReceiptOfAnOrdinaryField() {
	_LBF_Run(_Body)
	_Body(State) {
		global _LLM_Bridge_PrivacyAppCache, _LLM_Engine
		Source := _LBF_Source()
		Before := A_TickCount
		Receipt := _LLM_Bridge_ReadTypingPrivacy(Source, false)
		AssertEqual("SFD_EnsureFocusTracking,SFD_IsSecureField", _LBF_Order(State), "the field is tracked, then read")
		AssertEqual(102, _LBF_Args(State, "SFD_IsSecureField")[1], "on the typed control")
		AssertEqual(0, Receipt["source_secure"], "an ordinary field")
		AssertEqual("", Receipt["source_app"], "no exclusion list needs the application")
		AssertEqual(0, Receipt["agent_apps"].Length, "nor the agent's")
		AssertEqual(47, Receipt["secure_focus_generation"], "the verdict belongs to one focus")
		AssertTrue(Receipt["secure_at"] >= Before && Receipt["secure_at"] <= A_TickCount, "and to one moment")
		AssertEqual(101, Receipt["hwnd"]), AssertEqual(102, Receipt["control"])
		AssertEqual(5, Source.Count, "the source is left alone")
		AssertEqual(0, _LLM_Bridge_PrivacyAppCache, "no application was read")
		State.Answers["SFD_IsSecureField"] := true
		AssertEqual(1, _LLM_Bridge_ReadTypingPrivacy(Source, false)["source_secure"], "a password field")
		State.Answers["SFD_IsSecureField"] := (*) => _LBF_Throw("probe failed")
		AssertEqual(1, _LLM_Bridge_ReadTypingPrivacy(Source, false)["source_secure"], "a failed read is private")
		State.Answers["SFD_IsSecureField"] := false
		_LLM_Engine.Delete("disable_password_fields"), _LLM_Engine.Delete("disabled_apps")
		State.Calls := []
		AssertEqual(0, _LLM_Bridge_ReadTypingPrivacy(Source, false)["source_secure"], "the filter is on by default")
		AssertEqual(1, _LBF_Count(State, "SFD_IsSecureField"))
		AssertEqual(0, _LBF_Count(State, "_LLM_Engine_AppNameForAcceptSource"), "and no list excludes anything by default")
	}
}
Test("LLM bridge privacy: a receipt states the field, the focus and the moment", _LBF_ReceiptOfAnOrdinaryField)

_LBF_Throw(Message) {
	throw Error(Message)
}

_LBF_ReceiptReadsOnlyWhatIsAsked() {
	_LBF_Run(_Body)
	_Body(State) {
		global _LLM_Engine
		_LLM_Engine["disable_password_fields"] := false
		Receipt := _LLM_Bridge_ReadTypingPrivacy(_LBF_Source(), false)
		AssertEqual("", _LBF_Order(State), "with the filter off nothing is probed")
		AssertEqual(1, Receipt["source_secure"], "and an unread field is not declared ordinary")
		Apps := ["slack.exe"]
		State.Answers["LLM_Agent_Setting"] := Apps
		Receipt := _LLM_Bridge_ReadTypingPrivacy(_LBF_Source(), true)
		AssertEqual("SFD_EnsureFocusTracking,LLM_Agent_Setting,_LLM_Engine_AppNameForAcceptSource,SFD_IsSecureField",
			_LBF_Order(State), "the agent has its own filter, which nothing turns off")
		AssertEqual("agent_disabled_apps", _LBF_Args(State, "LLM_Agent_Setting")[1])
		AssertEqual(0, Receipt["source_secure"])
		AssertEqual("fixture.exe", Receipt["source_app"])
		AssertEqual("slack.exe", Receipt["agent_apps"][1])
		AssertFalse(Receipt["agent_apps"] == Apps, "the receipt keeps its own copy of the list")
		State.Calls := []
		Receipt := _LLM_Bridge_ReadTypingPrivacy(_LBF_Source("control", 1), true, ["given.exe"])
		AssertEqual(0, _LBF_Count(State, "LLM_Agent_Setting"), "a list already read is not read again")
		AssertEqual("given.exe", Receipt["agent_apps"][1])
		AssertEqual(1, _LBF_Count(State, "_LLM_Engine_AppNameForAcceptSource"))
		State.Calls := []
		Receipt := _LLM_Bridge_ReadTypingPrivacy(_LBF_Source("control", 2), true, 0)
		AssertEqual(0, Receipt["agent_apps"], "a malformed list is recorded as no list")
		AssertEqual(1, _LBF_Count(State, "_LLM_Engine_AppNameForAcceptSource"), "and still names the application")
	}
}
Test("LLM bridge privacy: a receipt probes only what a filter asks for", _LBF_ReceiptReadsOnlyWhatIsAsked)

_LBF_ReceiptReusesTheApplication() {
	_LBF_Run(_Body)
	_Body(State) {
		global _LLM_Engine, _LLM_Bridge_PrivacyAppCache, SFD_FIELD_CACHE, SFD_FIELD_CACHE_TTL_MS
		_LLM_Engine["disabled_apps"] := ["other.exe"]
		Before := A_TickCount
		AssertEqual("fixture.exe", _LLM_Bridge_ReadTypingPrivacy(_LBF_Source(), false)["source_app"], "the list needs the application")
		Cached := _LLM_Bridge_PrivacyAppCache
		AssertEqual("fixture.exe", Cached["app"]), AssertEqual(47, Cached["focus_generation"])
		AssertEqual(101, Cached["hwnd"]), AssertEqual(102, Cached["control"])
		AssertTrue(Cached["at"] >= Before && Cached["at"] <= A_TickCount, "the cache is dated")
		State.Answers["_LLM_Engine_AppNameForAcceptSource"] := "renamed.exe"
		AssertEqual("fixture.exe", _LLM_Bridge_ReadTypingPrivacy(_LBF_Source(), false)["source_app"], "the same focus keeps it")
		AssertEqual(1, _LBF_Count(State, "_LLM_Engine_AppNameForAcceptSource"), "without a second lookup")
		AssertTrue(_LLM_Bridge_PrivacyAppCache == Cached, "nor a new cache")
		for Label, Spoil in Map(
			"focus is not tracked", () => SFD_FIELD_CACHE["focus_tracking_active"] := false,
			"another control was read", () => Cached["control"] := 103,
			"the focus changed", () => Cached["focus_generation"] := 46,
			"the entry expired", () => SFD_FIELD_CACHE_TTL_MS := 0,
			"nothing was read", () => _LLM_Bridge_PrivacyAppCache := 0) {
			SFD_FIELD_CACHE["focus_tracking_active"] := true, SFD_FIELD_CACHE_TTL_MS := 600000
			Cached := _LBF_Source("focus_generation", 47, "at", A_TickCount, "app", "stale.exe")
			_LLM_Bridge_PrivacyAppCache := Cached
			Spoil.Call()
			AssertEqual("renamed.exe", _LLM_Bridge_ReadTypingPrivacy(_LBF_Source(), false)["source_app"], Label)
			AssertEqual("renamed.exe", _LLM_Bridge_PrivacyAppCache["app"], Label . ": the new name is kept")
		}
		_LLM_Engine["disabled_apps"] := "not a list"
		SFD_FIELD_CACHE_TTL_MS := 600000
		AssertEqual("renamed.exe", _LLM_Bridge_ReadTypingPrivacy(_LBF_Source(), false)["source_app"], "a malformed list still names the application")
	}
}
Test("LLM bridge privacy: the application is looked up once per focus", _LBF_ReceiptReusesTheApplication)





; =========================================
; =========================================
; ======= 7/ What a receipt permits =======
; =========================================
; =========================================

_LBF_Receipt(Changes*) {
	Receipt := _LBF_Source("source_secure", false, "source_app", "fixture.exe", "agent_apps", [],
		"secure_focus_generation", 47, "secure_at", A_TickCount)
	loop Changes.Length // 2
		Receipt[Changes[A_Index * 2 - 1]] := Changes[A_Index * 2]
	return Receipt
}

_LBF_AllowedTable() {
	_LBF_Run(_Body)
	_Body(State) {
		global _LLM_Engine
		Allowed(ForAgent, Changes*) => _LLM_Bridge_TypingPrivacyAllowed(_LBF_Receipt(Changes*), ForAgent) ? true : false
		AssertTrue(_LLM_Bridge_TypingPrivacyAllowed(_LBF_Receipt()), "an ordinary field feeds the predictions")
		AssertTrue(Allowed(true), "and the agent")
		for ForAgent in [false, true] {
			AssertFalse(Allowed(ForAgent, "source_secure", true), "a password field feeds nothing")
			AssertFalse(Allowed(ForAgent, "secure_focus_generation", 46), "nor a verdict from an older focus")
			_LLM_Engine["disabled_apps"] := ["FIXTURE"]
			AssertFalse(Allowed(ForAgent), "nor an excluded application")
			_LLM_Engine["disabled_apps"] := []
			_LLM_Engine.Delete("disable_password_fields")
			AssertFalse(Allowed(ForAgent, "source_secure", true), "the filter is on by default")
			_LLM_Engine["disable_password_fields"] := false
			AssertEqual(!ForAgent, Allowed(ForAgent, "source_secure", true), "turned off, it still protects the agent")
			AssertEqual(!ForAgent, Allowed(ForAgent, "secure_focus_generation", 46), "stale verdicts too")
			_LLM_Engine["disable_password_fields"] := true
		}
	}
}
Test("LLM bridge privacy: a secure, stale or excluded source feeds nothing", _LBF_AllowedTable)

_LBF_AgentExclusionTable() {
	_LBF_Run(_Body)
	_Body(State) {
		global _LLM_Menu
		Allowed(Menu, Apps, App := "slack.exe", ForAgent := true) {
			_LLM_Menu := Menu
			return _LLM_Bridge_TypingPrivacyAllowed(_LBF_Receipt("agent_apps", Apps, "source_app", App), ForAgent) ? true : false
		}
		Listed(Apps) => Map("agent_disabled_apps", Apps)
		AssertFalse(Allowed(Listed(["slack"]), []), "the menu's live list excludes")
		AssertTrue(Allowed(Listed(["teams"]), ["slack"]), "and replaces the receipt's")
		AssertTrue(Allowed(Listed([]), ["slack"], ""), "an empty list excludes nothing, an unnamed application included")
		AssertFalse(Allowed(Listed("slack"), []), "a malformed list excludes everything")
		AssertFalse(Allowed(Map(), ["slack"]), "a menu without a list leaves the receipt's")
		AssertTrue(Allowed(Map(), ["teams"]))
		AssertFalse(Allowed(0, ["slack"]), "so does a menu not built yet")
		AssertFalse(Allowed(0, 0), "a receipt without a list excludes everything")
		AssertTrue(Allowed(Listed(["slack"]), ["slack"], , false), "the predictions ignore the agent's list")
		_LLM_Menu := unset
		AssertTrue(_LLM_Bridge_TypingPrivacyAllowed(_LBF_Receipt(), true), "no menu at all leaves the receipt's list")
	}
}
Test("LLM bridge privacy: the agent's own exclusions follow the live menu", _LBF_AgentExclusionTable)

_LBF_AdmittedTable() {
	_LBF_Run(_Body)
	_Body(State) {
		Agent := _LBF_Receipt("agent_apps", ["fixture"])
		AssertTrue(_LLM_Bridge_AdmittedTypingCurrent(() => true, _LBF_Receipt()), "current and allowed")
		AssertFalse(_LLM_Bridge_AdmittedTypingCurrent(() => false, _LBF_Receipt()), "no longer current")
		AssertFalse(_LLM_Bridge_AdmittedTypingCurrent(() => true, _LBF_Receipt("source_secure", true)), "no longer allowed")
		AssertTrue(_LLM_Bridge_AdmittedTypingCurrent(() => true, Agent), "the agent's exclusions are the agent's alone")
		AssertFalse(_LLM_Bridge_AdmittedTypingCurrent(() => true, Agent, true))
	}
}
Test("LLM bridge privacy: an admitted text is current and allowed", _LBF_AdmittedTable)

_LBF_RejectionClearsItsOwnContext() {
	for Active in [true, false]
		_LBF_Run(_Body.Bind(Active))
	_Body(Active, State) {
		global _LLM_Bridge_Active, _LLM_Bridge_Buffer, _LLM_Bridge_AgentBuffer, _LLM_Engine
		global _LLM_Bridge_AgentBufferSource, _LLM_Bridge_AgentContentGeneration, _LLM_Bridge_ContentGeneration
		_LLM_Bridge_Active := Active
		_LLM_Bridge_Buffer := "typed", _LLM_Bridge_AgentBuffer := "typed"
		Generation := Active ? 5 : 7
		AssertEqual(0, _LLM_Bridge_RejectPrivateTyping(Active, _LBF_Source(), Generation - 1), "a refusal of an older text is void")
		AssertEqual("typed", _LLM_Bridge_Buffer), AssertEqual("typed", _LLM_Bridge_AgentBuffer)
		AssertEqual("", _LBF_Order(State), "and withdraws nothing")
		_LBF_AssertInterruptible(() => _LLM_Bridge_RejectPrivateTyping(Active, _LBF_Source(), Generation), "the thread is given back")
		AssertEqual(Active ? "" : "typed", _LLM_Bridge_Buffer, "the prediction context")
		AssertEqual(Active ? "typed" : "", _LLM_Bridge_AgentBuffer, "the agent context")
		AssertEqual(Active ? 6 : 5, _LLM_Bridge_ContentGeneration)
		AssertEqual(Active ? 7 : 8, _LLM_Bridge_AgentContentGeneration)
		AssertEqual(Active, IsObject(_LLM_Bridge_AgentBufferSource), "a rejected agent context has no owner")
		AssertEqual(Active ? 11 : 10, _LLM_Engine["request_id"], "a late prediction is refused")
		AssertEqual(Active ? "" : "seed", _LLM_Engine["last_buffer"])
		AssertEqual(Active ? "" : "signature", _LLM_Engine["active_request_signature"])
		AssertEqual(Active ? "LLM_Engine_CancelTimer,LLM_Agent_InvalidateTyping" : "LLM_Agent_InvalidateTyping",
			_LBF_Order(State), "the pending work is withdrawn, the agent's always")
		if Active {
			_LLM_Engine.Delete("request_id")
			_LLM_Bridge_RejectPrivateTyping(true, _LBF_Source(), 6)
			AssertEqual(1, _LLM_Engine["request_id"], "an engine that never asked starts at one")
		}
	}
}
Test("LLM bridge privacy: a rejected text leaves its context and its requests empty", _LBF_RejectionClearsItsOwnContext)
