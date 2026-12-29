; tests/unit/layouts/layout_manager/test_composer_unnamed_table_behaviour.ahk

; ==============================================================================
; MODULE: Composer Unnamed Emulation Table Behavior
; DESCRIPTION:
; An emulation table that names no source is not the table of the source being
; saved, whatever that source is called.
; ==============================================================================

#Requires AutoHotkey v2.0





; ================================
; ================================
; ======= 1/ Unnamed table =======
; ================================
; ================================

_CUTB_UnnamedTable() {
	Document := TOML_ParseDocument(StrReplace(_LCS_Source(), 'id = "source_fixture"', 'id = "mutated"'))
	Table := StrReplace(_LCS_Emulation(), '"source_fixture"', '"mutated"')
	AssertEqual("mutated", LayoutComposer_CheckEmulation(Table, Document)["layout"], "the source's own table")
	Unnamed := RegExReplace(Table, '"layout"\s*:\s*"mutated"\s*,', "", &Removed)
	AssertEqual(1, Removed)
	_LCB_AssertRefused("The emulation table is not the source's.",
		() => LayoutComposer_CheckEmulation(Unnamed, Document), "a table naming no source")
}
Test("composer unnamed table: a table that names no source is refused", _CUTB_UnnamedTable)
