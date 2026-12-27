; tests/unit/shortcuts/engine/test_physical_owner_rules.ahk

; ==============================================================================
; MODULE: Physical Shortcut Collision and Delivery Owners
; DESCRIPTION:
; What the collision owner reads before a physical slot is saved (the other
; slots, the rows, the live driver) and what the delivery owner binds, follows
; and refuses (shortcuts/engine/physical_delivery.ahk). Hotkeys, registrar and
; key states are recorded stand-ins unless a case names the live default.
; ==============================================================================

#Requires AutoHotkey v2.0

_POR_Ports(Changes := unset) {
	Ports := Map("assignments", () => Map(), "tap_keys", () => [], "registrar", () => [],
		"probe", (*) => false)
	if IsSet(Changes) {
		for Key, Value in Changes
			Ports[Key] := Value
	}
	return Ports
}

_POR_Row(Slot, Action := "copy", Section := unset) {
	return { Section: IsSet(Section) ? Section : ConfigKey.SHORTCUTS_KEYBOARD, Key: Slot, Value: Action }
}

_POR_Delete(Slot, Flag := true) {
	return { Section: ConfigKey.SHORTCUTS_KEYBOARD, Key: Slot, Value: "copy", Delete: Flag }
}

_POR_Call(Rows, Changes := unset) {
	return PhysicalShortcutCollisions(_POR_Ports(Changes?)).Call(Rows)
}

; Runs a body with a captured log and an empty delivery owner, both restored.
_POR_Run(Body) {
	global _LOGGER_TEST_SINK
	Saved := _LOGGER_TEST_SINK, Handles := PhysicalShortcutDelivery.Handles
	Lines := []
	try {
		PhysicalShortcutDelivery.Handles := Map()
		LoggerSetTestSink((Line) => Lines.Push(Line))
		Body.Call(Lines)
	} finally {
		_LOGGER_TEST_SINK := Saved
		PhysicalShortcutDelivery.Handles := Handles
	}
}

_POR_Logged(Lines, Fragment) {
	for Line in Lines {
		if InStr(Line, Fragment)
			return true
	}
	return false
}

_POR_Rows(*) {
	AssertEqual("unavailable", _POR_Call([]), "nothing to check")
	AssertEqual("unavailable", _POR_Call([_POR_Row("physical_ctrl_KeyQ", "copy", "shortcuts.script")]),
		"another section is not a physical slot")
	AssertEqual("unavailable", _POR_Call([_POR_Row("meta_c")]), "an ordinary slot is not checked here")
	AssertEqual("unavailable", _POR_Call([_POR_Delete("physical_ctrl_KeyQ")]), "a deletion asks for no key")
	AssertEqual(true, _POR_Call([_POR_Delete("physical_ctrl_KeyQ", false)]), "Delete false is a plain row")
	AssertEqual(true, _POR_Call([_POR_Row("meta_c"), _POR_Row("physical_ctrl_KeyQ")]),
		"the rows after a foreign one are read")
	AssertEqual(true, _POR_Call([_POR_Delete("physical_ctrl_KeyA"), _POR_Row("physical_ctrl_KeyQ")]))
	AssertEqual("source_changed", _POR_Call([_POR_Row("physical_ctrl_Nope")]), "a key the registry lost")
	AssertEqual("source_changed",
		_POR_Call([_POR_Row("physical_ctrl_Nope"), _POR_Row("physical_ctrl_Nope", "none")]))
	AssertEqual(true, _POR_Call([_POR_Row("physical_ctrl_KeyQ"), _POR_Row("physical_ctrl_KeyQ", "none")]),
		"a later row empties the slot")
}
Test("physical owner: only rows binding a physical slot are checked", () => _POR_Run(_POR_Rows))

_POR_Others(*) {
	Stored := (Assignments) => Map("assignments", ((Value, *) => Value).Bind(Assignments))
	AssertEqual("source_changed",
		_POR_Call([_POR_Row("physical_ctrl_KeyQ")], Stored(Map("physical_ctrl_Nope", "copy"))),
		"an unreadable stored slot cannot be cleared of collision")
	AssertEqual(true, _POR_Call([_POR_Row("physical_ctrl_KeyQ")],
		Stored(Map("physical_ctrl_Nope", "none", "meta_Nope", "copy"))), "unbound and ordinary slots hold nothing")
	AssertEqual(true, _POR_Call([_POR_Delete("physical_ctrl_Nope"), _POR_Row("physical_ctrl_KeyQ")],
		Stored(Map("physical_ctrl_Nope", "copy"))), "a deleted slot no longer counts")
	AssertEqual(true, _POR_Call([_POR_Row("physical_ctrl_KeyQ")], Stored(Map("physical_ctrl_KeyA", "copy"))))
	AssertEqual("source_changed", _POR_Call([_POR_Delete("physical_ctrl_KeyQ"), _POR_Row("physical_ctrl_KeyA")],
		Stored(Map("physical_ctrl_keyq", "copy"))), "a deletion removes only the exact spelling")
}
Test("physical owner: the stored physical slots are claims of the check", () => _POR_Run(_POR_Others))

