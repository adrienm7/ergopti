; tests/fixtures/core/text/json_blame_body.ahk

; ==============================================================================
; MODULE: Whom A Refused JSON Text Blames
; DESCRIPTION:
; Gives every document to every reader and tells each refusal once, with the
; function it names and the first document refused so. Argument: the report file.
; ==============================================================================

#Requires AutoHotkey v2.0
#SingleInstance Off
#NoTrayIcon
#Include ..\..\..\..\core\text\engine\json.ahk
#Include json_readers.ahk

Seen := Map(), FileEncoding("UTF-8")
Tell(Reader, Work, Where) {
	try Work()
	catch as Err {
		Key := Reader . ", by " . Err.What . ", " . StrReplace(RegExReplace(Err.Message, "\d+", "N"), ": ", ", ")
		if !Seen.Has(Key)
			Seen[Key] := true, FileAppend(Key . ": document " . Where . "`n", A_Args[1], "UTF-8-RAW")
	}
}
loop read A_ScriptDir . "\json_documents.txt" {
	Document := A_Index
	for Reader in Readers
		Tell(Reader[1], Reader[2].Bind(Unfolded(A_LoopReadLine)), Document)
}
for Name, Work in Map("contents of a quote", () => JsonStringDecodeContents('a"b'), "a member of none", () => JsonObjectMembers('{"a":1}', [[]]), "a member nobody holds", () => JsonParseWithMemberSpans('{"a":1}', ["b"]), "a member of a number", () => JsonParseWithMemberSpans('{"a":1}', ["a", "b"]))
	Tell(Name, Work, 0)
ExitApp(0)
