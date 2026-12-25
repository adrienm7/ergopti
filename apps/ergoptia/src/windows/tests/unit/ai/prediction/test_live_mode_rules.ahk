; apps/ergoptia/src/windows/tests/unit/ai/prediction/test_live_mode_rules.ahk

; ==============================================================================
; MODULE: AI Live Mode Rules (Windows)
; DESCRIPTION:
; The rules of ai/engine/prediction/live.ahk one by one: what live.json must
; hold, what one live keystroke asks for, what turning live mode on, moving it
; and turning it off changes, and when a prediction waits for the hotstring
; tooltip. test_live_mode.ahk drives the same rules through typing.
;
; ROOT CAUSE ENCODED:
; Live mode redirects the automatic trigger. A prompt, a count or a language
; kept from the previous live prompt would answer the next one, and a request
; painted over a hotstring tooltip retires a hotstring that can still expand.
; ==============================================================================

#Requires AutoHotkey v2.0





; ============================
; ============================
; ======= 1/ live.json =======
; ============================
; ============================

; @returns {Error|String} The error Callback raises, "" when it raises none.
_LLMR_ErrorOf(Callback) {
	Raised := ""
	try
		Callback()
	catch as Err
		Raised := Err
	return Raised
}

_LLMR_ConfigRefusals() {
	Debounce := "live.json debounce_ms is not a non-negative integer"
	Words := "live.json min_words is not a non-negative integer"
	for Row in [
		[Map("debounce_ms", 80, "min_words", 0), ""],
		[Map("debounce_ms", 200, "min_words", 3), ""],
		["{}", "live.json is missing or not JSON"],
		[Map("min_words", 0), Debounce],
		[Map("debounce_ms", -1, "min_words", 0), Debounce],
		[Map("debounce_ms", "80", "min_words", 0), Debounce],
		[Map("debounce_ms", 80.5, "min_words", 0), Debounce],
		[Map("debounce_ms", 80), Words],
		[Map("debounce_ms", 80, "min_words", -1), Words],
		[Map("debounce_ms", 80, "min_words", "0"), Words],
	] {
		AssertEqual(Row[2], LLM_Live_ConfigRefusal(Row[1]), "case " . A_Index . ": reason")
		Refusal := _LLMR_ErrorOf(_LLM_Live_ValidateConfig.Bind(Row[1], "folder\live.json"))
		if (Row[2] == "")
			AssertEqual("", Refusal, "case " . A_Index . ": accepted")
		else {
			AssertTrue(Refusal is ValueError, "case " . A_Index . ": refused")
			AssertEqual("folder\live.json: " . Row[2] . ".", Refusal.Message, "case " . A_Index . ": message")
		}
	}
	AssertEqual("", LLM_Live_ConfigRefusal(Map("debounce_ms", 0, "min_words", 0)), "zero is not negative")
	TooLong := _LLMR_ErrorOf(_LLM_Live_ValidateConfig.Bind(Map("debounce_ms", 999999999, "min_words", 0), "live.json"))
	AssertTrue(TooLong is ValueError, "a debounce the setting refuses is refused here too")
	AssertEqual("live.json: debounce_ms must be an integer the debounce setting accepts.", TooLong.Message, "as such")
}
Test("LLM live rules: live.json needs a debounce and a word floor", _LLMR_ConfigRefusals)

_LLMR_ShippedConfig() {
	Config := LLM_Live_Config()
	AssertEqual(2, Config.Count, "only what the engine reads is kept")
	AssertEqual(80, Config["debounce_ms"], "the shipped debounce")
	AssertEqual(0, Config["min_words"], "the shipped word floor")
	AssertTrue(LLM_Live_Config() == Config, "the file is read once")
}
Test("LLM live rules: the shipped live.json is kept once read", _LLMR_ShippedConfig)





; ========================================
; ========================================
; ======= 2/ What A Keystroke Asks =======
; ========================================
; ========================================

