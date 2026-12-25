; apps/ergoptia/src/windows/tests/unit/ai/prediction/test_request_plan_boundaries.ahk

; ==============================================================================
; MODULE: LLM Request Plan Boundaries
; DESCRIPTION:
; What the shared request transcripts (test_request_plan.ahk) leave open: the
; values just at and just beside each limit of the plan, the state a plan has
; before its first configuration, and the exact reason of every refusal. The
; refusals are part of the contract: the engine shows them as they are, and a
; value that is no delay or no boolean must never become a timer.
; ==============================================================================

#Requires AutoHotkey v2.0





; ==========================
; ==========================
; ======= 1/ Helpers =======
; ==========================
; ==========================

; The error type and full message Callback raises, "accepted" when it raises none.
_LRPB_Refusal(Callback) {
	try Callback.Call()
	catch Any as Raised
		return Type(Raised) . ": " . Raised.Message
	return "accepted"
}

; Decisions written as one line, so a table can state a whole answer.
_LRPB_Line(Decisions) {
	Line := ""
	for Decision in Decisions {
		Line .= (A_Index == 1 ? "" : " | ") . Decision["action"]
		for Field in ["token", "delay_ms", "key", "why"]
			Line .= Decision.Has(Field) ? " " . Field . "=" . Decision[Field] : ""
	}
	return Line
}

; A plan that predicts, with a floor of FloorMs.
_LRPB_Plan(FloorMs := 300, DebounceMs := 500) {
	Plan := LLMRequestPlan(() => FloorMs)
	Plan.Configure(Map("enabled", true, "debounce_ms", DebounceMs))
	return Plan
}





; =================================================
; =================================================
; ======= 2/ Configuration and input events =======
; =================================================
; =================================================

_LRPB_FreshPlanIsOff() {
	Plan := LLMRequestPlan(() => 300)
	AssertEqual("skip why=disabled", _LRPB_Line(Plan.OnInput(Map("cause", "explicit_trigger"))),
		"a plan nobody enabled arms nothing")
	AssertEqual("", _LRPB_Line(Plan.OnCancel()), "and has no timer to cancel")
	AssertEqual("stale token=1", _LRPB_Line(Plan.OnTimer(1)), "so any timer is stale")
	Plan.Configure(Map("enabled", true, "debounce_ms", 500))
	AssertEqual("arm token=1 delay_ms=500 why=Inactivity",
		_LRPB_Line(Plan.OnInput(Map("cause", "typing", "ends_word", true))),
		"instant word end and live mode are off until they are configured")
	AssertEqual("cancel token=1 | arm token=2 delay_ms=0 why=Hotstring-expiry",
		_LRPB_Line(Plan.OnInput(Map("cause", "expiry", "ends_word", true))), "an expiry is not a live one either")
}
Test("LLM request plan boundaries: a fresh plan is off and in debounce mode", _LRPB_FreshPlanIsOff)

_LRPB_SettingsKeepTheirValue() {
	Plan := LLMRequestPlan(() => 300)
	Typed := Map("cause", "typing", "ends_word", true)
	Plan.Configure(Map("enabled", true))
	Plan.Configure(Map("debounce_ms", 0))
	AssertEqual("arm token=1 delay_ms=0 why=Inactivity", _LRPB_Line(Plan.OnInput(Typed)),
		"a debounce of 0 is not never")
	Plan.Configure(Map("live_debounce_ms", 1))
	AssertEqual("cancel token=1 | arm token=2 delay_ms=1 why=Live", _LRPB_Line(Plan.OnInput(Typed)),
		"the smallest live debounce turns live mode on")
	Plan.Configure(Map("live_debounce_ms", 0))
	AssertEqual("cancel token=2 | arm token=3 delay_ms=0 why=Inactivity", _LRPB_Line(Plan.OnInput(Typed)),
		"a live debounce of 0 turns it off and leaves the debounce alone")
	Plan.Configure(Map("instant_on_word_end", true))
	Plan.Configure(Map("debounce_ms", 700))
	AssertEqual("cancel token=3 | arm token=4 delay_ms=0 why=Word-end", _LRPB_Line(Plan.OnInput(Typed)),
		"a key left out keeps its value")
	Plan.Configure(Map("instant_on_word_end", false))
	AssertEqual("cancel token=4 | arm token=5 delay_ms=700 why=Inactivity", _LRPB_Line(Plan.OnInput(Typed)),
		"and the debounce set meanwhile is used")
	Plan.Configure(Map("enabled", false))
	AssertEqual("skip why=disabled", _LRPB_Line(Plan.OnInput(Typed)), "switched off again")
}
Test("LLM request plan boundaries: a setting left out keeps its value", _LRPB_SettingsKeepTheirValue)

