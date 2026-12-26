; tests/unit/shortcuts/engine/test_physical_binding_rules.ahk

; ==============================================================================
; MODULE: Physical Shortcut Binding
; DESCRIPTION:
; The delivery owner of shortcuts/engine/physical_delivery.ahk: the slots it
; binds, follows after a save and releases, and the presses it refuses.
; ==============================================================================

#Requires AutoHotkey v2.0

; Qualified delivery over recorded registrations; State.Bound lists them.
_PBR_Ports(State, Assignments, Changes := unset) {
	Ports := Map("available", () => true, "assignments", () => Assignments,
		"collisions", (Rows) => (State.Checked.Push(Rows), true),
		"bind", (Chord, Callback, Owner) => (State.Bound.Push({ Chord: Chord, Callback: Callback, Owner: Owner }),
			"handle" . State.Bound.Length),
		"unbind", (Handle) => (State.Released.Push(Handle), true),
		"run", (Slot) => State.Ran.Push(Slot))
	if IsSet(Changes) {
		for Key, Value in Changes
			Ports[Key] := Value
	}
	return Ports
}

_PBR_Run(Body) {
	global _LOGGER_TEST_SINK
	Saved := _LOGGER_TEST_SINK, Handles := PhysicalShortcutDelivery.Handles
	State := { Bound: [], Checked: [], Released: [], Ran: [], Lines: [] }
	try {
		PhysicalShortcutDelivery.Handles := Map()
		LoggerSetTestSink((Line) => State.Lines.Push(Line))
		Body.Call(State)
	} finally {
		_LOGGER_TEST_SINK := Saved
		PhysicalShortcutDelivery.Handles := Handles
	}
}

_PBR_Logged(State, Fragment) {
	for Line in State.Lines {
		if InStr(Line, Fragment)
			return true
	}
	return false
}

_PBR_Bind(State) {
	Assignments := Map("meta_c", "copy", "physical_ctrl_KeyA", "none", "physical_ctrl_Nope", "copy",
		"physical_ctrl_KeyQ", "paste")
	AssertEqual(1, PhysicalShortcutDelivery.BindAll(_PBR_Ports(State, Assignments)))
	AssertEqual(1, State.Bound.Length)
	AssertEqual("ctrl+sc010", State.Bound[1].Chord)
	AssertEqual("physical_shortcuts:physical_ctrl_KeyQ", State.Bound[1].Owner)
	Row := State.Checked[1][1]
	AssertEqual(ConfigKey.SHORTCUTS_KEYBOARD, Row.Section, "the collision check sees the row to publish")
	AssertEqual("physical_ctrl_KeyQ", Row.Key)
	AssertEqual("paste", Row.Value)
	AssertEqual("handle1", PhysicalShortcutDelivery.Handles["^SC010"])
	AssertTrue(PhysicalShortcutDelivery.Owns("^SC010"))
	AssertFalse(PhysicalShortcutDelivery.Owns("*SC010"))
	AssertTrue(_PBR_Logged(State, "Registering physical shortcut slots"))
	AssertTrue(_PBR_Logged(State, "Slot 'physical_ctrl_Nope' names no Windows key; skipped."))
	AssertTrue(_PBR_Logged(State, "Physical shortcut slots registered (1 active)."))
}
Test("physical binding: each assigned slot is bound once on its key", () => _PBR_Run(_PBR_Bind))

_PBR_Refused(State) {
	Assignments := Map("physical_ctrl_KeyA", "copy", "physical_ctrl_KeyQ", "paste")
	AssertEqual(0, PhysicalShortcutDelivery.BindAll(_PBR_Ports(State, Assignments,
		Map("collisions", (*) => "source_changed"))))
	AssertEqual(0, State.Bound.Length)
	AssertTrue(_PBR_Logged(State, "Slot 'physical_ctrl_KeyA' not bound: source_changed."))
	AssertTrue(_PBR_Logged(State, "Slot 'physical_ctrl_KeyQ' not bound: source_changed."))
	AssertEqual(0, PhysicalShortcutDelivery.BindAll(_PBR_Ports(State, Assignments,
		Map("bind", (*) => ""))))
	AssertEqual(0, PhysicalShortcutDelivery.Handles.Count, "a refused registration is not remembered")
	AssertTrue(_PBR_Logged(State, "Slot 'physical_ctrl_KeyQ' could not be registered (^SC010)."))
	AssertEqual(0, PhysicalShortcutDelivery.BindAll(_PBR_Ports(State, Assignments,
		Map("available", () => false))))
	AssertTrue(_PBR_Logged(State, "Physical delivery is not qualified; no physical slot is bound."))
	AssertEqual(2, PhysicalShortcutDelivery.BindAll(_PBR_Ports(State, Assignments)))
}
Test("physical binding: a refused slot is left out and named", () => _PBR_Run(_PBR_Refused))

