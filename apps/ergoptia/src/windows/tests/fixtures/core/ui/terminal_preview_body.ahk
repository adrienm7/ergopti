; tests/fixtures/core/ui/terminal_preview_body.ahk

; ==============================================================================
; MODULE: Preview Of A Terminal Output
; DESCRIPTION:
; Asks the native side to plan one text and checks every field of its answer, over
; stand-ins that write the calls down. Argument: the report file.
; ==============================================================================

#Requires AutoHotkey v2.0
#SingleInstance Off
#NoTrayIcon
#Warn VarUnset, Off
#Include ..\stand_ins\references.ahk
#Include ..\stand_ins\stories.ahk

global _LLM_NavEventOwnerTerminalRouteOwner := 7, Output := "ab", Spoiled := 0, Port := 0
LLM_NavEventOwner_PeekTerminalRoute(Token, Index, Port) => Story.Ask("peek", Map("owner", 7, "token", 8, "sequence", 9), Token . "," . Index . "," . Shown(Port))
LLM_NavEventOwner_StepTerminalRoute(Snapshot, State) => Story.Ask("step", Map("Output", Output), Snapshot["sequence"] . "," . State)
_LLM_NavEventOwnerPortFn(Name, Port) => Story.Ask("port", Port, Name)
_LLM_NavEventOwnerNativeRequireOk(Status, What) => Story.Ask("require", 1, Status . "," . What)
_LLM_NavEventOwnerNativeExport(Name) => Story.Ask("export", Name, Name)
DllCall(Name, Kinds*) {
	DllCallRefuseUnsetReferences(Kinds)
	Types := "", Values := []
	for Part in Kinds
		Mod(A_Index, 2) ? Types .= Part . " " : Values.Push(Part)
	Story.Say(Name . "<" . RTrim(Types) . ">")
	return Plan(Values*)
}
; What the native side writes: a head, then a press and a release for each letter.
Plan(Owner, Token, Sequence, Index, Text, Length, Summary, Units, Capacity) {
	Read := Text is Buffer ? StrGet(Text, "UTF-16") : StrGet(Text)
	Status := Story.Ask("plan", 0, Owner . "," . Token . "," . Sequence . "," . Index . "," . Read . "," . Length . "," . Capacity)
	NumPut("UInt64", 7, "UInt64", 8, "UInt64", 9, "UInt64", 11, "UInt", Length * 2, "UInt", 0, "Int", 1, "UInt", 0, Summary)
	loop Length * 2
		NumPut("UShort", 0, "UShort", 0, "UShort", Ord(SubStr(Read, (A_Index + 1) // 2, 1)), "UChar", 1, "UChar", !Mod(A_Index, 2), "UShort", 0, Units, (A_Index - 1) * 10)
	; One field of the answer is spoiled: where it lies, its type and what it holds instead.
	if Spoiled
		NumPut(Spoiled[2], Spoiled[3], Spoiled[1] == "head" ? Summary : Units, Spoiled[4])
	return Status
}
#Include ..\..\..\..\core\ui\adapters\terminal_output_preview.ahk
Shown(Value) {
	Text := ""
	if Value is Map {
		for Name, Item in Value
			Text .= (A_Index > 1 ? " " : "") . Name . "=" . Shown(Item)
		return "{" . Text . "}"
	}
	if Value is Array {
		for Item in Value
			Text .= Shown(Item)
		return "[" . Text . "]"
	}
	return Value is Func ? Value.Name : IsObject(Value) ? Type(Value) : Value == "" ? "-" : Value
}
Asked() => Shown(LLM_NavEventOwner_PreviewTerminalOutput(8, 2, "neutral", Port))

Story.Each("preview", Asked)
for Status in [1, 2, 3, 4, 5, 6, 7, 8, 9, "text"]
	Story.One("preview answered " . Status, Asked, Map("plan1", Status), "require")
Story.One("preview without port", () => Shown(LLM_NavEventOwner_PreviewTerminalOutput(8, 2, "neutral")))
; A bare function would be run by the stand-in that gives the port.
Port := {Call: (This, Values*) => Plan(Values*)}
Story.Each("preview by a port", Asked)
Port := 0
Story.One("preview without output", Asked, Map("step1", Map()))
for Text in ["", 5, 0]
	Story.One("preview of <" . Text . "> " . Type(Text), Asked, Map("step1", Map("Output", Text)))
for Length in [1024, 1025]
	Story.One("preview of " . Length . " letters", () => StrLen(Asked()), Map("step1", Map("Output", StrReplace(Format("{:" . Length . "}", ""), " ", "a"))), "require")
Fields := [["owner", "head", "UInt64", 6, 0], ["token", "head", "UInt64", 9, 8], ["sequence", "head", "UInt64", 8, 16], ["no plan", "head", "UInt64", 0, 24], ["plan", "head", "UInt64", 1, 24], ["count", "head", "UInt", 3, 32], ["reserve", "head", "UInt", 1, 36], ["planner", "head", "Int", 2, 40], ["flag one", "head", "UChar", 1, 44], ["flag two", "head", "UChar", 1, 45], ["flag three", "head", "UChar", 1, 46], ["flag four", "head", "UChar", 1, 47]]
for Row in [0, 1, 2, 3]
	Fields.Push(["key of " . Row, "units", "UShort", 1, Row * 10], ["scan of " . Row, "units", "UShort", 1, Row * 10 + 2], ["letter of " . Row, "units", "UShort", 122, Row * 10 + 4], ["kind of " . Row, "units", "UChar", 2, Row * 10 + 6], ["direction of " . Row, "units", "UChar", Mod(Row, 2) ? 0 : 1, Row * 10 + 7], ["first reserve of " . Row, "units", "UChar", 1, Row * 10 + 8], ["second reserve of " . Row, "units", "UChar", 1, Row * 10 + 9])
Fields.Push(["unit past the end", "units", "UShort", 1, 40])
for Field in Fields
	Spoiled := [Field[2], Field[3], Field[4], Field[5]], Story.One("preview, other " . Field[1], Asked, , "require")
Spoiled := 0
for Row in [["owner", 0], ["token", 0], ["sequence", 0], ["owner", 6], ["token", 9], ["sequence", 8]]
	Story.One("preview, taken " . Row[1] . " " . Row[2], Asked, Map("peek1", Map("owner", 7, "token", 8, "sequence", 9).Set(Row[1], Row[2])), "require")
; A head that says 0 for what it must own, when what was taken says 0 or nothing too.
for Row in [["owner", 0], ["token", 8], ["sequence", 16]] {
	Spoiled := ["head", "UInt64", 0, Row[2]]
	Story.One("preview, no " . Row[1], Asked, Map("peek1", Map("owner", 7, "token", 8, "sequence", 9).Set(Row[1], 0)), "require")
}
Spoiled := 0
Decode(Changed := 0, Value := 0) {
	Given := [Buffer(48, 0), Buffer(20480, 0), Buffer(6, 0), 2, Map("owner", 7, "token", 8, "sequence", 9)]
	Story.Say("quiet"), Plan(7, 8, 9, 0, (StrPut("ab", Given[3], "UTF-16"), Given[3]), 2, Given[1], Given[2], 2048), Story.Trace := ""
	if Changed
		Given[Changed] := Value
	return Shown(_LLM_NavEventOwnerTerminalOutputDecode(Given*))
}
Story.One("decoded", Decode)
for Row in [[1, 47, "head"], [1, 49, "head"], [2, 20479, "units"], [2, 20481, "units"], [3, 5, "text"], [3, 7, "text"]]
	Story.One("decoded, " . Row[3] . " of " . Row[2], ((R) => Decode(R[1], Buffer(R[2], 0))).Bind(Row))
for Row in [[1, "head"], [2, "units"], [3, "text"], [5, "taken"]]
	Story.One("decoded, no " . Row[2], ((R) => Decode(R[1], 0)).Bind(Row))
Shape(Size) => {Size: Size}
for Row in [[1, 48, "head"], [2, 20480, "units"], [3, 6, "text"]]
	Story.One("decoded, false " . Row[3], ((R) => Decode(R[1], Shape(R[2]))).Bind(Row))
for Length in [-1, 1, 3, 2.0, "2"]
	Story.One("decoded, length " . Length . " " . Type(Length), ((L) => Decode(4, L)).Bind(Length))
Story.One("decoded, length below nothing", () => Shown(_LLM_NavEventOwnerTerminalOutputDecode(Buffer(48, 0), Buffer(20480, 0), Buffer(0), -1, Map())))
Story.One("decoded, 1024 letters over", () => Shown(_LLM_NavEventOwnerTerminalOutputDecode(Buffer(48, 0), Buffer(20480, 0), Buffer(2052, 0), 1025, Map())))
Story.One("decoded, nothing taken", () => Decode(5, Map()))
ExitApp(0)
