; tests/fixtures/core/ui/terminal_doubles_body.ahk

; ==============================================================================
; MODULE: Terminal Custody In Other Hands
; DESCRIPTION:
; Two letters whose native owner answers a wrong number, a wrong size or a wrong
; byte, one at a time; then somebody who comes back during a call, or who changes
; the record between two steps of a delivery. Argument: the report file.
; ==============================================================================

#Requires AutoHotkey v2.0
#SingleInstance Off
#NoTrayIcon
#Warn VarUnset, Off
#Include ..\stand_ins\terminal_doors.ahk

Run(Label, Work, Said := 0) => Story.One(Label, () => (Fresh(), Answer := Try1(Work), Answer . Seen()), Said)
; Several calls in turn, each with its own answer.
Turns(Works*) {
	Text := ""
	for Work in Works
		Text .= (A_Index > 1 ? ", " : "") . Try1(Work)
	return Text
}
class Given {
	static Attempt := 0, Receipt := 0
}
Begin() => Given.Attempt := LLM_NavEventOwner_BeginTerminalOutputAttempt(World.Handle)
Acked(Taken) => LLM_NavEventOwner_AcknowledgeTerminalOutput(World.Handle, Given.Attempt, Taken)
Serialize() => Given.Receipt := LLM_NavEventOwner_SerializeTerminalOutputAttempt(World.Handle, Given.Attempt)
Settle() => LLM_NavEventOwner_ConsumeTerminalOutput(World.Handle)
Cancel() => LLM_NavEventOwner_CancelTerminalOutput(World.Handle)
Marked(Name, Value := true) => (World.Record[Name] := Value, "marked")

; The plan: what may be asked for, and what the native owner answers.

Head(Changes) {
	Made := Native.Head()
	for Name, Value in Changes
		if Name ~= "^(kind|code|target_|effective_)"
			Made["route"][Name] := Value
		else
			Made[Name] := Value
	return Map("peek1", Made)
}
; A plan whose text is only told by its length.
Planned(PlanId := 77) => Map("plan_terminal_output", (Owner, Token, Sequence, Text, Length, Key) => (NumPut("UInt64", Token, "UInt64", Sequence, "UInt64", PlanId, Key), Story.Ask("port plan", 0, Length)))
Run("plan number one", () => Plan(Planned(1)))
Run("plan of another sequence", () => Plan(Map("plan_terminal_output", (Owner, Token, Sequence, Text, Length, Key) => (NumPut("UInt64", Token, "UInt64", 1, "UInt64", 77, Key), 0))))
Run("plan of the second kind", () => Plan(Planned()), Head(Map("kind", 2)))
Run("plan of the third kind", () => Plan(Planned()), Head(Map("kind", 3)))
Run("plan of a letter as a modifier", () => Plan(Planned()), Head(Map("kind", 4)))
FirstOwner() {
	global _LLM_NavEventOwnerTerminalRouteOwner := 1
	return Plan(Planned())
}
Nameless := Head(Map()), Nameless["peek1"].Delete("owner")
Run("plan of a capture that names no owner", FirstOwner, Nameless)
Stepping(Output, Next := "none") {
	KeylayoutEmulation_StepReplayRoute.DefineProp("Call", {call: (*) => Map("Output", Output, "Next", Next)})
	try return Shown(Plan(Planned()))
	finally KeylayoutEmulation_StepReplayRoute.DeleteProp("Call")
}
Letters(Count) => StrReplace(Format("{:" . Count . "}", ""), " ", "a")
Run("plan that enters a composition", Stepping.Bind("a", "acute")), Run("plan of a number", Stepping.Bind(5))
Run("plan of 1024 letters", Stepping.Bind(Letters(1024))), Run("plan of 1025 letters", Stepping.Bind(Letters(1025)))

; The attempt.

