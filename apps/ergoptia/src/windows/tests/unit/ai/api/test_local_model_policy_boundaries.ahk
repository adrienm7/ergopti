; apps/ergoptia/src/windows/tests/unit/ai/api/test_local_model_policy_boundaries.ahk

; ==============================================================================
; MODULE: Local Model Presence Boundaries
; DESCRIPTION:
; Calls _shared/ai/data/local_model_policy.ahk at the edges its callers rely
; on: what counts as an installed name, which list and error receipts are
; readable, and when a missing model is offered.
;
; ROOT CAUSE ENCODED:
; These answers start a download: a receipt read one field too generously
; offers to pull a model that is installed, or never offers the missing one.
; ==============================================================================

#Requires AutoHotkey v2.0





; ==================================
; ==================================
; ======= 1/ Names and lists =======
; ==================================
; ==================================

_LLMP_Names() {
	for Row in [["", ""], [5, ""], ["A", "a:latest"], ["A:B", "a:b"], ["h:1/A", "h:1/a:latest"],
		["h/A:7B", "h/a:7b"]]
		AssertEqual(Row[2], LLM_LocalModelNormalize(Row[1]), "row " . A_Index)
	Names := LLM_LocalModelNames([1, "x", Map(), Map("name", "A"), Map("model", "B:1"),
		Map("name", "", "model", "c"), Map("name", "d", "model", "E")])
	AssertEqual(5, Names.Count)
	for Name in ["a:latest", "b:1", "c:latest", "d:latest", "e:latest"]
		AssertTrue(Names.Has(Name) && Names[Name] == 1, Name)
}
Test("LLM local models: names are compared lower case with their tag", _LLMP_Names)

_LLMP_Receipt(Name := "", Value := unset) {
	Result := Map("ok", true, "status", 200, "body", '{"models":[{"name":"A"},{"model":"B"}]}')
	if (Name != "") {
		if IsSet(Value)
			Result[Name] := Value
		else
			Result.Delete(Name)
	}
	return Result
}

_LLMP_ListReceipts() {
	Good := LLM_LocalModelListReceipt(_LLMP_Receipt())
	AssertEqual(1, Good["ok"])
	AssertEqual(2, Good["names"].Count)
	AssertTrue(Good["names"].Has("a:latest") && Good["names"].Has("b:latest"))
	Unavailable := "model_list_unavailable", Unreadable := "unreadable_model_list"
	Rows := [["", Unavailable], [[], Unavailable], [_LLMP_Receipt("ok"), Unavailable],
		[_LLMP_Receipt("ok", false), Unavailable], [_LLMP_Receipt("ok", 2), Unavailable],
		[_LLMP_Receipt("status"), Unavailable], [_LLMP_Receipt("status", 201), Unavailable],
		[_LLMP_Receipt("status", 199), Unavailable], [_LLMP_Receipt("body"), Unreadable],
		[_LLMP_Receipt("body", "{"), Unreadable], [_LLMP_Receipt("body", "[1]"), Unreadable],
		[_LLMP_Receipt("body", "{}"), Unreadable], [_LLMP_Receipt("body", '{"models":{}}'), Unreadable],
		[_LLMP_Receipt("body", '{"models":[1]}'), Unreadable],
		[_LLMP_Receipt("body", '{"models":[{"name":"a"},{"name":"","model":""}]}'), Unreadable]]
	for Row in Rows {
		Answer := LLM_LocalModelListReceipt(Row[1])
		AssertEqual(0, Answer["ok"], "row " . A_Index)
		AssertEqual(Row[2], Answer["reason"], "row " . A_Index)
		AssertFalse(Answer.Has("names"), "a refusal carries no list")
	}
}
Test("LLM local models: only a whole successful receipt is an installed list", _LLMP_ListReceipts)





; ===========================
; ===========================
; ======= 2/ Failures =======
; ===========================
; ===========================

_LLMP_Missing() {
	Q := Chr(34)
	AssertEqual("a:1", LLM_LocalModelMissing(404, "model 'a:1' not found"))
	AssertEqual("b", LLM_LocalModelMissing(404, "model " . Q . "b" . Q . " not found, pull it"))
	AssertEqual("", LLM_LocalModelMissing(404, " model 'a' not found"), "only the whole answer")
	AssertEqual("", LLM_LocalModelMissing(404, "model a not found"))
	AssertEqual("", LLM_LocalModelMissing(404, "model '' not found"))
	AssertEqual("", LLM_LocalModelMissing(500, "model 'a' not found"))
	AssertEqual("", LLM_LocalModelMissing(404, 5))
}
Test("LLM local models: a 404 names the missing model", _LLMP_Missing)

_LLMP_ResponseFailures() {
	Text := '{"error":"model ' . "'m'" . ' not found"}'
	for Result in [Map("status", 404, "body", Text), Map("status", 404, "error_body", Text, "body", "{}")] {
		Failure := LLM_LocalModelResponseFailure(Result, "http://h")
		AssertTrue(Failure is Map, "row " . A_Index)
		AssertEqual(3, Failure.Count)
		AssertEqual("model_missing", Failure["reason"])
		AssertEqual("m", Failure["model"])
		AssertEqual("http://h", Failure["base_url"])
	}
	for Result in ["", Map("status", 404), Map("status", 404, "body", "{"), Map("status", 404, "body", "[1]"),
		Map("status", 404, "body", "{}"), Map("body", Text), Map("status", 500, "body", Text),
		Map("status", 404, "error_body", "{}", "body", Text)]
		AssertEqual(0, LLM_LocalModelResponseFailure(Result, "http://h"), "row " . A_Index)
}
Test("LLM local models: a response failure is read from the error body first", _LLMP_ResponseFailures)

_LLMP_IsMissing() {
	AssertEqual(1, LLM_LocalModelIsMissing(LLM_LocalModelFailure("m", "")) ? 1 : 0)
	for Failure in ["", Map(), Map("reason", "other", "model", "m", "base_url", ""),
		Map("reason", "model_missing", "base_url", ""), Map("reason", "model_missing", "model", "", "base_url", ""),
		Map("reason", "model_missing", "model", "m"), Map("reason", "model_missing", "model", "m", "base_url", 5)]
		AssertEqual(0, LLM_LocalModelIsMissing(Failure) ? 1 : 0, "row " . A_Index)
}
Test("LLM local models: a missing-model failure names its model and origin", _LLMP_IsMissing)

_LLMP_LoadFailed() {
	Text := "unable to load model: x"
	for Row in [[400, Text, 1], [500, Text, 1], [500, "error: " . Text, 1], [399, Text, 0], [200, Text, 0],
		["500", Text, 0], [500.0, Text, 0], [500, 5, 0], [500, "other", 0]]
		AssertEqual(Row[3], LLM_LocalModelLoadFailed(Row[1], Row[2]) ? 1 : 0, "row " . A_Index)
}
Test("LLM local models: unreadable weights are told from an error status", _LLMP_LoadFailed)

_LLMP_Notify() {
	Notified := Map("a:latest", true, "b:latest", false)
	AssertEqual(0, LLM_LocalModelShouldNotify(Notified, "A") ? 1 : 0, "already offered under its full name")
	AssertEqual(1, LLM_LocalModelShouldNotify(Notified, "b") ? 1 : 0)
	AssertEqual(1, LLM_LocalModelShouldNotify(Notified, "c") ? 1 : 0)
	AssertEqual(0, LLM_LocalModelShouldNotify(Notified, "") ? 1 : 0)
}
Test("LLM local models: a model is offered once", _LLMP_Notify)
