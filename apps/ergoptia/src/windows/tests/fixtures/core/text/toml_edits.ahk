; tests/fixtures/core/text/toml_edits.ahk

; ==============================================================================
; MODULE: TOML Edits Read From A File
; DESCRIPTION:
; Edits each source text of a file in each of the ways the same file lists after
; it. An edit is a section, a key and a value; « - » deletes a leaf, « -- » a
; whole value, « ! » a section. ¶ is a line break and ← a carriage return.
; Included by the bodies, which say how a text is edited.
; ==============================================================================

#Requires AutoHotkey v2.0
#Include ..\stand_ins\stories.ahk
#Include ..\..\..\..\core\text\engine\toml\helpers.ahk

PerfCount(Name, Count := 1) => 0
; Its byte order mark is shown as ^.
Marked(Text) => StrReplace(StrReplace(StrReplace(Text, Chr(0xFEFF), "^"), "`r", "←"), "`n", "¶")
; What Writer makes of Source after the edits.
Edited(Writer, Source, Edits) {
	Updates := [], Prefixes := []
	for Edit in StrSplit(Edits, " & ") {
		Parts := StrSplit(Edit, "|")
		if SubStr(Edit, 1, 1) == "!"
			Prefixes.Push(SubStr(Edit, 2))
		else if Parts[3] ~= "^--?$"
			Updates.Push({Section: Parts[1], Key: Parts[2], Delete: 1, WholeValue: Parts[3] == "--"})
		else
			Updates.Push({Section: Parts[1], Key: Parts[2], Value: _TOML_DocumentValue(Parts[3])})
	}
	return Writer(Source, Updates, Prefixes)
}
; Writes one line for each source and each way of the file.
EditAll(Name, Writer) {
	FileEncoding("UTF-8")
	Sources := [], Ways := [], List := Sources
	loop read A_ScriptDir . "\" . Name
		A_LoopReadLine == "=" ? List := Ways : List.Push(A_LoopReadLine)
	for Source in Sources
		for Way in Ways
			FileAppend(Source . " <- " . Way . ": " . Edited(Writer, StrReplace(StrReplace(Source, "¶", "`n"), "←", "`r"), Way) . "`n", A_Args[1], "UTF-8-RAW")
}
