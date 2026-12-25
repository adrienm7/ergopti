; tests/fixtures/core/ui/terminal_custody_body.ahk

; ==============================================================================
; MODULE: Terminal Output Custody Over A Fake Native Owner
; DESCRIPTION:
; Plans, attempts, serializes, acknowledges and settles two letters over a
; stand-in of the native module; then with each native call refused, unknown or
; raising, and with the record changed by somebody else while the call lasts.
; Argument: the report file.
; ==============================================================================

#Requires AutoHotkey v2.0
#SingleInstance Off
#NoTrayIcon
#Warn VarUnset, Off
#Include ..\stand_ins\terminal_doors.ahk

; The work, then with each of its calls failing each way, then with each change during each call.
All(Label, Work, Except := "^(copy|peek)\d") {
	Before() => Whole(Work)
	Story.Each(Label, Before, , Except, Kinds), Story.Reset(), Before(), Steps := Story.Order
	for Step in Steps
		for Change in Changes
			if !(Step ~= "^(peek|plan)") || Change ~= "^(owner|generation|again)$"
				Story.One(Label . ", " . Change . " during " . Step, Before, Map(Step, During.Bind(Change, Step ~= "^emit" ? 4 : Step ~= "^peek" ? Native.Head() : 0)))
}

; A consumer given the letters, then the packets of Windows, whose emitter takes Taken of them at a time.
Emit(Taken, Given) => Story.Ask("emit", Taken, IsObject(Given) ? Given["unit_count"] . (Given.Has("packets") ? " packets " . Given["packets"].Size : " units " . Given["units"].Length) : Given)
Consumed(Kind, Turns, Taken) {
	World.Consumer := Kind(901, "none", Map(), Taken == "nobody" ? 0 : Emit.Bind(Taken)), World.Handle := World.Consumer.Handle
	if !IsObject(World.Handle)
		return "no plan"
	World.Record := _LLM_TerminalOutputRecords[ObjPtr(World.Handle)], Text := ""
	loop Turns
		Text .= (A_Index > 1 ? ", " : "") . Try1(() => World.Consumer.Service())
	return Text
}
Letters(Turns, Taken := 4) => Consumed((Rest*) => Plainly(Rest*), Turns, Taken)
; The plain consumer takes no emitter without the port of a protocol test.
Plainly(Token, State, Port, Emitter) => (Made := TerminalOutputConsumer(Token, State), Made.Emitter := Emitter, Made)
Packets(Turns, Taken := 4) => Consumed(TerminalOutputPacketConsumer, Turns, Taken)
All("letters", () => Letters(2)), All("packets", () => Packets(2))
Story.Each("letters in two", Whole.Bind(() => Letters(3, 2)), , "^(copy|peek|plan)\d|\D1$", Kinds)
for Name, Kind in Map("letters", Letters, "packets", Packets)
	for Taken in [0, 1, 3, 5, -1, "4", "nobody"]
		Story.One(Name . " taken by " . Taken, () => Whole(() => Kind(3, Taken)))
for Name, Kind in Map("letters", Letters, "packets", Packets) {
	Unsent(Kind) => Kind(0) . Try1(() => World.Consumer.Cancel()) . ", " . Try1(() => World.Consumer.Cancel()) . ", " . Try1(() => World.Consumer.Service())
	Sent(Kind) => Kind(1, 1) . ", " . Try1(() => World.Consumer.Cancel())
	Story.Each(Name . " cancelled", Whole.Bind(Unsent.Bind(Kind)), , "^(peek|plan)", Kinds), Story.One(Name . " cancelled after a part", Whole.Bind(Sent.Bind(Kind)))
	for Change in Changes
		Story.One(Name . " cancelled, " . Change . " during cancel1", Whole.Bind(Unsent.Bind(Kind)), Map("cancel1", During.Bind(Change)))
}
Story.One("an emitter without a port", () => Whole(() => TerminalOutputConsumer(901, "none", 0, Emit)))

