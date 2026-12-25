; tests/fixtures/core/text/toml_editing_body.ahk

; ==============================================================================
; MODULE: TOML Documents Edited
; DESCRIPTION:
; Edits each source text of toml_edits.txt in each of the ways the same file
; lists, and writes the text that comes out or its refusal. An edit is a section,
; a key and a value; « - » deletes a leaf, « -- » a whole value, « ! » a section.
; ¶ is a line break and ← a carriage return. Argument: the report file.
; ==============================================================================

#Requires AutoHotkey v2.0
#SingleInstance Off
#NoTrayIcon
#Warn All, Off
#Include ..\stand_ins\stories.ahk
#Include ..\..\..\..\core\text\engine\toml\helpers.ahk

PerfCount(Name, Count := 1) => 0
Marked(Text) => StrReplace(StrReplace(Text, "`r", "←"), "`n", "¶")
Edited(Source, Edits) {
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
	try Result := TOML_BuildConfigDocumentCandidate(Source, Updates, Prefixes)
	catch as Err
		return "refused, " . Err.Message . (Err.HasOwnProp("CaseTwinSetting") ? " (" . Err.CaseTwinSetting . ")" : "")
	return (Result["preserve_source"] ? "kept" : Result["header_admission_parses"]) . " " . Marked(Result["content"])
}
FileEncoding("UTF-8")
Sources := [], Ways := [], List := Sources
loop read A_ScriptDir . "\toml_edits.txt"
	A_LoopReadLine == "=" ? List := Ways : List.Push(A_LoopReadLine)
for Source in Sources
	for Way in Ways
		FileAppend(Source . " <- " . Way . ": " . Edited(StrReplace(StrReplace(Source, "¶", "`n"), "←", "`r"), Way) . "`n", A_Args[1], "UTF-8-RAW")