_LLMR_Decide() {
	Config := Map("min_words", 4)
	Profile := Map("id", "p")
	Asked := LLM_Live_Decide(Config, Map("profile_id", "p", "num_predictions", 2), 3, Profile)
	AssertEqual("request", Asked["action"], "a known prompt is asked")
	AssertEqual(2, Asked["num_predictions"], "with its own count")
	AssertEqual(4, Asked["min_words"], "and live mode's word floor")
	Asked := LLM_Live_Decide(Config, Map("profile_id", "p", "num_predictions", 1), 3, Profile)
	AssertEqual(1, Asked["num_predictions"], "a count of one is a count of its own")
	Asked := LLM_Live_Decide(Config, Map("profile_id", "p"), 1, Profile)
	AssertEqual(1, Asked["num_predictions"], "else the menu's count")
	Stopped := LLM_Live_Decide(Config, Map("profile_id", "p"), 3, 0)
	AssertEqual("stop", Stopped["action"], "a deleted prompt stops live mode")
	AssertEqual("prompt deleted", Stopped["cause"], "and says why")
	for Row in [
		[Map(), 3, "receipt needs a profile_id"],
		[Map("profile_id", ""), 3, "receipt needs a profile_id"],
		[Map("profile_id", 5), 3, "receipt needs a profile_id"],
		[Map("profile_id", "p"), 0, "menu_count must be a whole number from 1"],
		[Map("profile_id", "p"), "3", "menu_count must be a whole number from 1"],
		[Map("profile_id", "p", "num_predictions", 0), 3, "receipt num_predictions must be a whole number from 1"],
		[Map("profile_id", "p", "num_predictions", "2"), 3, "receipt num_predictions must be a whole number from 1"],
	] {
		Refusal := _LLMR_ErrorOf(LLM_Live_Decide.Bind(Config, Row[1], Row[2], Profile))
		AssertTrue(Refusal is ValueError, "case " . A_Index . ": a caller bug raises")
		AssertEqual(Row[3], Refusal.Message, "case " . A_Index . ": naming it")
	}
}
Test("LLM live rules: a live keystroke asks its prompt or stops", _LLMR_Decide)





; ==============================
; ==============================
; ======= 3/ Transitions =======
; ==============================
; ==============================

; Runs Body(World) on a copy of the engine with live mode off, its two
; cancellations counted and the log lines kept.
_LLMR_Run(Body) {
	global _LLM_Engine, _LLM_Live, _LOGGER_TEST_SINK, _LOGGER_INFO_ENABLED, _LOGGER_DEDUP_KEY, _LOGGER_DEDUP_COUNT
	Saved := { Engine: _LLM_Engine, Live: _LLM_Live, Sink: _LOGGER_TEST_SINK, Info: _LOGGER_INFO_ENABLED }
	World := { Lines: [], Timers: 0, Requests: 0, Shown: false }
	Boundaries := [
		[LLM_Engine_CancelTimer, (Self) => World.Timers += 1],
		[LLM_Engine_CancelInflight, (Self, Args*) => World.Requests += 1],
		[TooltipIsVisible, (Self) => World.Shown],
	]
	for Boundary in Boundaries
		AssertFalse(Boundary[1].HasOwnProp("Call"), "boundary " . A_Index . " must be the real one before the fixture")
	try {
		_LLM_Engine := Saved.Engine.Clone()
		_LLM_Engine["debounce_ms"] := 700
		_LLM_Live := Map("active", false, "profile_id", "", "num_predictions", 0)
		_LOGGER_INFO_ENABLED := true
		; The logger drops a line equal to the one before it
		_LOGGER_DEDUP_KEY := "", _LOGGER_DEDUP_COUNT := 0
		LoggerSetTestSink((Line) => World.Lines.Push(Line))
		for Boundary in Boundaries
			Boundary[1].DefineProp("Call", { Call: Boundary[2] })
		Body(World)
	} finally {
		for Boundary in Boundaries
			if Boundary[1].HasOwnProp("Call")
				Boundary[1].DeleteProp("Call")
		_LOGGER_TEST_SINK := Saved.Sink
		_LOGGER_INFO_ENABLED := Saved.Info
		_LLM_Live := Saved.Live
		_LLM_Engine := Saved.Engine
	}
}

