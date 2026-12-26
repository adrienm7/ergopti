; tests/unit/ai/actions/test_agent_action_validation.ahk

; ==============================================================================
; MODULE: AI Agent Action Validation (Windows)
; DESCRIPTION:
; Nothing a model writes runs as is: each field of a proposed action is held to
; its rule, with the reason of the refusal, and only a normalized action leaves
; the validator. Then the list a raw answer holds, and the label an action
; shows in the tooltip.
; ==============================================================================

#Requires AutoHotkey v2.0





; ========================================
; ========================================
; ======= 1/ One action, validated =======
; ========================================
; ========================================

; @returns {Array} The user's tools of every scenario.
_LAVA_Tools() {
	return ["Envoyer la facture", "Mode focus"]
}

; Repeats a text Count times.
_LAVA_Repeat(Text, Count) {
	Out := ""
	loop Count
		Out .= Text
	return Out
}

; Asserts that an action, given as JSON, is refused for exactly this reason.
_LAVA_Refuse(Json, Expected) {
	Reason := "left over"
	Result := LLM_Agent_ValidateAction(LLM_Agent_Config(), JsonParse(Json), _LAVA_Tools(), &Reason)
	AssertEqual("", Result, Json . ": nothing passes")
	AssertEqual(Expected, Reason, Json)
}

; Asserts that an action is accepted without a reason, and returns it.
_LAVA_Accept(Action) {
	Reason := "left over"
	Result := LLM_Agent_ValidateAction(LLM_Agent_Config(), Action, _LAVA_Tools(), &Reason)
	AssertTrue(Result is Map, "accepted: " . Reason)
	AssertEqual("", Reason, "an accepted action has no reason")
	return Result
}

_LAVA_ShapeRefusals() {
	_LAVA_Refuse("5", "not an object")
	_LAVA_Refuse('["mail"]', "not an object")
	_LAVA_Refuse("{}", "unknown type ")
	_LAVA_Refuse('{"type":"run"}', "unknown type run")
	_LAVA_Refuse('{"type":5}', "unknown type Integer")
	_LAVA_Refuse('{"type":["mail"]}', "unknown type Array")
	_LAVA_Refuse('{"type":"mail","body":"b","cc":"x"}', "unknown field cc")
	_LAVA_Refuse('{"type":"mail"}', "body is missing")
	_LAVA_Refuse('{"type":"mail","body":null}', "body is missing")
	_LAVA_Refuse('{"type":"calendar","title":"T"}', "start is missing")
	_LAVA_Refuse('{"type":"shortcut"}', "name is missing")
}
Test("LLM agent validation: an unknown type or field and a missing one are named", _LAVA_ShapeRefusals)

_LAVA_FieldRefusals() {
	_LAVA_Refuse('{"type":"reminder","title":5}', "title is not text")
	_LAVA_Refuse('{"type":"reminder","title":""}', "title is empty")
	_LAVA_Refuse('{"type":"reminder","title":" \t\r\n\u000B\f "}', "title is empty")
	_LAVA_Refuse('{"type":"reminder","title":"T","due":"demain"}', "due is not a local time")
	_LAVA_Refuse('{"type":"reminder","title":"T","due":20270110}', "due is not a local time")
	_LAVA_Refuse('{"type":"mail","body":"b","to":"a@b.fr"}', "to is not a short list")
	_LAVA_Refuse('{"type":"mail","body":"b","to":["a@b.fr","Paul"]}', "to holds a non-address")
	_LAVA_Refuse('{"type":"shortcut","name":5}', "name is not text")
	_LAVA_Refuse('{"type":"shortcut","name":"Tout effacer"}', "name is not one of the user's tools")
	_LAVA_Refuse('{"type":"shortcut","name":"mode focus"}', "name is not one of the user's tools")
	Reason := ""
	Shortcut := Map("type", "shortcut", "name", "Mode focus")
	AssertEqual("", LLM_Agent_ValidateAction(LLM_Agent_Config(), Shortcut, "", &Reason), "a user without tools")
	AssertEqual("name is not one of the user's tools", Reason, "has none to run")
}
Test("LLM agent validation: a field of the wrong kind is refused with its reason", _LAVA_FieldRefusals)