_PBR_Follow(State) {
	Ports := _PBR_Ports(State, Map())
	AssertTrue(PhysicalShortcutDelivery.Follow("physical_ctrl_KeyQ", "copy", Ports))
	AssertEqual(1, State.Bound.Length, "a new action is bound without a reload")
	AssertEqual(0, State.Released.Length, "nothing to release first")
	AssertEqual("copy", State.Checked[1][1].Value)
	AssertTrue(PhysicalShortcutDelivery.Follow("physical_ctrl_KeyQ", "paste", _PBR_Ports(State, Map())))
	AssertEqual(1, State.Released.Length, "the old hotkey is released before the new one")
	AssertEqual("handle1", State.Released[1])
	AssertEqual(2, State.Bound.Length)
	AssertEqual("handle2", PhysicalShortcutDelivery.Handles["^SC010"])
	AssertFalse(PhysicalShortcutDelivery.Follow("physical_ctrl_KeyQ", "copy",
		_PBR_Ports(State, Map(), Map("unbind", (*) => false))), "a stuck hotkey is reported")
	AssertEqual(2, State.Bound.Length)
	AssertEqual("handle2", PhysicalShortcutDelivery.Handles["^SC010"], "it is still remembered")
	AssertTrue(_PBR_Logged(State, "Slot 'physical_ctrl_KeyQ' could not release its previous hotkey."))
	AssertTrue(PhysicalShortcutDelivery.Follow("physical_ctrl_KeyQ", "none", _PBR_Ports(State, Map())))
	AssertEqual(0, PhysicalShortcutDelivery.Handles.Count)
	AssertEqual(2, State.Bound.Length, "an emptied slot is not bound again")
	AssertTrue(PhysicalShortcutDelivery.Follow("physical_ctrl_Nope", "copy", _PBR_Ports(State, Map())))
	AssertEqual(2, State.Bound.Length, "a slot without a key binds nothing")
}
Test("physical binding: a saved slot is followed without a reload", () => _PBR_Run(_PBR_Follow))

_PBR_FollowUnqualified(State) {
	PhysicalShortcutDelivery.Handles["^SC010"] := "kept"
	AssertTrue(PhysicalShortcutDelivery.Follow("physical_ctrl_KeyQ", "none",
		_PBR_Ports(State, Map(), Map("available", () => false))))
	AssertEqual(0, State.Released.Length, "an unqualified delivery bound nothing and touches nothing")
	AssertEqual(1, PhysicalShortcutDelivery.Handles.Count)
	; The production getter answers no: without test seams nothing is bound.
	AssertTrue(PhysicalShortcutDelivery.Follow("physical_ctrl_KeyQ", "copy"))
	AssertEqual(0, PhysicalShortcutDelivery.BindAll())
	AssertEqual(1, PhysicalShortcutDelivery.Handles.Count)
}
Test("physical binding: nothing follows while delivery is unqualified", () => _PBR_Run(_PBR_FollowUnqualified))

; The live defaults: the assignments, the collision owner and the registrar.
_PBR_Live(State) {
	global KeyboardShortcutAssignments
	Saved := IsSet(KeyboardShortcutAssignments) ? KeyboardShortcutAssignments : unset
	static Code := 0x190
	Scan := Format("SC{:03X}", ++Code)
	Slot := "physical_ctrl_alt_shift_super_KeyQ"
	Model := PhysicalSlots(Map("schema_version", 1, "forms", [], "keys",
		Map("KeyQ", Map("kind", "key", "ahk", Scan))))
	try {
		KeyboardShortcutAssignments := unset
		AssertEqual(0, PhysicalShortcutDelivery.BindAll(Map("available", () => true, "model", Model)),
			"nothing is loaded yet")
		KeyboardShortcutAssignments := Map(Slot, "copy")
		AssertEqual(1, PhysicalShortcutDelivery.BindAll(Map("available", () => true, "model", Model)))
		Spec := "^!+#" . Scan
		AssertTrue(PhysicalShortcutDelivery.Handles.Has(Spec))
		AssertTrue(HotkeyRegistrarUnbind(PhysicalShortcutDelivery.Handles[Spec]))
	} finally KeyboardShortcutAssignments := IsSet(Saved) ? Saved : unset
}
Test("physical binding: the live assignments are bound through the registrar", () => _PBR_Run(_PBR_Live))