_LRPB_ConfigurationRefusals() {
	NoBoolean := " must be a boolean"
	NoDelay := " must be a non-negative finite number"
	for Row in [
		["enabled", 2, "ValueError: enabled" . NoBoolean],
		["enabled", -1, "ValueError: enabled" . NoBoolean],
		["enabled", 1.0, "ValueError: enabled" . NoBoolean],
		["enabled", "1", "ValueError: enabled" . NoBoolean],
		["enabled", 0, "accepted"],
		["enabled", 1, "accepted"],
		["instant_on_word_end", 2, "ValueError: instant_on_word_end" . NoBoolean],
		["instant_on_word_end", "yes", "ValueError: instant_on_word_end" . NoBoolean],
		["debounce_ms", "500", "ValueError: debounce_ms must be a number"],
		["debounce_ms", -1, "accepted"],
		["live_debounce_ms", -1, "ValueError: the live debounce" . NoDelay],
		["live_debounce_ms", -0.5, "ValueError: the live debounce" . NoDelay],
		["live_debounce_ms", "80", "ValueError: the live debounce" . NoDelay],
		["live_debounce_ms", 0.5, "accepted"]
	] {
		Plan := LLMRequestPlan(() => 300)
		AssertEqual(Row[3], _LRPB_Refusal(ObjBindMethod(Plan, "Configure", Map(Row[1], Row[2]))),
			Row[1] . " = " . Row[2] . " (" . Type(Row[2]) . ")")
	}
	AssertEqual("TypeError: configure needs a settings table",
		_LRPB_Refusal(ObjBindMethod(LLMRequestPlan(() => 300), "Configure", ["enabled"])), "a list is no settings table")
	AssertEqual("TypeError: the request plan needs a floor_ms function", _LRPB_Refusal(() => LLMRequestPlan(300)),
		"a fixed number is no floor port")
}
Test("LLM request plan boundaries: every setting refuses what it cannot use", _LRPB_ConfigurationRefusals)

_LRPB_InputRefusals() {
	Plan := _LRPB_Plan()
	Unknown := "ValueError: input event needs a known cause"
	for Row in [
		["a string", "typing", Unknown],
		["an event without a cause", Map("ends_word", true), Unknown],
		["an unknown cause", Map("cause", "click"), Unknown],
		["an override without its delay", Map("cause", "override"),
			"ValueError: the override delay must be a non-negative finite number"],
		["a negative override", Map("cause", "override", "delay_ms", -1),
			"ValueError: the override delay must be a non-negative finite number"],
		["an override of 0", Map("cause", "override", "delay_ms", 0), "accepted"]
	]
		AssertEqual(Row[3], _LRPB_Refusal(ObjBindMethod(Plan, "OnInput", Row[2])), Row[1])

	NoDebounce := LLMRequestPlan(() => 300)
	NoDebounce.Configure(Map("enabled", true))
	AssertEqual("ValueError: debounce_ms was never configured",
		_LRPB_Refusal(ObjBindMethod(NoDebounce, "OnInput", Map("cause", "typing", "ends_word", true))),
		"typing needs the debounce")
	AssertEqual("arm token=1 delay_ms=0 why=Hotstring-expiry",
		_LRPB_Line(NoDebounce.OnInput(Map("cause", "expiry", "ends_word", true))), "an expiry does not")
}
Test("LLM request plan boundaries: an input event names a known cause and a usable delay", _LRPB_InputRefusals)

