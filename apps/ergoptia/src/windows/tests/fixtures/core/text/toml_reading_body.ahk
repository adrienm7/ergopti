; tests/fixtures/core/text/toml_reading_body.ahk

; ==============================================================================
; MODULE: TOML Documents Read
; DESCRIPTION:
; Reads one TOML text after another, right or wrong, and writes what the
; document holds, the records of its keys and what each line is. The texts are
; the lines of toml_documents.txt, where ¶ is a line break, ← a carriage return and
; → a tabulation. Argument: the report file.
; ==============================================================================

#Requires AutoHotkey v2.0
#SingleInstance Off
#NoTrayIcon
#Warn All, Off
#Include ..\stand_ins\stories.ahk
#Include ..\..\..\..\core\text\engine\toml\helpers.ahk

class Counted {
	static Text := ""
}
PerfCount(Name, Count := 1) => Counted.Text .= " " . Name . "+" . Count
Escaped(Text) => StrReplace(StrReplace(StrReplace(StrReplace(StrReplace(Text, "\", "\\"), "`r", "\r"), "`n", "\n"), "`t", "\t"), Chr(0xFEFF), "\uFEFF")
Dump(Value) {
	if Value is TOML_Bool
		return Value.Value ? "yes" : "no"
	if Value is String
		return "'" . Escaped(Value) . "'"
	if Value is Array {
		Text := ""
		for Item in Value
			Text .= (A_Index > 1 ? ", " : "") . Dump(Item)
		return "[" . Text . "]"
	}
	if Value is Map {
		Text := ""
		for Key, Item in Value
			Text .= (A_Index > 1 ? ", " : "") . Escaped(Key) . "=" . Dump(Item)
		return "{" . Text . "}"
	}
	return Value is Float ? "~" . Value : Value
}
Joined(Parts, Between) {
	Text := ""
	for Part in Parts
		Text .= (A_Index > 1 ? Between : "") . Part
	return Text
}
Told(Records, Physical) {
	Text := ""
	for Record in Records
		Text .= " " . Joined(Record.Path, "/") . ":" . Escaped(Record.Raw) . (Record.NativeSection . "." . Record.NativeKey == Joined(Record.Path, ".") || Record.NativeSection == "" && Record.NativeKey == Joined(Record.Path, ".") ? "" : " as " . Record.NativeSection . "|" . Record.NativeKey)
	Text .= " |"
	for Line in Physical
		Text .= " " . SubStr(Line.Kind, 1, 1) . "<" . Escaped(Line.Text) . ">" . Line.Section
	return Text
}
Read(Source) {
	try Document := TOML_ParseDocument(Source, &Records, &Physical)
	catch as Err
		return "refused, " . Err.Message
	return Dump(Document) . " |" . Told(Records, Physical)
}
Line(Label, Text) => FileAppend(Escaped(Label) . ": " . Text . "`n", A_Args[1], "UTF-8-RAW")
FileEncoding("UTF-8")
loop read A_ScriptDir . "\toml_documents.txt"
	Line(A_LoopReadLine, Read(StrReplace(StrReplace(StrReplace(A_LoopReadLine, "¶", "`n"), "→", "`t"), "←", "`r")))

; Read alone: what is no text, a value with what surrounds it, and what is counted.
Alone(Work) {
	try return Dump(Work())
	catch as Err
		return "refused, " . Type(Err) . ", " . Err.Message
}
for Name, Work in Map("document", TOML_ParseDocument, "shared document", TOML_ParseDocumentShared)
	Line("a number as a " . Name, Alone(Work.Bind(5)))
for Name, Around in Map("spaces", "  ", "tabs", "`t", "returns", "`r", "breaks", "`n")
	for Value in ["1", '"x"', "[1, 2]", "{a = 1}", "true", "+5"]
		Line("value " . Value . " between " . Name, Alone(_TOML_DocumentValue.Bind(Around . Value . Around)))
for Text in ["", "a = 1", 'a = "x\"y" # c', "a = [1, {b = 'c'}]`n[t]"]
	Counted.Text := "", TOML_ParseDocument(Text), Line("counted <" . Text . ">", Trim(Counted.Text))
Counted.Text := "", TOML_ParseDocumentShared("b = 1"), TOML_ParseDocumentShared("b = 1"), Line("counted twice", Trim(Counted.Text))
