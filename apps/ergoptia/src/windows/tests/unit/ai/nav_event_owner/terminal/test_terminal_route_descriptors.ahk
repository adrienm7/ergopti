; tests/unit/ai/nav_event_owner/terminal/test_terminal_route_descriptors.ahk

; ==============================================================================
; MODULE: Terminal Route Descriptors
; DESCRIPTION:
; Which typed route descriptors are admitted, how a registry of them is laid out
; for the native owner, and how one reads back.
; ==============================================================================

#Requires AutoHotkey v2.0





; ====================================
; ====================================
; ======= 1/ Typed field rules =======
; ====================================
; ====================================
_LNQD_TYPED() {
	return "The terminal route contains an invalid typed field."
}

_LNQD_IDENTITY() {
	return "The terminal route key identity is invalid."
}

_LNQD_AssertAdmitted(Route, Message) {
	AssertEqual("", _LNQF_Refusal(() => _LLM_NavEventOwnerTerminalRouteValidate(Route)), Message)
	AssertEqual(1, _LLM_NavEventOwnerTerminalRouteValidate(Route), Message)
}

_LNQD_AssertRefused(Expected, Route, Message) {
	_LNQF_AssertRefused(Expected, () => _LLM_NavEventOwnerTerminalRouteValidate(Route), Message)
}

_LNQD_DescriptorCase() {
	Route := _LLM_NavEventOwnerTerminalRouteDescriptor(9, 8, 1, 0x41, 4)
	AssertEqual(13, Route.Count, "a descriptor carries thirteen fields")
	for Name, Value in Map("recipe_id", 9, "route_id", 8, "axis", 1, "code", 0x41, "kind", 4,
			"required_prefixes", 0, "prefix_bit", 0, "required_dead_key_id", 0, "next_dead_key_id", 0,
			"target_vk", 0, "target_scan", 0, "required_modifiers", 0, "effective_modifiers_lr", 0)
		AssertEqual(Value, Route[Name], "default " . Name)
	Route := _LLM_NavEventOwnerTerminalRouteDescriptor(9, 8, 1, 0x41, 4, 3, 0x10, 0xA0, 0x2A)
	for Name, Value in Map("required_modifiers", 3, "effective_modifiers_lr", 0x10,
			"target_vk", 0xA0, "target_scan", 0x2A)
		AssertEqual(Value, Route[Name], "given " . Name)
}
Test("terminal route descriptor: unnamed fields are neutral", _LNQD_DescriptorCase)

; The largest admitted value of each field, on a route that may carry it.
_LNQD_FieldLimits() {
	Dead := ["kind", 3]
	return [["recipe_id", 0x7FFFFFFFFFFFFFFF, []], ["route_id", 0xFFFFFFFF, []],
		["required_prefixes", 0xFFFFFFFF, []], ["required_dead_key_id", 0xFFFFFFFF, Dead],
		["next_dead_key_id", 0xFFFFFFFF, Dead], ["code", 0x1FF, []], ["target_vk", 0xFF, []],
		["target_scan", 0x1FF, []], ["axis", 2, []], ["required_modifiers", 15, []],
		["effective_modifiers_lr", 255, ["kind", 4]]]
}

_LNQD_LimitCase() {
	for Row in _LNQD_FieldLimits() {
		Name := Row[1]
		Base := _LNQF_Route(Row[3]*)
		_LNQD_AssertAdmitted(_LNQF_Copy(Base, Name, Row[2]), Name . " at its limit")
		if Name != "recipe_id"
			_LNQD_AssertRefused(_LNQD_TYPED(), _LNQF_Copy(Base, Name, Row[2] + 1), Name . " above its limit")
	}
	_LNQD_AssertAdmitted(_LNQF_Route("kind", 5, "prefix_bit", 0x80000000), "the last prefix bit")
	_LNQD_AssertRefused(_LNQD_TYPED(), _LNQF_Route("kind", 5, "prefix_bit", 0x100000000), "a 33rd prefix bit")
	_LNQD_AssertRefused("The terminal prefix transform is invalid.",
		_LNQF_Route("kind", 5, "prefix_bit", 0xFFFFFFFF), "every prefix bit is a typed value")
	_LNQD_AssertRefused(_LNQD_TYPED(), _LNQF_Route("kind", 7), "a seventh kind")
}
Test("terminal route descriptor: each field stops at its native width", _LNQD_LimitCase)

