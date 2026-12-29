; tests/unit/layouts/engine/test_shortcut_layout_boot_behaviour.ahk

; ==============================================================================
; MODULE: Shortcut Layout Boot Behavior Tests
; DESCRIPTION:
; The wildcard chords of the built-in emulation with and without a held
; modifier, and the boot's fill of the letter table.
; ==============================================================================

#Requires AutoHotkey v2.0





_SLB_Wild() => _SCL_With("qwerty", Map(), _SLB_WildBody)
_SLB_WildBody() {
	global _TextSenderKeyIsDown
	Sc := ""
	for Code, Char in ShortcutLayout_Cells() {
		if LayoutRowIsEmulated(Code)
			Sc := Code
	}
	Held := Map()
	Saved := _TextSenderKeyIsDown
	_TextSenderKeyIsDown := (Name) => Held.Has(Name)
	try {
		AssertTrue(_ShortcutLayout_Criterion(Sc), "the emulation types this key")
		AssertFalse(_ShortcutLayout_WildCriterion(Sc), "a plain press stays the layout's")
		Held["LWin"] := true
		AssertTrue(_ShortcutLayout_WildCriterion(Sc), "a chord of the Windows key is taken")
		AssertFalse(_ShortcutLayout_WildCriterion("SC039"), "on the chosen layout's keys only")
	} finally _TextSenderKeyIsDown := Saved
}
Test("shortcut layout: the wildcard variant needs both an emulated key and a held chord", _SLB_Wild)

_SLB_BootOwn() => _SCL_With(SHORTCUT_LAYOUT_OWN(), Map(), _SLB_BootOwnBody)
_SLB_BootOwnBody() {
	Table := Map("boot-only", "SC001")
	ShortcutLayout_BootRemapped(Table)
	AssertEqual(1, Table.Count, "the layout's own shortcuts keep the table the boot recorded")
	AssertEqual("SC001", Table["boot-only"])
}
Test("shortcut layout: the boot keeps its letter table while the layout keeps its shortcuts", _SLB_BootOwn)

_SLB_BootChosen() => _SCL_With("qwerty", Map(), _SLB_BootChosenBody)
_SLB_BootChosenBody() {
	Table := Map("boot-only", "SC001")
	ShortcutLayout_BootRemapped(Table)
	AssertFalse(Table.Has("boot-only"), "the boot's letters are replaced")
	for Sc, Char in ShortcutLayout_Cells() {
		if Char == "q"
			AssertEqual(Sc, Table["q"], "a slot follows the key whose chord names its letter")
	}
	AssertTrue(Table.Has("q"))
}
Test("shortcut layout: the boot fills the letter table from the chosen layout", _SLB_BootChosen)
