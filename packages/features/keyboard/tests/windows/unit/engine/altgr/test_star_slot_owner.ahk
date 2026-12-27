; tests/unit/keyboard/engine/altgr/test_star_slot_owner.ahk

; ==============================================================================
; MODULE: Who Answers A Windows-Key Shortcut
; DESCRIPTION:
; Several owners may want Win + one physical key: a shortcut of the user, a
; feature, Win+★ and the layout. At each press the broker picks one, and none
; when the driver is paused, a capture holds the keyboard or the layout moved
; since the start. The owners are described by each case; no hotkey is bound.
; ==============================================================================

#Requires AutoHotkey v2.0





; ==================================
; ==================================
; ======= 1/ What is allowed =======
; ==================================
; ==================================

; [shortcuts on, paused, capture live, layer on, output on screen] -> master, paused, inhibited
_SSTO_Gates() => [
	[true, false, false, false, true, "1 0 0"],
	[false, false, false, false, true, "0 0 0"],
	[true, true, false, false, true, "1 1 0"],
	[true, false, true, false, true, "1 0 1"],
	[true, false, false, true, true, "1 0 1"],
	[true, false, false, false, false, "1 0 1"],
]

; The harness does not load the layout's emitter: its answer stands in for it.
_SSTO_Gate(Row) {
	global LayerEnabled, _EmitReachedScreen
	Layer := LayerEnabled, LayerEnabled := Row[4]
	Screen := IsSet(_EmitReachedScreen) ? _EmitReachedScreen : unset
	_EmitReachedScreen := () => Row[5]
	try Gates := _HUI_With([[IsCategoryGated, (Name) => Name == "Shortcuts" && Row[1]], [StarSlotPaused, () => Row[2]],
		[SIHO_HasActive, () => Row[3]]], _StarSlotAdmission)
	finally {
		LayerEnabled := Layer
		_EmitReachedScreen := IsSet(Screen) ? Screen : unset
	}
	AssertEqual(Row[6], Gates["master"] . " " . Gates["paused"] . " " . Gates["inhibited"])
}

_SSTO_EveryGate() {
	for Row in _SSTO_Gates()
		_SSTO_Gate(Row)
}
Test("★ key owner: shortcuts off, a pause, a capture and a layer each close their gate", _SSTO_EveryGate)

; The driver suspends itself for a moment while it starts: that is no pause.
_SSTO_Pause() {
	Paused(Boot) => _HUI_With([[BootHotkeyWindowHoldsSuspend, () => Boot]], StarSlotPaused)
	Was := A_IsSuspended
	try {
		Suspend(0)
		AssertEqual("0 0", Paused(false) . " " . Paused(true), "a running driver")
		Suspend(1)
		AssertEqual("1 0", Paused(false) . " " . Paused(true), "a paused one, and one that is starting")
	} finally Suspend(Was ? 1 : 0)
}
Test("★ key owner: the suspension of the start is not a pause", _SSTO_Pause)

_SSTO_ArmedActions() {
	Read() => _StarSlotArmedAction("meta_a") . " " . _StarSlotArmedAction("meta_b") . " " . _StarSlotArmedAction("meta_c")
	Text := _SSTS_WithSlots(Map("meta_a", "copy", "meta_b", "ask_ai"),
		() => _HUI_With([[AiActionBlocked, (Action) => Action == "ask_ai"]], Read))
	AssertEqual("copy none none", Text, "a set action, one of the AI while it is off, no action")
}
Test("★ key owner: an AI action is not armed while the AI is off", _SSTO_ArmedActions)





; ==========================================
; ==========================================
; ======= 2/ The user's own shortcut =======
; ==========================================
; ==========================================

; The keys the user's slots name: letter -> [axis, code, implied modifiers].
_SSTO_Letters() => Map("a", ["vk", 67, ""], "b", ["vk", 68, ""], "c", ["sc", 0x2E, ""], "d", ["vk", 67, ""],
	"e", ["vk", 67, "+"], "f", ["vk", 0x2E, ""], "g", ["sc", 67, ""], "h", ["sc", 0x30, ""])

_SSTO_Resolve(Letters, Letter) {
	if !Letters.Has(Letter)
		return false
	Row := Letters[Letter]
	return Map("axis", Row[1], "code", Row[2], "implicit_modifiers", Row[3])
}

