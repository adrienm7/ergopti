; apps/ergoptia/src/windows/tests/unit/ai/prediction/test_engine_chain_and_cancellation.ahk

; ==============================================================================
; MODULE: Prediction Engine Chain and Cancellation (Windows)
; DESCRIPTION:
; What a hotstring chain arms (ai/engine/prediction/keystats.ahk), when the
; engine counts as busy, and what each cancellation retires. The engine copy and
; its recorded ports are those of test_engine_keystroke_timing.ahk.
;
; ROOT CAUSE ENCODED:
; A stopped generation could replay the prediction the user had just dismissed,
; and a chain fired inside a word predicted in the middle of it.
; ==============================================================================

#Requires AutoHotkey v2.0





; ======================================
; ======================================
; ======= 1/ The Hotstring Chain =======
; ======================================
; ======================================

; Delay in seconds, the milliseconds armed.
_LEKT_ChainDelays() {
	for Row in [["", 500], [0, 1], [0.25, 250], ["0.25", 250], [0.0016, 2], [2, 2000], [-3, 1], ["soon", 500]]
		_LEKT_Run(_Body.Bind(Row))
	_Body(Row, World) {
		Label := "a delay of <" . Row[1] . ">"
		Previous := Critical(37)
		try {
			AssertEqual(true, LLM_Engine_StartTimer(Row[1], "mot "), Label . ": accepted")
			AssertEqual(37, A_IsCritical, Label . ": the caller's critical setting is given back")
		} finally Critical(Previous)
		AssertEqual(0, _LEKT_AssertArmed(World, Row[2], "mot ", 11, 12, Label), Label . ": no prompt of its own")
	}
}
Test("LLM engine chain: a hotstring arms the delay it asks for, else the user's", _LEKT_ChainDelays)

_LEKT_ChainText() {
	_LEKT_Run(_LastBuffer)
	_LEKT_Run(_BridgeBuffer)
	_LEKT_Run(_NoLastBuffer)
	_LEKT_Run(_Nothing)
	_LastBuffer(World) {
		global _LLM_Engine, _LLM_Bridge_Buffer
		_LLM_Engine["last_buffer"] := "tapé "
		_LLM_Bridge_Buffer := "autre "
		AssertTrue(LLM_Engine_StartTimer(0), "the last keystroke's text serves")
		_LEKT_AssertArmed(World, 1, "tapé ", 11, 12, "the last keystroke")
	}
	_BridgeBuffer(World) {
		global _LLM_Engine, _LLM_Bridge_Buffer
		_LLM_Engine["last_buffer"] := ""
		_LLM_Bridge_Buffer := "pont "
		AssertTrue(LLM_Engine_StartTimer(0), "then the bridge's")
		_LEKT_AssertArmed(World, 1, "pont ", 11, 12, "the bridge")
	}
	_NoLastBuffer(World) {
		global _LLM_Engine, _LLM_Bridge_Buffer
		_LLM_Engine.Delete("last_buffer")
		_LLM_Bridge_Buffer := "pont "
		AssertTrue(LLM_Engine_StartTimer(0), "an engine that saw no keystroke yet")
		_LEKT_AssertArmed(World, 1, "pont ", 11, 12, "no keystroke yet")
	}
	_Nothing(World) {
		global _LLM_Engine
		_LLM_Engine["last_buffer"] := ""
		AssertEqual(false, LLM_Engine_StartTimer(0), "no text at all is refused")
		AssertEqual(0, World.Armed.Length, "and arms nothing")
	}
}
Test("LLM engine chain: the text is the caller's, the last keystroke's or the bridge's", _LEKT_ChainText)

