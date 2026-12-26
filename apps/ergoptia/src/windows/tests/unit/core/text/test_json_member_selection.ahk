; tests/unit/core/text/test_json_member_selection.ahk

; ==============================================================================
; MODULE: JSON Member Selection Tests
; DESCRIPTION:
; Literal positions, lengths and kinds of the span readers, the members a
; selection decodes, the refusal of each invalid selection and the decode
; accounting of core/text/engine/json.ahk.
; ==============================================================================

#Requires AutoHotkey v2.0

_JsMs_Refusal(Callback) {
	try Callback.Call()
	catch as Err
		return Type(Err) . ": " . Err.Message . (Err.Extra == "" ? "" : " <" . Err.Extra . ">")
	return "accepted"
}

; Compares every field of one span; the fields not listed must be absent.
_JsMs_Span(Expected, Actual, Label) {
	AssertEqual(Expected.Count, Actual.Count, Label . " field count")
	for Field, Value in Expected
		AssertEqual(Value, Actual[Field], Label . " " . Field)
}





; ========================
; ========================
; ======= 1/ Spans =======
; ========================
; ========================

_JsMs_ObjectSpans() {
	Source := '{"a": 1, "b":{"c":[2]}}'
	Spans := JsonObjectMemberSpans(Source)
	AssertEqual(2, Spans.Count)
	_JsMs_Span(Map("start", 7, "length", 1, "text", "1", "kind", "number",
		"member_start", 2, "member_length", 6, "member_text", '"a": 1'), Spans["a"], "a")
	_JsMs_Span(Map("start", 14, "length", 9, "text", '{"c":[2]}', "kind", "object",
		"member_start", 10, "member_length", 13, "member_text", '"b":{"c":[2]}'), Spans["b"], "b")
	_JsMs_Span(Map("start", 19, "length", 3, "text", "[2]", "kind", "array",
		"member_start", 15, "member_length", 7, "member_text", '"c":[2]'),
		JsonObjectMemberSpans(Source, ["b"])["c"], "b.c")
	AssertEqual(0, JsonObjectMemberSpans(" { } ").Count)
	AssertEqual("ValueError: JSON object has no selected member. <z>",
		_JsMs_Refusal(() => JsonObjectMemberSpans(Source, ["b", "z"])))
	AssertEqual("TypeError: Selected JSON member is not an object.",
		_JsMs_Refusal(() => JsonObjectMemberSpans(Source, ["a"])))
}
Test("json spans: a member is located by its value and by its whole text", _JsMs_ObjectSpans)

_JsMs_SpanTree() {
	for Tree in [JsonObjectMemberSpanTree('{"a": 1, "b":{"c":[2]}}'),
		JsonDocumentMembers(JsonParseWithMemberSpans('{"a": 1, "b":{"c":[2]}}', []))] {
		AssertEqual(2, Tree.Count)
		_JsMs_Span(Map("start", 7, "length", 1, "text", "1", "kind", "number"), Tree["a"], "a")
		AssertEqual(5, Tree["b"].Count, "an object span also holds its members")
		AssertEqual(14, Tree["b"]["start"])
		AssertEqual(9, Tree["b"]["length"])
		_JsMs_Span(Map("start", 19, "length", 3, "text", "[2]", "kind", "array"),
			JsonSpanObjectMembers(Tree["b"])["c"], "b.c")
	}
	; Escaped keys, an array before the wanted member, white space at every joint.
	Source := ' { "x\n" : [ { "s" : 0 } ] , "s" : { "k\t" : "v\n" , "l" : { } } , "y" : 2 } '
	Selected := JsonParseWithMemberSpans(Source, ["s"])["members"]
	AssertEqual(2, Selected.Count)
	AssertEqual('"v\n"', Selected["k`t"]["text"])
	AssertEqual(0, Selected["l"]["members"].Count)
	AssertEqual("object", Selected["l"]["kind"])
	Kinds := ""
	for Key, Span in JsonObjectMemberSpanTree('{"a":"s","b":true,"c":false,"d":null,"e":-1,"f":[],"g":{}}')
		Kinds .= Key . "=" . Span["kind"] . " "
	AssertEqual("a=string b=boolean c=boolean d=null e=number f=array g=object ", Kinds)
	AssertEqual("TypeError: Selected JSON member is not an object.",
		_JsMs_Refusal(() => JsonDocumentMembers(JsonParseWithMemberSpans("[1]", []))))
	AssertEqual("TypeError: Selected JSON member is not an object.", _JsMs_Refusal(() => JsonObjectMemberSpanTree("[1]")))
	AssertEqual("TypeError: Selected JSON member is not an object.",
		_JsMs_Refusal(() => JsonSpanObjectMembers(Map("kind", "array"))))
}
Test("json spans: a tree holds each nested member at its place in the whole text", _JsMs_SpanTree)

