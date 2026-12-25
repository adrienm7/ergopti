; tests/unit/core/text/test_json_refusals.ahk

; ==============================================================================
; MODULE: JSON Refusal And Decode Tests
; DESCRIPTION:
; core/text/engine/json.ahk walks a document in several ways: a decode by
; anchored matches, an exact decode, a lossless one and a validation that builds
; nothing. Each must refuse a malformed text with the same message at the same
; position, and accept every value the JSON grammar allows.
; ==============================================================================

#Requires AutoHotkey v2.0

; What Callback refuses, "accepted" when it returns.
_JsRf_Refusal(Callback) {
	try Callback.Call()
	catch as Err
		return Err.Message
	return "accepted"
}

; A decoded value as text: kinds, number types and the three sentinels.
_JsRf_Show(Value) {
	global JSON_NULL, JSON_TRUE, JSON_FALSE
	if (Value is Map) {
		Text := ""
		for Key, Item in Value
			Text .= (Text == "" ? "" : ",") . Key . "=" . _JsRf_Show(Item)
		return "{" . Text . "}"
	}
	if (Value is Array) {
		Text := ""
		for Item in Value
			Text .= (Text == "" ? "" : ",") . _JsRf_Show(Item)
		return "[" . Text . "]"
	}
	if IsObject(Value)
		return Value == JSON_NULL ? "NULL" : Value == JSON_TRUE ? "TRUE" : Value == JSON_FALSE ? "FALSE" : "?"
	return (Value is String) ? "'" . Value . "'" : (Value is Float) ? "float:" . Value : "int:" . Value
}

_JsRf_Repeat(Text, Count) {
	Out := ""
	loop Count
		Out .= Text
	return Out
}





; ===========================
; ===========================
; ======= 1/ Refusals =======
; ===========================
; ===========================