_POR_Specs(Entries) {
	return Map("registrar", ((Value, *) => Value).Bind(Entries))
}

_POR_Registrar(Lines) {
	Rows := [_POR_Row("physical_ctrl_KeyQ")]
	AssertEqual("collision", _POR_Call(Rows, _POR_Specs([Map("spec", "*SC010", "owner", "layer")])),
		"a wildcard holds the key under every modifier")
	AssertTrue(_POR_Logged(Lines, "Slot 'physical_ctrl_KeyQ' collides with 'hotkey__layer'."))
	AssertEqual(true, _POR_Call(Rows, _POR_Specs([Map("spec", "!SC010", "owner", "x")])), "another modifier")
	AssertEqual(true, _POR_Call(Rows, _POR_Specs([Map("spec", "*SC011", "owner", "x")])), "another key")
	AssertEqual("collision", _POR_Call(Rows, _POR_Specs([Map("spec", "^WheelUp", "owner", "g"),
		Map("spec", "^SC010", "owner", "after")])), "the entries after a mouse hotkey are read")
	AssertEqual("collision", _POR_Call(Rows, _POR_Specs([
		Map("spec", "^SC010", "owner", "physical_shortcuts:physical_ctrl_KeyQ"),
		Map("spec", "^SC010", "owner", "after")])), "the entries after the owner's own are read")
	AssertEqual("collision", _POR_Call(Rows, _POR_Specs([Map("spec", "^SC010", "owner", "physical_shortcuts")])),
		"only the delivery owner's prefixed bindings are its own")
}
Test("physical owner: the registrar's live bindings are claims", () => _POR_Run(_POR_Registrar))

_POR_Probe(Lines) {
	Probed := []
	Ports := Map("probe", (Name) => (Probed.Push(Name), false))
	AssertEqual(true, _POR_Call([_POR_Row("physical_ctrl_alt_shift_super_KeyQ")], Ports))
	AssertEqual(4, Probed.Length)
	for Index, Name in ["^!+#SC010", "*SC010", "$^!+#SC010", "~^!+#SC010"]
		AssertEqual(Name, Probed[Index])
	AssertEqual("collision", _POR_Call([_POR_Row("physical_ctrl_KeyQ")],
		Map("probe", (Name) => Name == "~^SC010")))
	AssertTrue(_POR_Logged(Lines, "collides with the existing hotkey '~^SC010'."))
	PhysicalShortcutDelivery.Handles["^SC010"] := "h"
	AssertEqual(true, _POR_Call([_POR_Row("physical_ctrl_KeyQ")], Map("probe", (Name) => Name == "^SC010")),
		"the delivery owner's own hotkey is no collision")
}
Test("physical owner: every AutoHotkey variant of the key is probed", () => _POR_Run(_POR_Probe))

; A scan code bound by no other test nor by an earlier run of this one: a native
; variant outlives its hotkey.
_POR_SpareScan() {
	static Code := 0x170
	return Format("SC{:03X}", ++Code)
}

; A registry holding Q on the given scan code.
_POR_Model(Scan) {
	return PhysicalSlots(Map("schema_version", 1, "forms", [], "keys",
		Map("KeyQ", Map("kind", "key", "ahk", Scan))))
}

