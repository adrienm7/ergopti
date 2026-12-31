; tests/unit/ai/settings/test_service_data_edges.ahk

; ==============================================================================
; MODULE: Service Data Edges (Windows)
; DESCRIPTION:
; The shared constants once read, the address templates and Ollama's own words
; about a missing model.
;
; ROOT CAUSE ENCODED:
; A constants file refused without a line in the log left a driver without its
; AI and without a reason, and a second quoted name replaced the model's.
; ==============================================================================

#Requires AutoHotkey v2.0





; =======================================
; =======================================
; ======= 1/ The Shared Constants =======
; =======================================
; =======================================

_LSDE_RefusalsAreLogged() {
	for Row in [
		[Map(), "inference.json not found at"],
		[Map("inference.json", "{}"), "inference.json holds no table of tunables"],
		[Map("inference.json", "{"), "inference.json is no valid JSON: "],
	]
		_LCMN_WithShared(Row[1], _LCMN_WithConstants.Bind(Logged.Bind(_LLM_Common_GetInference, Row[2])))
	_LCMN_WithShared(Map("inference.json", '{"a":{"x":1}}'), _LCMN_WithConstants.Bind(Unreadable))
	_LCMN_WithConstants(Logged.Bind(_LLM_Common_Cfg.Bind("a", "y"), "inference.json is missing tunable 'a.y'"), Map("a", Map("x", 1)))
	Logged(Read, Reason) {
		Refusal := []
		Lines := _LACN_Logged(() => Refusal.Push(_LNQF_Refusal(Read)))
		AssertTrue(Refusal[1] != "", "refused: " . Reason)
		AssertEqual(1, _LPP_LinesWith(Lines, "ERROR", Reason), "and the log says why: " . Reason)
	}
	Unreadable() {
		_AAG_WithFn(FSRead, (Self, Path) => false, Logged.Bind(_LLM_Common_GetInference, "inference.json could not be read at"))
	}
}
Test("inference constants: a refused file leaves its reason in the log", _LSDE_RefusalsAreLogged)

_LSDE_ListsComeFromTheSameRead() {
	_LCMN_WithShared(Map("inference.json", '{"a":{"x":1,"list":["p","q"]}}'), _LCMN_WithConstants.Bind(Body))
	Body() {
		_LLM_Common_GetInference()
		_AAG_WithFn(FSRead, (Self, Path) => false, () => AssertEqual("<p><q>",
			_LCMN_Joined(_LLM_Common_GetStringArray("a", "list")), "a file that went away since still answers"))
	}
}
Test("inference constants: a list comes from the file already read", _LSDE_ListsComeFromTheSameRead)





; =======================================
; =======================================
; ======= 2/ Addresses And Models =======
; =======================================
; =======================================

_LSDE_TemplateOfNoText() {
	for Template in [Map("base_url", "{a}"), ["{a}"], {}] {
		Parsed := ApiUrlTemplateFields(Template)
		AssertTrue(Parsed["valid"], "a " . Type(Template) . " holds no misplaced brace")
		AssertEqual(0, Parsed["fields"].Length, "and no field")
	}
}
Test("LLM API address: what is no text has no field", _LSDE_TemplateOfNoText)

_LSDE_MissingModelName() {
	for Row in [
		['model "llama3" not found, try pulling it first', "llama3"],
		["model 'llama3:8b' not found", "llama3:8b"],
		['model "a" not found, "b" not found', "a"],
		["model 'a' not found, 'b' not found", "a"],
		['model "a"b" not found', ""],
		['model "" not found', ""],
	]
		AssertEqual(Row[2], LLM_LocalModelMissing(404, Row[1]), Row[1])
}
Test("LLM local model: the missing model is the first name quoted", _LSDE_MissingModelName)
