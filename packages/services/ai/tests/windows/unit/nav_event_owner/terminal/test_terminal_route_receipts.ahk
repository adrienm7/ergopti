; tests/unit/ai/nav_event_owner/terminal/test_terminal_route_receipts.ahk

; ==============================================================================
; MODULE: Terminal Route Receipts
; DESCRIPTION:
; Which native receipts of a queued terminal key are decoded, what each field
; becomes, and what the zero-based peek answers for every native status.
; ==============================================================================

#Requires AutoHotkey v2.0





; ===================================
; ===================================
; ======= 1/ Receipt identity =======
; ===================================
; ===================================
; A receipt that names no route, which every other field can then vary on.
_LNQR_Unrouted(Status := -1) {
	return _LNTR_Receipt(0, 0, 1, 2, 0, Status)
}

; ``Receipt`` with one value written at ``Offset``.
_LNQR_Put(Receipt, Type, Value, Offset) {
	NumPut(Type, Value, Receipt, Offset)
	return Receipt
}

_LNQR_AssertDecode(Expected, Receipt, Message, Token := 0) {
	AssertEqual(Expected, _LNQF_Refusal(() => _LLM_NavEventOwnerTerminalRouteDecode(Receipt, Token)), Message)
}

_LNQR_IdentityCase() {
	for Value in [0, "receipt", Map(), Buffer(183, 0), Buffer(185, 0), Buffer(168, 0)]
		_LNQR_AssertDecode("The terminal route receipt ABI size is invalid.", Value, "only 184 bytes are a receipt")
	Refused := "The terminal route receipt identity is invalid."
	for Row in [["UInt64", 0, 0, "no token"], ["Int64", -1, 0, "an overflowed token"],
			["UInt64", 0, 8, "no sequence"], ["Int64", -1, 8, "an overflowed sequence"],
			["Int", -11, 64, "a status below the refusals"], ["Int", 3, 64, "a status above the outcomes"]]
		_LNQR_AssertDecode(Refused, _LNQR_Put(_LNQR_Unrouted(), Row[1], Row[2], Row[3]), Row[4])
	_LNQR_AssertDecode(Refused, _LNQR_Unrouted(), "another capture's receipt", 902)
	_LNQR_AssertDecode("", _LNQR_Unrouted(), "the expected capture's receipt", 901)
	_LNQR_AssertDecode("", _LNQR_Unrouted(), "no expected capture")
	for Row in [["UInt64", 1, 0, "token"], ["UInt64", 1, 8, "sequence"]]
		_LNQR_AssertDecode("", _LNQR_Put(_LNQR_Unrouted(), Row[1], Row[2], Row[3]), "the first " . Row[4])
	for Status in [-10, -1, 1, 2]
		AssertEqual(Status, _LLM_NavEventOwnerTerminalRouteDecode(_LNQR_Unrouted(Status))["status"],
			"an unrouted status crosses unchanged")
}
Test("terminal route receipt: only a sized, numbered receipt of the capture decodes", _LNQR_IdentityCase)

_LNQR_EventCase() {
	Refused := "The terminal route event provenance is invalid."
	for Row in [["Int64", -1, 120, "timestamp"], ["Int64", -1, 128, "source"], ["UShort", 256, 136, "virtual key"],
			["UShort", 512, 138, "scan code"], ["UInt", 0, 136, "no key at all"], ["UChar", 0, 140, "no origin"],
			["UChar", 5, 140, "an unknown origin"], ["UChar", 2, 141, "key-up flag"], ["UChar", 2, 142, "repeat flag"],
			["UShort", 0x0101, 141, "a repeated release"]]
		_LNQR_AssertDecode(Refused, _LNQR_Put(_LNQR_Unrouted(), Row[1], Row[2], Row[3]), Row[4])
	for Row in [["UInt64", 0, 120], ["UInt64", 0, 128], ["UShort", 255, 136], ["UShort", 511, 138],
			["UShort", 0, 136], ["UShort", 0, 138], ["UChar", 1, 140], ["UChar", 4, 140],
			["UChar", 1, 141], ["UChar", 1, 142]]
		_LNQR_AssertDecode("", _LNQR_Put(_LNQR_Unrouted(), Row[1], Row[2], Row[3]),
			"value " . Row[2] . " at " . Row[3])
}
Test("terminal route receipt: an event has one real key and one direction", _LNQR_EventCase)