; The native owner with one thing changed once it wrote its answer.
Beginning(After, Status := 0) {
	Answer(Values*) => (Native.BeginTerminalOutputAttempt(Values*), Told := After(Values*), Told is Error ? Fail(Told) : Status)
	return Map("begin_terminal_output_attempt", Answer)
}
Fail(Failure) {
	throw Failure
}
Started(After, Status := 0) => (Plan(Beginning(After, Status)), Begin())
; Units, room, count and attempt are the third to the sixth of the call.
Run("attempt without a number", Started.Bind((V*) => NumPut("UInt64", 0, V[6])))
Run("attempt number one", Started.Bind((V*) => NumPut("UInt64", 1, V[6])))
Run("attempt of five units", Started.Bind((V*) => NumPut("UInt", 5, V[5])))
Run("attempt of another letter", Started.Bind((V*) => NumPut("UShort", 122, V[3], 4)))
Run("attempt refused", Started.Bind((V*) => 0, 2))
Run("attempt cut short, raising", Started.Bind((V*) => (V[6].Size := 4, Error("no attempt"))))
Run("attempt cut short, unknown", Started.Bind((V*) => V[6].Size := 4, 3))
Run("attempt of a forgotten record, raising", Started.Bind((V*) => (Meanwhile.forgotten(), Error("no attempt"))))
; An answer that leaves unwritten what is 0: the number of the attempt is then none.
Silent(Owner, Key, Units, Room, Count, Attempt) {
	Number := Buffer(8, 0)
	return Native.BeginTerminalOutputAttempt(Owner, Key, Units, Room, Count, Number)
}
Run("attempt whose number is not written", () => (Plan(Map("begin_terminal_output_attempt", Silent)), Begin()))
SecondShort(V*) => Native.Attempts > 1 ? V[3].Size := 32 : 0
Run("second attempt of another size", () => (Plan(Beginning(SecondShort)), Turns(Begin, () => Acked(1), Begin)))
; Somebody back in the middle of the call, once.
Again := (Name, Works*) => ((V*) => Story.Counts.Get(Name, 0) > 1 ? 0 : Story.Say("meanwhile " . Turns(Works*)))
Run("attempt asked again meanwhile", Started.Bind(Again("begin", Begin, Cancel, Settle)))
Acknowledging(After) {
	Answer(Values*) => (Told := Native.AcknowledgeTerminalOutput(Values*), After(Values*), Told)
	return Map("acknowledge_terminal_output", Answer)
}
Run("acknowledged again meanwhile", () => (Plan(Acknowledging(Again("acknowledge", () => Acked(1), Begin, Cancel, Settle))), Turns(Begin, () => Acked(1))))
Guarded(Name) => (Plan(), Turns(Begin, Marked.Bind(Name), Acked.Bind(1), Serialize))
Ended(Name) => (Plan(), Turns(Begin, Acked.Bind(4), Marked.Bind(Name), Settle))
for Name in ["busy", "unknown"]
	Run("acknowledged and copied while " . Name, Guarded.Bind(Name))
for Name in ["busy", "unknown", "pending"]
	Run("settled while " . Name, Ended.Bind(Name))
Registered(Value) {
	global _LLM_TerminalOutputRecords
	Plan()
	if IsObject(Value)
		_LLM_TerminalOutputRecords[ObjPtr(World.Handle)] := 5
	else
		World.Record["record_id"] := String(World.Record["record_id"])
	return Begin()
}
Run("record numbered by a text", Registered.Bind("")), Run("record that is a number", Registered.Bind([]))
Run("status of nobody", () => LLM_NavEventOwner_TerminalOutputCustodyStatus(0)), Run("a number is no record", () => _LLM_TerminalOutputBindingCurrent(Map(), 1))

; A Shift by its key code, repeated: one unit, whose repeat and code come back whole.
Shifted := Head(Map("kind", 4, "code", 0xA0, "target_vk", 0xA0, "target_scan", 0, "effective_modifiers_lr", 16, "modifiers_lr_after", 16))
Shifted["peek1"]["event"]["vk"] := 0xA0, Shifted["peek1"]["event"]["repeat"] := 1
Shift() {
	global _LLM_NavEventOwnerTerminalRouteRecipes := Map(5, Map("generation", 3, "layout_id", 1, "recipe", Map(), "route", Map("code", 0xA0)))
	Answer(Owner, Key, Units, Room, Count, Attempt) {
		NumPut("UShort", 0xA0, Units), NumPut("UChar", 2, "UChar", 0, "UChar", 1, Units, 6), NumPut("UInt", 1, Count), NumPut("UInt64", 9, Attempt)
		return 0
	}
	Plan(Map("begin_terminal_output_attempt", Answer))
	Unit := Begin()["units"][1]
	return "key " . Unit["vk"] . " repeated " . Unit["repeat"] . " taken " . Acked(1)
}
Run("shift repeated", Shift, Shifted)
; The same key while another keyboard already holds a Shift: nothing to type, one edge to settle.
Twice := Shifted.Clone(), Twice["peek1"] := Shifted["peek1"].Clone(), Twice["peek1"]["modifiers_lr_before"] := 16
HeldShift() {
	global _LLM_NavEventOwnerTerminalRouteRecipes := Map(5, Map("generation", 3, "layout_id", 1, "recipe", Map(), "route", Map("code", 0xA0)))
	Plan(Planned())
	return Turns(Begin, Settle)
}
Run("shift held already", HeldShift, Twice)
; Each entry of a port is asked for by its own name, with the owner and the key.
Ending(Name, Work) => (Plan(Map(Name, (Owner, Key) => Story.Ask("port " . Name, 0, Owner . "," . Keyed(Key)))), Work())
Run("canceled by a port", Ending.Bind("cancel_terminal_output", Cancel))
Run("settled by a port", Ending.Bind("consume_terminal_output", () => Turns(Begin, () => Acked(4), Settle)))

