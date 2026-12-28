; tests/fixtures/core/ui/terminal_sender_doubles_body.ahk

; ==============================================================================
; MODULE: Terminal Sender In Other Hands
; DESCRIPTION:
; The sender of the packets asked by itself, without the consumer that watches it:
; with a record that changed, a number of packets out of its bounds, or a copy that
; came out wrong. Each native call is written down with its types. Argument: the
; report file.
; ==============================================================================

#Requires AutoHotkey v2.0
#SingleInstance Off
#NoTrayIcon
#Warn VarUnset, Off
#Include ..\stand_ins\terminal_doors.ahk
#Include ..\..\..\..\core\ui\adapters\terminal_output_sendinput.ahk

class Given {
	static Attempt := 0, Receipt := 0, Send := 0, Copies := 0, OnCopy := 0
}
; The keyboard is never touched: the call to Windows is only written down.
Typed(Self, Target, Parts*) {
	Text := ""
	loop Parts.Length // 2
		Text .= Parts[A_Index * 2 - 1] . " " . (Parts[A_Index * 2 - 1] == "Ptr" ? "" : Parts[A_Index * 2] . " ")
	Story.Say(RegExReplace(Target, "^.*\\") . "<" . Text . (Mod(Parts.Length, 2) ? Parts[Parts.Length] : "") . ">")
	if Target ~= "SendInput$"
		return Parts[2]
	Answer := Func.Prototype.Call.Call(DllCall, Target, Parts*)
	Given.Copies += 1
	if IsObject(Given.OnCopy)
		Given.OnCopy.Call(Given.Copies, Parts[2], Parts[4])
	return Answer
}
DllCall.DefineProp("Call", {call: Typed})
Sender(Count, Packets, Size) => Story.Ask("send", Count, Count . "x" . Size . " in " . Packets.Size)

; Two letters copied for their packets, and the sender made for them.
Ready() {
	World.Handle := LLM_NavEventOwner_PlanTerminalOutput(901, "none"), World.Record := _LLM_TerminalOutputRecords[ObjPtr(World.Handle)]
	Given.Attempt := LLM_NavEventOwner_BeginTerminalOutputAttempt(World.Handle)
	Given.Receipt := LLM_NavEventOwner_SerializeTerminalOutputAttempt(World.Handle, Given.Attempt)
	Given.Send := LLM_NavEventOwner_TerminalOutputPacketEmitter(World.Handle, Sender)
	; A consumer holds the record while its packets are sent.
	World.Record["busy"] := true, Given.Copies := 0, Story.Trace := ""
}
Run(Label, Before, Said := 0) => Story.One(Label, () => (Fresh(), Given.OnCopy := 0, Ready(), Before(), Answer := Try1(() => Given.Send.Call(Given.Receipt)), Given.OnCopy := 0, Answer . Seen()), Said)

Run("sent", () => 0)
Run("sent, the sender raising", () => 0, Map("send1", Error("no keys")))
Run("record forgotten", () => _LLM_TerminalOutputRecords.Clear())
Run("record nobody holds", () => World.Record["busy"] := false)
Run("count in words", () => World.Record["attempt_count"] := "4")
; A copy that comes out wrong, or that somebody changes when the next one is made.
Spoil(Which, OnSource, Number, To, From) => Number == Which ? NumPut("UChar", 1, OnSource ? From : To, 4) : 0
Run("first copy wrong", () => Given.OnCopy := Spoil.Bind(1, false)), Run("second copy wrong", () => Given.OnCopy := Spoil.Bind(2, false)), Run("first copy changed at the second", () => Given.OnCopy := Spoil.Bind(2, true))
Run("record changed at the first copy", () => Given.OnCopy := (Number, *) => Number == 1 ? World.Record["pending"] := false : 0)

; Everything that names the packets says the same number of them, which is wrong all the same.
Numbered(Count) {
	Record := World.Record, Units := Buffer(Count * 10, 0), Packets := Buffer(Count * 40, 0), Given.Attempt["units"] := []
	loop Count {
		Up := !Mod(A_Index, 2)
		NumPut("UShort", 97, "UChar", 1, "UChar", Up, Units, (A_Index - 1) * 10 + 4)
		NumPut("UInt", 1, Packets, (A_Index - 1) * 40), NumPut("UShort", 97, "UInt", Up ? 6 : 4, Packets, (A_Index - 1) * 40 + 10), NumPut("UInt64", 0x4552475054524D31, Packets, (A_Index - 1) * 40 + 24)
		Given.Attempt["units"].Push(Map("vk", 0, "scan", 0, "utf16", 97, "kind", 1, "key_up", Up, "repeat", 0, "reserved", 0))
	}
	Shown := Buffer(Count * 40, 0)
	loop Count * 5
		NumPut("UInt64", NumGet(Packets, (A_Index - 1) * 8, "UInt64"), Shown, (A_Index - 1) * 8)
	Record["canonical"] := Units, Record["attempt_count"] := Count, Record["packet_byte_count"] := Count * 40
	Record["packet_private"] := Packets, Record["packet_public"] := Shown, Given.Receipt["packets"] := Shown
	Given.Receipt["unit_count"] := Count, Given.Attempt["unit_count"] := Count
}
for Count in [0, 1, 2048, 2049]
	Run(Count . " packets", Numbered.Bind(Count))

; Windows itself, asked for two packets.
Story.One("windows", () => (Fresh(), _LLM_TerminalOutputPacketNative(2, Buffer(80, 0), 40)))
ExitApp(0)
