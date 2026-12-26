; tests/unit/ai/prediction/bridge/test_bridge_initial_state.ahk

; ==============================================================================
; MODULE: LLM Bridge Initial State and Fixture
; DESCRIPTION:
; What the bridge holds before anything runs, and the fixture (_LBF_) every other
; bridge file runs its cases in.
;
; FEATURES & RATIONALE:
; 1. The fixture states every global the bridge reads, replaces its collaborators
;    with recording ports, and gives all of it back whatever the case did.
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

; Raises an ordinary error, for a port that fails.
_LBF_Throw(Message) {
	throw Error(Message)
}

; A privacy receipt of the fixture's own ordinary field.
_LBF_Receipt(Changes*) {
	Receipt := _LBF_Source("source_secure", false, "source_app", "fixture.exe", "agent_apps", [],
		"secure_focus_generation", 47, "secure_at", A_TickCount)
	loop Changes.Length // 2
		Receipt[Changes[A_Index * 2 - 1]] := Changes[A_Index * 2]
	return Receipt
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
