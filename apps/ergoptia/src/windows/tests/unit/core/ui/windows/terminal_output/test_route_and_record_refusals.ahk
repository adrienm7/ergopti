; tests/unit/core/ui/windows/terminal_output/test_route_and_record_refusals.ahk

; ==============================================================================
; MODULE: Terminal Output Route and Record Refusal Tests
; DESCRIPTION:
; The statuses, handles and owners of a terminal output, and which key route may
; name its own output: each field changed alone, with the exact refusal it gets
; before any key is sent. Nothing is emitted.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include %A_LineFile%\..\refusal_helpers.ahk





; =======================================
; =======================================
; ======= 1/ Statuses and records =======
; =======================================
; =======================================

_TCRJ_Statuses() {
	Known := ""
	Loop 12
		Known .= _LLM_TerminalOutputKnownStatus(A_Index - 2) ? A_Index - 2 . " " : ""
	AssertEqual("0 1 2 4 5 6 8 ", Known, "the statuses the native owner may answer")
	AssertTrue(_LLM_TerminalOutputStatus(0) == true)
	for Status in [2, 4, 5, 8]
		AssertTrue(_LLM_TerminalOutputStatus(Status) == false, "status " . Status . " is a plain refusal")
	AssertEqual("Terminal output custody failed with status 1", _TCRJ_Refusal(() => _LLM_TerminalOutputStatus(1)))
}
Test("terminal output: the native statuses are told apart (terminal-output-refusals)", _TCRJ_Statuses)

_TCRJ_UnknownKeys() {
	Key := Buffer(30, 0)
	Loop 30
		NumPut("UChar", A_Index, Key, A_Index - 1)
	Kept := _LLM_TerminalOutputUnknownKey(5, 901, 3, Key)
	NumPut("UChar", 99, Key, 0)
	AssertEqual("5 901 3 30 24", Kept["owner"] . " " . Kept["token"] . " " . Kept["sequence"] . " " . Kept["key_size"] . " "
		. Kept["key"].Size)
	AssertEqual("1 24", NumGet(Kept["key"], 0, "UChar") . " " . NumGet(Kept["key"], 23, "UChar"), "its own copy")
	Short := Buffer(2, 7)
	Kept := _LLM_TerminalOutputUnknownKey(5, 901, 3, Short)
	AssertEqual("7 0", NumGet(Kept["key"], 1, "UChar") . " " . NumGet(Kept["key"], 2, "UChar"), "nothing past a short key")
	Kept := _LLM_TerminalOutputUnknownKey(5, 901, 3, Buffer(0))
	AssertEqual(0, NumGet(Kept["key"], 0, "UInt64"))
	Encoded := _LLM_TerminalOutputKey(Map("token", 901, "sequence", 3, "plan_id", 7))
	AssertEqual("24 901 3 7", Encoded.Size . " " . NumGet(Encoded, 0, "UInt64") . " " . NumGet(Encoded, 8, "UInt64") . " "
		. NumGet(Encoded, 16, "UInt64"))
}
Test("terminal output: an uncertain key is kept as it was (terminal-output-refusals)", _TCRJ_UnknownKeys)

_TCRJ_HandleFields() {
	global _LLM_TerminalOutputRecords, _LLM_TerminalOutputUnknown
	World := _TCRJ_Planned(), Handle := World.Handle, Record := World.Record
	Read := () => _LLM_TerminalOutputRecord(Handle)
	Identity := "The terminal custody handle changed its owned identity."
	Delivery := "The terminal custody handle cannot authorize delivery."
	for Name in ["owner", "token", "sequence", "plan_id", "unit_count"]
		for Value in [Handle[Name] + 1, String(Handle[Name]), "missing"]
			AssertEqual(Identity, _TCRJ_Changed(Handle, [Name], Value, Read), Name)
	for Name in ["delivery_enabled", "cohort_complete"]
		for Value in [1, "0"]
			AssertEqual(Delivery, _TCRJ_Changed(Handle, [Name], Value, Read), Name)
	for Value in [Record["record_id"] + 1, "x"]
		AssertEqual("The terminal custody registry changed its retained record instance.",
			_TCRJ_Changed(Record, ["record_id"], Value, Read))
	AssertTrue(Read() == Record, "an unchanged handle is served")
	AssertEqual(0, _LLM_TerminalOutputRecord(Handle.Clone()), "a copy owns nothing")
	AssertEqual(0, _LLM_TerminalOutputRecord("handle"))
	_LLM_TerminalOutputUnknown := Map()
	AssertEqual(0, Read(), "nothing is served while an outcome is unknown")
	_LLM_TerminalOutputUnknown := 0
	Status := LLM_NavEventOwner_TerminalOutputCustodyStatus(Handle)
	AssertEqual("0 0 0 0 4 0 0", Status["accepted"] . " " . Status["pending"] . " " . Status["attempt_id"] . " "
		. Status["unknown"] . " " . Status["unit_count"] . " " . Status["delivery_enabled"] . " " . Status["cohort_complete"])
}
Test("terminal output: a changed handle is served nothing (terminal-output-refusals)",
	(*) => _LNTOC_WithState(_TCRJ_HandleFields))