; ==================================
; ==================================
; ======= 2/ Receipt content =======
; ==================================
; ==================================
_LNQR_FieldCase() {
	Receipt := _LNQR_Unrouted(2)
	NumPut("UInt64", 21, "UInt64", 22, "UInt64", 23, "UInt64", 24, "UInt64", 25,
		"UInt64", 26, "UInt64", 27, "UInt", 28, "UInt", 29, Receipt, 0)
	NumPut("UChar", 30, "UChar", 31, Receipt, 68)
	NumPut("UInt64", 32, "UInt64", 33, "UInt", 34, Receipt, 72)
	NumPut("UInt64", 35, "UInt64", 36, "UInt", 37, Receipt, 96)
	NumPut("UInt64", 38, "UInt64", 39, "UShort", 40, "UShort", 41,
		"UChar", 3, "UChar", 0, "UChar", 1, Receipt, 120)
	Snapshot := _LLM_NavEventOwnerTerminalRouteDecode(Receipt, 21)
	for Name, Value in Map("token", 21, "sequence", 22, "owner", 23, "observed_generation", 24,
			"observed_layout_id", 25, "route_generation", 26, "route_layout_id", 27, "prefixes_before", 28,
			"prefixes_after", 29, "status", 2, "modifiers_lr_before", 30, "modifiers_lr_after", 31,
			"route", 0, "admission_stamp", 0, "metadata_only", 1, "cohort_complete", 0, "transformed_output_enabled", 0)
		AssertEqual(Value, Snapshot[Name], Name)
	AssertEqual(20, Snapshot.Count)
	_LNQR_AssertComposition(Snapshot["composition_before"], 32)
	_LNQR_AssertComposition(Snapshot["composition_after"], 35)
	for Name, Value in Map("timestamp", 38, "source_id", 39, "vk", 40, "scan", 41,
			"origin", 3, "key_up", 0, "repeat", 1)
		AssertEqual(Value, Snapshot["event"][Name], "event " . Name)
	AssertEqual(7, Snapshot["event"].Count)
}

_LNQR_AssertComposition(Composition, First) {
	AssertEqual(First, Composition["generation"])
	AssertEqual(First + 1, Composition["layout_id"])
	AssertEqual(First + 2, Composition["dead_key_id"])
}
Test("terminal route receipt: every native field keeps its own name", _LNQR_FieldCase)

_LNQR_RegistrationCase() {
	for Offset in [16, 24, 32, 40, 48]
		_LNQR_AssertDecode("The terminal route registration identity overflowed.",
			_LNQR_Put(_LNQR_Unrouted(), "Int64", -1, Offset), "an overflowed identity at " . Offset)
	for Offset in [16, 24, 32, 40, 48]
		_LNQR_AssertDecode("", _LNQR_Put(_LNQR_Unrouted(), "UInt64", 0, Offset),
			"an unrouted key may lack the identity at " . Offset)
	Refused := "The terminal route composition ownership is invalid."
	for Offset in [72, 96] {
		for Row in [[1, 0, 0], [0, 1, 0], [-1, 0, 0], [0, -1, 0], [0, 1, 1], [1, 0, 1], [-1, 1, 1], [1, -1, 1]]
			_LNQR_AssertDecode(Refused, _LNQR_Compose(Offset, Row), "composition " . Row[1] . "," . Row[2] . "," . Row[3])
		_LNQR_AssertDecode("", _LNQR_Compose(Offset, [1, 1, 1]), "an owned dead key")
		_LNQR_AssertDecode("", _LNQR_Compose(Offset, [0, 0, 0]), "no dead key")
	}
}

