; tests/unit/ai/actions/test_vision_requester_currency.ahk

; ==============================================================================
; MODULE: Screen Reading Requester (Windows)
; DESCRIPTION:
; Who a screen reading still belongs to. A strict yes is needed at each step: the
; newest reading, the same life of the AI, the AI on and the driver running. Any
; other answer, a truthy text included, is a no. Then the text request that the
; answers and the translation share.
;
; ROOT CAUSE ENCODED:
; A late answer painted over a newer reading, or sent after the AI was switched
; off, is the driver acting for a user who asked for something else.
; ==============================================================================

#Requires AutoHotkey v2.0





; =================================
; =================================
; ======= 1/ Who is current =======
; =================================
; =================================

; The verdict as text, so false and 0 read the same but true and 2 do not.
_LVRC_Is(Expected, Actual, Why) {
	AssertEqual(Expected ? "1" : "0", String(Actual), Why)
}

_LVRC_Callback() {
	for Row in [
		[0, true, "no requester was named"],
		[1, false, "a number is no requester"],
		["", false, "an empty text"],
		["0", false, "a text zero"],
		[() => true, true, "a current requester"],
		[() => false, false, "a withdrawn one"],
		[() => 2, false, "a number other than true"],
		[() => "1", false, "a truthy text"],
		[() => "", false, "no answer"],
	]
		_LVRC_Is(Row[2], _LLM_Vision_CallbackCurrent(Row[1]), Row[3])
}
Test("screen requester: only a strict yes keeps a request current", _LVRC_Callback)

_LVRC_Flow() {
	global _LLM_Vision_Generation
	Now := _LLM_Vision_Generation
	for Row in [
		[Map("generation", Now, "requester_current", () => true), true, "the newest reading"],
		[Map("generation", Now - 1, "requester_current", () => true), false, "an older one"],
		[Map("generation", Now, "requester_current", () => false), false, "a withdrawn one"],
		[Map("generation", Now, "requester_current", () => 2), false, "a number other than true"],
		[Map("generation", Now, "requester_current", () => "1"), false, "a truthy text"],
		[Map("generation", Now, "requester_current", 1), false, "a requester that cannot answer"],
		[Map("generation", Now), false, "no requester"],
	]
		_LVRC_Is(Row[2], _LLM_Vision_IsCurrent(Row[1]), Row[3])
}
Test("screen requester: a reading is current while it is the newest and its requester says so", _LVRC_Flow)

_LVRC_Scope() {
	_LVCP_Run(Body)
	Body(Calls, Lines, Fx) {
		global _LLM_AuxGeneration, _LLM_Menu, _LLM_Vision_Generation
		Life := _LLM_AuxGeneration, Whole := _LLM_Menu, Newest := _LLM_Vision_Generation
		try {
			for Row in [
				[1, 1, Map("enabled", true), true, "the first life of the AI"],
				[7, 7, Map("enabled", true), true, "a later one"],
				[7, 6, Map("enabled", true), false, "an earlier life"],
				[7, 8, Map("enabled", true), false, "a life that is not begun"],
				[0, 0, Map("enabled", true), false, "no life"],
				[-1, -1, Map("enabled", true), false, "a missing one"],
				[1, "1", Map("enabled", true), false, "a text"],
				[7, 7, Map("enabled", false), false, "the AI off"],
				[7, 7, Map("enabled", 2), false, "a switch that is no boolean"],
				[7, 7, Map(), false, "no switch"],
				[7, 7, "broken", false, "no menu"],
			] {
				_LLM_AuxGeneration := Row[1], _LLM_Menu := Row[3]
				_LVRC_Is(Row[4], _LLM_Vision_RequestScopeCurrent(Row[2]), Row[5])
				_LVRC_Is(Row[4], _LLM_Vision_RenderIsCurrent(Newest, Row[2]), Row[5] . ", painting")
				_LVRC_Is(false, _LLM_Vision_RenderIsCurrent(Newest - 1, Row[2]), Row[5] . ", an older reading")
			}
			_LLM_AuxGeneration := 7, _LLM_Menu := Map("enabled", true)
			_LVCP_Paused(() => _LVRC_Is(false, _LLM_Vision_RequestScopeCurrent(7), "a paused driver"))
		} finally {
			_LLM_AuxGeneration := Life
			_LLM_Menu := Whole
		}
	}
}
Test("screen requester: a request lives in one life of an AI that is on", _LVRC_Scope)

_LVRC_Notice() {
	_LVCP_Run(Body)
	Body(Calls, Lines, Fx) {
		global _LLM_Vision_Generation
		_LVRC_Is(false, _LLM_Vision_NotifyCurrent(_LVCP_Flow("generation", _LLM_Vision_Generation - 1),
			"llm.vision.read_failed"), "a stale reading")
		AssertEqual("", _LPP_PendingNotice(), "tells nothing")
		_LLM_Vision_NotifyCurrent(_LVCP_Flow(), "llm.vision.read_failed")
		AssertEqual(t("llm.vision.read_failed"), _LPP_PendingNotice(), "a current one does")
	}
}
Test("screen requester: a stale reading shows no notice", _LVRC_Notice)