_JsMs_LastMemberWins() {
	AssertEqual(false, JsonParseWithMemberSpans('{"a":{"b":2},"a":1}', ["a"])["members"], "a later scalar hides the object")
	AssertEqual(false, JsonParseWithMemberSpans('{"a":{"b":2},"a":[]}', ["a"])["members"], "a later array hides the object")
	AssertEqual("2", JsonParseWithMemberSpans('{"a":1,"a":{"b":2},"c":3}', ["a"])["members"]["b"]["text"])
	AssertEqual("3", JsonParseWithMemberSpans('{"o":{"a":{"b":3}},"a":{"b":4}}', ["o", "a"])["members"]["b"]["text"])
	AssertEqual("2", JsonObjectMemberSpans('{"a":1,"a":{"b":2}}', ["a"])["b"]["text"])
}
Test("json spans: a repeated member is its last occurrence", _JsMs_LastMemberWins)

_JsMs_ArraySpans() {
	Spans := JsonArrayElementSpans('[1, "b" ,[2]]')
	AssertEqual(3, Spans.Length)
	_JsMs_Span(Map("start", 2, "length", 1, "text", "1", "value", 1), Spans[1], "first")
	_JsMs_Span(Map("start", 5, "length", 3, "text", '"b"', "value", "b"), Spans[2], "second")
	AssertEqual(10, Spans[3]["start"])
	AssertEqual(3, Spans[3]["length"])
	AssertEqual(2, Spans[3]["value"][1])
	AssertEqual(0, JsonArrayElementSpans(" [ ] ").Length)
	AssertEqual("TypeError: Selected JSON source is not an array.", _JsMs_Refusal(() => JsonArrayElementSpans("{}")))
}
Test("json spans: an array element is located and decoded", _JsMs_ArraySpans)





; =============================
; =============================
; ======= 2/ Selections =======
; =============================
; =============================

_JsMs_ArrayObjects() {
	Rows := JsonArrayObjectMembers('[{"a":1}, {"b":2,"a":"x"} ]', ["a"])
	AssertEqual(2, Rows.Length)
	AssertEqual(3, Rows[1].Count)
	AssertEqual(2, Rows[1]["start"])
	AssertEqual(7, Rows[1]["length"])
	AssertEqual(1, Rows[1]["members"]["a"])
	AssertEqual(11, Rows[2]["start"])
	AssertEqual(15, Rows[2]["length"])
	AssertEqual(1, Rows[2]["members"].Count, "a member nobody asked for is not decoded")
	AssertEqual("x", Rows[2]["members"]["a"])
	AssertEqual(0, JsonArrayObjectMembers(" [ ] ", ["a"]).Length)
	AssertEqual("TypeError: Selected JSON source is not an array.", _JsMs_Refusal(() => JsonArrayObjectMembers("{}", ["a"])))
	AssertEqual("TypeError: JSON array element 1 is not an object.", _JsMs_Refusal(() => JsonArrayObjectMembers("[1]", ["a"])))
	AssertEqual("TypeError: JSON array element 3 is not an object.",
		_JsMs_Refusal(() => JsonArrayObjectMembers("[{},{},[]]", ["a"])))
}
Test("json selection: each object of an array gives its place and its named members", _JsMs_ArrayObjects)