_LAVA_Limits() {
	Smile := Chr(0x1F642)
	Title := _LAVA_Repeat(Smile, 200)
	AssertEqual(Title, _LAVA_Accept(Map("type", "reminder", "title", "`n " . Title . "`t `r"))["title"],
		"200 characters fit once the spaces around them are gone")
	_LAVA_Refuse('{"type":"reminder","title":"' . Title . 'x"}', "title is too long")
	AssertEqual("a  b", _LAVA_Accept(Map("type", "reminder", "title", "  a  b  "))["title"], "inner spaces stay")
	List := []
	loop 20
		List.Push("p" . A_Index . "@b.fr")
	Kept := _LAVA_Accept(Map("type", "mail", "body", "b", "to", List))["to"]
	AssertEqual("", _LVS_DeepEqual(List, Kept), "20 addresses are all kept, in order")
	List.Push("p21@b.fr")
	Reason := ""
	AssertEqual("", LLM_Agent_ValidateAction(LLM_Agent_Config(), Map("type", "mail", "body", "b", "to", List),
		[], &Reason), "one more")
	AssertEqual("to is not a short list", Reason, "is too many")
	Shortcut := _LAVA_Accept(Map("type", "shortcut", "name", "Mode focus", "input", "x"))
	AssertEqual("", _LVS_DeepEqual(Map("type", "shortcut", "name", "Mode focus", "input", "x"), Shortcut),
		"the last of the user's tools runs with its input")
	AssertEqual(0, _LAVA_Accept(Map("type", "mail", "body", "b", "to", []))["to"].Length, "an empty list is a list")
}
Test("LLM agent validation: text, address and tool limits hold at their exact bound", _LAVA_Limits)

_LAVA_CalendarEnd() {
	Start := '{"type":"calendar","title":"T","start":"2027-12-31T23:30"'
	AssertEqual("2028-01-01T00:30", _LAVA_Accept(JsonParse(Start . "}"))["end"], "an hour by default")
	AssertEqual("2027-12-31T23:31", _LAVA_Accept(JsonParse(Start . ',"end":"2027-12-31T23:31"}'))["end"],
		"a minute is a duration")
	_LAVA_Refuse(Start . ',"end":"2027-12-31T23:30"}', "end is not after start")
	_LAVA_Refuse(Start . ',"end":"2027-12-31T23:29"}', "end is not after start")
	AssertFalse(_LAVA_Accept(JsonParse('{"type":"reminder","title":"T"}')).Has("end"), "a reminder has no end")
}
Test("LLM agent validation: an event ends after its start, an hour later by default", _LAVA_CalendarEnd)

_LAVA_SchemaIsData() {
	Config := JsonParse('{"actions":{"ping":{"note":{"type":"text","max":3}},"odd":{"x":{"type":"colour"}}}}')
	Reason := "left over"
	Bare := LLM_Agent_ValidateAction(Config, Map("type", "ping"), [], &Reason)
	AssertEqual("", _LVS_DeepEqual(Map("type", "ping"), Bare), "a field no rule requires may be absent")
	AssertEqual("", Reason, "without a reason")
	Refusal := "none"
	try LLM_Agent_ValidateAction(Config, Map("type", "odd", "x", "red"), [], &Reason)
	catch ValueError as Refused
		Refusal := Refused.Message
	AssertEqual("LLM_Agent: unknown field rule colour.", Refusal, "a rule the validator lacks fails loudly")
}
Test("LLM agent validation: optional fields may be absent, an unknown rule fails loudly", _LAVA_SchemaIsData)

_LAVA_Addresses() {
	for Address in ["a@b.c", "anne+ops@example.org", "é@exemple.fr", "a.b@c.d.e", "o'neil@x.ie"]
		AssertTrue(_LLM_Agent_IsEmail(Address) == true, Address)
	for Text in ["", "a", "a@b", "a@bc", "ab.c", "@b.c", "a@.c", "a@b.", "a@b@c.d", "Paul a@b.c", "a@b.c Paul",
		"a@b.c,", "<a@b.c>", "a@b.c;", '"a"@b.c', "a@b.c`n", "a`t@b.c", 5, [], ""]
		AssertTrue(_LLM_Agent_IsEmail(Text) == false, "refused " . A_Index)
	; 254 bytes at most: the ASCII tail is 6 bytes, each accented letter 2
	AssertTrue(_LLM_Agent_IsEmail(_LAVA_Repeat("é", 124) . "@abc.d"), "254 bytes")
	AssertFalse(_LLM_Agent_IsEmail(_LAVA_Repeat("é", 124) . "x@abc.d"), "255 bytes")
	AssertFalse(_LLM_Agent_IsEmail(_LAVA_Repeat("é", 200) . "@abc.d"), "406 bytes in 206 characters")
}
Test("LLM agent validation: one address of at most 254 bytes, nothing around it", _LAVA_Addresses)