; The packets.

Serializing(After, Status := 0, Observer := 0) {
	Answer(Values*) => (Native.SerializeTerminalOutputAttempt(Values*), After(Values*), Status)
	Port := Map("serialize_terminal_output_attempt", Answer)
	if Observer
		Port["observe_terminal_output_packet_copy"] := Observer
	return Port
}
Copied(After, Status := 0, Observer := 0) => (Plan(Serializing(After, Status, Observer)), Begin(), Serialize())
Nothing(V*) => 0
; Key, packets and count are the second, the fourth and the sixth of the call.
Run("packets refused", Copied.Bind(Nothing, 2))
for Name, After in Map("a longer key", (V*) => V[2].Size := 32, "longer packets", (V*) => V[4].Size := 81960, "a longer count", (V*) => V[6].Size := 8,
	"another token", (V*) => NumPut("UInt64", 1, V[2], 0), "another sequence", (V*) => NumPut("UInt64", 1, V[2], 8), "another plan", (V*) => NumPut("UInt64", 1, V[2], 16), "another count", (V*) => NumPut("UInt", 1, V[6]),
	"another byte", (V*) => NumPut("UChar", 1, V[4], 4), "another mark", (V*) => NumPut("UChar", 0, V[4], 24))
	Run("packets with " . Name, Copied.Bind(After))
; What a port that watches the copies sees, and what it can change then.
Watch(When, Change, Stage, Destination, Source) {
	Story.Say(Stage . " " . NumGet(Destination, 0, "UChar"))
	if Stage == When
		Change(Destination, Source)
}
Watched(When := "", Change := Nothing) => Copied(Nothing, 0, Watch.Bind(When, Change))
Unit(V*) => Given.Attempt["units"][1]["utf16"] := 122
Run("packets watched", Watched), Run("letter changed before the copies", () => Copied(Unit, 0, Watch.Bind("", Nothing)))
Run("letter changed before the first copy", () => Watched("before_owned", Unit))
for Name, Change in Map("first copy longer", ["after_owned", (To, From) => To.Size := 200], "first copy changed", ["after_owned", (To, From) => NumPut("UChar", 1, To, 4)],
	"second copy longer", ["after_public", (To, From) => To.Size := 200], "its source longer", ["after_public", (To, From) => From.Size := 200],
	"second copy changed", ["after_public", (To, From) => NumPut("UChar", 1, To, 4)], "its source changed", ["after_public", (To, From) => NumPut("UChar", 1, From, 4)])
	Run("packets, " . Name, Watched.Bind(Change*))

; A copy shown again to its owner.
Shows(Before, Proof := 0) {
	Copied(Nothing), Authority := Proof ? _LLM_TerminalOutputCaptureAuthority(World.Handle, World.Record) : 0
	Before()
	return LLM_NavEventOwner_ValidateTerminalOutputPackets(World.Handle, Given.Receipt, Authority)
}
Renumbered() {
	for Kept in [World.Handle, World.Record, Given.Receipt, Given.Attempt]
		Kept["sequence"] := 41
}
Run("copy shown again", Shows.Bind(Nothing)), Run("copy shown with its proof", Shows.Bind(Nothing, 1)), Run("copy renumbered everywhere", Shows.Bind(Renumbered, 1)), Run("copy whose letter changed", Shows.Bind(Unit))
Run("copy of a record that changed hands", Shows.Bind(() => World.Record["handle"] := World.Handle.Clone()))