; Without ports the owner reads the live assignments, tap keys and native hotkeys.
_POR_Live(*) {
	global KeyboardShortcutAssignments, TapKeyAssignments, TAP_KEY_ORDER, TAP_KEY_SCANCODES
	SavedKeyboard := IsSet(KeyboardShortcutAssignments) ? KeyboardShortcutAssignments : unset
	SavedTaps := TapKeyAssignments
	Scan := _POR_SpareScan()
	Name := "^!+#" . Scan
	try {
		KeyboardShortcutAssignments := unset
		AssertEqual(true, PhysicalShortcutCollisions(Map("registrar", () => [], "probe", (*) => false))
			.Call([_POR_Row("physical_ctrl_KeyQ")]), "no assignment is loaded yet")
		Probed := []
		PhysicalShortcutCollisions(Map("probe", (Variant) => (Probed.Push(Variant), false)))
			.Call([_POR_Row("physical_ctrl_KeyQ")])
		AssertEqual("^SC010", Probed[1], "the shared registry by default")
		KeyboardShortcutAssignments := Map("physical_ctrl_Nope", "copy")
		AssertEqual("source_changed", PhysicalShortcutCollisions().Call([_POR_Row("physical_ctrl_KeyQ")]),
			"the live keyboard assignments are read")
		KeyboardShortcutAssignments := Map()
		TapKeyAssignments := Map(TAP_KEY_ORDER[1], "copy")
		Owner := PhysicalShortcutCollisions(Map("registrar", () => [], "probe", (*) => false))
		Code := PhysicalSlots.Load().CodeFor(Format("SC{:03X}", TAP_KEY_SCANCODES[TAP_KEY_ORDER[1]]))
		AssertEqual("collision", Owner.Call([_POR_Row("physical_none_" . Code)]), "the live tap key")
		TapKeyAssignments := Map(TAP_KEY_ORDER[1], "none")
		AssertEqual(true, Owner.Call([_POR_Row("physical_none_" . Code)]), "an unassigned tap key is free")
		Live := PhysicalShortcutCollisions(Map("model", _POR_Model(Scan)))
		Rows := [_POR_Row("physical_ctrl_alt_shift_super_KeyQ")]
		AssertEqual(true, Live.Call(Rows), "nothing live holds it")
		Hotkey(Name, (*) => 0, "On")
		try AssertEqual("collision", Live.Call(Rows), "a native variant registered on the key")
		finally Hotkey(Name, "Off")
	} finally {
		KeyboardShortcutAssignments := IsSet(SavedKeyboard) ? SavedKeyboard : unset
		TapKeyAssignments := SavedTaps
	}
}
Test("physical owner: the live driver is read when no port is given", () => _POR_Run(_POR_Live))

; Two registry keys may name one scan code: binding both is a collision.
_POR_Twins(Lines) {
	Model := PhysicalSlots(Map("schema_version", 1, "forms", [], "keys",
		Map("KeyQ", Map("kind", "key", "ahk", "SC010"), "KeyZ", Map("kind", "key", "ahk", "SC010"))))
	AssertEqual("collision", _POR_Call([_POR_Row("physical_ctrl_KeyQ")], Map("model", Model,
		"assignments", () => Map("physical_ctrl_KeyZ", "paste"))))
	AssertTrue(_POR_Logged(Lines, "collides with 'keyboard__physical_ctrl_KeyZ'."))
}
Test("physical owner: another slot on the same scan code collides", () => _POR_Run(_POR_Twins))

_POR_Resolver(*) {
	Ports := Map("registrar", () => [Map("spec", "^named_q", "owner", "custom")],
		"scan_of", (Key) => Key == "named_q" ? 16 : 0)
	AssertEqual("collision", _POR_Call([_POR_Row("physical_ctrl_KeyQ")], Ports),
		"the given resolver names the key of a registrar binding")
}
Test("physical owner: the injected key resolver is used", () => _POR_Run(_POR_Resolver))

; The tap key tables are filled at boot: a save before that sees no tap key.
_POR_TapTables(*) {
	global TapKeyAssignments, TAP_KEY_ORDER, TAP_KEY_SCANCODES
	SavedTaps := TapKeyAssignments, SavedOrder := TAP_KEY_ORDER
	Code := PhysicalSlots.Load().CodeFor(Format("SC{:03X}", TAP_KEY_SCANCODES[SavedOrder[1]]))
	Owner := PhysicalShortcutCollisions(Map("assignments", () => Map(), "registrar", () => [],
		"probe", (*) => false))
	Rows := [_POR_Row("physical_none_" . Code)]
	try {
		TapKeyAssignments := Map()
		AssertEqual(true, Owner.Call(Rows), "a tap key with no stored action is free")
		TapKeyAssignments := unset
		AssertEqual(true, Owner.Call(Rows), "no assignment table yet")
		TapKeyAssignments := Map(SavedOrder[1], "copy")
		TAP_KEY_ORDER := unset
		AssertEqual(true, Owner.Call(Rows), "no key order yet")
	} finally {
		TapKeyAssignments := SavedTaps
		TAP_KEY_ORDER := SavedOrder
	}
}
Test("physical owner: tap keys count only once their tables are loaded", () => _POR_Run(_POR_TapTables))
