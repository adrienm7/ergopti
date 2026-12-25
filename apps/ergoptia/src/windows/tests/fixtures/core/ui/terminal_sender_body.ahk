; tests/fixtures/core/ui/terminal_sender_body.ahk

; ==============================================================================
; MODULE: Terminal Packets Given To Their Sender
; DESCRIPTION:
; Gives the packets of two letters to a chosen sender, and to Windows itself,
; over the stand-in of the native owner; then with the record, the packets or the
; copies changed by somebody else while each call lasts. Argument: the report file.
; ==============================================================================

#Requires AutoHotkey v2.0
#SingleInstance Off
#NoTrayIcon
#Warn VarUnset, Off
#Include ..\stand_ins\terminal_doors.ahk
#Include ..\..\..\..\core\ui\adapters\terminal_output_sendinput.ahk

; What the sender is given: how many packets, of which size, and the letter and the flags of each.
Given(Count, Packets, Size) {
	Text := Count . "x" . Size . " in " . Packets.Size
	loop Count
		Text .= " " . Chr(NumGet(Packets, (A_Index - 1) * 40 + 10, "UShort")) . NumGet(Packets, (A_Index - 1) * 40 + 12, "UInt")
	return Text
}
class Sender {
	static Packets := 0, Receipt := 0
	static Take(Taken, Count, Packets, Size) => (this.Packets := Packets, Story.Ask("send", Taken, Given(Count, Packets, Size)))
}
Emitter(Taken, Receipt) {
	Sender.Receipt := Receipt
	return LLM_NavEventOwner_TerminalOutputPacketEmitter(World.Handle, Sender.Take.Bind(Sender, Taken))(Receipt)
}
Sent(Turns, Taken := 4) {
	World.Consumer := TerminalOutputPacketConsumer(901, "none", Map(), Emitter.Bind(Taken)), World.Handle := World.Consumer.Handle
	World.Record := _LLM_TerminalOutputRecords[ObjPtr(World.Handle)], Text := ""
	loop Turns
		Text .= (A_Index > 1 ? ", " : "") . Try1(() => World.Consumer.Service())
	return Text
}
Story.One("send", Whole.Bind(Sent.Bind(2))), Story.One("send in two", Whole.Bind(Sent.Bind(3, 2)))
for Taken in [0, 1, 3, 5, -1, "4", 4.0]
	Story.One("send, " . Type(Taken) . " " . Taken . " taken", Whole.Bind(Sent.Bind(2, Taken)))
Story.One("send, the sender raising", Whole.Bind(Sent.Bind(2)), Map("send1", Error("no keys")))

; What else can change under it: a byte, a length, the count, the attempt or the receipt.
Moved(What) {
	Record := World.Record
	switch What {
		case "sent byte": NumPut("UChar", 1, Sender.Packets, 159)
		case "kept byte": NumPut("UChar", 1, Record["packet_private"], 159)
		case "shown byte": NumPut("UChar", 1, Record["packet_public"], 159)
		case "sent length": Sender.Packets.Size := 200
		case "kept length": Record["packet_private"].Size := 200
		case "shown length": Record["packet_public"].Size := 200
		case "both lengths": Record["packet_private"].Size := 200, Record["packet_public"].Size := 200, Record["packet_byte_count"] := 200
		case "count": Record["attempt_count"] := 3
		case "count as a text": Record["attempt_count"] := "4"
		case "attempt": Record["owned_attempt"] := Record["owned_attempt"].Clone()
		case "receipt": Record["packet_receipt"] := Record["packet_receipt"].Clone()
		case "its handle": Record["handle"] := Record["handle"].Clone()
		case "its flags": Record["pending"] := false
		default: Meanwhile.%What%()
	}
}
Things := ["owner", "generation", "handle", "record", "both", "clone", "forgotten", "handles", "attempt", "again", "sent byte", "kept byte", "shown byte", "sent length", "kept length", "shown length", "both lengths", "count", "count as a text", "receipt", "its handle", "its flags"]
; Two copies are made before the packets are given, the third is the witness and the fourth what is sent.
for Step, Answer in Map("copy3", 0, "copy4", 0, "send1", 4)
	for What in Things
		if Step == "send1" || !(What ~= "^sent")
			Story.One(What . " during " . Step, Whole.Bind(Sent.Bind(2)), Map(Step, Mover.Bind(What, Answer)), "copy3|send")
Mover(What, Answer) => (Moved(What), Answer)

; The emitter itself: who may have one, and what it takes.
Kept(Sending := 0) => (World.Handle := LLM_NavEventOwner_PlanTerminalOutput(901, "none", 0), World.Record := _LLM_TerminalOutputRecords[ObjPtr(World.Handle)], LLM_NavEventOwner_TerminalOutputPacketEmitter(World.Handle, Sending || (Rest*) => Story.Say("sent")))
Story.One("emitter", Whole.Bind(Kept)), Story.One("emitter of a text", Whole.Bind(Kept.Bind("no"))), Story.One("emitter of nobody", () => Whole(() => LLM_NavEventOwner_TerminalOutputPacketEmitter(0, (Rest*) => 0)))
Uncertain() => (Kept(), World.Record["unknown"] := true, LLM_NavEventOwner_TerminalOutputPacketEmitter(World.Handle, (Rest*) => 0))
Story.One("emitter of an uncertain record", Whole.Bind(Uncertain)), Story.One("emitter given nothing", Whole.Bind(() => Kept()(0)))

; Windows itself.
class Keyboard {
	static SendInput(Count, Packets, Size) => Story.Ask("SendInput", Count, Count . "," . (Packets > 0) . "," . Size)
}
Native.DefineProp("User32\SendInput", {call: (Self, Rest*) => Keyboard.SendInput(Rest*)})
Direct(Rest*) => Whole(() => _LLM_TerminalOutputPacketNative(Rest*))
Story.One("windows", Direct.Bind(2, Buffer(80), 40)), Story.One("windows, one refused", Direct.Bind(2, Buffer(80), 40), Map("SendInput1", 1)), Story.One("windows, none", Direct.Bind(0, Buffer(0), 40)), Story.One("windows, 2048", Direct.Bind(2048, Buffer(81920), 40))
for Index, Row in [["2", Buffer(80), 40], [-1, Buffer(80), 40], [2049, Buffer(81960), 40], [2, Buffer(80), "40"], [2, Buffer(78), 39], [2, {Size: 80, Ptr: 1}, 40], [2, Buffer(79), 40], [2, Buffer(120), 40]]
	Story.One("windows, wrong " . Index, Direct.Bind(Row*))
