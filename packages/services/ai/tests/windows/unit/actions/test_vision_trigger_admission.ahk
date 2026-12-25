; tests/unit/ai/actions/test_vision_trigger_admission.ahk

; ==============================================================================
; MODULE: Screen Reading Admission (Windows)
; DESCRIPTION:
; What a screen reading checks before it captures anything, in order: the AI
; menu's own refusals, the binding, the model, the backend's entry, the access
; token and the excluded applications. Each refusal is judged by what the user
; is told and by the capture that must not start.
;
; ROOT CAUSE ENCODED:
; The screen may show an application the user keeps away from the AI. A refusal
; decided after the capture would already have copied it to disk.
; ==============================================================================

#Requires AutoHotkey v2.0





; ===========================
; ===========================
; ======= 1/ Fixtures =======
; ===========================
; ===========================

; Runs Body with a focused application and the list of excluded ones.
_LVTA_Excluding(Apps, Focused, Body) {
	global _LLM_Engine
	_LLM_Engine["disabled_apps"] := Apps
	_AAG_WithFn(WIGetFocused, (Self) => Map("appId", Focused), Body)
}

; Asserts that nothing was captured and what the user is told, then clears it.
_LVTA_AssertRefused(Fx, Notice, Why) {
	AssertEqual(0, Fx.Captures.Length, Why . ": nothing is captured")
	AssertEqual(Notice, _LPP_PendingNotice(), Why . ": what the user is told")
	TooltipHide("ScreenReadingTest", true)
}





; ==================================
; ==================================
; ======= 2/ The call itself =======
; ==================================
; ==================================

_LVTA_UnknownArguments() {
	for Row in [
		["window", "answers", "LLM_Vision_Trigger: unknown capture kind window."],
		["", "answers", "LLM_Vision_Trigger: unknown capture kind ."],
		["region", "prompts", "LLM_Vision_Trigger: unknown answer list prompts."],
		["full", "", "LLM_Vision_Trigger: unknown answer list ."],
	]
		AssertEqual(Row[3], _LNQF_Refusal(LLM_Vision_Trigger.Bind(Row[1], "openai", Row[2])), "case " . A_Index)
}
Test("screen reading: an unknown capture or answer list is a caller bug", _LVTA_UnknownArguments)

_LVTA_EveryKindAndList() {
	_LVCP_Run(Body)
	Body(Calls, Lines, Fx) {
		for Row in [["region", "answers", 3], ["full", "answers", 3], ["region", "error_answers", 2], ["full", "error_answers", 2]] {
			AssertEqual(true, LLM_Vision_Trigger(Row[1], "openai", Row[2]), "case " . A_Index . " starts")
			AssertEqual(A_Index, Fx.Captures.Length)
			AssertEqual(Row[1], Fx.Captures[A_Index].Kind, "the asked capture")
			AssertEqual(1568, Fx.Captures[A_Index].MaxEdge, "shrunk to the configured edge")
			_LVS_Complete(Fx.Captures[A_Index], true)
			_LPP_Answer(Fx.Vision[A_Index], "SCREEN: hello")
			Before := Calls.Length
			loop Row[3]
				_LPP_Answer(Calls[Before - 1 + A_Index], "ANSWER: text " . A_Index)
			AssertEqual(Before - 1 + Row[3], Calls.Length, "as many answers as the asked list holds")
		}
	}
}
Test("screen reading: each capture kind drafts the asked list", _LVTA_EveryKindAndList)





; =========================================
; =========================================
; ======= 3/ The AI menu's refusals =======
; =========================================
; =========================================

_LVTA_MenuRefusals() {
	_LVCP_Run(Body)
	Body(Calls, Lines, Fx) {
		global _LLM_Menu
		_LLM_Menu["enabled"] := false
		AssertEqual(false, LLM_Vision_Trigger("full", "openai"))
		_LVTA_AssertRefused(Fx, t("llm.manual_prediction.disabled"), "the AI off")
		_LLM_Menu.Delete("enabled")
		AssertEqual(false, LLM_Vision_Trigger("full", "openai"))
		_LVTA_AssertRefused(Fx, t("llm.manual_prediction.disabled"), "a menu that never was switched on")
		_LLM_Menu["enabled"] := true
		_LLM_Menu["api_entries"] := []
		AssertEqual(false, LLM_Vision_Trigger("full", "local"))
		_LVTA_AssertRefused(Fx, t("llm.manual_prediction.backend_not_ready"), "a menu backend that is not ready")
		AssertEqual(1, _LPP_LinesWith(Lines, "INFO",
			"Manual prediction refused (backend_not_ready): backend 'api', 0 context character(s)."))
	}
}
Test("screen reading: the menu's refusals are the manual prediction's own", _LVTA_MenuRefusals)

_LVTA_Paused() {
	_LVCP_Run(Body)
	Body(Calls, Lines, Fx) {
		Told := _LATR_Record(NotifyPausedRefusal, () => _LVCP_Paused(() =>
			AssertEqual(false, LLM_Vision_Trigger("full", "openai"), "a paused driver starts nothing")))
		AssertEqual(1, Told.Length, "the pause is told by its own notice")
		AssertEqual(0, Fx.Captures.Length)
	}
}
Test("screen reading: a paused driver captures nothing", _LVTA_Paused)





