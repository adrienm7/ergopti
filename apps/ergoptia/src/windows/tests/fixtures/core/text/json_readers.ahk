; tests/fixtures/core/text/json_readers.ahk

; ==============================================================================
; MODULE: Every Reader Of A JSON Text
; DESCRIPTION:
; The readers the JSON bodies play over json_documents.txt, how each answer is
; told, and how a line of that file becomes a text.
; ==============================================================================

#Requires AutoHotkey v2.0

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
	while Start := InStr(Line, "«") {
		Middle := InStr(Line, ":", , Start), End := InStr(Line, "»", , Middle)
		Line := SubStr(Line, 1, Start - 1) . StrReplace(Format("{:0" . SubStr(Line, Start + 1, Middle - Start - 1) . "}", 0), "0", SubStr(Line, Middle + 1, End - Middle - 1)) . SubStr(Line, End + 1)
	}
	for Mark, Unit in Map("¶", 10, "→", 9, "←", 13, "▲", 0xD800, "▼", 0xDC00)
		Line := StrReplace(Line, Mark, Chr(Unit))
	return Line
}
