; tests/unit/core/ui/windows/terminal_output/test_attempt_and_packet_refusals.ahk

; ==============================================================================
; MODULE: Terminal Output Attempt and Packet Refusal Tests
; DESCRIPTION:
; The attempts, native packets and previews of a terminal output: each field
; changed alone, with the exact refusal it gets before any key is sent. Nothing
; is emitted.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include %A_LineFile%\..\refusal_helpers.ahk





; ==============================================
; ==============================================
; ======= 1/ Attempts and native packets =======
; ==============================================
; ==============================================

_TCRJ_Begun() {
	World := _TCRJ_Planned()
	World.Attempt := LLM_NavEventOwner_BeginTerminalOutputAttempt(World.Handle)
	return World
}

_TCRJ_AttemptFields() {
	World := _TCRJ_Begun(), Attempt := World.Attempt, Record := World.Record
	Check := () => _LLM_TerminalOutputValidateAttempt(Record, Attempt)
	AssertEqual("", _TCRJ_Refusal(Check))
	Required := "An owned output attempt receipt is required."
	AssertEqual(Required, _TCRJ_Refusal(() => _LLM_TerminalOutputValidateAttempt(Record, 0)))
	for Value in [0, "missing"]
		AssertEqual(Required, _TCRJ_Changed(Attempt, ["units"], Value, Check))
	for Name in ["owner", "token", "sequence", "plan_id", "attempt_id"]
		for Value in [Attempt[Name] + 1, String(Attempt[Name]), "missing"]
			AssertEqual("The output attempt changed its immutable identity.", _TCRJ_Changed(Attempt, [Name], Value, Check), Name)
	Suffix := "The output attempt has an invalid suffix or delivery guard."
	for Row in [["unit_count", 3], ["unit_count", "4"], ["delivery_enabled", 1],
			["delivery_enabled", "0"], ["cohort_complete", 1], ["cohort_complete", "0"], ["units", []]]
		AssertEqual(Suffix, _TCRJ_Changed(Attempt, [Row[1]], Row[2], Check), Row[1])
	AssertEqual("The output attempt contains an invalid unit.", _TCRJ_Changed(Attempt, ["units", 2], 5, Check))
	for Index in [1, 4]
		for Name in ["vk", "scan", "utf16", "kind", "key_up", "repeat", "reserved"]
			for Value in [Attempt["units"][Index][Name] + 1, String(Attempt["units"][Index][Name]), "missing"]
				AssertEqual("The caller changed an immutable output unit.",
					_TCRJ_Changed(Attempt, ["units", Index, Name], Value, Check), Index . " " . Name)
}
Test("terminal output: an attempt changed in any field is refused (terminal-output-refusals)",
	(*) => _LNTOC_WithState(_TCRJ_AttemptFields))

; One canonical unit: virtual key, scan code, character, kind and key-up flag.
_TCRJ_Unit(Vk, Scan, Unit, Kind, Up) {
	Canonical := Buffer(10, 0)
	NumPut("UShort", Vk, "UShort", Scan, "UShort", Unit, "UChar", Kind, "UChar", Up, Canonical)
	return Map("canonical", Canonical, "accepted", 0, "attempt_count", 1)
}

