; tests/fixtures/core/ui/terminal_native_body.ahk

; ==============================================================================
; MODULE: Terminal Native Calls
; DESCRIPTION:
; Plays two letters from their plan to their end in a process that has done nothing
; yet, and writes down each native call with the type and the value of each of its
; arguments. Argument: the report file.
; ==============================================================================

#Requires AutoHotkey v2.0
#SingleInstance Off
#NoTrayIcon
#Warn VarUnset, Off
#Include ..\stand_ins\terminal_doors.ahk

; A buffer is said by its size, a handle on nothing by what it is.
Said(Part) => Part is Buffer ? Part.Size . " bytes" : IsObject(Part) ? Type(Part) : Part == "" ? "-" : Part
Typed(Self, Target, Parts*) {
	Text := ""
	for Part in Parts
		Text .= (A_Index > 1 ? " " : "") . Said(Part)
	Story.Say(RegExReplace(Target, "^.*\\") . "<" . Text . ">")
	return Func.Prototype.Call.Call(DllCall, Target, Parts*)
}
DllCall.DefineProp("Call", {call: Typed})
; The route is asked with the very port the caller gave, 0 for the native owner itself.
LLM_NavEventOwner_PeekTerminalRoute.DefineProp("Call", {call: (Self, Token, Offset, Port) => Story.Ask("peek", Native.Head(), Token . "," . Offset . "," . Said(Port))})
_LLM_NavEventOwnerTerminalRouteRecipes := Map(5, Map("generation", 3, "layout_id", 1, "recipe", Map(), "route", Map("code", 65)))

; Nothing is reset before the first line: what the file starts with must let a plan through.
Story.One("first letters", () => (World.Handle := LLM_NavEventOwner_PlanTerminalOutput(901, "none"), Said(World.Handle)))
Played(Work) => () => (Fresh(), Try1(Work) . Seen())
Consumer(Kind) {
	World.Consumer := Kind(901, "none"), World.Handle := World.Consumer.Handle, World.Record := _LLM_TerminalOutputRecords[ObjPtr(World.Handle)]
	return Try1(() => World.Consumer.Service()) . ", " . Try1(() => World.Consumer.Cancel())
}
Story.One("letters nobody takes", Played(() => Consumer(TerminalOutputConsumer)))
Story.One("packets nobody takes", Played(() => Consumer(TerminalOutputPacketConsumer)))
AllOfIt() {
	Plan(), Attempt := LLM_NavEventOwner_BeginTerminalOutputAttempt(World.Handle)
	Receipt := LLM_NavEventOwner_SerializeTerminalOutputAttempt(World.Handle, Attempt)
	Taken := LLM_NavEventOwner_AcknowledgeTerminalOutput(World.Handle, Attempt, 4)
	return Receipt["packets"].Size . " " . Taken . " " . LLM_NavEventOwner_ConsumeTerminalOutput(World.Handle)
}
Story.One("letters to their end", Played(AllOfIt))
ExitApp(0)