_LVRC_Reasons() {
	for Row in [
		[Map("reason", "timeout", "message", "late"), "timeout", "the reason first"],
		[Map("reason", "", "message", "late"), "late", "the message when the reason is empty"],
		[Map("reason", 400, "message", "late"), "late", "or no text"],
		[Map("message", "late"), "late", "or absent"],
		[Map("reason", 400, "message", 12), "unknown", "neither is a text"],
		[Map("reason", "", "message", ""), "unknown", "both empty"],
		[Map(), "unknown", "neither"],
		["timeout", "unknown", "a text is no failure record"],
		[0, "unknown", "no record"],
	]
		AssertEqual(Row[2], _LLM_Vision_FailureReason(Row[1]), Row[3])
}
Test("screen requester: a failure's reason is its first text", _LVRC_Reasons)





; ==========================================
; ==========================================
; ======= 2/ The shared text request =======
; ==========================================
; ==========================================

_LVRC_RemoteText() {
	_LVCP_Run(Body)
	Body(Calls, Lines, Fx) {
		global _LLM_Engine
		Posts := [], OnSuccess := (*) => 0, OnFail := (*) => 0, Current := () => true
		LLM_Engine_SetPort("http", _LPP_RecordingHttp((Args*) => Posts.Push(Args)))
		_LLM_Engine["temperature"] := 1
		_LVRQ_ArmEngine()
		_LVRC_Is(true, LLM_Vision_SendText("System.", "User.", 64, OnSuccess, OnFail, Current), "it is sent")
		_LVRQ_AssertEngine(true, "a request the user asked for")
		AssertEqual(1, Posts.Length)
		Sent := Posts[1]
		AssertEqual("remote-a", Sent[1]["Id"], "through the menu's active entry")
		for Index, Value in Map(2, "System.", 3, "User.", 4, 1.0, 7, "", 8, 64, 9, "", 10, 0)
			AssertEqual(Value, Sent[Index], "argument " . Index)
		AssertTrue(Sent[4] is Float, "the temperature travels as a decimal")
		for Index, Value in Map(5, OnSuccess, 6, OnFail, 11, Current)
			AssertEqual(ObjPtr(Value), ObjPtr(Sent[Index]), "argument " . Index)
		_LLM_Engine["temperature"] := "-0.0"
		_LVRC_Is(true, LLM_Vision_SendText("System.", "User.", 64, OnSuccess, OnFail, Current), "it is sent")
		AssertEqual("0.0", String(Posts[2][4]), "a zero temperature travels without a sign")
	}
}
Test("screen requester: a text request carries its prompt, budget and requester", _LVRC_RemoteText)

_LVRC_TextRefusals() {
	_LVCP_Run(Body)
	Body(Calls, Lines, Fx) {
		global _LLM_Engine
		Send := (Current) => LLM_Vision_SendText("S", "U", 64, (*) => 0, (*) => 0, Current)
		_LVRQ_ArmEngine()
		_LVRC_Is(false, Send(_LATR_Current(0)), "a withdrawn requester")
		_LVRQ_AssertEngine(false, "a withdrawn requester")
		_LVRC_Is(false, Send(_LATR_Current(1)), "a requester withdrawn by the cancellation")
		_LVRQ_AssertEngine(true, "a requester withdrawn by the cancellation")
		_LLM_Engine["api_entries"] := []
		_LVRQ_ArmEngine()
		_LVRC_Is(false, Send(0), "no API entry")
		_LVRQ_AssertEngine(false, "no API entry")
		AssertEqual(0, Calls.Length + Fx.Ollama.Length + Fx.Vision.Length, "none of them sends")
	}
}
Test("screen requester: a text request that cannot go sends nothing", _LVRC_TextRefusals)

_LVRC_LocalText() {
	_LVCP_Run(Body)
	Body(Calls, Lines, Fx) {
		global _LLM_Engine
		_LLM_Engine["model"] := "vendor/custom:1b"
		for Backend in ["ollama", ""] {
			if (Backend == "")
				_LLM_Engine.Delete("backend")
			else
				_LLM_Engine["backend"] := Backend
			_LVRQ_ArmEngine()
			_LVRC_Is(true, LLM_Vision_SendText("System.", "Two`nlines.", 64, (*) => 0, (*) => 0, () => true), "it is sent")
			_LVRQ_AssertEngine(true, "a request the user asked for")
			AssertEqual(A_Index, Fx.Ollama.Length, "to the local server")
			Payload := JsonParse(Fx.Ollama[A_Index]["body"])
			AssertEqual("vendor/custom:1b", Payload["model"], "with the menu's model")
			AssertEqual("System.", Payload["messages"][1]["content"])
			AssertEqual("Two`nlines.", Payload["messages"][2]["content"], "every line of it")
			AssertEqual(64, Payload["options"]["num_predict"], "within its budget")
			AssertTrue(Payload.Has("think"), "and says whether to think")
		}
		AssertEqual(0, Calls.Length, "no provider is asked")
	}
}
Test("screen requester: a text request follows the menu's local backend", _LVRC_LocalText)
