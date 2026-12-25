; tests/fixtures/core/json_fresh_process_body.ahk

; ==============================================================================
; MODULE: JSON In A Fresh Process
; DESCRIPTION:
; The first calls of the JSON codec: its counters before and after one document,
; and the known root before any was recorded. Argument: the report file.
; ==============================================================================

#Requires AutoHotkey v2.0
#SingleInstance Off
#NoTrayIcon

JFP_Tell(Label, Text) => FileAppend(Label . ": " . Text . "`n", A_Args[1], "UTF-8-RAW")
JFP_Tally() {
	Tally := JsonDecodeTally(), Text := ""
	for Name, Count in Tally
		Text .= Name . "=" . Count . " "
	return Text
}
#Include ..\..\..\core\text\engine\json.ahk

JFP_Tell("first", JFP_Tally())
for Text in ["", "mutated", "{}"]
	JFP_Tell("known " . A_Index, IsObject(JsonKnownRoot(Text)))
Root := JsonParse('{"ab": [1, "xyz"]}')
JFP_Tell("then", JFP_Tally())
JFP_Tell("read", Root["ab"][1] . Root["ab"][2])
ExitApp(0)