_TCRJ_Authority() {
	global _LLM_TerminalOutputRecords, _LLM_TerminalOutputUnknown
	World := _TCRJ_Planned(), Handle := World.Handle, Record := World.Record
	Authority := _LLM_TerminalOutputCaptureAuthority(Handle, Record)
	AssertTrue(Authority["handle"] == Handle)
	AssertEqual("901 3 7 4 901", Authority["token"] . " " . Authority["sequence"] . " " . Authority["plan_id"] . " "
		. Authority["unit_count"] . " " . NumGet(Authority["key"], 0, "UInt64"))
	Current := () => _LLM_TerminalOutputAuthorityCurrent(Authority, Record)
	AssertTrue(Current() == true)
	AssertFalse(_LLM_TerminalOutputAuthorityCurrent(0, Record))
	Check(Target, Name, Value) {
		Answer := ""
		AssertEqual("", _TCRJ_Changed(Target, [Name], Value, () => Answer := Current()))
		AssertTrue(Answer == false, "a changed " . Name)
	}
	for Name in ["owner", "token", "sequence", "plan_id", "unit_count"]
		for Target in [Handle, Record]
			for Value in [Record[Name] + 1, String(Record[Name]), "missing"]
				Check(Target, Name, Value)
	Check(Record, "handle", Handle.Clone())
	NoBinding := "Terminal custody has no exact original handle binding."
	AssertEqual(NoBinding, _TCRJ_Refusal(() => _LLM_TerminalOutputCaptureAuthority(Handle, Record.Clone())))
	AssertEqual(NoBinding, _TCRJ_Refusal(() => _LLM_TerminalOutputCaptureAuthority(Handle.Clone(), Record)))
	AssertEqual(NoBinding, _TCRJ_Changed(Record, ["handle"], 0, () => _LLM_TerminalOutputCaptureAuthority(Handle, Record)))
	AssertTrue(_LLM_TerminalOutputBindingCurrent(Handle, Record) == true)
	AssertFalse(_LLM_TerminalOutputBindingCurrent(Handle, Record.Clone()))
	AssertFalse(_LLM_TerminalOutputBindingCurrent(Handle.Clone(), Record))
	AssertFalse(_LLM_TerminalOutputBindingCurrent(0, Record))
	AssertTrue(_LLM_TerminalOutputRequireRecord(Handle, Record) == true)
	AssertTrue(_LLM_TerminalOutputRequireRecord(Handle, Record, Authority) == true)
	_LLM_TerminalOutputMarkUnknown(Record)
	AssertTrue(Record["unknown"] == true)
	AssertEqual(0, _LLM_TerminalOutputUnknown, "a record still in place holds its own uncertainty")
	Record["unknown"] := false
	Replaced := "The callback replaced the original terminal record binding."
	AssertEqual(Replaced, _TCRJ_Refusal(() => _LLM_TerminalOutputRequireRecord(Handle, Record.Clone(), Authority)))
	AssertTrue(_LLM_TerminalOutputUnknown is Map, "a replaced one is kept apart")
	First := _LLM_TerminalOutputUnknown
	_LLM_TerminalOutputMarkUnknown(Record.Clone(), Authority)
	AssertTrue(_LLM_TerminalOutputUnknown == First, "the first uncertainty is never replaced")
	AssertTrue(First["handle"] == Handle)
}
Test("terminal output: the owner of a key is proved before and after each call (terminal-output-refusals)",
	(*) => _LNTOC_WithState(_TCRJ_Authority))





; ======================================================
; ======================================================
; ======= 2/ Which route may name its own output =======
; ======================================================
; ======================================================

_TCRJ_Canonical(Snapshot, Text := "none") {
	global _LLM_NavEventOwnerTerminalRouteOwner, _LLM_NavEventOwnerTerminalRouteRecipes
	return _LLM_TerminalOutputCanonical(Snapshot, Text, _LLM_NavEventOwnerTerminalRouteOwner,
		_LLM_NavEventOwnerTerminalRouteRecipes)
}

