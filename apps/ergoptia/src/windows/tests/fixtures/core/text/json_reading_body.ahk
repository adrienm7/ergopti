; tests/fixtures/core/text/json_reading_body.ahk

; ==============================================================================
; MODULE: JSON Texts Read Every Way
; DESCRIPTION:
; Reads each line of json_documents.txt with every reader of JSON, and writes
; what each one finds or its refusal. In the file ¶ is a line break, → a
; tabulation, ← a carriage return, ▲ and ▼ the two halves of a character left
; alone, and «3:x» is xxx. Argument: the report file.
; ==============================================================================

#Requires AutoHotkey v2.0
#SingleInstance Off
#NoTrayIcon
#Include ..\..\..\..\core\text\engine\json.ahk

Escaped(Text) {
	static Shown := Map(9, "→", 10, "¶", 13, "←", 0xD800, "▲", 0xDC00, "▼")
	Out := "", Alone := !NativeTextIsWellFormedUtf16(StrPtr(Text), StrLen(Text))
	loop StrLen(Text) {
		Unit := NumGet(StrPtr(Text), (A_Index - 1) * 2, "UShort")
		Out .= Unit < 32 || Alone && Unit > 0xD7FF && Unit < 0xE000 ? Shown.Get(Unit, "<" . Unit . ">") : SubStr(Text, A_Index, 1)
	}
	return StrLen(Out) > 90 ? SubStr(Out, 1, 30) . "…" . StrLen(Out) : Out
}
Dump(Value, Depth := 0) {
	if Value is String
		return "'" . Escaped(Value) . "'"
	if Depth > 4
		return "…"
	if Value is Array {
		Text := ""
		for Item in Value
			Text .= (A_Index > 1 ? "," : "") . Dump(Item, Depth + 1)
		return "[" . Text . "]"
	}
	if Value is Map {
		Text := ""
		for Key, Item in Value
			Text .= (A_Index > 1 ? "," : "") . Escaped(Key) . "=" . Dump(Item, Depth + 1)
		return "{" . Text . "}"
	}
	if IsObject(Value)
		return Value == JSON_NULL ? "null" : Value == JSON_TRUE ? "true" : Value == JSON_FALSE ? "false" : Type(Value)
	return Value is Float ? "~" . Value : Value
}
; Where each member stands, what it is and what it holds.
Spans(Members) {
	if !(Members is Map)
		return Dump(Members)
	Text := ""
	for Key, Span in Members
		Text .= (A_Index > 1 ? "," : "") . Escaped(Key) . "@" . Span["start"] . "+" . Span["length"] . SubStr(Span["kind"], 1, 2) . (Span.Has("member_start") ? "/" . Span["member_start"] . "+" . Span["member_length"] : "") . (Span.Has("members") ? Spans(Span["members"]) : "<" . Escaped(Span["text"]) . ">")
	return "(" . Text . ")"
}
Listed(Rows) {
	Text := ""
	for Row in Rows
		Text .= (A_Index > 1 ? "," : "") . Row["start"] . "+" . Row["length"] . (Row.Has("value") ? Dump(Row["value"], 1) : Dump(Row["members"], 1))
	return "[" . Text . "]"
}
Read(Work) {
	try return Work()
	catch as Err
		return "refused " . StrReplace(Err.Message, "JSON: ") . (Err.Extra == "" ? "" : " <" . Err.Extra . ">")
}
Whole(Text) => (Found := JsonParseWithMemberSpans(Text, ["a"]), Dump(Found["root"]) . Spans(Found["members"]))
Readers := [["parse", (Text) => Dump(JsonParse(Text))], ["exact", (Text) => Dump(JsonParseLossless(Text))], ["tree", (Text) => Spans(JsonObjectMemberSpanTree(Text))], ["members", (Text) => Spans(JsonObjectMemberSpans(Text))], ["members of a", (Text) => Spans(JsonObjectMemberSpans(Text, ["a"]))], ["with a", Whole], ["elements", (Text) => Listed(JsonArrayElementSpans(Text))], ["a and b of each", (Text) => Listed(JsonArrayObjectMembers(Text, ["a", "b"]))], ["a of it", (Text) => Dump(JsonObjectMembers(Text, ["a"]))], ["none of it", (Text) => Dump(JsonObjectMembers(Text, []))], ["a and \E of it", (Text) => Dump(JsonObjectMembers(Text, ["a", "\E"]))]]
Unfolded(Line) {
	while RegExMatch(Line, "«(\d+):([^»]*)»", &Part)
		Line := SubStr(Line, 1, Part.Pos - 1) . StrReplace(Format("{:0" . Part[1] . "}", 0), "0", Part[2]) . SubStr(Line, Part.Pos + Part.Len)
	for Mark, Unit in Map("¶", 10, "→", 9, "←", 13, "▲", 0xD800, "▼", 0xDC00)
		Line := StrReplace(Line, Mark, Chr(Unit))
	return Line
}
FileEncoding("UTF-8")
loop read A_ScriptDir . "\json_documents.txt" {
	Text := Unfolded(A_LoopReadLine), Line := "", First := ""
	for Reader in Readers {
		Answer := Read(Reader[2].Bind(Text)), First := A_Index == 1 ? Answer : First
		; A reader that refuses as the first one does is told by its name alone.
		Line .= A_Index == 1 ? Answer : "; " . Reader[1] . (Answer == First ? "" : " " . Answer)
	}
	FileAppend(StrReplace(A_LoopReadLine, ": ", ":") . ": " . Line . "`n", A_Args[1], "UTF-8-RAW")
}

