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

#Include json_readers.ahk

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