_LNQD_TypeCase() {
	AssertTrue(_LNQF_Route().Has("kind") && _LNQF_Route().Has("recipe_id"), "the loop below reads a real route")
	for Name in _LNQF_Route() {
		_LNQD_AssertRefused(_LNQD_TYPED(), _LNQF_Without(_LNQF_Route(), Name), "without " . Name)
		_LNQD_AssertRefused(_LNQD_TYPED(), _LNQF_Route(Name, "1"), Name . " as text")
		_LNQD_AssertRefused(_LNQD_TYPED(), _LNQF_Route(Name, 1.0), Name . " as a float")
		_LNQD_AssertRefused(_LNQD_TYPED(), _LNQF_Route(Name, -1), "negative " . Name)
	}
	for Value in [0, "route", [1], {recipe_id: 1}]
		_LNQD_AssertRefused("A typed terminal route is required.", Value, "only a Map is a route")
}
Test("terminal route descriptor: every field is a present non-negative integer", _LNQD_TypeCase)





; =====================================
; =====================================
; ======= 2/ Key identity rules =======
; =====================================
; =====================================
_LNQD_IdentityCase() {
	for Name in ["recipe_id", "route_id", "code", "axis", "kind"]
		_LNQD_AssertRefused(_LNQD_IDENTITY(), _LNQF_Route(Name, 0), Name . " names nothing")
	_LNQD_AssertAdmitted(_LNQF_Route("axis", 1, "code", 255), "the last virtual key")
	_LNQD_AssertRefused(_LNQD_IDENTITY(), _LNQF_Route("axis", 1, "code", 256), "beyond the virtual keys")
	_LNQD_AssertAdmitted(_LNQF_Route("axis", 2, "code", 256), "an extended scan code")
	_LNQD_AssertAdmitted(_LNQF_Route("target_vk", 1), "a virtual key target")
	_LNQD_AssertAdmitted(_LNQF_Route("target_scan", 1), "a scan target")
	_LNQD_AssertRefused(_LNQD_IDENTITY(), _LNQF_Route("target_vk", 1, "target_scan", 1), "two targets")
	for Name in ["recipe_id", "route_id", "code", "axis", "kind"]
		_LNQD_AssertAdmitted(_LNQF_Route(Name, 1), "the first " . Name)
}
Test("terminal route descriptor: a route names one key and at most one target", _LNQD_IdentityCase)

_LNQD_DigitCase() {
	Refused := "The direct-digit source descriptor is invalid."
	for Code in [0x02, 0x03, 0x0B]
		_LNQD_AssertAdmitted(_LNQF_Route("kind", 6, "code", Code), "digit scan " . Code)
	for Code in [0x01, 0x0C]
		_LNQD_AssertRefused(Refused, _LNQF_Route("kind", 6, "code", Code), "scan outside the digit row " . Code)
	_LNQD_AssertRefused(Refused, _LNQF_Route("kind", 6, "code", 2, "axis", 1), "a digit is a scan code")
	for Name in ["target_vk", "target_scan", "required_modifiers", "required_prefixes", "prefix_bit",
			"effective_modifiers_lr", "required_dead_key_id", "next_dead_key_id"]
		_LNQD_AssertRefused(Refused, _LNQF_Route("kind", 6, "code", 2, Name, 1), "a digit carries no " . Name)
}
Test("terminal route descriptor: a direct digit is one bare number-row key", _LNQD_DigitCase)

_LNQD_TransformCase() {
	for Held in [["kind", 4, "effective_modifiers_lr", 1], ["kind", 5, "prefix_bit", 1]] {
		Base := _LNQF_Route(Held*)
		_LNQD_AssertAdmitted(Base, "a bare held transform of kind " . Held[2])
		for Name in ["required_modifiers", "required_prefixes", "required_dead_key_id", "next_dead_key_id"]
			_LNQD_AssertRefused("A held terminal transform cannot depend on a chord.",
				_LNQF_Copy(Base, Name, 1), "kind " . Held[2] . " with " . Name)
	}
	Modifier := "The terminal modifier transform is invalid."
	_LNQD_AssertRefused(Modifier, _LNQF_Route("kind", 4), "a held modifier changes modifiers")
	_LNQD_AssertRefused(Modifier, _LNQF_Route("kind", 4, "effective_modifiers_lr", 1, "prefix_bit", 1),
		"a held modifier is no prefix")
	Prefix := "The terminal prefix transform is invalid."
	_LNQD_AssertRefused(Prefix, _LNQF_Route("kind", 5), "a held prefix sets one bit")
	_LNQD_AssertRefused(Prefix, _LNQF_Route("kind", 5, "prefix_bit", 1, "effective_modifiers_lr", 1),
		"a held prefix is no modifier")
	for Bits in [3, 5, 6, 0xC0000000]
		_LNQD_AssertRefused(Prefix, _LNQF_Route("kind", 5, "prefix_bit", Bits), "several prefix bits " . Bits)
	for Bits in [2, 4, 0x80000000]
		_LNQD_AssertAdmitted(_LNQF_Route("kind", 5, "prefix_bit", Bits), "one prefix bit " . Bits)
}
Test("terminal route descriptor: a held transform depends on no chord", _LNQD_TransformCase)