_LEKT_ChainRefusals() {
	_LEKT_Run(_InsideWord)
	_LEKT_Run(_InsideWordWithoutDelay)
	_LEKT_Run(_Never)
	_LEKT_Run(_GuardRefuses)
	_LEKT_Run(_GuardAdmits)
	_InsideWord(World) {
		global _LLM_Engine
		Waiting := () => 0
		_LLM_Engine["pending_timer"] := Waiting
		AssertEqual(false, LLM_Engine_StartTimer(0, "mo"), "a chain inside a word is refused")
		AssertEqual(0, World.Armed.Length, "arms nothing")
		AssertEqual("before", _LLM_Engine["last_buffer"], "records nothing")
		AssertEqual(0, World.CancelledTimers.Length, "and leaves what was waiting")
	}
	_InsideWordWithoutDelay(World) {
		AssertEqual(false, LLM_Engine_StartTimer("", "mo"), "without a delay of its own too")
		AssertEqual(0, World.Armed.Length, "it arms nothing")
	}
	_Never(World) {
		global _LLM_Engine
		_LLM_Engine["debounce_ms"] := -1
		AssertEqual(false, LLM_Engine_StartTimer("", "mot "), "a debounce of never refuses the chain")
		AssertEqual("before", _LLM_Engine["last_buffer"], "and records nothing")
		AssertFalse(_LLM_Engine["timer_active"], "nothing waits")
	}
	_GuardRefuses(World) {
		global _LLM_Engine
		Waiting := () => 0
		_LLM_Engine["pending_timer"] := Waiting
		Guard := _LEKT_Guard(0)
		AssertEqual(false, LLM_Engine_StartTimer(0, "mot ", Guard.Fn), "a caller that lost its turn is refused")
		AssertTrue(Guard.State.Critical > 0, "checked with the engine held")
		AssertEqual(0, World.CancelledTimers.Length, "the newer timer keeps waiting")
		AssertEqual(0, World.Armed.Length, "and nothing else is armed")
	}
	_GuardAdmits(World) {
		Scheduled := []
		AssertTrue(LLM_Engine_StartTimer(0, "mot ", _LEKT_Guard(1).Fn,
			(Fn, Period) => Scheduled.Push([Fn, Period]), Map("hwnd", 21, "control", 22)), "a current caller is admitted")
		AssertEqual(1, Scheduled.Length, "through its own scheduler")
		AssertEqual(-1, Scheduled[1][2], "at once")
		Scheduled[1][1].Call()
		AssertEqual(21, World.Fired[1][2]["hwnd"], "for the window it captured")
		AssertEqual(22, World.Fired[1][2]["control"], "and the control")
	}
}
Test("LLM engine chain: a refused chain leaves the waiting prediction alone", _LEKT_ChainRefusals)

_LEKT_ChainInLiveMode() {
	_LEKT_Run(_Body)
	_Body(World) {
		global _LLM_Live
		_LLM_Live := Map("active", true, "profile_id", "translate_en", "num_predictions", 0)
		AssertTrue(LLM_Engine_StartTimer("", "mot "), "live mode redirects the chain too")
		AssertEqual("translate_en", _LEKT_AssertArmed(World, 80, "mot ", 11, 12, "live chain")["profile_id"],
			"to its own prompt")
	}
}
Test("LLM engine chain: live mode redirects the chain to its prompt and debounce", _LEKT_ChainInLiveMode)





; ==================================
; ==================================
; ======= 2/ What Is Running =======
; ==================================
; ==================================

_LEKT_Busy() {
	Live := Map("cancelled", false)
	Unmarked := Map()
	Retired := Map("cancelled", true)
	for Row in [
		{ Busy: false, Label: "nothing runs" },
		{ Busy: true, Timer: true, Label: "a debounce waits" },
		{ Busy: true, Streams: ["stream"], Label: "a stream is read" },
		{ Busy: true, Ollama: Live, Label: "an Ollama request" },
		{ Busy: true, Ollama: Unmarked, Label: "an Ollama request never cancelled" },
		{ Busy: false, Ollama: Retired, Label: "a cancelled Ollama request" },
		{ Busy: false, Ollama: "gone", Label: "an Ollama entry that is no request" },
		{ Busy: true, Remote: Live, Label: "a remote request" },
		{ Busy: true, Remote: Unmarked, Label: "a remote request never cancelled" },
		{ Busy: false, Remote: Retired, Label: "a cancelled remote request" },
		{ Busy: false, Remote: "gone", Label: "a remote entry that is no request" },
		{ Busy: true, Ollama: Retired, Remote: Live, Label: "a remote request after a cancelled one" },
	]
		_LEKT_Run(_Body.Bind(Row))
	_LEKT_Run(_NoTimerKey)
	_Body(Row, World) {
		global _LLM_Engine, _LLM_Ollama_ActiveStreams, _LLM_Ollama_Async, _LLM_Remote_Async
		_LLM_Engine["timer_active"] := Row.HasOwnProp("Timer")
		if Row.HasOwnProp("Streams")
			_LLM_Ollama_ActiveStreams := Row.Streams
		if Row.HasOwnProp("Ollama")
			_LLM_Ollama_Async := Map(1, Row.Ollama)
		if Row.HasOwnProp("Remote")
			_LLM_Remote_Async := Map(1, Row.Remote)
		AssertEqual(Row.Busy, LLM_Engine_IsBusy(), Row.Label)
	}
	_NoTimerKey(World) {
		global _LLM_Engine
		_LLM_Engine.Delete("timer_active")
		AssertEqual(false, LLM_Engine_IsBusy(), "an engine that armed nothing yet")
	}
}
Test("LLM engine: it is busy while a timer, a stream or a live request remains", _LEKT_Busy)