; An expiry is held to the word boundary like typing, and withdraws the timer
; the previous word end armed.
_LRPB_ExpiryInsideAWord() {
	Plan := _LRPB_Plan()
	Plan.OnInput(Map("cause", "typing", "ends_word", true))
	AssertEqual("cancel token=1 | skip why=mid-word", _LRPB_Line(Plan.OnInput(Map("cause", "expiry"))),
		"an expiry that does not say it ends a word is inside one")
	AssertEqual("stale token=1", _LRPB_Line(Plan.OnTimer(1)), "the withdrawn timer never fires")
}
Test("LLM request plan boundaries: an expiry inside a word withdraws the pending timer", _LRPB_ExpiryInsideAWord)

_LRPB_WrongTokenKeepsTheTimer() {
	Plan := _LRPB_Plan()
	Plan.OnInput(Map("cause", "typing", "ends_word", true))
	AssertEqual("stale token=0", _LRPB_Line(Plan.OnTimer(0)), "a lower token is stale")
	AssertEqual("stale token=2", _LRPB_Line(Plan.OnTimer(2)), "a higher one too")
	AssertEqual("fire token=1 why=Inactivity", _LRPB_Line(Plan.OnTimer(1)), "and the armed timer still fires")
	AssertEqual("", _LRPB_Line(Plan.OnCancel()), "a fired timer has nothing left to cancel")
}
Test("LLM request plan boundaries: a stale timer leaves the pending one armed", _LRPB_WrongTokenKeepsTheTimer)

_LRPB_WordBoundaryEdges() {
	for Row in [["a ", true], [" a ", true], [" a", false], ["a  ", true], ["été…", true], ["😀 ", true],
			["…", false], ["a(", false], ["a«", false]]
		AssertEqual(Row[2], LLMRequestPlan.EndsAtWordBoundary(Row[1]), "'" . Row[1] . "'")
	AssertEqual("TypeError: the word boundary needs a string",
		_LRPB_Refusal(() => LLMRequestPlan.EndsAtWordBoundary(12)), "a number is no typed text")
}
Test("LLM request plan boundaries: one letter before the boundary is a word", _LRPB_WordBoundaryEdges)





; =======================================================
; =======================================================
; ======= 3/ Dispatch, explicit requests, batches =======
; =======================================================
; =======================================================

_LRPB_FloorHoldsTheFirstVariantOnly() {
	Asked := []
	Plan := LLMRequestPlan(() => (Asked.Push(1), 300))
	AssertEqual("send", _LRPB_Line(Plan.OnDispatch(Map(), 1000)), "nothing was sent yet")
	AssertEqual(0, Asked.Length, "so the floor is not even read")
	AssertEqual("", _LRPB_Line(Plan.OnSent(1000)), "recording a request decides nothing")
	for Row in [
		[Map(), 1299, "defer delay_ms=1 why=rate floor"],
		[Map(), 1300, "send"],
		[Map("variant", 1), 1000, "defer delay_ms=300 why=rate floor"],
		[Map("variant", 2), 1000, "send"],
		[Map("explicit", false, "variant", 0), 1000, "defer delay_ms=300 why=rate floor"],
		[Map("explicit", true, "variant", 1), 1000, "send"]
	]
		AssertEqual(Row[3], _LRPB_Line(Plan.OnDispatch(Row[1], Row[2])), "case " . A_Index)
	AssertEqual("", _LRPB_Line(Plan.Reset()), "a reset decides nothing")
	AssertEqual("send", _LRPB_Line(Plan.OnDispatch(Map(), 1000)), "and forgets the last request")
}
Test("LLM request plan boundaries: the floor holds the first variant only", _LRPB_FloorHoldsTheFirstVariantOnly)

_LRPB_DispatchRefusals() {
	Plan := _LRPB_Plan("300")
	Plan.OnSent(1000)
	AssertEqual("ValueError: the request floor must be a non-negative finite number",
		_LRPB_Refusal(ObjBindMethod(Plan, "OnDispatch", Map(), 1100)), "a floor given as text is refused")
	AssertEqual("TypeError: a dispatch needs a request table",
		_LRPB_Refusal(ObjBindMethod(Plan, "OnDispatch", "explicit", 1100)), "a string is no request")
	AssertEqual("TypeError: a dispatch needs the clock",
		_LRPB_Refusal(ObjBindMethod(Plan, "OnDispatch", Map("explicit", true), "now")), "even an explicit one")
	AssertEqual("TypeError: a sent request needs the clock", _LRPB_Refusal(ObjBindMethod(Plan, "OnSent", "now")),
		"text is no time")
}
Test("LLM request plan boundaries: a dispatch needs a request, a clock and a floor", _LRPB_DispatchRefusals)

