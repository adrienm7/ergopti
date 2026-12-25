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
#Include ..\stand_ins\story.ahk

KEYLAYOUT_NEUTRAL_STATE := "none"
_LLM_NavEventOwnerTerminalRouteOwner := 7, _LLM_NavEventOwnerTerminalRouteGeneration := 3, _LLM_NavEventOwnerTerminalRouteRecipes := 0
_LLM_NavEventOwnerNativeExport(Name) => RegExReplace(Name, "^ErgoptiNav_")
_LLM_NavEventOwnerPortFn(Name, Port) => Port is Map ? Port.Get(Name, 0) : 0
_LLM_NavEventOwnerNativeRequireOk(Status, What) {
	if Status != 0
		throw Error(What . " answered " . Status)
}
_LLM_NavEventOwnerTerminalRouteValidate(Route) => Story.Say("route checked")
KeylayoutEmulation_StepReplayRoute(Recipe, State) => Map("Output", "ab", "Next", "none")
LLM_NavEventOwner_PeekTerminalRoute(Token, Offset, Port) => Story.Ask("peek", Native.Head(), Token . "," . Offset . "," . IsObject(Port))
DllCall(Target, Values*) {
	if Target == "Kernel32\RtlMoveMemory" {
		loop Values[6]
			NumPut("UChar", NumGet(Values[4], A_Index - 1, "UChar"), Values[2], A_Index - 1)
		return Story.Ask("copy", 0, Values[6])
	}
	Items := []
	loop Values.Length // 2
		Items.Push(Values[A_Index * 2])
	return Native.%Target%(Items*)
}
Keyed(Key) => NumGet(Key, 0, "UInt64") . "/" . NumGet(Key, 8, "UInt64") . "/" . NumGet(Key, 16, "UInt64")

; The native owner of the route: what it holds, and what it writes in the caller's buffers.
class Native {
	static Accepted := 0, Attempts := 0, Letters := [97, 97, 98, 98]
	static Head() => Map("owner", 7, "status", 0, "sequence", 40, "prefixes_before", 0, "prefixes_after", 0, "composition_before", Map("dead_key_id", 0), "composition_after", Map("dead_key_id", 0),
		"observed_generation", 3, "observed_layout_id", 1, "route_generation", 3, "route_layout_id", 1, "modifiers_lr_before", 0, "modifiers_lr_after", 0,
		"route", Map("recipe_id", 5, "axis", 1, "code", 65, "required_prefixes", 0, "prefix_bit", 0, "required_dead_key_id", 0, "next_dead_key_id", 0, "kind", 1, "effective_modifiers_lr", 0, "required_modifiers", 0),
		"event", Map("origin", 1, "source_id", 2, "key_up", 0, "repeat", 0, "vk", 65, "scan", 30))
	static PlanTerminalOutput(Owner, Token, Sequence, Text, Length, Key) {
		NumPut("UInt64", Token, "UInt64", Sequence, "UInt64", 77, Key)
		return Story.Ask("plan", 0, Owner . "," . Token . "," . Sequence . "," . StrGet(Text, "UTF-16") . "," . Length . "," . Key.Size)
	}
	static BeginTerminalOutputAttempt(Owner, Key, Units, Room, Count, Attempt) {
		Left := this.Letters.Length - this.Accepted
		loop Left
			NumPut("UShort", this.Letters[this.Accepted + A_Index], "UChar", 1, "UChar", !Mod(this.Accepted + A_Index, 2), Units, (A_Index - 1) * 10 + 4)
		NumPut("UInt", Left, Count), NumPut("UInt64", 500 + ++this.Attempts, Attempt)
		return Story.Ask("begin", 0, Owner . "," . Keyed(Key) . "," . Units.Size . "," . Room)
	}
	static SerializeTerminalOutputAttempt(Owner, Key, Attempt, Packets, Room, Count) {
		Left := this.Letters.Length - this.Accepted
		loop Left {
			Base := (A_Index - 1) * 40
			NumPut("UInt", 1, Packets, Base), NumPut("UShort", this.Letters[this.Accepted + A_Index], "UInt", Mod(this.Accepted + A_Index, 2) ? 4 : 6, Packets, Base + 10), NumPut("UInt64", 0x4552475054524D31, Packets, Base + 24)
		}
		NumPut("UInt", Left, Count)
		return Story.Ask("serialize", 0, Owner . "," . Keyed(Key) . "," . Attempt . "," . Packets.Size . "," . Room)
	}
	static AcknowledgeTerminalOutput(Owner, Key, Attempt, Taken) {
		Answer := Story.Ask("acknowledge", 0, Owner . "," . Keyed(Key) . "," . Attempt . "," . Taken)
		this.Accepted += Answer == 0 && Answer is Integer ? Taken : 0
		return Answer
	}
	static ConsumeTerminalOutput(Owner, Key) => Story.Ask("consume", 0, Owner . "," . Keyed(Key))
	static CancelTerminalOutput(Owner, Key) => Story.Ask("cancel", 0, Owner . "," . Keyed(Key))
}
#Include ..\..\..\..\core\ui\adapters\terminal_output_custody.ahk