; The five 16-bit words of an output unit list, one unit per word group.
_TCRJ_Units(Canonical) {
	Text := ""
	Loop Canonical["count"] {
		Offset := (A_Index - 1) * 10
		Text .= Format("{1:X}/{2:X}/{3:X}/{4}{5}{6}{7} ", NumGet(Canonical["units"], Offset, "UShort"),
			NumGet(Canonical["units"], Offset + 2, "UShort"), NumGet(Canonical["units"], Offset + 4, "UShort"),
			NumGet(Canonical["units"], Offset + 6, "UChar"), NumGet(Canonical["units"], Offset + 7, "UChar"),
			NumGet(Canonical["units"], Offset + 8, "UChar"), NumGet(Canonical["units"], Offset + 9, "UChar"))
	}
	return Text
}

_TCRJ_CharacterRoute() {
	State := _LNTOC_State()
	Snapshot := LLM_NavEventOwner_PeekTerminalRoute(901, 0, State.Port)
	Plan := _TCRJ_Canonical(Snapshot)
	AssertEqual("a 2 0/0/61/1000 0/0/61/1100 ", Plan["text"] . " " . Plan["count"] . " " . _TCRJ_Units(Plan),
		"one key down and one key up of the character")
	Refuse := (Path, Value) => _TCRJ_Changed(Snapshot, Path, Value, () => _TCRJ_Canonical(Snapshot))
	Neutral := "Terminal output is outside the owned neutral subset."
	AssertEqual(Neutral, _TCRJ_Refusal(() => _TCRJ_Canonical(Snapshot, "acute")))
	AssertEqual(Neutral, _TCRJ_Refusal(() => _TCRJ_Canonical(Snapshot, 0)))
	for Row in [[["owner"], Snapshot["owner"] + 1], [["status"], 1], [["route"], 0], [["event"], 0], [["prefixes_before"], 1],
			[["prefixes_after"], 1], [["composition_before", "dead_key_id"], 1], [["composition_after", "dead_key_id"], 1],
			[["status"], "missing"], [["prefixes_before"], "missing"], [["prefixes_after"], "missing"]]
		AssertEqual(Neutral, Refuse(Row[1], Row[2]), ArrayJoin(Row[1], "."))
	Registration := "The terminal output registration identity is malformed."
	for Name in ["observed_generation", "observed_layout_id", "route_generation", "route_layout_id"]
		for Value in [0, -1, "1", "missing"]
			AssertEqual(Registration, Refuse([Name], Value), Name)
	AssertEqual("The terminal output recipe precedes no observed registration.", Refuse(["route_generation"], 2))
	Abi := "The terminal output event ABI is malformed."
	for Name in ["origin", "source_id", "key_up", "repeat", "vk", "scan"]
		for Value in ["0", "missing"]
			AssertEqual(Abi, Refuse(["event", Name], Value), Name)
	Provenance := "The terminal output event is outside its owned provenance."
	for Row in [["origin", 0], ["origin", 3], ["source_id", 0], ["key_up", -1], ["key_up", 2], ["repeat", -1], ["repeat", 2]]
		AssertEqual(Provenance, Refuse(["event", Row[1]], Row[2]), Row[1] . " " . Row[2])
	Snapshot["event"]["key_up"] := 1
	AssertEqual(Provenance, Refuse(["event", "repeat"], 1), "a released key does not repeat")
	Snapshot["event"]["key_up"] := 0
	for Row in [["origin", 1], ["origin", 2], ["repeat", 1], ["vk", 0x99]]
		AssertEqual("", Refuse(["event", Row[1]], Row[2]), "allowed: " . Row[1] . " " . Row[2])
	AssertEqual("The terminal output recipe is no longer retained.", Refuse(["route", "recipe_id"], 9999))
	Captured := "Terminal output changed its captured registration identity."
	AssertEqual(Captured, Refuse(["event", "scan"], 0x11), "another key than the route's")
	AssertEqual(Captured, Refuse(["route_layout_id"], Snapshot["route_layout_id"] + 1))
	AssertEqual("Terminal output changed its captured descriptor.", Refuse(["route", "route_id"], 18))
	Modifiers := "The terminal character changed its effective modifiers."
	AssertEqual(Modifiers, Refuse(["modifiers_lr_after"], 16))
	AssertEqual(Modifiers, Refuse(["modifiers_lr_before"], 16))
	Snapshot["event"]["key_up"] := 1
	Released := _TCRJ_Canonical(Snapshot)
	AssertEqual(" 0 0", Released["text"] . " " . Released["count"] . " " . Released["units"].Size, "a release types nothing")
	Snapshot["modifiers_lr_before"] := 16, Snapshot["modifiers_lr_after"] := 16
	AssertEqual("", _TCRJ_Refusal(() => _TCRJ_Canonical(Snapshot)), "whatever is held by then")
	Snapshot["modifiers_lr_after"] := 0
	AssertEqual(Modifiers, _TCRJ_Refusal(() => _TCRJ_Canonical(Snapshot)), "as long as it did not move")
}
Test("terminal output: a character route is refused by its first foreign field (terminal-output-refusals)",
	(*) => _LNTOC_WithState(_TCRJ_CharacterRoute))

