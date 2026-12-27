; tests/fixtures/core/ui/terminal_text_failures_body.ahk

; ==============================================================================
; MODULE: Terminal Failures That Are No Error
; DESCRIPTION:
; Two letters whose sender or native owner fails by raising a text. What was typed
; is then as unknown as after an Error. Argument: the report file.
; ==============================================================================

#Requires AutoHotkey v2.0
#SingleInstance Off
#NoTrayIcon
#Warn VarUnset, Off
#Include ..\stand_ins\terminal_doors.ahk
#Include ..\..\..\..\core\ui\adapters\terminal_output_sendinput.ahk

Run(Label, Work) => Story.One(Label, () => (Fresh(), Answer := Tried(Work), Answer . Seen()))
; One call, also when it raises something that is no Error.
Tried(Work) {
	try return Shown(Work())
	catch Any as Raised
		return "raised " . (Raised is Error ? Raised.Message : Raised)
}
Turns(Works*) {
	Text := ""
	for Work in Works
		Text .= (A_Index > 1 ? ", " : "") . Tried(Work)
	return Text
}

class Given {
	static Attempt := 0
}
Texts(*) {
	Story.Say("fails")
	throw "a text"
}
Consumer(Kind, Emitter) => (World.Consumer := Kind(901, "none", Map(), Emitter), World.Handle := World.Consumer.Handle, World.Record := _LLM_TerminalOutputRecords[ObjPtr(World.Handle)])
Service() => World.Consumer.Service()
; The consumer is a parameter here: a closure made in a loop would lose it.
Blocks(Kind) => Run(Kind.Prototype.__Class . " whose emitter raises a text", () => (Consumer(Kind, Texts), Turns(Service, Service, Service, () => World.Consumer.Cancel())))
Blocks(TerminalOutputConsumer), Blocks(TerminalOutputPacketConsumer)
Sending(Receipt) => LLM_NavEventOwner_TerminalOutputPacketEmitter(World.Handle, Texts).Call(Receipt)
Run("packets whose sender raises a text", () => (Consumer(TerminalOutputPacketConsumer, Sending), Turns(Service, Service)))
Begin() => Given.Attempt := LLM_NavEventOwner_BeginTerminalOutputAttempt(World.Handle)
Acked() => LLM_NavEventOwner_AcknowledgeTerminalOutput(World.Handle, Given.Attempt, 4)
Serialize() => LLM_NavEventOwner_SerializeTerminalOutputAttempt(World.Handle, Given.Attempt)
Settle() => LLM_NavEventOwner_ConsumeTerminalOutput(World.Handle)
Cancel() => LLM_NavEventOwner_CancelTerminalOutput(World.Handle)
for Name, Works in Map("plan", [], "begin", [Begin, Begin], "serialize", [Begin, Serialize, Serialize], "acknowledge", [Begin, Acked, Acked], "consume", [Begin, Acked, Settle, Settle], "cancel", [Cancel, Cancel])
	Run(Name . " raising a text", Failing.Bind(Name, Works))
Failing(Name, Works) {
	Entry := Name . "_terminal_output" . (Name ~= "begin|serialize" ? "_attempt" : "")
	return Turns(() => Plan(Map(Entry, Texts)), Works*)
}
ExitApp(0)