_TCRJ_PacketFlags() {
	Packet := Buffer(40, 0)
	Accepts(Record, Vk, Code, Flags) {
		NumPut("UInt", 1, Packet, 0)
		NumPut("UShort", Vk, "UShort", Code, "UInt", Flags, Packet, 8)
		NumPut("UInt64", 0x4552475054524D31, Packet, 24)
		return _TCRJ_Refusal(() => _LLM_TerminalOutputValidateNativePackets(Packet, Record)) == ""
	}
	for Row in [
		[_TCRJ_Unit(0, 0, 0xE9, 1, 0), 0, 0xE9, 4, "a character pressed"],
		[_TCRJ_Unit(0, 0, 0xE9, 1, 1), 0, 0xE9, 6, "a character released"],
		[_TCRJ_Unit(0xA0, 0, 0, 2, 0), 0xA0, 0, 0, "a key by its meaning"],
		[_TCRJ_Unit(0xA0, 0, 0, 2, 1), 0xA0, 0, 2, "released"],
		[_TCRJ_Unit(0, 0x2A, 0, 2, 0), 0, 0x2A, 8, "a key by its position"],
		[_TCRJ_Unit(0, 0x2A, 0, 2, 1), 0, 0x2A, 10, "released"],
		[_TCRJ_Unit(0, 0x11D, 0, 2, 0), 0, 0x1D, 9, "an extended key"],
		[_TCRJ_Unit(0, 0x11D, 0, 2, 1), 0, 0x1D, 11, "released"]
	] {
		AssertTrue(Accepts(Row[1], Row[2], Row[3], Row[4]), Row[5])
		Loop 5
			AssertFalse(Accepts(Row[1], Row[2], Row[3], Row[4] ^ (1 << (A_Index - 1))), Row[5] . " has no other flag")
		AssertFalse(Accepts(Row[1], Row[2] + 1, Row[3], Row[4]))
		AssertFalse(Accepts(Row[1], Row[2], Row[3] + 1, Row[4]))
	}
}
Test("terminal output: a packet says exactly its key (terminal-output-refusals)", _TCRJ_PacketFlags)

_TCRJ_PacketFields() {
	global _LLM_NavEventOwnerTerminalRouteOwner, _LLM_TerminalOutputUnknown
	World := _TCRJ_Begun(), Handle := World.Handle, Record := World.Record
	Receipt := LLM_NavEventOwner_SerializeTerminalOutputAttempt(Handle, World.Attempt)
	AssertEqual("4 40 160 0 0", Receipt["unit_count"] . " " . Receipt["packet_size"] . " " . Receipt["packets"].Size . " "
		. Receipt["delivery_enabled"] . " " . Receipt["cohort_complete"])
	AssertEqual(0, LLM_NavEventOwner_SerializeTerminalOutputAttempt(Handle, World.Attempt), "one copy per attempt")
	Check := () => (Record["unknown"] := false, LLM_NavEventOwner_ValidateTerminalOutputPackets(Handle, Receipt))
	AssertEqual("", _TCRJ_Refusal(Check))
	for Name in ["owner", "token", "sequence", "plan_id", "attempt_id"]
		for Value in [Receipt[Name] + 1, String(Receipt[Name]), "missing"]
			AssertEqual("The public packet receipt changed its owned identity.", _TCRJ_Changed(Receipt, [Name], Value, Check), Name)
	Bounds := "The public packet buffer changed its exact bounds or delivery guards."
	for Row in [["unit_count", 3], ["unit_count", "4"], ["packet_size", 39], ["packet_size", "40"],
			["delivery_enabled", 1], ["delivery_enabled", "0"], ["cohort_complete", 1], ["cohort_complete", "0"],
			["packets", Buffer(160, 0)], ["packets", "missing"]]
		AssertEqual(Bounds, _TCRJ_Changed(Receipt, [Row[1]], Row[2], Check), Row[1])
	AssertEqual(Bounds, _TCRJ_Changed(Record, ["packet_byte_count"], 159, Check))
	AssertTrue(Record["unknown"], "a refused receipt leaves its record uncertain")
	Uncertain := "The packet receipt is foreign, stale or uncertain."
	AssertEqual(Uncertain, _TCRJ_Changed(Record, ["pending"], false, Check))
	AssertEqual(Uncertain, _TCRJ_Refusal(() => (Record["unknown"] := false,
		LLM_NavEventOwner_ValidateTerminalOutputPackets(Handle, Receipt.Clone()))))
	Record["unknown"] := true
	AssertEqual(Uncertain, _TCRJ_Refusal(() => LLM_NavEventOwner_ValidateTerminalOutputPackets(Handle, Receipt)))
	Record["unknown"] := false
	AssertEqual("The packet copy has no retained terminal owner.",
		_TCRJ_Refusal(() => LLM_NavEventOwner_ValidateTerminalOutputPackets(Handle.Clone(), Receipt)))
	SavedOwner := _LLM_NavEventOwnerTerminalRouteOwner
	_LLM_NavEventOwnerTerminalRouteOwner := SavedOwner + 1
	try AssertEqual(Uncertain, _TCRJ_Refusal(Check), "another session's owner")
	finally _LLM_NavEventOwnerTerminalRouteOwner := SavedOwner
	for Offset in [0, 159] {
		NumPut("UChar", NumGet(Receipt["packets"], Offset, "UChar") ^ 1, Receipt["packets"], Offset)
		AssertEqual("The caller changed an immutable native packet byte.", _TCRJ_Refusal(Check))
		NumPut("UChar", NumGet(Receipt["packets"], Offset, "UChar") ^ 1, Receipt["packets"], Offset)
	}
	AssertEqual("", _TCRJ_Refusal(Check), "put back, it is itself again")
}
Test("terminal output: a packet copy changed in any field is refused (terminal-output-refusals)",
	(*) => _LNTOC_WithState(_TCRJ_PacketFields))