_LNQD_CharacterCase() {
	Refused := "The terminal character transition is invalid."
	for Kind in [1, 2] {
		_LNQD_AssertAdmitted(_LNQF_Route("kind", Kind, "required_modifiers", 4, "required_prefixes", 3,
			"required_dead_key_id", 2, "next_dead_key_id", 1), "a character may depend on a chord")
		_LNQD_AssertAdmitted(_LNQF_Route("kind", Kind), "a character needs no dead key")
	}
	for Kind in [1, 2, 3]
		for Name in ["effective_modifiers_lr", "prefix_bit"]
			_LNQD_AssertRefused(Refused, _LNQF_Route("kind", Kind, "next_dead_key_id", 1, Name, 1),
				"kind " . Kind . " holds no " . Name)
	_LNQD_AssertRefused(Refused, _LNQF_Route("kind", 3), "a dead key enters or leaves a state")
	_LNQD_AssertAdmitted(_LNQF_Route("kind", 3, "next_dead_key_id", 1), "a dead key enters a state")
	_LNQD_AssertAdmitted(_LNQF_Route("kind", 3, "required_dead_key_id", 1), "a dead key leaves a state")
}
Test("terminal route descriptor: a character neither holds a modifier nor a prefix", _LNQD_CharacterCase)





; ==================================
; ==================================
; ======= 3/ Registry layout =======
; ==================================
; ==================================
; Every field of a route holds its own value, so a swapped or shifted one shows.
_LNQD_Distinct() {
	return Map("recipe_id", 0x1122334455667788, "route_id", 0xA1A2A3A4, "required_prefixes", 0xB1B2B3B4,
		"prefix_bit", 0, "required_dead_key_id", 0xC1C2C3C4, "next_dead_key_id", 0xD1D2D3D4,
		"code", 0x1AB, "target_vk", 0, "target_scan", 0x1CD, "axis", 2, "kind", 3,
		"required_modifiers", 9, "effective_modifiers_lr", 0)
}

; The forty bytes of a descriptor, as [field, offset, NumGet type].
_LNQD_Layout() {
	return [["recipe_id", 0, "UInt64"], ["route_id", 8, "UInt"], ["required_prefixes", 12, "UInt"],
		["prefix_bit", 16, "UInt"], ["required_dead_key_id", 20, "UInt"], ["next_dead_key_id", 24, "UInt"],
		["code", 28, "UShort"], ["target_vk", 30, "UShort"], ["target_scan", 32, "UShort"],
		["axis", 34, "UChar"], ["kind", 35, "UChar"], ["required_modifiers", 36, "UChar"],
		["effective_modifiers_lr", 37, "UChar"]]
}

_LNQD_BytesCase() {
	Routes := [_LNQD_Distinct(), _LNQF_Route("target_vk", 0xF3),
		_LNQF_Route("route_id", 6, "code", 0x20, "kind", 5, "prefix_bit", 0x40000000),
		_LNQF_Route("route_id", 7, "code", 0x21, "kind", 4, "effective_modifiers_lr", 0xE5)]
	Bytes := _LLM_NavEventOwnerTerminalRouteMarshal(Routes)
	AssertEqual(160, Bytes.Size, "forty bytes a descriptor")
	for Index, Route in Routes {
		for Field in _LNQD_Layout()
			AssertEqual(Route[Field[1]], NumGet(Bytes, (Index - 1) * 40 + Field[2], Field[3]),
				Field[1] . " of route " . Index)
		AssertEqual(0, NumGet(Bytes, (Index - 1) * 40 + 38, "UShort"), "the padding stays clear")
		Read := _LLM_NavEventOwnerTerminalRouteRead(Bytes, (Index - 1) * 40)
		AssertEqual(13, Read.Count)
		for Name, Value in Route
			AssertEqual(Value, Read[Name], Name . " reads back from route " . Index)
	}
	AssertEqual(0, _LLM_NavEventOwnerTerminalRouteMarshal([]).Size, "an empty registry has no bytes")
	NumPut("UChar", 0, Bytes, 34)
	_LNQF_AssertRefused(_LNQD_IDENTITY(), () => _LLM_NavEventOwnerTerminalRouteRead(Bytes, 0),
		"a descriptor read back is validated")
}
Test("terminal route registry: each field has its own bytes", _LNQD_BytesCase)

