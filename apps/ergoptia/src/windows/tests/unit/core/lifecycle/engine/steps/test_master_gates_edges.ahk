; tests/unit/core/lifecycle/engine/steps/test_master_gates_edges.ahk

; ==============================================================================
; MODULE: Master Gate Edge Tests
; DESCRIPTION:
; A superseded feature whose section the configuration lacks. The projection
; itself is in test_master_gates_projection.ahk.
; ==============================================================================

#Requires AutoHotkey v2.0

_MGE_AnAbsentSectionHasNothingToSupersede() {
	; A namesake of the feature, one level above the section that is missing.
	Features := Map("layout", Map(ConfigLeaf.EMULATED_LAYOUT, "another"), "shortcuts", Map("taken", true))
	Entries := [Map("section", "shortcuts.absent", "id", "taken")]
	AssertEqual(0, _MG_SupersedeForEmulatedLayout(Features, Entries))
	AssertEqual(1, Features["shortcuts"]["taken"], "a feature of another section stays on")
}
Test("master gates: a superseded feature of an absent section turns nothing off (master-gates-edges)",
	_MGE_AnAbsentSectionHasNothingToSupersede)