_JsRf_EveryWalk() {
	Tab := Chr(9)
	for Row in [
		["", "unexpected end of input."],
		["  ", "unexpected end of input."],
		["[1,", "unexpected end of input."],
		['{"a":', "unexpected end of input."],
		["[1", "expected ',' or ']' at position 3."],
		["[1 2]", "expected ',' or ']' at position 4."],
		["[[] 2]", "expected ',' or ']' at position 5."],
		["[1}", "expected ',' or ']' at position 3."],
		['{"a":1 "b":2}', "expected ',' or '}' at position 8."],
		['{"a":[] "b":2}', "expected ',' or '}' at position 9."],
		['{"a":1', "expected ',' or '}' at position 7."],
		['{"a":1]', "expected ',' or '}' at position 7."],
		["{", "expected string key at position 2."],
		["{a:1}", "expected string key at position 2."],
		['{"a":1,}', "expected string key at position 8."],
		['{"a":[],1:2}', "expected string key at position 9."],
		['{"a" 1}', "expected ':' at position 6."],
		['{"a"', "expected ':' at position 5."],
		['{"a\n"=1}', "expected ':' at position 7."],
		['{"a":1}x', "unexpected trailing data at position 8."],
		["1 2", "unexpected trailing data at position 3."],
		["[1]]", "unexpected trailing data at position 4."],
		['"ab', "unterminated string starting near position 4."],
		['{"ab', "unterminated string starting near position 5."],
		['"a' . Tab . 'b"', "unescaped control character at position 3."],
		['"' . Tab . '"', "unescaped control character at position 2."],
		['"' . Chr(0x1F) . '"', "unescaped control character at position 2."],
		['"a\qb"', "invalid escape sequence at position 5."],
		['"a\Nb"', "invalid escape sequence at position 5."],
		['"a\', "invalid escape sequence at position 5."],
		['"\u12G4"', "invalid \u escape at position 4."],
		['"\u12"', "invalid \u escape at position 4."],
		['"\uD83D"', "high surrogate without low surrogate at position 8."],
		['"\uD83D\n"', "high surrogate without low surrogate at position 8."],
		['"\uD83D\u12"', "invalid low surrogate at position 10."],
		['"\uD83D\uDBFF"', "high surrogate without low surrogate at position 8."],
		['"\uD83D\uE000"', "high surrogate without low surrogate at position 8."],
		['"\uDC00"', "isolated low surrogate at position 4."],
		['"\uDFFF"', "isolated low surrogate at position 4."],
		['{"\u0000":1}', "NUL object key cannot be represented at position 5."],
		["tru", "expected boolean literal at position 1."],
		["[fals]", "expected boolean literal at position 2."],
		["tRUE", "expected boolean literal at position 1."],
		["nul", "expected 'null' literal at position 1."],
		["TRUE", "invalid number at position 1."],
		["-", "invalid number at position 1."],
		["01", "invalid number at position 1."],
		["-01", "invalid number at position 1."],
		["1.", "invalid number at position 1."],
		["1e", "invalid number at position 1."],
		["+1", "invalid number at position 1."],
		[".5", "invalid number at position 1."],
		["[1,--1]", "invalid number at position 4."],
		["[" . Chr(11) . "1]", "invalid number at position 2."],
		["9223372036854775808", "integer out of range at position 1."],
		["[0,-9223372036854775809]", "integer out of range at position 4."],
		["1e999", "number must be finite at position 1."],
		["[-1.5E999]", "number must be finite at position 2."]] {
		Text := Row[1], Expected := "JSON: " . Row[2]
		AssertEqual(Expected, _JsRf_Refusal(() => JsonParse(Text)), "JsonParse of <" . Text . ">")
		AssertEqual(Expected, _JsRf_Refusal(() => JsonParseLossless(Text)), "JsonParseLossless of <" . Text . ">")
		AssertEqual(Expected, _JsRf_Refusal(() => JsonObjectMemberSpans(Text)), "the validation of <" . Text . ">")
	}
}
Test("json refusals: decode, lossless decode and validation name the same fault at the same position",
	_JsRf_EveryWalk)

_JsRf_ArrayWalks() {
	; The two array readers, whose root array is walked by their own loop.
	for Row in [["[{},", "unexpected end of input."], ["[{} 2]", "expected ',' or ']' at position 5."],
		["[{}", "expected ',' or ']' at position 4."], ["[{}}", "expected ',' or ']' at position 4."],
		["[{}] x", "unexpected trailing data at position 6."], ["[]]", "unexpected trailing data at position 3."],
		["[{},]", "invalid number at position 5."], ["", "unexpected end of input."],
		["{", "expected string key at position 2."], ['[{"a":1 2}]', "expected ',' or '}' at position 9."],
		['[{"a":tru}]', "expected boolean literal at position 7."]] {
		Text := Row[1], Expected := "JSON: " . Row[2]
		AssertEqual(Expected, _JsRf_Refusal(() => JsonArrayElementSpans(Text)), "the element spans of <" . Text . ">")
		AssertEqual(Expected, _JsRf_Refusal(() => JsonArrayObjectMembers(Text, ["a"])), "the selection in <" . Text . ">")
		AssertEqual(Expected, _JsRf_Refusal(() => JsonArrayObjectMembers(Text, [])), "the empty selection in <" . Text . ">")
	}
	AssertEqual("JSON: unexpected end of input.", _JsRf_Refusal(() => JsonArrayElementSpans("[1,")))
	AssertEqual("JSON: unexpected end of input.", _JsRf_Refusal(() => JsonArrayObjectMembers("[{},", ["a"])))
	for Row in [["{} x", "unexpected trailing data at position 4."], ["", "unexpected end of input."],
		["[1", "expected ',' or ']' at position 3."], ['{"a":1,2}', "expected string key at position 8."],
		['{"b":nul}', "expected 'null' literal at position 6."]] {
		Text := Row[1]
		AssertEqual("JSON: " . Row[2], _JsRf_Refusal(() => JsonObjectMembers(Text, ["a"])), "the object selection in <" . Text . ">")
	}
}
Test("json refusals: the array and object readers keep the parser's diagnostics", _JsRf_ArrayWalks)





; ================================
; ================================
; ======= 2/ Nesting bound =======
; ================================
; ================================

_JsRf_Nesting() {
	; 128 levels are allowed, the 129th container is refused where it opens.
	Deep := _JsRf_Repeat("[", 127) . "1" . _JsRf_Repeat("]", 127)
	Object := '{"a":' . Deep . "}"
	AssertEqual("accepted", _JsRf_Refusal(() => JsonParse("[" . Deep . "]")))
	AssertEqual("accepted", _JsRf_Refusal(() => JsonParseLossless("[" . Deep . "]")))
	AssertEqual("accepted", _JsRf_Refusal(() => JsonArrayElementSpans("[" . Deep . "]")))
	AssertEqual("accepted", _JsRf_Refusal(() => JsonParse(Object)))
	AssertEqual(255, JsonObjectMemberSpans(Object)["a"]["length"])
	AssertEqual(255, JsonObjectMemberSpanTree(Object)["a"]["length"])
	AssertEqual("accepted", _JsRf_Refusal(() => JsonObjectMembers(Object, ["a"])))
	AssertEqual("accepted", _JsRf_Refusal(() => JsonObjectMembers(Object, ["b"])))
	; The last level holds an empty container, spaces and all.
	for Row in [["[ ]"], ["{`t}"], ["[ 7 ]"], ['{ "k" : 7 }']] {
		Source := '{"a":' . _JsRf_Repeat("[", 126) . Row[1] . _JsRf_Repeat("]", 126) . "}"
		AssertEqual(252 + StrLen(Row[1]), JsonObjectMemberSpans(Source)["a"]["length"], "the last level " . Row[1])
	}
	Refused := "JSON: maximum nesting depth exceeded at position "
	for Text in ["[[" . Deep . "]]", _JsRf_Repeat("[", 128) . "{}" . _JsRf_Repeat("]", 128)] {
		Source := Text
		for Reader in [JsonParse, JsonParseLossless, JsonObjectMemberSpans, JsonArrayElementSpans]
			AssertEqual(Refused . "129.", _JsRf_Refusal(Reader.Bind(Source)), Reader.Name . " of 129 levels")
	}
	Over := '{"a":[' . Deep . "]}"
	for Key in ["a", "b"] {
		Name := Key
		AssertEqual(Refused . "133.", _JsRf_Refusal(() => JsonObjectMembers(Over, [Name])), "a member read as " . Name)
		AssertEqual(Refused . "133.", _JsRf_Refusal(() => JsonArrayObjectMembers("[" . Object . "]", [Name])),
			"an element's member read as " . Name)
	}
	Fits := '[{"a":' . _JsRf_Repeat("[", 126) . _JsRf_Repeat("]", 126) . "}]"
	AssertEqual("accepted", _JsRf_Refusal(() => JsonArrayObjectMembers(Fits, ["a"])))
	AssertEqual("accepted", _JsRf_Refusal(() => JsonArrayObjectMembers(Fits, ["b"])))
}
Test("json refusals: a document nests 128 containers and no more, whichever way it is read", _JsRf_Nesting)





; =================================
; =================================
; ======= 3/ Decoded values =======
; =================================
; =================================

_JsRf_Values() {
	Emoji := Chr(0x1F600)
	for Row in [["0", "int:0"], ["-0", "int:0"], ["-12", "int:-12"], ["1.5", "float:1.5"], ["-2.5E+1", "float:-25.0"],
		["2e0", "float:2.0"], ["5E-1", "float:0.5"], ["123456789012345678", "int:123456789012345678"],
		["9223372036854775807", "int:9223372036854775807"], ["-9223372036854775808", "int:-9223372036854775808"],
		['""', "''"], ['"é``x"', "'é``x'"], ['"' . Emoji . '"', "'" . Emoji . "'"],
		['"\"\\\/\n\r\t\b\f"', "'" . '"' . "\/`n`r`t" . Chr(8) . Chr(12) . "'"],
		['"\u0041\u00e9\u00E9"', "'Aéé'"], ['"\uD83D\uDE00x"', "'" . Emoji . "x'"],
		['"\ud800\udc00"', "'" . Chr(0x10000) . "'"], ['"\uDBFF\uDFFF"', "'" . Chr(0x10FFFF) . "'"],
		['"\uD7FF\uE000"', "'" . Chr(0xD7FF) . Chr(0xE000) . "'"],
		["null", "NULL"], ["[]", "[]"], ["{}", "{}"], [" [ ] ", "[]"], ["`r`n{`t}`n", "{}"],
		['[1,"a",[2,[3,[4]]],{"b":{"c":{"d":[5]}}}]', "[int:1,'a',[int:2,[int:3,[int:4]]],{b={c={d=[int:5]}}}]"],
		['{ "a" : 1 ,`n`t"b\n" : [ 2 , "x\ty" ] ,`r`n"c" : null }', "{a=int:1,b`n=[int:2,'x`ty'],c=NULL}"],
		['{"a":1,"a":"z","A":2}', "{A=int:2,a='z'}"], ['{"a\"b":"c"}', "{a" . '"' . "b='c'}"]] {
		Text := Row[1]
		AssertEqual(Row[2], _JsRf_Show(JsonParse(Text)), "JsonParse of <" . Text . ">")
		AssertEqual(Row[2], _JsRf_Show(JsonParseLossless(Text)), "JsonParseLossless of <" . Text . ">")
		AssertEqual(Row[2], _JsRf_Show(JsonArrayElementSpans("[" . Text . "]")[1]["value"]), "the element <" . Text . ">")
		; Validated only, then selected: the same text between two members.
		Wrapped := '{"p":0,"v":' . Text . ',"q":1}'
		AssertEqual(Trim(Text, " `t`r`n"), JsonObjectMemberSpans(Wrapped)["v"]["text"], "the span of <" . Text . ">")
		AssertEqual("{q=int:1}", _JsRf_Show(JsonObjectMembers(Wrapped, ["q"])), "a member after the skipped <" . Text . ">")
		AssertEqual("{v=" . Row[2] . "}", _JsRf_Show(JsonObjectMembers(Wrapped, ["v"])), "the selected <" . Text . ">")
	}
}
Test("json decode: every value of the grammar decodes the same through each reader", _JsRf_Values)

_JsRf_Booleans() {
	Text := '{"t":true,"f":false,"n":null,"one":1,"in":[true,[false,{"x":true}]]}'
	AssertEqual("{f=int:0,in=[int:1,[int:0,{x=int:1}]],n=NULL,one=int:1,t=int:1}", _JsRf_Show(JsonParse(Text)))
	AssertEqual("{f=FALSE,in=[TRUE,[FALSE,{x=TRUE}]],n=NULL,one=int:1,t=TRUE}", _JsRf_Show(JsonParseLossless(Text)))
	AssertEqual("TRUE", _JsRf_Show(JsonParseLossless(" true ")))
	AssertEqual("FALSE", _JsRf_Show(JsonParseLossless("false")))
}
Test("json decode: only the lossless decode keeps a boolean apart from a number", _JsRf_Booleans)