_LRPB_ExplicitRequests() {
	Plan := _LRPB_Plan()
	NoKey := "ValueError: an explicit request needs a shortcut key"
	NoState := "ValueError: an explicit request needs in_flight"
	for Row in [
		["a string", "tone", NoKey],
		["no key", Map("in_flight", true), NoKey],
		["an empty key", Map("key", "", "in_flight", true), NoKey],
		["a number as key", Map("key", 7, "in_flight", true), NoKey],
		["no state", Map("key", "tone"), NoState],
		["a text state", Map("key", "tone", "in_flight", "1"), NoState],
		["a state of 2", Map("key", "tone", "in_flight", 2), NoState],
		["a state of -1", Map("key", "tone", "in_flight", -1), NoState],
		["a fractional state", Map("key", "tone", "in_flight", 1.0), NoState]
	]
		AssertEqual(Row[3], _LRPB_Refusal(ObjBindMethod(Plan, "OnExplicit", Row[2])), Row[1])
	AssertEqual("supersede key=tone | send", _LRPB_Line(Plan.OnExplicit(Map("key", "tone", "in_flight", 1))))
	AssertEqual("send", _LRPB_Line(Plan.OnExplicit(Map("key", "tone", "in_flight", 0))))
}
Test("LLM request plan boundaries: an explicit request names its shortcut and its state", _LRPB_ExplicitRequests)

_LRPB_BackendOverlaps() {
	AssertEqual(true, LLM_RequestPlanBackendOverlaps("b", ["a", "b"]), "any listed backend overlaps")
	AssertEqual(false, LLM_RequestPlanBackendOverlaps("c", ["a", "b"]), "an unlisted one does not")
	AssertEqual(false, LLM_RequestPlanBackendOverlaps("B", ["a", "b"]), "names are exact")
	AssertEqual(false, LLM_RequestPlanBackendOverlaps("ollama", []), "a given empty list is not the shipped one")
	NoKind := "ValueError: backend must be a non-empty string"
	AssertEqual(NoKind, _LRPB_Refusal(() => LLM_RequestPlanBackendOverlaps("", ["a"])), "an empty kind")
	AssertEqual(NoKind, _LRPB_Refusal(() => LLM_RequestPlanBackendOverlaps(3, ["a"])), "a number as kind")
	AssertEqual("TypeError: the candidates policy needs a concurrent_backends list",
		_LRPB_Refusal(() => LLM_RequestPlanBackendOverlaps("a", Map("a", 1))), "a table is no list")
}
Test("LLM request plan boundaries: a backend overlaps only when it is listed", _LRPB_BackendOverlaps)

_LRPB_Batches() {
	for Row in [
		[true, 1, false, true, "sequential 1x1 0"], [true, 2, false, true, "batch 1x2 0"],
		[false, 1, false, true, "sequential 1x1 0"], [false, 2, false, true, "sequential 2x1 1"],
		[false, 2, true, true, "sequential 2x1 0"], [false, 2, false, false, "sequential 2x1 0"]
	] {
		Plan := LLM_RequestPlanBatching(Row[1], Row[2], Row[3], Row[4])
		AssertEqual(Row[5], Plan["mode"] . " " . Plan["calls"] . "x" . Plan["per_call"] . " " . Plan["concurrent"],
			"case " . A_Index)
	}
	for Row in [
		[2, 1, 0, 0, "batch_profile must be a boolean"], [0, 0, 0, 0, "requested must be a whole number from 1"],
		[0, "2", 0, 0, "requested must be a whole number from 1"],
		[0, 1, 2, 0, "sequential_mode must be a boolean"], [0, 1, 0, 2, "overlaps must be a boolean"]
	]
		AssertEqual("ValueError: " . Row[5],
			_LRPB_Refusal(LLM_RequestPlanBatching.Bind(Row[1], Row[2], Row[3], Row[4])), "refusal " . A_Index)
}
Test("LLM request plan boundaries: two predictions are the first batch and the first overlap", _LRPB_Batches)