_TCRJ_CopyIdentity() {
	global _LLM_NavEventOwnerTerminalRouteOwner
	World := _TCRJ_Begun(), Handle := World.Handle, Record := World.Record, Attempt := World.Attempt
	Authority := _LLM_TerminalOutputCaptureAuthority(Handle, Record)
	Key := _LLM_TerminalOutputKey(Record)
	Record["busy"] := true
	Check := (Bytes := 160, Used := Key) => _TCRJ_Refusal(() =>
		_LLM_TerminalOutputValidateCopyIdentity(Handle, Record, Attempt, Used, Bytes, Authority))
	Changed := "The copy observer changed retained native attempt custody."
	AssertEqual("", Check())
	AssertEqual(Changed, Check(159))
	AssertEqual(Changed, Check(160, Buffer(23, 0)))
	for Index, Offset in [0, 8, 16] {
		Other := _LLM_TerminalOutputKey(Record)
		NumPut("UInt64", 5555, Other, Offset)
		AssertEqual(Changed, Check(160, Other), "field " . Index . " of the key")
	}
	for Row in [["unknown", true], ["pending", false], ["busy", false], ["owned_attempt", Attempt.Clone()]]
		AssertEqual(Changed, _TCRJ_Changed(Record, [Row[1]], Row[2],
			() => _LLM_TerminalOutputValidateCopyIdentity(Handle, Record, Attempt, Key, 160, Authority)), Row[1])
	Destination := Buffer(160, 0), Source := Buffer(200, 6), Steps := []
	Record["port"]["observe_terminal_output_packet_copy"] := (Stage, *) => Steps.Push(Stage . NumGet(Destination, 159, "UChar"))
	Copy := (To, From, Size) => _TCRJ_Refusal(() => _LLM_TerminalOutputCopyPacketBytes(To, From, Record, "owned", 160, Size,
		Handle, Attempt, Key, Authority))
	AssertEqual("", Copy(Destination, Source, 200))
	AssertEqual("before_owned0,after_owned6", ArrayJoin(Steps, ","), "every byte is copied between the two observations")
	Sizes := "The retained packet copy buffers changed before copying."
	AssertEqual(Sizes, Copy(Buffer(161), Source, 200))
	AssertEqual(Sizes, Copy(Destination, Source, 199))
	AssertEqual(Sizes, Copy(Destination, "text", 200))
	Record["port"].Delete("observe_terminal_output_packet_copy")
	Record["busy"] := false
}
Test("terminal output: a packet is copied only for its own attempt (terminal-output-refusals)",
	(*) => _LNTOC_WithState(_TCRJ_CopyIdentity))





; ==============================
; ==============================
; ======= 2/ The preview =======
; ==============================
; ==============================

; A well-formed preview of the text "a" and its three buffers.
_TCRJ_Preview() {
	World := { Summary: Buffer(48, 0), Units: Buffer(20480, 0), Text: Buffer(4, 0), Length: 1,
		Snapshot: Map("owner", 5, "token", 901, "sequence", 3) }
	NumPut("UShort", 0x61, World.Text)
	NumPut("UInt64", 5, "UInt64", 901, "UInt64", 3, "UInt64", 7, "UInt", 2, "UInt", 0, "Int", 1, World.Summary)
	for Index in [0, 1]
		NumPut("UShort", 0x61, "UChar", 1, "UChar", Index, World.Units, Index * 10 + 4)
	return World
}
_TCRJ_Decode(World) => _LLM_NavEventOwnerTerminalOutputDecode(World.Summary, World.Units, World.Text, World.Length, World.Snapshot)

