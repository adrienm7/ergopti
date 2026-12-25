; apps/ergoptia/src/windows/tests/unit/ai/api/test_remote_formats_malformed_answers.ahk

; ==============================================================================
; MODULE: Remote API Formats — Malformed Answers and Edges
; DESCRIPTION:
; What the shared vectors (test_remote_formats.ahk) leave open in
; ai/engine/api/remote_formats.ahk: answers of the wrong JSON type, the order in
; which the places of a decision are read, the edges of a Backboard model id and
; the exact JSON written for empty, nested and typed values. A provider's answer
; is outside data: each reader must answer "nothing" for a shape it does not
; know, never throw inside a transport callback.
; ==============================================================================

#Requires AutoHotkey v2.0





; ============================
; ============================
; ======= 1/ Backboard =======
; ============================
; ============================

_LRFM_SplitModelEdges() {
	for Row in [
		["a/b", "a|b"], ["0/b", "0|b"], ["Z9/b", "Z9|b"], ["a-b_c.d/m", "a-b_c.d|m"], ["a/b/", "a|b/"],
		["a/b c", "a|b c"], ["a/b`nc", "a|b`nc"], ["a/été", "a|été"],
		["-a/b", ""], ["_a/b", ""], [".a/b", ""], ["é/b", ""], ["a b/c", ""], [" a/b", ""], ["", ""], ["/", ""],
		["a/ ", ""], ["a/ b", ""], ["a/b ", ""], ["a/b`t", ""], ["a/b`n", ""], ["a/b`r", ""],
		["a/" . Chr(0x0B) . "b", ""], ["a/b" . Chr(0x0C), ""]
	] {
		Split := LLM_RemoteFormats_BackboardSplitModel(Row[1])
		AssertEqual(Row[2], (Split is Map) ? Split["provider"] . "|" . Split["name"] : Split, "model <" . Row[1] . ">")
	}
	AssertEqual("", LLM_RemoteFormats_BackboardSplitModel(7), "a number is no model id")
	AssertEqual("", LLM_RemoteFormats_BackboardSplitModel(Map("id", "a/b")), "neither is an object")
	AssertEqual("", LLM_RemoteFormats_BackboardMessageRequest("https://b.invalid", Map("text", "x")),
		"a message without a model is refused")
	AssertEqual("", LLM_RemoteFormats_BackboardMessageRequest("https://b.invalid", Map("text", "x", "model", "m")),
		"so is a model without a provider")
}
Test("LLM remote formats: a Backboard model id is a provider, a slash and a name", _LRFM_SplitModelEdges)

_LRFM_BackboardScalars() {
	for Row in [["a string", "asst"], ["no id", Map()], ["a number as id", Map("assistant_id", 12)],
			["an object as id", Map("assistant_id", Map("id", "asst"))]]
		AssertEqual("", LLM_RemoteFormats_BackboardAssistantId(Row[2]), Row[1])
	for Row in [["a string", "text"], ["no content", Map()], ["a number", Map("content", 3)],
			["null", Map("content", JSON_NULL)], ["a list", Map("content", ["text"])]] {
		Text := "left over"
		AssertEqual(false, LLM_RemoteFormats_BackboardText(Row[2], &Text), Row[1] . ": no text")
		AssertEqual("", Text, Row[1] . ": and no text left over")
	}
	Text := "left over"
	AssertEqual(true, LLM_RemoteFormats_BackboardText(Map("content", ""), &Text), "an empty content is an answer")
	AssertEqual("", Text, "with an empty text")
	AssertEqual(true, LLM_RemoteFormats_BackboardText(Map("content", "à jeudi"), &Text), "a content is an answer")
	AssertEqual("à jeudi", Text, "with its text")
}
Test("LLM remote formats: Backboard's id and text are strings or nothing", _LRFM_BackboardScalars)

; Reads one decision answer as "<where>:<answers as JSON>".
_LRFM_Decision(Response) {
	Where := "left over"
	Answers := LLM_RemoteFormats_BackboardDecisionAnswers(Response, &Where)
	return Where . ":" . (IsObject(Answers) ? LLM_RemoteFormats_Encode(Answers) : Answers)
}

_LRFM_DecisionPlaces() {
	Nested := Map("answers", Map("from", "nested"))
	Content := '{"answers":{"from":"content"}}'
	for Row in [
		["the three places", Map("system_one", Nested, "answers", Map("from", "top"), "content", Content),
			'system_one:{"from":"nested"}'],
		["the two last ones", Map("answers", Map("from", "top"), "content", Content), 'answers:{"from":"top"}'],
		["the last one", Map("content", Content), 'content:{"from":"content"}'],
		["a system_one without answers", Map("system_one", Map("id", 1), "answers", ["top"]), 'answers:["top"]'],
		["a system_one whose answers are text", Map("system_one", Map("answers", "x"), "content", Content),
			'content:{"from":"content"}'],
		["a system_one that is a list", Map("system_one", [Nested], "answers", ["top"]), 'answers:["top"]'],
		["a list of answers", Map("system_one", Map("answers", [1])), "system_one:[1]"],
		["a list of answers in the content", Map("content", '{"answers":[2]}'), "content:[2]"],
		["a content without answers", Map("content", '{"model":"jev"}'), ":"],
		["a content whose answers are text", Map("content", '{"answers":"mail"}'), ":"],
		["a content that is a JSON list", Map("content", "[1]"), ":"],
		["prose", Map("content", "Un mail, je crois."), ":"],
		["an empty content", Map("content", ""), ":"],
		["a null content", Map("content", JSON_NULL), ":"],
		["answers that are text", Map("answers", "mail"), ":"],
		["an empty answer", Map(), ":"],
		["a string", "answers", ":"]
	]
		AssertEqual(Row[3], _LRFM_Decision(Row[2]), Row[1])
}
Test("LLM remote formats: a decision is read from its first known place", _LRFM_DecisionPlaces)

