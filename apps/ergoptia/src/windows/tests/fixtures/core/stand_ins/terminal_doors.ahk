; tests/fixtures/core/stand_ins/terminal_doors.ahk

; ==============================================================================
; MODULE: Fake Native Owner Of The Terminal Output
; DESCRIPTION:
; Stands in for the native module that holds a route of two letters, and for
; what the custody asks around it; then the real custody, what is held of it, and
; the ways somebody else can change it. Included by the bodies.
; ==============================================================================

#Requires AutoHotkey v2.0
#Include references.ahk
#Include story.ahk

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
	DllCallRefuseUnsetReferences(Values)
	if Target ~= "RtlMoveMemory$" {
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
During(Change, Answer := 0) => (Meanwhile.%Change%(), Answer)