_LLMR_LiveModeIsOffAtLoad() {
	_LLMR_Run(_Body)
	_Body(World) {
		AssertEqual(false, LLM_Engine_LiveIsActive(), "live mode is off")
		AssertEqual(0, LLM_Engine_LiveOverride(), "typing has no prompt of its own")
		AssertEqual(700, LLM_Engine_LiveDebounceMs(), "and the menu's debounce")
		AssertEqual(false, LLM_Engine_LiveStop("nothing"), "there is nothing to stop")
		AssertEqual(0, World.Timers + World.Requests + World.Lines.Length, "so nothing happens")
	}
}
Test("LLM live rules: live mode that is off changes nothing", _LLMR_LiveModeIsOffAtLoad)

_LLMR_StartMoveStop() {
	_LLMR_Run(_Body)
	_Body(World) {
		global _LLM_Live
		LLM_Engine_LiveStart("translate", 2, "Esperanto")
		AssertEqual(true, LLM_Engine_LiveIsActive(), "live mode is on")
		AssertEqual(80, LLM_Engine_LiveDebounceMs(), "with live.json's debounce")
		AssertEqual(1, World.Timers, "a debounce holding the previous prompt is cancelled")
		Override := LLM_Engine_LiveOverride()
		AssertEqual("translate", Override["profile_id"], "typing runs its prompt")
		AssertEqual(2, Override["num_predictions"], "its count")
		AssertEqual("Esperanto", Override["translation_target"], "its language")
		AssertEqual(true, Override["live"], "as a live request")
		AssertContains(World.Lines[1],
			"Live mode on with 'translate' (2 prediction(s), 80 ms debounce, 0 minimum word(s)).", "the start is logged")

		LLM_Engine_LiveStart("translate_en")
		Override := LLM_Engine_LiveOverride()
		AssertEqual("translate_en", Override["profile_id"], "moving runs the new prompt")
		AssertEqual(0, Override["num_predictions"], "with the menu's count")
		AssertFalse(Override.Has("translation_target"), "the language of the old one is gone")
		AssertContains(World.Lines[2],
			"Live mode moved with 'translate_en' (the menu's prediction(s), 80 ms debounce", "the move is logged")

		LLM_Engine_LiveStart("translate", 1, "Esperanto")
		AssertContains(World.Lines[3], "(1 prediction(s)", "a count of one is a count of its own")
		AssertEqual(0, World.Requests, "a start leaves the request in flight")
		AssertEqual(true, LLM_Engine_LiveStop("the test ends"), "live mode was on")
		AssertEqual(false, LLM_Engine_LiveIsActive(), "it is off")
		AssertEqual(4, World.Timers, "the armed live request is cancelled")
		AssertEqual(1, World.Requests, "so is the one in flight")
		AssertContains(World.Lines[4], "Live mode off (the test ends).", "the stop is logged with its reason")
		AssertEqual("", _LLM_Live["profile_id"], "no prompt is kept")
		AssertEqual(0, _LLM_Live["num_predictions"], "nor count")
		AssertFalse(_LLM_Live.Has("translation_target"), "nor language")
	}
}
Test("LLM live rules: starting, moving and stopping replace the whole prompt", _LLMR_StartMoveStop)

; A refused start is a caller bug: the prompt running stays the one running.
_LLMR_RefusedStart() {
	_LLMR_Run(_Body)
	_Body(World) {
		LLM_Engine_LiveStart("translate_en", 1)
		for Args in [["", 1], ["basic", 99], ["basic", 1, "Esperanto"], ["translate", 1, "a|b"]] {
			AssertTrue(_LLMR_ErrorOf(LLM_Engine_LiveStart.Bind(Args*)) is ValueError, "case " . A_Index . ": refused")
			AssertEqual("translate_en", LLM_Engine_LiveOverride()["profile_id"], "case " . A_Index . ": prompt kept")
			AssertEqual(1, LLM_Engine_LiveOverride()["num_predictions"], "case " . A_Index . ": count kept")
		}
		AssertEqual(1, World.Timers, "and its armed request keeps waiting")
	}
}
Test("LLM live rules: a refused start leaves live mode as it was", _LLMR_RefusedStart)