_PBR_Press(State) {
	Press := (Ports) => PhysicalShortcutDelivery._Press("physical_ctrl_KeyQ", "^SC010",
		(Slot) => State.Ran.Push(Slot), Ports)
	Ready := Map("suspended", false, "physical", true, "altgr", false)
	AssertTrue(Press(Ready))
	AssertEqual("physical_ctrl_KeyQ", State.Ran[1])
	for Gate, Value in Map("suspended", true, "physical", false, "altgr", true) {
		Ports := Ready.Clone()
		Ports[Gate] := Value
		AssertFalse(Press(Ports), Gate . " refuses the press")
	}
	AssertEqual(1, State.Ran.Length)
	for Flags in ["suspended=1, physical=1, altgr=0", "suspended=0, physical=0, altgr=0",
		"suspended=0, physical=1, altgr=1"]
		AssertTrue(_PBR_Logged(State, "press refused (" . Flags . ")"), Flags)
	; Without seams the live state is read: no key is down under the tests.
	AssertFalse(PhysicalShortcutDelivery._Press("physical_ctrl_KeyQ", "^SC010",
		(Slot) => State.Ran.Push(Slot)))
	AssertFalse(Press("no ports"))
	AssertEqual(1, State.Ran.Length)
}
Test("physical binding: a press runs only for the held key, running, without AltGr", () => _PBR_Run(_PBR_Press))

; The callback handed to the registrar presses the slot and runs its action.
_PBR_Callback(State) {
	AssertEqual(1, PhysicalShortcutDelivery.BindAll(_PBR_Ports(State, Map("physical_ctrl_KeyQ", "copy"))))
	State.Bound[1].Callback.Call(Map("suspended", false, "physical", true, "altgr", false))
	AssertEqual(1, State.Ran.Length)
	AssertEqual("physical_ctrl_KeyQ", State.Ran[1])
}
Test("physical binding: the bound callback runs its slot's action", () => _PBR_Run(_PBR_Callback))

_PBR_FollowOnce(State) {
	Model := PhysicalSlots(Map("schema_version", 1, "forms", [], "keys",
		Map("KeyQ", Map("kind", "key", "ahk", "SC07B"))))
	Asked := []
	Ports := _PBR_Ports(State, Map(), Map("model", Model,
		"available", () => (Asked.Push(true), Asked.Length == 1)))
	AssertTrue(PhysicalShortcutDelivery.Follow("physical_ctrl_KeyQ", "copy", Ports))
	AssertEqual(1, State.Bound.Length, "one qualification answer covers the whole follow")
	AssertEqual("ctrl+sc07b", State.Bound[1].Chord, "the given model names the key")
	AssertTrue(PhysicalShortcutDelivery.Handles.Has("^SC07B"))
	AssertTrue(PhysicalShortcutDelivery.Follow("physical_ctrl_KeyQ", "none",
		_PBR_Ports(State, Map(), Map("model", Model))))
	AssertEqual(1, State.Released.Length, "released under the given model's key")
}
Test("physical binding: a follow uses the given model and asks once", () => _PBR_Run(_PBR_FollowOnce))

_PBR_FollowEmptied(State) {
	AssertTrue(PhysicalShortcutDelivery.Follow("physical_ctrl_KeyQ", "none", _PBR_Ports(State, Map())))
	AssertFalse(_PBR_Logged(State, "Registering physical shortcut slots"), "nothing is registered")
	AssertEqual(0, State.Checked.Length)
}
Test("physical binding: emptying a slot starts no registration", () => _PBR_Run(_PBR_FollowEmptied))