Fresh() {
	global _LLM_TerminalOutputRecords := Map(), _LLM_TerminalOutputCreating := false, _LLM_TerminalOutputUnknown := 0, _LLM_NavEventOwnerTerminalRouteOwner := 7, _LLM_NavEventOwnerTerminalRouteGeneration := 3
	global _LLM_NavEventOwnerTerminalRouteRecipes := Map(5, Map("generation", 3, "layout_id", 1, "recipe", Map(), "route", Map("code", 65)))
	Native.Accepted := 0, Native.Attempts := 0, World.Handle := 0, World.Record := 0, World.Consumer := 0
}
; What a scenario holds: the handle, its record and the consumer.
class World {
	static Handle := 0, Record := 0, Consumer := 0
}
Held(Record) => Record["accepted"] . "/" . Record["unit_count"] . (Record["pending"] ? " pending " . Record["attempt_count"] . " of " . Record["attempt_id"] : "") . (Record["busy"] ? " busy" : "") . (Record["unknown"] ? " unknown" : "")
Seen() {
	Text := " | kept " . _LLM_TerminalOutputRecords.Count
	if IsObject(World.Record)
		Text .= " " . Held(World.Record)
	if IsObject(_LLM_TerminalOutputUnknown)
		Text .= " uncertain " . _LLM_TerminalOutputUnknown["token"] . "/" . _LLM_TerminalOutputUnknown["key_size"] . " " . Keyed(_LLM_TerminalOutputUnknown["key"]) . (_LLM_TerminalOutputUnknown.Has("record") ? " of its record" : "")
	if IsObject(Consumer := World.Consumer)
		Text .= " consumer" . (Consumer.Busy ? " busy" : "") . (Consumer.Blocked ? " blocked" : "") . (Consumer.Retired ? " retired" : "") . (IsObject(Consumer.Attempt) ? " attempting" : "") . " " . Consumer.Accepted
	return Text . (_LLM_TerminalOutputCreating ? " creating" : "")
}
Shown(Answer) => IsObject(Answer) ? Type(Answer) . (Answer is Map && Answer.Has("attempt_id") ? " " . Answer["attempt_id"] . " of " . Answer["unit_count"] : "") : Answer
; One call and what is held after it, also when it raises.
Try1(Work) {
	try return Shown(Work())
	catch as Err
		return "raised " . Err.Message
}
Plan(Port := 0) {
	World.Handle := LLM_NavEventOwner_PlanTerminalOutput(901, "none", Port)
	if IsObject(World.Handle)
		World.Record := _LLM_TerminalOutputRecords[ObjPtr(World.Handle)]
	return World.Handle
}
Kinds := [2, 1, 3, "0", "raise"]
Whole(Work) => (Fresh(), Answer := Try1(Work), Answer . Seen())

; Somebody else at work while a native call lasts.
class Meanwhile {
	static owner() => this.Global("owner", 8)
	static generation() => this.Global("generation", 4)
	static Global(Name, Value) {
		global _LLM_NavEventOwnerTerminalRouteOwner, _LLM_NavEventOwnerTerminalRouteGeneration
		if Name == "owner"
			_LLM_NavEventOwnerTerminalRouteOwner := Value
		else
			_LLM_NavEventOwnerTerminalRouteGeneration := Value
	}
	static handle() => World.Handle ? World.Handle["sequence"] := 41 : 0
	static record() => World.Record ? World.Record["token"] := 902 : 0
	static both() => (this.handle(), World.Record ? World.Record["sequence"] := 41 : 0)
	static clone() {
		if !World.Handle
			return
		Copy := World.Record.Clone(), Copy["record_id"] := ObjPtr(Copy), _LLM_TerminalOutputRecords[ObjPtr(World.Handle)] := Copy
	}
	static forgotten() => _LLM_TerminalOutputRecords.Clear()
	static handles() => World.Consumer ? World.Consumer.Handle := World.Handle.Clone() : 0
	static attempt() => World.Consumer ? World.Consumer.Attempt := Map("other", 1) : 0
	static again() => World.Consumer ? Story.Say("service again " . Try1(() => World.Consumer.Service()) . ", cancel " . Try1(() => World.Consumer.Cancel())) : (World.Handle ? Story.Say("begin again " . Try1(() => LLM_NavEventOwner_BeginTerminalOutputAttempt(World.Handle))) : Story.Say("plan again " . Try1(Plan)))
}
Changes := ["owner", "generation", "handle", "record", "both", "clone", "forgotten", "handles", "attempt", "again"]
; The work, then with each of its calls failing each way, then with each change during each call.
All(Label, Work, Except := "^(copy|peek)\d") {
	Before() => Whole(Work)
	Story.Each(Label, Before, , Except, Kinds), Story.Reset(), Before(), Steps := Story.Order
	for Step in Steps
		for Change in Changes
			if !(Step ~= "^(peek|plan)") || Change ~= "^(owner|generation|again)$"
				Story.One(Label . ", " . Change . " during " . Step, Before, Map(Step, During.Bind(Change, Step ~= "^emit" ? 4 : Step ~= "^peek" ? Native.Head() : 0)))
}
During(Change, Answer := 0) => (Meanwhile.%Change%(), Answer)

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