_LRFM_DecisionsAnswers() {
	for Row in [["a string", "answers"], ["no answers", Map("model", "jev")], ["text", Map("answers", "mail")],
			["null", Map("answers", JSON_NULL)]]
		AssertEqual("", LLM_RemoteFormats_DecisionsAnswers(Row[2]), Row[1])
	AssertEqual('["mail"]', LLM_RemoteFormats_Encode(LLM_RemoteFormats_DecisionsAnswers(Map("answers", ["mail"]))),
		"a list of answers is kept")
}
Test("LLM remote formats: decisions answers are an object, a list or nothing", _LRFM_DecisionsAnswers)





; ==============================
; ==============================
; ======= 2/ JSON bodies =======
; ==============================
; ==============================

_LRFM_EncodedValues() {
	for Row in [
		[Map(), "{}"], [[], "[]"], ["", '""'], [Map("a", ""), '{"a":""}'], [[""], '[""]'], [["", ""], '["",""]'],
		[Map("a", 1, "b", 2, "c", 3), '{"a":1,"b":2,"c":3}'], [[1, 2, 3], "[1,2,3]"], [Map(1, "x"), '{"1":"x"}'],
		[Map("a", [Map("b", [])]), '{"a":[{"b":[]}]}'], [["1", 1, 0.5, -2], '["1",1,0.5,-2]'],
		[LLM_REMOTE_JSON_FALSE, "false"], [JSON_NULL, "null"], [Map('d"é', "l’été"), '{"d\"é":"l’été"}']
	]
		AssertEqual(Row[2], LLM_RemoteFormats_Encode(Row[1]), "expects " . Row[2])
	for Row in [["Func", _LRFM_EncodedValues], ["Object", { a: 1 }]] {
		Raised := ""
		try LLM_RemoteFormats_Encode([Row[2]])
		catch TypeError as Err
			Raised := Err.Message
		AssertEqual("LLM_RemoteFormats_Encode: cannot write a " . Row[1] . " as JSON.", Raised, Row[1])
	}
}
Test("LLM remote formats: each value has one JSON form, and an unknown one is refused", _LRFM_EncodedValues)

_LRFM_AgentBodies() {
	AssertEqual('{"model":"m","instructions":"s","input":"l’été","max_output_tokens":16,"temperature":0,"stream":false}',
		LLM_RemoteFormats_AgentBody("m", "s", "l’été", 16, "0"), "a temperature of 0 is sent")
	AssertEqual('{"model":"m","input":"\"t\"","max_output_tokens":1,"stream":false}',
		LLM_RemoteFormats_AgentBody("m", "", '"t"', 1), "no instructions and no temperature leave their keys out")
}
Test("LLM remote formats: the Agent API body is written key by key", _LRFM_AgentBodies)





; =========================================
; =========================================
; ======= 3/ Agent API answer shape =======
; =========================================
; =========================================

_LRFM_AgentText() {
	Part := Map("type", "output_text", "text", "un ")
	for Row in [
		["a string", "output", false, ""],
		["no output", Map("status", "completed"), false, ""],
		["an output that is text", Map("output", "un"), false, ""],
		["an empty output", Map("output", []), true, ""],
		["two parts of two messages", Map("output", [Map("type", "message", "content", [Part, Part]),
			Map("type", "message", "content", [Map("type", "output_text", "text", "deux")])]), true, "un un deux"],
		["items that are no message", Map("output", ["message", Map(), Map("content", [Part]),
			Map("type", "reasoning", "content", [Part]), Map("type", "message", "content", [Part])]), true, "un "],
		["messages without a content list", Map("output", [Map("type", "message"),
			Map("type", "message", "content", "deux"), Map("type", "message", "content", [Part])]), true, "un "],
		["parts that are no text", Map("output", [Map("type", "message", "content", ["un", Map(), Map("text", "x"),
			Map("type", "refusal", "text", "x"), Map("type", "output_text"), Map("type", "output_text", "text", 5),
			Part])]), true, "un "]
	] {
		Text := "left over"
		AssertEqual(Row[3], LLM_RemoteFormats_AgentText(Row[2], &Text), Row[1])
		AssertEqual(Row[4], Text, Row[1] . ": text")
	}
}
Test("LLM remote formats: an Agent API answer is the text of its messages", _LRFM_AgentText)

_LRFM_AgentFailures() {
	for Row in [
		["nothing said", Map(), false], ["completed", Map("status", "completed"), false],
		["a null error", Map("error", JSON_NULL, "status", "completed"), false],
		["a null error on a failed answer", Map("error", JSON_NULL, "status", "failed"), true],
		["an error object", Map("error", Map("message", "bad key")), true],
		["an error text", Map("error", "bad key", "status", "completed"), true],
		["a failed status", Map("status", "failed"), true]
	]
		AssertEqual(Row[3], LLM_RemoteFormats_AgentFailed(Row[2]), Row[1])
}
Test("LLM remote formats: an Agent API answer fails on an error or a failed status", _LRFM_AgentFailures)