; Which slot owns the key 0x2E, whose virtual key is 67; Assigned are the
; slots with an action, Written those the user's file holds.
_SSTO_Claim(Assigned, Written, Source := unset, Resolver := unset) {
	Slots := Map(), Present := Written
	for Slot in Assigned
		Slots[Slot] := "do_" . Slot
	if Written is Array {
		Present := Map()
		for Slot in Written
			Present[Slot] := "written"
	}
	Letters := _SSTO_Letters(), Used := IsSet(Resolver) ? Resolver : _SSTO_Resolve.Bind(Letters)
	Key := IsSet(Source) ? Source : Map("native_code", 0x2E)
	return _SSTS_WithSlots(Slots, () => _HUI_With([
		[HotkeyRegistrarNativeKeyResolverSnapshot, (Port) => (AssertEqual(77, Port["get_layout"].Call()), Used)],
		[KS_ScancodeToVk, (Scan, Hkl) => (AssertEqual("46 77", Scan . " " . Hkl), 67)],
		[_KeyboardSlotChord, (Slot) => Slot],
		[ChordParse, (Slot) => Map("ok", Slot != "meta_z", "key", Slot == "meta_z" ? "a" : SubStr(Slot, 6))]],
		() => _StarSlotExplicitClaim(Key, 77, Present)))
}

_SSTO_ClaimText(Claim) => Claim is Map ? Claim["slot"] . " " . Claim["action"] . " " . Claim["axis"] . " " . _HUI_Join(Claim["slots"]) : Claim

_SSTO_ClaimsOfTheUser() {
	AssertEqual("meta_a do_meta_a vk meta_a", _SSTO_ClaimText(_SSTO_Claim(["meta_a"], ["meta_a"])), "a shortcut on that letter")
	Three := ["meta_a", "meta_c", "meta_d"]
	AssertEqual("meta_c do_meta_c sc meta_a|meta_c|meta_d", _SSTO_ClaimText(_SSTO_Claim(Three, Three)),
		"a shortcut on the key itself comes before those on its letter")
	AssertEqual("meta_a do_meta_a vk meta_a|meta_d", _SSTO_ClaimText(_SSTO_Claim(["meta_a", "meta_d"], ["meta_a", "meta_d"])),
		"of two on its letter, the first")
	for Slot in ["ctrl_a", "meta_b", "meta_e", "meta_f", "meta_g", "meta_h", "meta_z", "meta_y"]
		AssertTrue(_SSTO_Claim([Slot], [Slot]) == 0, Slot . " is no shortcut of this key")
	AssertTrue(_SSTO_Claim([], ["meta_a"]) == 0, "a slot this version does not know")
	AssertTrue(_SSTO_Claim(["meta_a"], []) == 0, "a slot the user never wrote")
	AssertTrue(_SSTO_Claim(["meta_a"], ["meta_a"], 0) == 0, "no key types ★")
	AssertContains(_SSTA_Refusal(() => _SSTO_Claim(["meta_a"], ["meta_a"], , 0)), "source identity could not be resolved")
}
Test("★ key owner: only a shortcut the user wrote for that very key takes it", _SSTO_ClaimsOfTheUser)

_SSTO_ClaimsOfTheFileAtBoot() {
	global _IniCache
	Saved := _IniCache
	try {
		_IniCache := Map()
		AssertTrue(_SSTO_Claim(["meta_a"], 0) == 0, "a file without shortcuts")
		_IniCache := Map("shortcuts.keyboard", Map("meta_a", "copy"))
		AssertEqual("meta_a do_meta_a vk meta_a", _SSTO_ClaimText(_SSTO_Claim(["meta_a"], 0)), "the file read at the start")
	} finally _IniCache := Saved
}
Test("★ key owner: without newer slots, those of the file read at the start count", _SSTO_ClaimsOfTheFileAtBoot)