; The other way: a text written, and what the readers do with keys that are none.
Told(Label, Work) => FileAppend(Label . ": " . Read(Work) . "`n", A_Args[1], "UTF-8-RAW")
Texts := Map("nothing", "", "a word", "word", "a quote", 'a"b\c/d', "controls", Chr(1) . Chr(8) . "`t`n`f`r" . Chr(31), "separators", Chr(0x2028) . "x" . Chr(0x2029), "a tag", "</a>&<b'", "a letter", "é" . Chr(0x1F600), "a half", Chr(0xD800) . "x", "a delete", Chr(127))
for Name, Text in Texts {
	Told("write " . Name, Written.Bind(Text)), Told("write and read " . Name, ReadBack.Bind(Text))
}
Written(Text) => Escaped(JsonStringLiteral(Text)) . " " . Escaped(JsonStringLiteral(Text, true)) . " " . Escaped(JsonStringContents(Text)) . " " . Escaped(JsonStringContents(Text, true))
ReadBack(Text) => JsonParse(JsonStringLiteral(Text)) == Text && JsonStringDecodeContents(JsonStringContents(Text, true)) == Text
Told("read contents with a quote", () => JsonStringDecodeContents('a"b')), Told("read contents cut", () => JsonStringDecodeContents("a\")), Told("read contents and more", () => JsonStringDecodeContents('a","b'))
Nul := "ab", NumPut("UShort", 0, StrPtr(Nul), 2)
for Name, Keys in Map("a text", "a", "a number", [1], "a zero", [Nul], "nobody", ["z"], "a scalar", ["b"], "deeper", ["a", "c"], "deeper nobody", ["a", "z"], "itself", []) {
	for Reader, Work in Map("members", JsonObjectMemberSpans, "with", (Text, Parts) => JsonParseWithMemberSpans(Text, Parts)["members"])
		Told(Reader . " of " . Name, Found.Bind(Work, Keys))
	if Name != "a zero"
		Told("chosen by " . Name, Chosen.Bind(Keys))
}
Found(Work, Keys) => Spans(Work('{"a":{"c":{"d":1}},"b":2}', Keys))
Chosen(Keys) => Dump(JsonObjectMembers('{"a":{"c":{"d":1}},"b":2}', Keys))
Nested := JsonParseWithMemberSpans('{"a":{"c":1},"b":2}', [])["members"]
Told("inside a", () => Spans(JsonSpanObjectMembers(Nested["a"]))), Told("inside b", () => Spans(JsonSpanObjectMembers(Nested["b"])))
Told("members of a list", () => Spans(JsonDocumentMembers(JsonParseWithMemberSpans("[]", [])))), Told("members of a document", () => Spans(JsonDocumentMembers(JsonParseWithMemberSpans('{"a":1}', []))))
Told("shared", () => (First := JsonParseShared("k", "[1]"), First == JsonParseShared("k", "[1]")) . (First == JsonParseShared("k", "[2]")) . Dump(JsonParseShared("k", "[2]")) . (First == JsonParseShared("other", "[1]")))
Told("known", () => JsonKnownRoot("{}") . Dump(JsonKnownRoot("{}", Map("x", 1))) . Dump(JsonKnownRoot("{}")) . Dump(JsonKnownRoot("{ }")) . Dump(JsonKnownRoot("[]", [])))
Told("counted", Counted)
Counted() {
	Before := JsonDecodeTally(), JsonParse('{"ab":["cde",1,{"f":"g\n"}]}'), JsonObjectMemberSpanTree('{"ab":{"c":1}}'), JsonParseLossless('["xy",[]]'), After := JsonDecodeTally(), Text := ""
	for Name, Count in After
		Text .= " " . Name . "+" . (Count - Before[Name])
	return Text
}
