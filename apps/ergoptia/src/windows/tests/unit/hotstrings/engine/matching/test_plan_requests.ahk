; tests/unit/hotstrings/engine/matching/test_plan_requests.ahk

; ==============================================================================
; MODULE: What An Injection Plan Asks For
; DESCRIPTION:
; A plan built from an incomplete or wrong request: what is refused and why, and
; what is assumed when an optional part is missing.
; ==============================================================================

#Requires AutoHotkey v2.0





; ===========================
; ===========================
; ======= 1/ Refusals =======
; ===========================
; ===========================

_PLR_Request(Path := "terminator", Extra := 0) {
	Request := Map("path", Path, "trigger_len", 3, "event_len", 1, "event_on_screen", 1, "replacement", "text")
	if Extra
		for Name, Value in Extra
			Request[Name] := Value
	return Request
}

_PLR_Refused() {
	for Row in [["trigger_len", -1, "trigger_len must be a non-negative integer"], ["trigger_len", "3", "trigger_len must be a non-negative integer"],
		["event_len", -1, "event_len must be a non-negative integer"], ["event_len", 1.0, "event_len must be a non-negative integer"],
		["event_on_screen", 2, "event_on_screen must be a boolean"], ["event_on_screen", "1", "event_on_screen must be a boolean"],
		["path", "Auto", "path must be 'auto' or 'terminator', got Auto"], ["path", 1, "path must be 'auto' or 'terminator', got 1"],
		["replacement", 5, "replacement must be a string"]]
		AssertExact("ValueError: " . Row[3], _EXP_Answer(HSE_PlanBuild.Bind(_PLR_Request(, Map(Row[1], Row[2])))))
	AssertExact("TypeError: the injection plan needs a request Map", _EXP_Answer(HSE_PlanBuild.Bind("x")))
	for Name in ["path", "trigger_len", "event_len", "event_on_screen"] {
		Request := _PLR_Request()
		Request.Delete(Name)
		AssertThrows(HSE_PlanBuild.Bind(Request), Name . " is required")
	}
	Request := _PLR_Request()
	Request.Delete("replacement")
	AssertExact("ValueError: replacement must be a string", _EXP_Answer(HSE_PlanBuild.Bind(Request)))
	AssertEqual(0, HSE_PlanBuild(_PLR_Request("auto", Map("trigger_len", 0, "event_len", 0)))["erase"], "a length may be 0")
}
Test("plan requests: a wrong request is refused with its reason (plan-requests)", _PLR_Refused)





; ===================================
; ===================================
; ======= 2/ What is optional =======
; ===================================
; ===================================

; A plan as erase|text|tail|final.
_PLR_Told(Request) {
	Plan := HSE_PlanBuild(Request)
	AssertExact(Plan["text"] . Plan["tail"], Plan["buffer_suffix"])
	AssertTrue(IsObject(Plan["replay"]) == (Plan["tail"] != ""), "a tail is typed again")
	return _HUI_Join([Plan["erase"], Plan["text"], Plan["tail"], Plan["final_result"]])
}

_PLR_Optional() {
	AssertExact("4|text||0", _PLR_Told(_PLR_Request()), "no end character is known")
	AssertExact("4|text| |0", _PLR_Told(_PLR_Request(, Map("terminator", " "))), "typed again unless told otherwise")
	AssertExact("4|text||0", _PLR_Told(_PLR_Request(, Map("terminator", " ", "consume_terminator", true))))
	AssertExact("5|text||1", _PLR_Told(_PLR_Request(, Map("nbsp_stripped", true, "final_result", true))))
	AssertExact("6|next||0", _PLR_Told(_PLR_Request(, Map("terminator", " ", "final_result", true,
		"cascade", Map("replacement", "next", "trigger_len", 5)))), "the chain decides, its end character included")
	AssertExact("6|next| |1", _PLR_Told(_PLR_Request(, Map("terminator", " ", "cascade", Map("replacement", "next", "trigger_len", 5, "tail", " ", "final_result", true)))))
}
Test("plan requests: what a request may leave out (plan-requests)", _PLR_Optional)