_LNQR_Compose(Offset, Row) {
	Receipt := _LNQR_Unrouted()
	NumPut("Int64", Row[1], "Int64", Row[2], "UInt", Row[3], Receipt, Offset)
	return Receipt
}
Test("terminal route receipt: a dead key belongs to one registered layout", _LNQR_RegistrationCase)

_LNQR_AdmissionCase() {
	Refused := "The terminal route admission ownership is invalid."
	for Row in [["UInt64", 0, 16, "no owner"], ["UInt64", 0, 40, "no route generation"],
			["UInt64", 0, 48, "no route layout"], ["UInt64", 0, 24, "a route from the future"],
			["UChar", 3, 140, "a foreign origin"], ["UChar", 4, 140, "a lower integrity"], ["Int", 1, 64, "an ignored key"]]
		_LNQR_AssertDecode(Refused, _LNQR_Put(_LNTR_Receipt(), Row[1], Row[2], Row[3]), Row[4])
	for Row in [["UInt64", 1, 16, "owner"], ["UChar", 2, 140, "own replay origin"], ["UInt64", 2, 24, "a later observer"],
			["UInt64", 1, 48, "the first layout"]]
		AssertEqual(17, _LLM_NavEventOwnerTerminalRouteDecode(_LNQR_Put(_LNTR_Receipt(), Row[1], Row[2], Row[3]))["route"]["recipe_id"],
			Row[4])
	_LNQR_AssertDecode("The terminal route key identity is invalid.",
		_LNTR_Receipt(0), "an admitted key names its recipe")
	Uncertain := _LNQR_Put(_LNTR_Receipt(17, 17, 1, 2, 0, 2), "UChar", 3, 140)
	AssertEqual(17, _LLM_NavEventOwnerTerminalRouteDecode(Uncertain)["route"]["recipe_id"],
		"an uncertain route keeps its evidence whatever its origin")
	_LNQR_AssertDecode(Refused, _LNQR_Put(_LNTR_Receipt(17, 17, 1, 2, 0, -4), "UInt64", 0, 16),
		"a refused route still names its owner")
	_LNQR_AssertDecode(Refused, _LNQR_Put(_LNTR_Receipt(0), "UInt64", 0, 16), "an admitted key has an owner")
}
Test("terminal route receipt: an admitted key names its owner, layout and recipe", _LNQR_AdmissionCase)

_LNQR_WithdrawnOwnerCase() {
	Receipt := _LNQR_Unrouted()
	_LNQF_WhileReplaced(_LLM_NavEventOwnerNativeEnsureLoaded, (*) => 7,
		() => _LNQR_AssertDecode("The original historical metadata owner was withdrawn.", Receipt, "no foreign stamp"))
	_LNQF_WhileReplaced(_LLM_NavEventOwnerNativeEnsureLoaded, (*) => Map("Next", "", "Output", "x"),
		() => _LNQF_AssertRefused("The original historical row owner was withdrawn.",
			() => LLM_NavEventOwner_StepTerminalRoute(Map(), "none"), "no foreign row"))
}
Test("terminal route receipt: a foreign loader neither stamps nor steps", _LNQR_WithdrawnOwnerCase)