_LEKT_StopGeneration() {
	_LEKT_Run(_Body)
	_LEKT_Run(_FirstRequest)
	_Body(World) {
		global _LLM_Engine
		LLM_Engine_OnKeystroke("mot ")
		Waiting := World.Armed[1].Fn
		World.Streams := 0, World.Async := 0, World.Spared := []
		Store := _LLM_Engine_SlotDisplayStore()
		Displays := { Ctx: Store.Ctx, ByText: Store.ByText }
		Previous := Critical(37)
		try {
			Store.Ctx := "context"
			Store.ByText := Map("shown", Map())
			AssertEqual(9, LLM_Engine_StopGeneration(), "the new request id is given")
			AssertEqual(37, A_IsCritical, "with the caller's critical setting")
			AssertEqual("", Store.Ctx, "the displayed rows are forgotten")
			AssertEqual(0, Store.ByText.Count, "all of them")
		} finally {
			Critical(Previous)
			Store.Ctx := Displays.Ctx
			Store.ByText := Displays.ByText
		}
		AssertEqual(9, _LLM_Engine["request_id"], "every callback of an older request is stale")
		AssertTrue(World.CancelledTimers[World.CancelledTimers.Length] == Waiting, "the waiting timer is cancelled")
		AssertFalse(_LLM_Engine["timer_active"], "and nothing waits")
		Waiting.Call()
		AssertEqual(0, World.Fired.Length, "not even a timer that escaped")
		for Key in ["last_ctx", "last_result", "last_semantic_signature", "active_request_signature"]
			AssertEqual("", _LLM_Engine[Key], Key . " is dropped: a dismissed prediction is not replayed")
		AssertEqual(0, _LLM_Engine["last_results"].Length, "nor are its variants")
		AssertEqual(1, World.Observers, "the bridge's deferred work is cancelled")
		AssertEqual(1, World.Streams, "the stream is")
		AssertEqual(1, World.Async, "the Ollama request is")
		AssertEqual("api_test", World.Spared[1], "the remote ones are, but the user's own test of an entry")
	}
	_FirstRequest(World) {
		global _LLM_Engine
		_LLM_Engine.Delete("request_id")
		_LLM_Engine.Delete("pending_timer")
		AssertEqual(1, LLM_Engine_StopGeneration(), "an engine that sent nothing yet starts at 1")
		AssertEqual(0, World.CancelledTimers.Length, "with no timer to cancel")
		AssertEqual("", _LLM_Engine["pending_timer"], "and none waiting")
	}
}
Test("LLM engine: a stop retires the request, the timer and the cached prediction", _LEKT_StopGeneration)

; Typing retires the request alone: the cache and the timer are kept.
_LEKT_CancelInflight() {
	_LEKT_Run(_Body)
	_LEKT_Run(_Refused)
	_LEKT_Run(_FirstRequest)
	_Body(World) {
		global _LLM_Engine
		_LLM_Engine["timer_active"] := true
		Previous := Critical(37)
		try {
			LLM_Engine_CancelInflight()
			AssertEqual(37, A_IsCritical, "the caller's critical setting is given back")
		} finally Critical(Previous)
		AssertEqual(8, _LLM_Engine["request_id"], "the request id moves on")
		AssertEqual("", _LLM_Engine["active_request_signature"], "the request is no longer the active one")
		AssertEqual("context", _LLM_Engine["last_ctx"], "the cached prediction is kept")
		AssertTrue(_LLM_Engine["timer_active"], "so is the waiting timer")
		AssertEqual(1, World.Streams, "the stream is cancelled")
		AssertEqual(1, World.Async, "the Ollama request is")
		AssertEqual("api_test", World.Spared[1], "the remote ones are, but the user's own test of an entry")
	}
	_Refused(World) {
		global _LLM_Engine
		Guard := _LEKT_Guard(0)
		AssertEqual(false, LLM_Engine_CancelInflight(Guard.Fn), "a caller that lost its turn is refused")
		AssertTrue(Guard.State.Critical > 0, "checked with the engine held")
		AssertEqual(7, _LLM_Engine["request_id"], "the newer request stays")
		AssertEqual(0, World.Streams + World.Async + World.Spared.Length, "and nothing is cancelled")
	}
	_FirstRequest(World) {
		global _LLM_Engine
		_LLM_Engine.Delete("request_id")
		LLM_Engine_CancelInflight()
		AssertEqual(1, _LLM_Engine["request_id"], "an engine that sent nothing yet starts at 1")
	}
}
Test("LLM engine: typing retires the request in flight and keeps the rest", _LEKT_CancelInflight)