; ==============================
; ==============================
; ======= 4/ The binding =======
; ==============================
; ==============================

_LVTA_Bindings() {
	_LVCP_Run(Body)
	Body(Calls, Lines, Fx) {
		global _LLM_Vision_Generation
		Generation := _LLM_Vision_Generation
		for Row in [
			["OpenAI", "", "Screen reading ignored: the binding's vision backend is invalid (invalid backend id)."],
			["openai|", "", "Screen reading ignored: the binding's vision backend is invalid (invalid model length)."],
			["backboard|m", t("llm.vision.read_failed"), "'backboard' cannot read an image (backboard format)."],
			["cerebras", t("llm.vision.no_model"), "the backend 'cerebras' has no default vision model."],
			["nope|m", t("llm.vision.read_failed"), "Screen reading refused: 'nope' is not an API provider."],
			["anthropic", t("llm.vision.read_failed"),
				"Screen reading refused: no API entry is configured for 'anthropic'."],
		] {
			AssertEqual(false, LLM_Vision_Trigger("region", Row[1]), Row[1])
			_LVTA_AssertRefused(Fx, Row[2], Row[1])
			AssertEqual(1, _LVS_LinesMentioning(Lines, Row[3]), Row[1] . ": the log says why")
		}
		AssertEqual(Generation, _LLM_Vision_Generation, "a refused reading supersedes none")
		AssertEqual(true, LLM_Vision_Trigger("region", "local"), "the local server needs no entry")
		AssertEqual(Generation + 1, _LLM_Vision_Generation, "an admitted one is the newest")
		AssertEqual(1, Fx.Captures.Length)
		AssertEqual(6, _LVS_LinesMentioning(Lines, "Screen reading refused") + _LVS_LinesMentioning(Lines, "Screen reading ignored"),
			"and no refusal is logged for it")
	}
}
Test("screen reading: a binding that cannot run is refused before the capture", _LVTA_Bindings)





; ========================================
; ========================================
; ======= 5/ Excluded applications =======
; ========================================
; ========================================

_LVTA_ExcludedApplication() {
	_LVCP_Run(Body)
	Body(Calls, Lines, Fx) {
		global _LLM_Vision_Generation
		Generation := _LLM_Vision_Generation
		_LVTA_Excluding(["bank.exe"], "bank.exe", () =>
			AssertEqual(false, LLM_Vision_Trigger("full", "openai"), "an excluded application in front"))
		AssertEqual(0, Fx.Captures.Length, "is never captured")
		AssertEqual(Generation, _LLM_Vision_Generation, "nor does it supersede a reading")
		AssertEqual(1, _LPP_LinesWith(Lines, "INFO", "Screen reading refused: the focused app is excluded from the AI."))
		_LVTA_Excluding(["bank.exe"], "editor.exe", () =>
			AssertEqual(true, LLM_Vision_Trigger("full", "openai"), "another application in front"))
		AssertEqual(1, Fx.Captures.Length, "is captured")
	}
}
Test("screen reading: an application excluded from the AI is never captured", _LVTA_ExcludedApplication)

; The focused-application probe may let a menu change run.
_LVTA_WithdrawnWhileAdmitted() {
	_LVCP_Run(Body)
	Body(Calls, Lines, Fx) {
		global _LLM_Engine, _LLM_Menu, _LLM_Vision_Generation
		Generation := _LLM_Vision_Generation
		_LLM_Engine["disabled_apps"] := ["bank.exe"]
		_AAG_WithFn(WIGetFocused, SwitchedOff, () =>
			AssertEqual(false, LLM_Vision_Trigger("full", "openai"), "the AI is switched off meanwhile"))
		AssertEqual(0, Fx.Captures.Length)
		AssertEqual(Generation, _LLM_Vision_Generation)
		SwitchedOff(Self) {
			_LLM_Menu["enabled"] := false
			return Map("appId", "editor.exe")
		}
	}
}
Test("screen reading: the AI switched off during the checks captures nothing", _LVTA_WithdrawnWhileAdmitted)





; ===================================
; ===================================
; ======= 6/ The access token =======
; ===================================
; ===================================

; Runs Body(Posts, Calls, Lines, Fx) with a provider that exchanges its key.
_LVTA_WithToken(Body) {
	_LTE_Run((Posts, ExchangeLines) => _LVCP_Run((Calls, Lines, Fx) => Body.Call(Posts, Calls, Lines, Fx),
		_LTE_VisionMenu()))
}

