; tests/unit/shortcuts/engine/test_physical_press_altgr.ahk

; ==============================================================================
; MODULE: Physical Slot Press and Follow Defaults
; DESCRIPTION:
; What shortcuts/engine/physical_delivery.ahk reads when no port is given: a
; press is refused while the right Alt (AltGr) key is held, and following a new
; action reads the physical-key registry once.
; ==============================================================================

#Requires AutoHotkey v2.0

; Runs one press with the live AltGr reading replaced by Held.
_PPA_Press(Held) {
	Ran := []
	KS_IsDown.DefineProp("Call", { Call: (Self, Name) => Name == "RAlt" ? Held : false })
	try
		PhysicalShortcutDelivery._Press("physical_none_KeyQ", "SC010", (Slot) => Ran.Push(Slot),
			Map("suspended", false, "physical", true))
	finally
		KS_IsDown.DeleteProp("Call")
	return Ran.Length
}

_PPA_AltGr() {
	AssertEqual(0, _PPA_Press(true), "AltGr held: the press belongs to the layout")
	AssertEqual(1, _PPA_Press(false), "AltGr up: the action runs")
}
Test("physical press: the held AltGr key refuses the action", _PPA_AltGr)

_PPA_Follow() {
	Model := PhysicalSlots(Map("schema_version", 1, "forms", [], "keys",
		Map("KeyQ", Map("kind", "key", "ahk", "SC010"))))
	Loads := []
	SavedLoad := PhysicalSlots.GetOwnPropDesc("Load")
	SavedHandles := PhysicalShortcutDelivery.Handles
	try {
		PhysicalShortcutDelivery.Handles := Map()
		PhysicalSlots.DefineProp("Load", { Call: (Self, Path := "") => (Loads.Push(Path), Model) })
		AssertEqual(true, PhysicalShortcutDelivery.Follow("physical_ctrl_KeyQ", "copy",
			Map("available", () => 1, "collisions", (Rows) => true,
				"bind", (Chord, Callback, Owner) => "handle")))
		AssertTrue(PhysicalShortcutDelivery.Owns("^SC010"), "the slot is live")
		AssertEqual(1, Loads.Length, "the registry is read once for one change")
	} finally {
		PhysicalSlots.DefineProp("Load", SavedLoad)
		PhysicalShortcutDelivery.Handles := SavedHandles
	}
}
Test("physical follow: a change reads the key registry once", _PPA_Follow)