; ==================================
; ==================================
; ======= 2/ The answer read =======
; ==================================
; ==================================

; @returns {String} The titles of the reminders read, "unreadable" without a list.
_LAVA_Titles(Raw, &Rejected) {
	Actions := LLM_Agent_ParseActions(LLM_Agent_Config(), Raw, _LAVA_Tools(), &Rejected)
	if !(Actions is Array) {
		AssertEqual("", Actions, "an unreadable answer is an empty text")
		return "unreadable"
	}
	Titles := ""
	for Action in Actions
		Titles .= Action["title"] . "|"
	return Titles
}

_LAVA_AnswerList() {
	One := '[{"type":"reminder","title":"un"}]'
	for Raw in ["ACTIONS:" . One, "actions: " . One, "Voici. Actions:`n" . One . ".", "ACTIONS: voici " . One . "x",
		"[1] ACTIONS: " . One]
		AssertEqual("un|", _LAVA_Titles(Raw, &Rejected), Raw)
	for Raw in ["", One, "ACTIONS", "ACTIONS:", "ACTIONS: ]", "ACTIONS: [", "ACTIONS: ] puis [",
		'ACTIONS: {"type":"reminder","title":"un"}', "ACTIONS: [un]"]
		AssertEqual("unreadable", _LAVA_Titles(Raw, &Rejected), Raw)
	AssertEqual("unreadable", _LAVA_Titles(5, &Rejected), "an answer that is no text")
	AssertEqual(0, Rejected.Length, "holds nothing to refuse either")
	List := ""
	for Title in ["1", "2", "3", "4"]
		List .= '{"type":"reminder","title":"' . Title . '"},{"type":"run"},'
	AssertEqual("1|2|3|", _LAVA_Titles("ACTIONS: [" . RTrim(List, ",") . "]", &Rejected), "the first three")
	AssertEqual("", _LVS_DeepEqual(["unknown type run", "unknown type run", "unknown type run", "unknown type run"],
		Rejected), "every refusal is told, past the third action too")
}
Test("LLM agent answer: the list after the tag, whatever surrounds it, capped", _LAVA_AnswerList)





; ==================================
; ==================================
; ======= 3/ Labels and cuts =======
; ==================================
; ==================================

_LAVA_MailLabels() {
	Smile := Chr(0x1F642)
	Sixty := _LAVA_Repeat(Smile, 60)
	for Row in [
		[Map("type", "mail", "subject", Sixty, "body", "b"), "llm.agent.label.mail", [Sixty]],
		[Map("type", "mail", "subject", Sixty . "x", "body", "b"), "llm.agent.label.mail", [Sixty . "…"]],
		[Map("type", "mail", "body", "Bonjour`rPaul"), "llm.agent.label.mail", ["Bonjour"]],
		[Map("type", "mail", "body", "`nPaul"), "llm.agent.label.mail", [""]],
		[Map("type", "mail", "body", "b", "to", []), "llm.agent.label.mail", ["b"]],
		[Map("type", "mail", "body", "b", "to", ["a@b.fr"]), "llm.agent.label.mail_to", ["b", "a@b.fr"]]] {
		Label := LLM_Agent_Label(Row[1])
		AssertEqual(Row[2], Label["key"], "key of case " . A_Index)
		AssertEqual("", _LVS_DeepEqual(Row[3], Label["args"]), "arguments of case " . A_Index)
	}
}
Test("LLM agent labels: a draft is named by 60 characters of its subject, or its first line", _LAVA_MailLabels)

_LAVA_CodepointCuts() {
	First := Chr(0x10000), Last := Chr(0x10FFFF)
	Low := Chr(0xDC00)
	for Row in [["abc", 0, ""], ["abc", 1, "a"], ["abc", 3, "abc"], ["abc", 4, "abc"], ["", 2, ""],
		[First . "b", 1, First], [Last . "b", 1, Last], ["a" . First . Last . "b", 2, "a" . First],
		["a" . First . Last . "b", 3, "a" . First . Last], [Chr(0xD7FF) . "b", 1, Chr(0xD7FF)],
		[Low . "b", 1, Low], [Chr(0xFFFD) . "b", 1, Chr(0xFFFD)]]
		AssertEqual(Row[3], _LLM_Agent_CodepointPrefix(Row[1], Row[2]), "cut " . A_Index)
}
Test("LLM agent labels: a cut never splits a surrogate pair", _LAVA_CodepointCuts)
