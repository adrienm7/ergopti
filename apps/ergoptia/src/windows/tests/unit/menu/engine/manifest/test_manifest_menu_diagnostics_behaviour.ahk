; tests/unit/menu/engine/manifest/test_manifest_menu_diagnostics_behaviour.ahk

; ==============================================================================
; MODULE: Manifest Menu Diagnostics Behaviour Tests
; DESCRIPTION:
; A declaration or a provider row the renderer cannot draw is left out and said
; in the log, naming the menu and the row, so a missing tray entry is never
; silent.
; ==============================================================================

#Requires AutoHotkey v2.0

; The log lines Body writes.
_MMDG_Lines(Body) {
	global _LOGGER_TEST_SINK
	Lines := []
	Snapshot := _TLOG_CaptureLoggerState()
	Saved := _LOGGER_TEST_SINK
	try {
		_ResetLogger()
		_LOGGER_TEST_SINK := (Line) => Lines.Push(Line)
		Body.Call()
	} finally {
		_LOGGER_TEST_SINK := Saved
		_TLOG_RestoreLoggerState(Snapshot)
	}
	Text := ""
	for Line in Lines
		Text .= Line . "`n"
	return Text
}

_MMDG_Declarations(Root) {
	Commands := Map("sw", (*) => 0, "pick", (*) => 0, "go", (*) => 0)
	Root["m"] := [
		Map("type", "toggle", "id", "sw", "i18n", "k.title", "disabled_reason_key", ""),
		Map("type", "choice", "id", "pick", "i18n", "k.title", "path", "a.b"),
		Map("type", "group", "i18n", "k.a"),
		Map("type", "letter_picker"),
		Map("type", "command", "id", "go", "i18n", "k.b")]
	Built := ""
	Text := _MMDG_Lines(() => Built := _MMFX_Native(MenuRenderer_Build("m", "Cat", Map(), , , Commands)))
	AssertEqual("Bee|", Built, "only the complete row is drawn")
	AssertContains(Text, "Invalid disabled reason for toggle 'sw'")
	AssertContains(Text, "choice item in 'm' needs id, i18n, path and choices")
	AssertContains(Text, "group item missing id or i18n")
	AssertContains(Text, "letter_picker item missing id")
}
Test("manifest diagnostics: an incomplete declaration is skipped and named",
	() => _MMFX_With(Map(), _MMFX_Strings(), _MMDG_Declarations))

_MMDG_Dialect(Root) {
	Rows := [Map("title", "Wrong name"), Map("label", "Tree", "menu", []),
		Map("label", "Callback", "fn", (*) => 0), Map("label", "Both", "action", (*) => 0, "items", [Map("label", "x")])]
	Text := _MMDG_Lines(() => _MR_RenderRows(Menu(), Rows, "the_list", 1))
	AssertContains(Text, "List 'the_list' row 'Wrong name' uses 'title'")
	AssertContains(Text, "List 'the_list' row 'Tree' hangs its subtree on 'menu'")
	AssertContains(Text, "List 'the_list' row 'Callback' carries 'fn'")
	AssertContains(Text, "List 'the_list' row 'Both' carries both an 'action' and a subtree")
	AssertFalse(InStr(_MMDG_Lines(() => _MR_RenderRows(Menu(), [Map("label", "Fine", "action", (*) => 0)],
		"the_list", 1)), "List 'the_list'"), "a well-formed row is not reported")
}
Test("manifest diagnostics: a row in another driver's dialect is named",
	() => _MMFX_With(Map(), _MMFX_Strings(), _MMDG_Dialect))

_MMDG_Limits(Root) {
	Target := Menu()
	Text := _MMDG_Lines(() => _MR_RenderRows(Target, "no array", "the_list", 1))
	AssertContains(Text, "List 'the_list' produced no row array")
	Deep := _MMDG_Lines(() => _MR_RenderRows(Target, [Map("label", "x")], "the_list", MR_MAX_LIST_DEPTH + 1))
	AssertContains(Deep, "nests deeper than " . MR_MAX_LIST_DEPTH)
	AssertEqual(0, TrayMenuItemCount(Target), "neither draws a row")
	AssertEqual(1, _MR_RenderRows(Target, [Map("label", "x")], "the_list", MR_MAX_LIST_DEPTH),
		"the deepest allowed level is drawn")
}
Test("manifest diagnostics: a list that cannot be drawn says why",
	() => _MMFX_With(Map(), _MMFX_Strings(), _MMDG_Limits))