_LVTA_TokenWait() {
	_LVTA_WithToken(Body)
	Body(Posts, Calls, Lines, Fx) {
		global _LLM_Vision_Generation, LTE_PROVIDER
		Generation := _LLM_Vision_Generation
		AssertEqual(true, LLM_Vision_Trigger("region", LTE_PROVIDER . "|m"), "the action is accepted")
		AssertEqual(0, Fx.Captures.Length, "nothing is captured before the token")
		AssertEqual(Generation + 1, _LLM_Vision_Generation, "the wait is the newest reading")
		AssertEqual(1, _LPP_LinesWith(Lines, "INFO", "waits for the access token of '" . LTE_PROVIDER . "'"))
		_LTE_Pump()
		_LTE_Answer(Posts[1])
		AssertEqual(1, Fx.Captures.Length, "the capture follows the token")
		AssertEqual("region", Fx.Captures[1].Kind)
		AssertEqual(Generation + 2, _LLM_Vision_Generation)
		AssertEqual("", _LPP_PendingNotice())
	}
}
Test("screen reading: the capture waits for the provider's access token", _LVTA_TokenWait)

_LVTA_NoWaitForAPlainKey() {
	_LVCP_Run(Body)
	Body(Calls, Lines, Fx) {
		global _LLM_Vision_Generation
		Generation := _LLM_Vision_Generation
		AssertEqual(true, LLM_Vision_Trigger("region", "openai"))
		AssertEqual(1, Fx.Captures.Length, "a plain key captures at once")
		AssertEqual(Generation + 1, _LLM_Vision_Generation, "as one reading")
		AssertEqual(0, _LVS_LinesMentioning(Lines, "waits for the access token"))
	}
}
Test("screen reading: a provider with a plain key waits for nothing", _LVTA_NoWaitForAPlainKey)

_LVTA_TokenRefused() {
	_LVTA_WithToken(Body)
	Body(Posts, Calls, Lines, Fx) {
		global LTE_PROVIDER
		AssertEqual(true, LLM_Vision_Trigger("full", LTE_PROVIDER . "|m"))
		_LTE_Pump()
		_LTE_Answer(Posts[1], "", 400)
		_LVTA_AssertRefused(Fx, t("llm.vision.read_failed"), "a refused exchange")
		AssertEqual(1, _LPP_LinesWith(Lines, "WARNING", "the access token of '" . LTE_PROVIDER . "' could not be fetched ("))
	}
}
Test("screen reading: a refused access token is told and captures nothing", _LVTA_TokenRefused)

_LVTA_TokenForADroppedReading() {
	_LVTA_WithToken(Body)
	Body(Posts, Calls, Lines, Fx) {
		global _LLM_Menu, LTE_PROVIDER
		AssertEqual(true, LLM_Vision_Trigger("full", LTE_PROVIDER . "|m"))
		_LLM_Menu["enabled"] := false
		_LTE_Pump()
		_LTE_Answer(Posts[1], "", 400)
		_LVTA_AssertRefused(Fx, "", "a refusal after the AI was switched off")
		AssertEqual(1, _LPP_LinesWith(Lines, "INFO", "access token arrived after the action was dropped"))
	}
}
Test("screen reading: a token that comes after the action was dropped says nothing", _LVTA_TokenForADroppedReading)

_LVTA_WithdrawnBeforeTheWait() {
	_LVTA_WithToken(Body)
	Body(Posts, Calls, Lines, Fx) {
		global _LLM_Menu, _LLM_Vision_Generation, LTE_PROVIDER
		Generation := _LLM_Vision_Generation
		Waits := _LATR_Record(_LLMRemote_WithAccess, () => _AAG_WithFn(_LLMRemote_NeedsAccess, SwitchedOff, () =>
			AssertEqual(false, LLM_Vision_Trigger("full", LTE_PROVIDER . "|m"), "the AI is switched off meanwhile")))
		AssertEqual(0, Waits.Length, "no token is asked for")
		AssertEqual(0, Fx.Captures.Length)
		AssertEqual(Generation, _LLM_Vision_Generation)
		SwitchedOff(Self, Resolved) {
			_LLM_Menu["enabled"] := false
			return true
		}
	}
}
Test("screen reading: the AI switched off before the token wait asks for no token", _LVTA_WithdrawnBeforeTheWait)





; ==================================================
; ==================================================
; ======= 7/ The backends a binding may name =======
; ==================================================
; ==================================================

_LVTA_BackendList() {
	Choices := LLM_Vision_BackendChoices()
	Rows := StrSplit(LLM_Vision_BackendChoicesText(), "`n")
	AssertEqual(Choices.Length, Rows.Length, "one line per backend")
	for Index, Choice in Choices
		AssertEqual(Choice["value"] . " — " . Choice["label"], Rows[Index], "line " . Index)
	Defaults := Map()
	for Choice in Choices
		Defaults[Choice["value"]] := Choice["defaultModel"]
	for Row in [["local", "qwen2.5vl:3b"], ["openai", "gpt-4o-mini"], ["anthropic", "claude-haiku-4-5"], ["cerebras", ""]]
		AssertEqual(Row[2], Defaults[Row[1]], Row[1] . ": its default model")
	AssertEqual("", _LLM_Vision_Choice("a", "A", Map("default_models", Map("a", 12)))["defaultModel"],
		"a default that is no text is none")
	AssertEqual("", _LLM_Vision_Choice("b", "B", Map("default_models", Map("a", "m")))["defaultModel"],
		"no default is the empty text")
}
Test("screen reading: the backends are listed one per line with their default models", _LVTA_BackendList)