_LNQD_CompositionCase() {
	Bytes := Buffer(32, 0)
	NumPut("UInt64", 0x1112131415161718, "UInt64", 0x2122232425262728, "UInt", 0x31323334, Bytes, 8)
	Composition := _LLM_NavEventOwnerTerminalRouteComposition(Bytes, 8)
	AssertEqual(3, Composition.Count)
	AssertEqual(0x1112131415161718, Composition["generation"])
	AssertEqual(0x2122232425262728, Composition["layout_id"])
	AssertEqual(0x31323334, Composition["dead_key_id"])
}
Test("terminal route registry: a composition reads three fields", _LNQD_CompositionCase)





; =================================
; =================================
; ======= 4/ Registry rules =======
; =================================
; =================================
_LNQD_AssertRegistry(Expected, Routes, Message) {
	AssertEqual(Expected, _LNQF_Refusal(() => _LLM_NavEventOwnerTerminalRouteMarshal(Routes)), Message)
}

_LNQD_RegistryCase() {
	First := _LNQF_Route()
	Other(Changes*) => _LNQF_Copy(_LNQF_Route("route_id", 6), Changes*)
	for Value in [0, "x", Map(1, First)]
		_LNQD_AssertRegistry("A typed terminal route registry is required.", Value, "a registry is an Array")
	_LNQD_AssertRegistry("The terminal route registry repeats an identity.",
		[First, _LNQF_Route("code", 0x20)], "one identity, two keys")
	_LNQD_AssertRegistry("The terminal route registry repeats an event selector.",
		[First, Other("kind", 2, "recipe_id", 99, "next_dead_key_id", 4)], "one event, two routes")
	for Change in [["required_modifiers", 1], ["required_prefixes", 1], ["required_dead_key_id", 1],
			["code", 0x11], ["axis", 1]]
		_LNQD_AssertRegistry("", [First, Other(Change*)], "another event by its " . Change[1])
	Overlap := "The terminal route registry overlaps a held transform."
	Modifier := ["kind", 4, "effective_modifiers_lr", 1], Prefix := ["kind", 5, "prefix_bit", 1]
	for Held in [Modifier, Prefix] {
		_LNQD_AssertRegistry(Overlap, [_LNQF_Route(Held*), Other("required_modifiers", 1)], "held, then typed")
		_LNQD_AssertRegistry(Overlap, [_LNQF_Route("required_modifiers", 1), Other(Held*)], "typed, then held")
		_LNQD_AssertRegistry("", [_LNQF_Route(Held*), Other("code", 0x11)], "another key is free")
	}
	; The third route still meets the transform the first one registered.
	_LNQD_AssertRegistry(Overlap, [_LNQF_Route(Modifier*), Other("code", 0x11),
		_LNQF_Copy(Other("required_modifiers", 2), "route_id", 7)], "a family is remembered")
}
Test("terminal route registry: one identity, one selector, no held overlap", _LNQD_RegistryCase)

_LNQD_MissingEntryCase() {
	Missing := "The terminal route registry contains a missing entry."
	Hole := [_LNQF_Route(), _LNQF_Route("route_id", 6, "code", 0x20)]
	Hole.Delete(2)
	_LNQD_AssertRegistry(Missing, Hole, "a hole at the end")
	; An entry withdrawn between the admission of the registry and its marshalling.
	Asked := 0
	Shifting := [_LNQF_Route()]
	Shifting.DefineProp("Has", {Call: (*) => ++Asked == 1})
	_LNQD_AssertRegistry(Missing, Shifting, "an entry withdrawn while marshalling")
	AssertEqual(2, Asked, "the entry is checked on both passes")
	_LNQF_WhileReplaced(_LLM_NavEventOwnerNativeEnsureLoaded, (*) => 40,
		() => _LNQD_AssertRegistry("The original terminal route storage owner was withdrawn.",
			[_LNQF_Route()], "a foreign storage owner sizes nothing"))
}
Test("terminal route registry: a missing entry or storage owner refuses", _LNQD_MissingEntryCase)

_LNQD_NeighbourCase() {
	; Two selectors whose digits would read alike without what separates them.
	for Fields in [["code", "required_modifiers", 1, 14, 11, 4], ["required_modifiers", "required_prefixes", 1, 12, 11, 2],
			["required_prefixes", "required_dead_key_id", 1, 12, 11, 2]] {
		Routes := []
		Loop 2
			Routes.Push(_LNQF_Route("route_id", A_Index, "recipe_id", A_Index, Fields[1], Fields[A_Index * 2 + 1], Fields[2], Fields[A_Index * 2 + 2]))
		AssertEqual(80, _LLM_NavEventOwnerTerminalRouteMarshal(Routes).Size, Fields[1] . " beside " . Fields[2])
	}
}
Test("terminal route registry: two selectors never read as one", _LNQD_NeighbourCase)