_JsMs_NamedMembers() {
	Source := '{"ab":1,"a":2,"axb":3,"a.b":4,"A":5,"a\\E":6,"n":{"a":7},"q\"":8,"a":9}'
	for Row in [[["a"], "a=9 "], [["A"], "A=5 "], [["a.b"], "a.b=4 "], [["ab", "axb"], "ab=1 axb=3 "],
		[["a\E"], "a\E=6 "], [['q"'], 'q"=8 '], [["missing"], ""], [[], ""]] {
		Text := ""
		for Key, Value in JsonObjectMembers(Source, Row[1])
			Text .= Key . "=" . Value . " "
		AssertEqual(Row[2], Text, "selection " . A_Index)
	}
	AssertEqual(7, JsonObjectMembers(Source, ["n"])["n"]["a"], "a selected container is decoded whole")
	AssertEqual("TypeError: Selected JSON source is not an object.", _JsMs_Refusal(() => JsonObjectMembers("[1]", ["a"])))
}
Test("json selection: only exactly named members of an object are decoded, the last one winning", _JsMs_NamedMembers)

_JsMs_InvalidSelections() {
	Selection := "TypeError: JSON member selections require "
	Path := "TypeError: JSON member paths require "
	for Row in [
		[() => JsonObjectMembers("{}", "a"), Selection . "an array of decoded string keys."],
		[() => JsonArrayObjectMembers("[]", [1]), Selection . "decoded string keys."],
		[() => JsonObjectMemberSpans("{}", "a"), Path . "an array of decoded string keys."],
		[() => JsonParseWithMemberSpans("{}", [1]), Path . "decoded string keys."],
		[() => JsonParseWithMemberSpans("{}", ["ab" . Chr(0)]), "ValueError: JSON member paths cannot contain NUL code units."],
		[() => JsonObjectMemberSpans("{}", [Chr(0) . "a"]), "ValueError: JSON member paths cannot contain NUL code units."]]
		AssertEqual(Row[2], _JsMs_Refusal(Row[1]))
}
Test("json selection: a selection or path that is no list of keys is refused", _JsMs_InvalidSelections)





; ==============================================
; ==============================================
; ======= 3/ Accounting and shared roots =======
; ==============================================
; ==============================================

; What Callback added: containers, string units, document passes, document units.
_JsMs_Cost(Callback) {
	Before := JsonDecodeTally()
	Callback.Call()
	After := JsonDecodeTally()
	AssertEqual(4, After.Count)
	Text := ""
	for Field in ["containers", "string_units", "document_passes", "document_units"]
		Text .= (After[Field] - Before[Field]) . " "
	return RTrim(Text)
}

_JsMs_Accounting() {
	; 3 containers; "ab" "cde" "f" "gh" and one decoded line feed: 9 units.
	Source := '{"ab":"cde","f":[1,{"gh":"\n"}]}'
	AssertEqual("3 9 1 32", _JsMs_Cost(() => JsonParse(Source)))
	AssertEqual("3 9 1 32", _JsMs_Cost(() => JsonParseLossless(Source)))
	AssertEqual("1 2 1 6", _JsMs_Cost(() => JsonParse('["xy"]')))
	AssertEqual("0 3 1 32", _JsMs_Cost(() => JsonObjectMemberSpans(Source)), "spans decode the keys they return only")
	AssertEqual("0 3 1 32", _JsMs_Cost(() => JsonObjectMemberSpanTree(Source)), "the array's keys are not members")
	AssertEqual("3 9 1 34", _JsMs_Cost(() => JsonArrayElementSpans("[" . Source . "]")))
	AssertEqual("2 3 1 27", _JsMs_Cost(() => JsonArrayObjectMembers('[{"a":1}, {"b":2,"a":"x"} ]', ["a"])),
		"a member nobody asked for costs no decoded unit")
	AssertEqual("1 0 1 32", _JsMs_Cost(() => JsonObjectMembers(Source, ["zz"])), "nor does a skipped one")
}