; ===============================================
; ===============================================
; ======= 4/ Behind the Hotstring Tooltip =======
; ===============================================
; ===============================================

_LLMR_RequestIsLive() {
	_LLMR_Run(_Body)
	_Body(World) {
		global _LLM_Engine
		for Row in [
			[Map("request_id", 5, "live", true), true, "the live request"],
			[Map("request_id", 4, "live", true), false, "an older live request"],
			[Map("request_id", 5, "live", false), false, "an explicit prompt"],
			[Map("request_id", 5), false, "a prompt without the mark"],
			["", false, "an ordinary request"],
		] {
			_LLM_Engine["request_prompt_override"] := Row[1]
			AssertEqual(Row[2], _LLM_Engine_RequestIsLive(5), Row[3])
		}
		_LLM_Engine.Delete("request_prompt_override")
		AssertEqual(false, _LLM_Engine_RequestIsLive(5), "an engine that recorded no prompt")
	}
}
Test("LLM live rules: a request is live by the prompt it recorded", _LLMR_RequestIsLive)

_LLMR_WhileTooltipChoice() {
	_LLMR_Run(_Body)
	_Body(World) {
		global _LLM_Engine
		_LLM_Engine["while_hotstring_tooltip"] := "both"
		AssertEqual("both", LLM_Engine_WhileHotstringTooltip(), "the published choice")
		_LLM_Engine.Delete("while_hotstring_tooltip")
		AssertEqual("wait", LLM_Engine_WhileHotstringTooltip(), "the manifest default before the first one")
	}
}
Test("LLM live rules: predictions wait for the hotstring tooltip by default", _LLMR_WhileTooltipChoice)

; Tooltip shown, the user's choice, the request's prompt, held.
_LLMR_TooltipHolds() {
	Live := Map("request_id", 5, "live", true)
	Explicit := Map("request_id", 5, "live", false)
	Unmarked := Map("request_id", 5)
	_LLMR_Run(_Body)
	_Body(World) {
		global _LLM_Engine
		for Row in [
			[false, "wait", 0, false], [false, "wait", Live, false], [false, "both", 0, false],
			[true, "wait", 0, true], [true, "wait", Live, true], [true, "wait", Explicit, false],
			[true, "wait", Unmarked, false],
			[true, "both", 0, false], [true, "both", Live, true], [true, "both", Explicit, false],
		] {
			World.Shown := Row[1]
			_LLM_Engine["while_hotstring_tooltip"] := Row[2]
			_LLM_Engine["request_prompt_override"] := Row[3]
			AssertEqual(Row[4], _LLM_Engine_HotstringTooltipHolds(Row[3]) ? true : false, "case " . A_Index . ": prompt")
			AssertEqual(Row[4], _LLM_Engine_RequestHeldByHotstring(5) ? true : false, "case " . A_Index . ": request")
		}
		; A prompt recorded for another request says nothing about this one
		World.Shown := true
		_LLM_Engine["while_hotstring_tooltip"] := "both"
		_LLM_Engine["request_prompt_override"] := Live
		AssertFalse(_LLM_Engine_RequestHeldByHotstring(6), "an ordinary request is not held as the live one")
		_LLM_Engine["while_hotstring_tooltip"] := "wait"
		_LLM_Engine["request_prompt_override"] := Explicit
		AssertTrue(_LLM_Engine_RequestHeldByHotstring(6), "nor let through as the explicit one")
		_LLM_Engine.Delete("request_prompt_override")
		AssertTrue(_LLM_Engine_RequestHeldByHotstring(6), "an engine that recorded no prompt holds it too")
	}
}
Test("LLM live rules: only a named prompt or the user's choice covers a hotstring", _LLMR_TooltipHolds)
