; tests/unit/ai/prediction/bridge/test_bridge_fallback_rollback.ahk

; ==============================================================================
; MODULE: LLM Bridge Fallback Rollback
; DESCRIPTION:
; The shared hook may accept the bridge's characters and refuse its keys. The
; bridge then takes its first subscription back from that same hook: a half
; subscribed bridge would read text without ever seeing a key that moves the caret.
; ==============================================================================

#Requires AutoHotkey v2.0

_LBFR_SecondRefused() {
	_LBL_Run(_Body)
	_Body(State, Log) {
		global HookDispatcher
		Accept := HookDispatcher.GetOwnPropDesc("Register")
		HookDispatcher.DefineProp("Register", {Call: (Self, Event, Args*) => Event == HookDispatcherConst.EVT_KB_DOWN
			? _LBF_Throw("the hook is gone") : Accept.Call.Call(Self, Event, Args*)})
		AssertEqual("Error: the hook is gone", _LBF_Raised(() => _LLM_Bridge_RegisterDispatcherFallback()))
		AssertEqual("on:keyboard_char,off:keyboard_char", _LBL_Events(Log), "the shared hook keeps no half of the bridge")
		AssertTrue(Log[1][3] == Log[2][3], "the callback taken back is the one it was given")
	}
}
Test("LLM bridge fallback: the shared hook gives back the first event when it refuses the second", _LBFR_SecondRefused)