_JsMs_KnownRoot() {
	Root := Map("k", 1)
	try {
		AssertEqual(Root, JsonKnownRoot('{"k":1}', Root), "a recorded root is returned")
		AssertEqual(Root, JsonKnownRoot('{"k":1}'))
		AssertEqual(false, JsonKnownRoot('{"K":1}'), "another text, even by its case alone, has no known root")
		AssertEqual(false, JsonKnownRoot("[]", []), "a root that is no object is never known")
	} finally
		JsonKnownRoot("", false)
	AssertEqual(false, JsonKnownRoot('{"k":1}'))
}
Test("json roots: a decoded root is known by its exact text only", _JsMs_KnownRoot)





; ==================================
; ==================================
; ======= 4/ Encoded strings =======
; ==================================
; ==================================

_JsMs_Literals() {
	for Row in [["", '""'], ["plain é " . Chr(0x1F600), '"plain é ' . Chr(0x1F600) . '"'], ['a"b\c', '"a\"b\\c"'],
		["`n`r`t" . Chr(8) . Chr(12), '"\n\r\t\b\f"'], [Chr(1) . "x" . Chr(0x1F), '"\u0001x\u001f"'],
		[Chr(0x0B) . "\n", '"\u000b\\n"'], [Chr(0x2028) . Chr(0x2029), '"\u2028\u2029"'],
		["a" . Chr(0) . Chr(0) . '"b', '"a\u0000\u0000\"b"'], [Chr(0), '"\u0000"'], [12, '"12"'], ["/ ", '"/ "'],
		["<a>&", '"<a>&"']]
		AssertEqual(Row[2], JsonStringLiteral(Row[1]))
	for Row in [["<a>&", '"\u003ca\u003e\u0026"'], ["plain", '"plain"'], ["`n<", '"\n\u003c"'], [">" . Chr(0) . "&", '"\u003e\u0000\u0026"']]
		AssertEqual(Row[2], JsonStringLiteral(Row[1], true), "for an inline script")
	AssertEqual('a\"b<', JsonStringContents('a"b<'))
	AssertEqual('a\"b\u003c', JsonStringContents('a"b<', true))
	AssertEqual("", JsonStringContents(""))
	AssertEqual('a"bA/', JsonStringDecodeContents('a\"b\u0041\/'))
	AssertEqual("", JsonStringDecodeContents(""))
	AssertEqual("JSON: unexpected trailing data at position 3.", _JsMs_Message(() => JsonStringDecodeContents('"')))
}
_JsMs_Message(Callback) {
	try Callback.Call()
	catch as Err
		return Err.Message
	return "accepted"
}
Test("json strings: contents are escaped once, HTML delimiters on request", _JsMs_Literals)
Test("json accounting: containers, decoded units and document passes are counted", _JsMs_Accounting)

_JsMs_KeysOfPatterns() {
	for Key in ["a+b", "a.b", "(", "[x", "$", "a|b"] {
		Members := JsonObjectMembers('{"z":0,"' . Key . '":1,"y":2}', [Key])
		AssertEqual("1 1", Members.Count . " " . Members.Get(Key, "absent"), "the member « " . Key . " » is found among those skipped")
	}
	AssertEqual("", _JsonSkipMembersRun(["a", "b\E"], true), "a key that would end its own quotation leaves nothing to skip at once")
	AssertTrue(_JsonSkipMembersRun(["a", "b\e"], true) != "")
}
Test("json members: a key is found whatever it means in a pattern", _JsMs_KeysOfPatterns)