_SSTO_OwnsTheSlots(State) {
	Owns() => StarSlotOwnsOrdinarySlot("meta_a") . " " . StarSlotOwnsOrdinarySlot("meta_d") . " " . StarSlotOwnsOrdinarySlot("meta_e")
	AssertEqual("0 0 0", Owns(), "before the start")
	State["initialized"] := true
	AssertEqual("1 1 0", Owns())
	State["ordinary_claim"] := 0
	AssertEqual("0 0 0", Owns(), "nothing was taken")
}
Test("★ key owner: the slots the broker took are known once it started",
	_SSTA_With.Bind(Map("ordinary_claim", Map("slots", ["meta_a", "meta_d"])), _SSTO_OwnsTheSlots))





; ==========================================
; ==========================================
; ======= 3/ The layout of the start =======
; ==========================================
; ==========================================

_SSTO_Signature(Base, Digits, Layout, Id) {
	global Features, KLE_Id
	Saved := [Features, KLE_Id]
	Features := Map("layout", Map("ergopti_base", Base, "direct_access_digits", Digits, "emulated_layout", Layout)), KLE_Id := Id
	try return _StarSlotSourceSignature()
	finally Features := Saved[1], KLE_Id := Saved[2]
}

_SSTO_EverySettingCounts() {
	Seen := Map()
	for Row in [["a", "b", "c", "d"], ["ab", "", "c", "d"], ["a", "bc", "", "d"], ["a", "b", "cd", ""], ["b", "b", "c", "d"]]
		Seen[_SSTO_Signature(Row*)] := true
	AssertEqual(5, Seen.Count, "two different choices are never taken for the same")
	AssertEqual(_SSTO_Signature("a", "b", "c", "d"), _SSTO_Signature("a", "b", "c", "d"))
}
Test("★ key source: each layout setting is part of what the ★ key was read from", _SSTO_EverySettingCounts)

; Whether the layout is still the one of the start, on layout Hkl with signature
; Signature, when the key 0x2E is tap-hold Tap.
_SSTO_IsCurrent(Hkl, Signature, Tap := "", Active := true) => _HUI_With([
	[KS_ResolveKeyboardLayout, () => Hkl], [_StarSlotSourceSignature, () => Signature],
	[TapHoldResolveKeyIdFromVkSc, (Vk, Sc) => (AssertEqual("0 46", Vk . " " . Sc), Tap)],
	[TapHoldIsActive, (*) => Active]], _StarSlotSourceIsCurrent)

_SSTO_SourceStaysCurrent(State) {
	AssertTrue(_SSTO_IsCurrent(77, "azerty") == true, "nothing moved")
	AssertTrue(_SSTO_IsCurrent(78, "azerty") == false, "another layout in the window in front")
	AssertTrue(_SSTO_IsCurrent(77, "AZERTY") == false, "another layout setting")
	AssertTrue(_SSTO_IsCurrent(77, "azerty", "letter_c") == false, "a tap-hold now owns the ★ key")
	AssertTrue(_SSTO_IsCurrent(77, "azerty", "letter_c", false) == true, "that tap-hold is off")
	State["decision"] := Map("source", 0)
	AssertTrue(_SSTO_IsCurrent(77, "azerty", "letter_c") == true, "no key types ★: none can be taken")
	State["decision"] := 0
	AssertTrue(_SSTO_IsCurrent(77, "azerty", "letter_c") == true, "nothing was decided")
}
Test("★ key source: a changed layout, setting or tap-hold drops the ★ key",
	_SSTA_With.Bind(Map("hkl", 77, "source_signature", "azerty", "decision", Map("source", Map("native_code", 0x2E))),
		_SSTO_SourceStaysCurrent))

_SSTO_Delivery(Current) {
	Now := _HUI_With([[_StarSlotSourceIsCurrent, () => Current], [_StarSlotAdmission, () => Map("master", true, "paused", false)],
		[_StarSlotArmedAction, (Slot) => "do_" . Slot]], _StarSlotDeliveryState)
	Text := ""
	for Name in ["master", "paused", "source_generation", "configuration_generation", "action"]
		Text .= Now[Name] . " "
	return Text
}
_SSTO_DeliveryState(State) {
	AssertEqual("1 0 5 6 do_meta_star ", _SSTO_Delivery(true))
	AssertEqual("1 0 -1 6 do_meta_star ", _SSTO_Delivery(false), "a layout that moved is of no generation")
}
Test("★ key source: a press is checked against the layout and the slots of now",
	_SSTA_With.Bind(Map("source_generation", 5, "configuration_generation", 6), _SSTO_DeliveryState))
