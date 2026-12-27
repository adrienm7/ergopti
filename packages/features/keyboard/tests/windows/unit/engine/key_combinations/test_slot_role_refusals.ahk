; packages/features/keyboard/tests/windows/unit/engine/key_combinations/test_slot_role_refusals.ahk

; ==============================================================================
; MODULE: Neutral Slot Refusals
; DESCRIPTION:
; Why a slot id is refused, and which Windows chords have no slot. The shared
; corpus says which ids are refused; the reason is what the log shows a user
; whose config.toml holds a mistyped slot, so each malformed shape must get the
; reason of its own mistake, and a chord with no exact slot must never be named
; by the nearest one.
; ==============================================================================

#Requires AutoHotkey v2.0

_SRRF_EachMistakeHasItsReason() {
	for Row in [
		[5, "not a string"],
		["", "not a string"],
		["primary__a", "empty token"],
		["_a", "empty token"],
		["_primary_a", "empty token"],
		["primary_", "empty token"],
		["p_x", "unknown role p"],
		["ctrl_a", "unknown role ctrl"],
		["Primary_a", "unknown role Primary"],
		["shift_primary_a", "role out of order or repeated: primary"],
		["primary_primary_a", "role out of order or repeated: primary"],
		["primary_shift", "no key after the roles"],
		["alt", "no key after the roles"],
		["a", "no modifier: a bare key is never a shortcut slot"],
	] {
		Parsed := SlotRoleParse(Row[1])
		AssertFalse(Parsed.Has("roles"), "'" . Row[1] . "' is no slot")
		AssertEqual(Row[2], Parsed["reason"], "'" . Row[1] . "'")
		AssertEqual(Row[2], SlotRoleNative(Row[1])["reason"], "'" . Row[1] . "' as a chord")
	}
	AssertEqual(SlotRolesData()["absent_reason"]["secondary"], SlotRoleNative("secondary_a")["reason"],
		"a role this keyboard lacks says why")
}
Test("neutral slots: each malformed id is refused with the reason of its own mistake", _SRRF_EachMistakeHasItsReason)

_SRRF_ChordWithoutASlotHasNone() {
	for Row in [
		[["ctrl", "hyper"], "g", "a foreign modifier beside a known one"],
		[["ctrl", "ctrl"], "g", "a repeated modifier"],
		[["ctrl", "ctrl", "shift"], "g", "a repeated modifier beside another"],
		[["ctrl"], 5, "a key that is a number"],
		[["ctrl"], "", "no key"],
		[["ctrl"], "shift_v", "a key that is itself a slot"],
		[["ctrl"], "alt", "a role in the place of the key"],
		[[], "a", "no modifier"],
	]
		AssertEqual("", SlotRoleFromNative(Row[1], Row[2]), Row[3] . " has no slot")
	AssertEqual("primary_mutated", SlotRoleFromNative(["ctrl"], "mutated"), "any other key id is kept as it is")
	AssertEqual("primary_shift_g", SlotRoleFromNative(["shift", "ctrl"], "g"), "in whatever order the modifiers come")
}
Test("neutral slots: a chord with no exact slot is given none", _SRRF_ChordWithoutASlotHasNone)

_SRRF_ChordKeySpelling() {
	AssertEqual("return", SlotRoleChordKey("enter"), "the catalogue spells its own keys")
	AssertEqual("sc03a", SlotRoleChordKey("capslock"))
	AssertEqual("SC03A", SlotRoleChordKey("SC03A"), "a physical key outside the catalogue is its own chord key")
}
Test("neutral slots: a key outside the catalogue keeps its own spelling", _SRRF_ChordKeySpelling)
