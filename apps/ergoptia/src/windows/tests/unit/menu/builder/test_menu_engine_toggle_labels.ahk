; tests/unit/menu/builder/test_menu_engine_toggle_labels.ahk

; ==============================================================================
; MODULE: The Label a Switch Click Is Told By, and a Paused Refusal
; DESCRIPTION:
; A click whose caller holds no label is told by the switch's own title, one
; with a label by that label; a switch refused while paused answers false and
; reports no failed write, since nothing was written.
; ==============================================================================

#Requires AutoHotkey v2.0

_TMETL_Said(Seen, Label) {
	for Notice in Seen.notices
		if InStr(Notice, Label, true)
			return true
	return false
}

_TMETL_Labels(Fixture) {
	Path := "hotstrings.rolls.hc"
	Title := GetMenuTitleByPath(Path)
	Assert(Title != "", "the switch has a title")
	Seen := _TMCR_Observe(() => ToggleFeatureV2(Path))
	AssertTrue(_TMETL_Said(Seen, Title), "a click without a label is told by the switch's title")
	Seen := _TMCR_Observe(() => ToggleFeatureV2(Path, "Caller probe label"))
	AssertTrue(_TMETL_Said(Seen, "Caller probe label"), "a caller's label is the one told")
	AssertFalse(_TMETL_Said(Seen, Title), "and replaces the title")
}
Test("menu engine: a switch click is told by its caller's label, else its title", _TMER_Live.Bind(_TMETL_Labels))

_TMETL_Paused(Fixture) {
	Answer := ""
	Suspend(true)
	try Seen := _TMCR_Observe(() => Answer := ToggleFeatureV2(ConfigKey.HOTSTRINGS_TYPOGRAPHY . ".enabled", "Probe"))
	finally Suspend(false)
	AssertEqual(false, Answer, "a paused refusal answers false")
	AssertFalse(InStr(Seen.log, "Could not persist"), "and reports no failed write")
}
Test("menu engine: a switch refused while paused reports no failed write", _TMER_Live.Bind(_TMETL_Paused))