; The entries one by one, out of their order.
Begin() => LLM_NavEventOwner_BeginTerminalOutputAttempt(World.Handle)
Serialize(Attempt) => LLM_NavEventOwner_SerializeTerminalOutputAttempt(World.Handle, Attempt)
Told(Label, Works*) {
	Text() {
		Fresh(), Line := ""
		for Work in Works
			Line .= (A_Index > 1 ? ", " : "") . Try1(Work)
		return Line . Seen()
	}
	Story.One(Label, Text)
}
Attempted := {Value: 0}
Keep() => Attempted.Value := Begin()
Acked(Taken) => LLM_NavEventOwner_AcknowledgeTerminalOutput(World.Handle, Attempted.Value, Taken)
Settle() => LLM_NavEventOwner_ConsumeTerminalOutput(World.Handle)
Cancel() => LLM_NavEventOwner_CancelTerminalOutput(World.Handle)
Told("no plan", Begin, () => Serialize(0), Acked.Bind(1), Settle, Cancel), Told("plan twice", Plan, () => LLM_NavEventOwner_PlanTerminalOutput(902, "none"))
Told("settle early", Plan, Settle, Keep, Settle, Cancel, Acked.Bind(1), Settle, Cancel), Told("begin twice", Plan, Keep, Begin), Told("begin at the end", Plan, Keep, Acked.Bind(4), Begin, () => Acked(0), Settle, Settle), Told("acknowledge before", Plan, () => Acked(0))
Told("acknowledge too much", Plan, Keep, Acked.Bind(5), Acked.Bind(-1), Acked.Bind("1"), Acked.Bind(4)), Told("serialize before", Plan, () => Serialize(0)), Told("serialize another", Plan, Keep, () => Serialize(Attempted.Value.Clone())), Told("serialize twice", Plan, Keep, () => Serialize(Attempted.Value), () => Serialize(Attempted.Value))
Copied() => LLM_NavEventOwner_AcknowledgeTerminalOutput(World.Handle, Attempted.Value.Clone(), 1)
Told("acknowledge a copy", Plan, Keep, () => Serialize(Attempted.Value), Copied), Told("acknowledge a copy of letters", Plan, Keep, Copied), Told("cancel at once", Plan, Cancel, Cancel, Plan)
for Name in ["busy", "unknown", "pending"]
	Told("everything while " . Name, Plan, Marked.Bind(Name), Begin, () => Serialize(0), () => Acked(0), Settle, Cancel)
Marked(Name) => World.Record[Name] := true
Told("plan of nothing", () => Nobody())
Nobody() {
	Story.Said := Map("peek1", 0)
	return Plan()
}
Ported(Status) => Map("plan_terminal_output", (Owner, Token, Sequence, Text, Length, Key) => (NumPut("UInt64", Token, "UInt64", Sequence, "UInt64", 0, Key), Story.Ask("port plan", Status, Length)))
Told("plan by a port, number 0", () => Plan(Ported(0))), Told("plan by a port, refused", () => Plan(Ported(4)))
Resized(Size) => Map("plan_terminal_output", (Owner, Token, Sequence, Text, Length, Key) => (Key.Size := Size, 0))
for Size in [0, 16, 32]
	Told("plan with a key of " . Size, () => Plan(Resized(Size)))
for Index, Name in ["Units", "Count", "Attempt"]
	Told("begin with other " . Name, () => Plan(Map("begin_terminal_output_attempt", Other.Bind(Index))), Begin)
Other(Index, Owner, Key, Units, Room, Count, Attempt) {
	Native.BeginTerminalOutputAttempt(Owner, Key, Units, Room, Count, Attempt), [Units, Count, Attempt][Index].Size := 32
	return 0
}
for Status in [0, 1, 2, 3, 4, 5, 6, 7, 8]
	Told("status " . Status, () => _LLM_TerminalOutputKnownStatus(Status), () => _LLM_TerminalOutputStatus(Status))