_TCRJ_PreviewFields() {
	Preview := _TCRJ_Decode(_TCRJ_Preview())
	AssertEqual("5 901 3 7 2 1 0 0 0", Preview["owner"] . " " . Preview["token"] . " " . Preview["sequence"] . " "
		. Preview["plan_id"] . " " . Preview["unit_count"] . " " . Preview["planner_status"] . " " . Preview["dispatchable"] . " "
		. Preview["delivery_enabled"] . " " . Preview["cohort_complete"])
	AssertEqual("1 97 1 0", Preview["units"][2]["kind"] . " " . Preview["units"][2]["utf16"] . " " . Preview["units"][2]["key_up"]
		. " " . Preview["units"][2]["repeat"])
	Abi := "The terminal output preview ABI is invalid."
	for Name, Value in Map("Summary", Buffer(47), "Units", Buffer(20479), "Text", Buffer(3), "Length", 2, "Snapshot", 0) {
		World := _TCRJ_Preview()
		World.%Name% := Value
		AssertEqual(Abi, _TCRJ_Refusal(_TCRJ_Decode.Bind(World)), Name)
	}
	for Length in [-1, 1025, "1"] {
		World := _TCRJ_Preview()
		World.Length := Length, World.Text := Buffer(Max(0, (Integer(Length) + 1) * 2), 0)
		AssertEqual(Abi, _TCRJ_Refusal(_TCRJ_Decode.Bind(World)), "length " . Length)
	}
	Guard := "The terminal output preview ownership or guard is invalid."
	for Row in [["UInt64", 6, 0], ["UInt64", 902, 8], ["UInt64", 4, 16], ["UInt64", 0, 24], ["UInt", 1, 32], ["UInt", 1, 36],
			["Int", 0, 40], ["Int", 2, 40], ["UChar", 1, 44], ["UChar", 1, 45], ["UChar", 1, 46], ["UChar", 1, 47]] {
		World := _TCRJ_Preview()
		NumPut(Row[1], Row[2], World.Summary, Row[3])
		AssertEqual(Guard, _TCRJ_Refusal(_TCRJ_Decode.Bind(World)), "summary byte " . Row[3])
	}
	for Index, Name in ["owner", "token", "sequence"] {
		World := _TCRJ_Preview()
		World.Snapshot[Name] := 0
		NumPut("UInt64", 0, World.Summary, (Index - 1) * 8)
		AssertEqual(Guard, _TCRJ_Refusal(_TCRJ_Decode.Bind(World)), "a zero " . Name . " owns nothing")
	}
	for Unit in [0, 1]
		for Offset in [0, 2, 4, 6, 7, 8, 9] {
			World := _TCRJ_Preview()
			Position := Unit * 10 + Offset
			NumPut("UChar", NumGet(World.Units, Position, "UChar") ^ 1, World.Units, Position)
			AssertEqual("The preview differs from its canonical UTF-16 recipe.", _TCRJ_Refusal(_TCRJ_Decode.Bind(World)),
				"unit byte " . Position)
		}
	Empty := _TCRJ_Preview()
	Empty.Length := 0, Empty.Text := Buffer(2, 0), NumPut("UInt", 0, Empty.Summary, 32)
	AssertEqual(0, _TCRJ_Decode(Empty)["units"].Length, "a key that types nothing previews nothing")
	Long := _TCRJ_Preview()
	Long.Length := 1024, Long.Text := Buffer(2050, 0), NumPut("UInt", 2048, Long.Summary, 32)
	Loop 2048
		NumPut("UShort", 0, "UChar", 1, "UChar", Mod(A_Index - 1, 2), Long.Units, (A_Index - 1) * 10 + 4)
	AssertEqual(2048, _TCRJ_Decode(Long)["units"].Length, "the longest text is previewed whole")
}
Test("terminal output: a preview changed in any field is refused (terminal-output-refusals)", _TCRJ_PreviewFields)