Run("letters acknowledged on a changed copy", () => (Copied(Nothing), NumPut("UChar", 1, Given.Receipt["packets"], 4), Acked(4)))
; The left Ctrl by its place, 0x1D, is not the right one, 0x11D.
Placed(Scan, Flags) {
	One := Buffer(10, 0), Packet := Buffer(40, 0)
	NumPut("UShort", Scan, One, 2), NumPut("UChar", 2, One, 6)
	NumPut("UInt", 1, Packet), NumPut("UShort", 0x1D, "UInt", Flags, Packet, 10), NumPut("UInt64", 0x4552475054524D31, Packet, 24)
	_LLM_TerminalOutputValidateNativePackets(Packet, Map("canonical", One, "accepted", 0, "attempt_count", 1))
	return "itself"
}
Run("left control", Placed.Bind(0x1D, 8)), Run("left control as the right one", Placed.Bind(0x1D, 9)), Run("right control", Placed.Bind(0x11D, 9))

; The consumers.

Consumer(Kind, Emitter := 0) => (World.Consumer := Kind(901, "none", Map(), Emitter), World.Handle := World.Consumer.Handle, World.Record := _LLM_TerminalOutputRecords[ObjPtr(World.Handle)], World.Consumer)
Asked() => Turns(() => World.Consumer.Service(), () => World.Consumer.Cancel())
Over(Name) => (Consumer(TerminalOutputConsumer).%Name% := true, Asked())
; Whoever holds the handle changed it since: a consumer that is over does not even look.
OverSince(Name) => (Consumer(TerminalOutputPacketConsumer).%Name% := true, World.Handle["sequence"] := 41, Asked())
for Name in ["Busy", "Blocked", "Retired"]
	Run("letters, " . Name, Over.Bind(Name)), Run("packets, " . Name, OverSince.Bind(Name))
Run("letters canceled with an attempt", () => (Consumer(TerminalOutputConsumer).Attempt := Map(), World.Consumer.Cancel()))
; One entry of the custody stood in for: the real one answers, then somebody acts.
Doubled(Entry, After, Work) {
	Answer(Self, Values*) => After(Func.Prototype.Call.Call(Entry, Values*))
	Entry.DefineProp("Call", {call: Answer})
	try return Work()
	finally Entry.DeleteProp("Call")
}
Lost(Change, Then, Answer) => (Meanwhile.%Change%(), Then is Error ? Fail(Then) : Then == "" ? Answer : Then)
Serviced(Change, Then) => (Consumer(TerminalOutputPacketConsumer), Doubled(LLM_NavEventOwner_TerminalOutputCustodyStatus, Lost.Bind(Change, Then), () => World.Consumer.Service()))
for Name, Then in Map("", "", ", raising", Error("no status"))
	for Change in ["clone", "both"]
		Run("packets, " . Change . " after the status" . Name, Serviced.Bind(Change, Then))
; The entry that cancels is stood in for whole: it answers no, or raises.
for Name, Then in Map("", false, ", raising", Error("no cancel"))
	for Change in ["clone", "both"]
		Run("packets canceled, " . Change . Name, Refused.Bind(Change, Then))
Refused(Change, Then) => (Consumer(TerminalOutputPacketConsumer), Refusing(Lost.Bind(Change, Then)))
Refusing(Answer) {
	LLM_NavEventOwner_CancelTerminalOutput.DefineProp("Call", {call: (*) => Answer(false)})
	try return World.Consumer.Cancel()
	finally LLM_NavEventOwner_CancelTerminalOutput.DeleteProp("Call")
}
Sending() => Consumer(TerminalOutputPacketConsumer, (Receipt) => Story.Ask("emit", 4, Receipt["packets"].Size))
Run("packets of a copied receipt", () => (Sending(), Doubled(LLM_NavEventOwner_SerializeTerminalOutputAttempt, (Receipt) => Receipt.Clone(), () => World.Consumer.Service())))
Run("packets refused by another record", () => (Sending(), Doubled(LLM_NavEventOwner_SerializeTerminalOutputAttempt, (Receipt) => Lost("clone", 0, Receipt), () => World.Consumer.Service())))
ExitApp(0)