; The recipe of a character under Shift: every modifier bit counts as its own kind.
_TCRJ_ModifierKinds() {
	global _LLM_NavEventOwnerTerminalRouteRecipes
	State := _LNTOC_State()
	Snapshot := LLM_NavEventOwner_PeekTerminalRoute(901, 0, State.Port)
	Shifted := 0
	for Id, Admission in _LLM_NavEventOwnerTerminalRouteRecipes
		if (Admission["route"]["kind"] <= 2 && Admission["route"]["code"] == 0x10 && Admission["route"]["required_modifiers"] == 4)
			Shifted := Admission
	AssertTrue(IsObject(Shifted), "the key has a shifted character")
	Snapshot["route"] := Shifted["route"].Clone()
	Accepted := ""
	Loop 8 {
		Bit := 1 << (A_Index - 1)
		Snapshot["modifiers_lr_before"] := Bit, Snapshot["modifiers_lr_after"] := Bit
		Accepted .= _TCRJ_Refusal(() => _TCRJ_Canonical(Snapshot)) == "" ? Bit . " " : ""
	}
	AssertEqual("16 32 ", Accepted, "either Shift, and no other modifier")
	Snapshot["modifiers_lr_before"] := 48, Snapshot["modifiers_lr_after"] := 48
	AssertEqual("A", _TCRJ_Canonical(Snapshot)["text"], "both together too")
	; The other kinds, on a route that requires each in turn.
	for Required, Expected in Map(1, "1 2 ", 2, "4 8 ", 8, "64 128 ") {
		Shifted["route"]["required_modifiers"] := Required, Snapshot["route"]["required_modifiers"] := Required
		Accepted := ""
		Loop 8 {
			Bit := 1 << (A_Index - 1)
			Snapshot["modifiers_lr_before"] := Bit, Snapshot["modifiers_lr_after"] := Bit
			Accepted .= _TCRJ_Refusal(() => _TCRJ_Canonical(Snapshot)) == "" ? Bit . " " : ""
		}
		AssertEqual(Expected, Accepted, "the left and right keys of kind " . Required)
	}
	Shifted["route"]["required_modifiers"] := 4
}
Test("terminal output: a character needs its own modifiers held (terminal-output-refusals)",
	(*) => _LNTOC_WithState(_TCRJ_ModifierKinds))