; ==================================
; ==================================
; ======= 3/ Zero-based peek =======
; ==================================
; ==================================
_LNQR_PeekArgumentsCase() {
	State := {Status: 4, Calls: []}
	Port := Map("peek_terminal_route", _LNTR_Peek.Bind(State))
	for Row in [[0, 0], [-1, 0], ["901", 0], [901.0, 0], [901, -1], [901, "0"], [901, 0.0]]
		_LNQF_AssertRefused("A terminal route token and zero-based index are required.",
			LLM_NavEventOwner_PeekTerminalRoute.Bind(Row[1], Row[2], Port), "token " . Row[1] . " index " . Row[2])
	AssertEqual(0, State.Calls.Length, "no invalid request reaches the native queue")
	AssertEqual(0, LLM_NavEventOwner_PeekTerminalRoute(1, 0, Port), "the first token and index are valid")
	AssertEqual(1, State.Calls.Length)
	Lent := []
	LLM_NavEventOwner_PeekTerminalRoute(1, 0, Map("peek_terminal_route", (Token, Index, Receipt) => (Lent.Push(Receipt), 4)))
	Loop 184
		AssertEqual(0, NumGet(Lent[1], A_Index - 1, "UChar"), "the queue is lent a blank receipt, byte " . A_Index)
}
Test("terminal route peek: a positive token and a zero-based index", _LNQR_PeekArgumentsCase)

_LNQR_PeekStatusCase() {
	State := {Status: 0, Calls: []}
	Port := Map("peek_terminal_route", _LNTR_Peek.Bind(State))
	AssertEqual(901, LLM_NavEventOwner_PeekTerminalRoute(901, 0, Port)["token"])
	_LNQF_AssertRefused("The terminal route receipt identity is invalid.",
		() => LLM_NavEventOwner_PeekTerminalRoute(902, 0, Port), "a receipt of another capture")
	for Status in [4, 8] {
		State.Status := Status
		AssertEqual(0, LLM_NavEventOwner_PeekTerminalRoute(901, 0, Port), "an empty queue answers nothing")
	}
	for Status in [1, 3, 5, 7, 9] {
		State.Status := Status
		_LNQF_AssertRefused("Terminal route metadata peek failed with status " . Status,
			() => LLM_NavEventOwner_PeekTerminalRoute(901, 0, Port))
	}
	for Status in ["0", 0.0, "", Map()] {
		State.Status := Status
		_LNQF_AssertRefused("Terminal route peek returned a malformed ACK.",
			() => LLM_NavEventOwner_PeekTerminalRoute(901, 0, Port))
	}
}
Test("terminal route peek: each native status has one outcome", _LNQR_PeekStatusCase)

; Without a port the peek is the native call, which fills the caller's buffer.
_LNQR_PeekNativeCase() {
	State := {Status: 8, Write: (Args) => NumPut("UInt", 0xCAFE, Args[3], 180)}
	_LNQF_WithExport("ErgoptiNav_PeekTerminalRoute", 3, State, Peek)
	Peek(Asked) {
		AssertEqual(0, LLM_NavEventOwner_PeekTerminalRoute(901, 6, Map()), "a native empty queue answers nothing")
		AssertEqual(901, State.Calls[1][1], "the token crosses first")
		AssertEqual(6, State.Calls[1][2] & 0xFFFFFFFF, "the index crosses second")
		State.Status := -4
		Receipt := Buffer(184, 0)
		AssertEqual(-4, _LLM_NavEventOwnerNativePeekTerminalRoute(902, 7, Receipt), "a status is signed")
		AssertEqual(0xCAFE, NumGet(Receipt, 180, "UInt"), "the native side writes the whole receipt")
		AssertEqual(2, Asked.Length)
	}
}
Test("terminal route peek: the native call fills the caller's buffer", _LNQR_PeekNativeCase)

_LNQR_SmallRecipeCase() {
	for Recipe in [1, 0x100, 0x10000] {
		Snapshot := _LLM_NavEventOwnerTerminalRouteDecode(_LNTR_Receipt(Recipe, 0x100, 1, 2, 0, 2))
		AssertTrue(Snapshot["route"] is Map, "a recipe is a recipe whatever its bytes")
		AssertEqual(Recipe, Snapshot["route"]["recipe_id"])
	}
}
Test("terminal route receipt: a refused press still names its recipe", _LNQR_SmallRecipeCase)
