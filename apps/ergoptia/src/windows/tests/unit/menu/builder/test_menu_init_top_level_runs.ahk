; tests/unit/menu/builder/test_menu_init_top_level_runs.ahk

; ==============================================================================
; MODULE: Top-Level Rows That Follow Each Other Without a Separator
; DESCRIPTION:
; A declared separator is drawn once, before the next staged row: the rows
; after it follow without another one. One taken back from a row that staged
; nothing still goes to the next staged row.
; ==============================================================================

#Requires AutoHotkey v2.0

_TMITLR_Runs() {
	Builders := Map("a", _TMIS_Stage.Bind("a"), "b", _TMIS_Stage.Bind("b"), "c", _TMIS_Stage.Bind("c"),
		"empty", (*) => 0)
	Run := _TMIS_Staged(() => _MI_StageTopLevel([_TMIS_Row("a"), _TMIS_Row("---"), _TMIS_Row("b"), _TMIS_Row("c")],
		Builders))
	AssertEqual("submenu:a|-|submenu:b|submenu:c", _TMIS_Shape(Run), "one separator, then the rows that follow it")
	Taken := _TMIS_Staged(() => _MI_StageTopLevel([_TMIS_Row("a"), _TMIS_Row("---"), _TMIS_Row("empty"),
		_TMIS_Row("b"), _TMIS_Row("c")], Builders))
	AssertEqual("submenu:a|-|submenu:b|submenu:c", _TMIS_Shape(Taken),
		"the separator taken back from an empty row goes to the next staged one")
}
Test("root stages: a separator is drawn once, before the next staged row", _TMITLR_Runs)