_TCRJ_NaturalModifiers() {
	global _LLM_NavEventOwnerTerminalRouteRecipes
	State := _LNTOC_State()
	Snapshot := LLM_NavEventOwner_PeekTerminalRoute(901, 0, State.Port)
	Expected := Map("2:1D", 1, "2:11D", 2, "2:38", 4, "2:138", 8, "2:2A", 16, "2:36", 32, "2:15B", 64, "2:15C", 128,
		"1:A2", 1, "1:A3", 2, "1:A4", 4, "1:A5", 8, "1:A0", 16, "1:A1", 32, "1:5B", 64, "1:5C", 128)
	Outside := "The terminal output modifier is outside its natural subset."
	Seen := 0
	for Id, Admission in _LLM_NavEventOwnerTerminalRouteRecipes {
		Route := Admission["route"]
		if (Route["kind"] != 4)
			continue
		Name := Route["axis"] . ":" . Format("{1:X}", Route["code"])
		Seen += 1
		AssertTrue(Expected.Has(Name), "a modifier key: " . Name)
		Bit := Expected[Name]
		Snapshot["route"] := Route.Clone()
		Snapshot["event"]["scan"] := Route["axis"] == 2 ? Route["code"] : 0
		Snapshot["event"]["vk"] := Route["axis"] == 1 ? Route["code"] : 0
		Snapshot["event"]["repeat"] := 0
		for Up in [0, 1] {
			Snapshot["event"]["key_up"] := Up
			Snapshot["modifiers_lr_before"] := Up ? Bit : 0, Snapshot["modifiers_lr_after"] := Up ? 0 : Bit
			Plan := _TCRJ_Canonical(Snapshot)
			AssertEqual(Format("{1:X}/{2:X}/0/2{3}00 ", Route["axis"] == 1 ? Route["code"] : 0,
				Route["axis"] == 2 ? Route["code"] : 0, Up), _TCRJ_Units(Plan), Name . " keeps its own edge")
			AssertEqual("", Plan["text"])
		}
		Snapshot["event"]["key_up"] := 0, Snapshot["event"]["repeat"] := 1
		Snapshot["modifiers_lr_before"] := 0, Snapshot["modifiers_lr_after"] := Bit
		AssertTrue(InStr(_TCRJ_Units(_TCRJ_Canonical(Snapshot)), "/0/2010 ") > 0, "a repeat stays one")
		Snapshot["modifiers_lr_before"] := Bit
		Held := _TCRJ_Canonical(Snapshot)
		AssertEqual("0 0", Held["count"] . " " . Held["units"].Size, "a modifier already held adds nothing")
		Snapshot["modifiers_lr_before"] := Bit ^ 255, Snapshot["modifiers_lr_after"] := Bit
		AssertEqual(1, _TCRJ_Canonical(Snapshot)["count"], "only its own bit is compared")
		Other := Bit == 1 ? 2 : 1
		Route["effective_modifiers_lr"] := Other, Snapshot["route"]["effective_modifiers_lr"] := Other
		AssertEqual(Outside, _TCRJ_Refusal(() => _TCRJ_Canonical(Snapshot)), Name . " cannot stand for another")
		Route["effective_modifiers_lr"] := Bit, Snapshot["route"]["effective_modifiers_lr"] := Bit
		Target := Route["axis"] == 1 ? "target_vk" : "target_scan"
		Saved := Route[Target]
		Route[Target] := 0x7F, Snapshot["route"][Target] := 0x7F
		AssertEqual(Outside, _TCRJ_Refusal(() => _TCRJ_Canonical(Snapshot)), Name . " sends itself")
		Route[Target] := Saved
		Captured := "Terminal output changed its captured registration identity."
		Snapshot["route"] := Route.Clone()
		Field := Route["axis"] == 1 ? "vk" : "scan"
		AssertEqual(Captured, _TCRJ_Changed(Snapshot, ["event", Field], 0x7E, () => _TCRJ_Canonical(Snapshot)))
	}
	AssertEqual(16, Seen, "eight modifiers, by position and by meaning")
	AssertEqual("The terminal output recipe is no longer retained.",
		_TCRJ_Changed(Snapshot, ["route", "recipe_id"], 9999, () => _TCRJ_Canonical(Snapshot)))
}
Test("terminal output: each modifier key keeps its own edge (terminal-output-refusals)",
	(*) => _LNTOC_WithState(_TCRJ_NaturalModifiers))

_TCRJ_ComposingRoutes() {
	State := _LNTOC_State()
	Snapshot := LLM_NavEventOwner_PeekTerminalRoute(901, 0, State.Port)
	global _LLM_NavEventOwnerTerminalRouteRecipes
	Admission := _LLM_NavEventOwnerTerminalRouteRecipes[Snapshot["route"]["recipe_id"]]
	Both(Name, Value) {
		Saved := Admission["route"][Name]
		Admission["route"][Name] := Value, Snapshot["route"][Name] := Value
		try return _TCRJ_Refusal(() => _TCRJ_Canonical(Snapshot))
		finally Admission["route"][Name] := Saved, Snapshot["route"][Name] := Saved
	}
	Composing := "A composing terminal route cannot authorize neutral output."
	for Name in ["required_prefixes", "required_dead_key_id", "next_dead_key_id"]
		AssertEqual(Composing, Both(Name, 1), Name)
	AssertEqual("The canonical KLE model is no longer owned.",
		_TCRJ_Changed(Admission, ["recipe"], 0, () => _TCRJ_Canonical(Snapshot)))
	AssertEqual("Terminal output changed its captured registration identity.",
		_TCRJ_Changed(Admission, ["generation"], 7, () => _TCRJ_Canonical(Snapshot)))
}
Test("terminal output: a route that composes names no output (terminal-output-refusals)",
	(*) => _LNTOC_WithState(_TCRJ_ComposingRoutes))
