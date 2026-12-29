; tests/unit/menu/builder/test_menu_engine_toggle_trace.ahk

; ==============================================================================
; MODULE: What a Tray Switch Click Leaves Behind
; DESCRIPTION:
; Every switch clicked in the tray is logged with its id and its outcome, told
; to the user by its label, and a write that fails answers false with the log
; naming the switch: until the log said so, « I turned it off » could not be
; checked.
;
; FEATURES & RATIONALE:
; 1. The configuration of _TMER_Live is a fixture; pointing ConfigurationFile
;    at its folder makes every write refuse.
; 2. False is asserted as such: the menu dispatcher tells an empty answer from
;    a refusal.
; ==============================================================================

#Requires AutoHotkey v2.0

_TMETT_Said(Seen, Label) {
	for Notice in Seen.notices
		if InStr(Notice, Label, true)
			return true
	return false
}

_TMETT_LiveSection(Fixture) {
	global ConfigurationFile
	Path := "hotstrings.rolls.hc"
	Now := !MenuFeatureRowChecked(Path) ? "enabled" : "disabled"
	Answer := ""
	Seen := _TMCR_Observe(() => Answer := ToggleFeatureV2(Path, "Rolls probe"))
	AssertEqual(true, Answer, "the live switch is committed")
	AssertContains(Seen.log, "[INFO] [Menu] Feature 'hotstrings.rolls.hc' toggled live to " . Now . ".",
		"the log names the switch and its new state")
	AssertTrue(_TMETT_Said(Seen, "Rolls probe"), "the user is told by the row's label")
	Good := ConfigurationFile
	ConfigurationFile := Fixture.directory
	try Seen := _TMCR_Observe(() => Answer := ToggleFeatureV2(Path, "Rolls probe"))
	finally ConfigurationFile := Good
	AssertEqual(false, Answer, "a refused write answers false")
	AssertContains(Seen.log, "Could not persist the live feature toggle 'hotstrings.rolls.hc'", "the log names it")
}
Test("menu engine: a live hotstring switch is logged, told, and refused by name", _TMER_Live.Bind(_TMETT_LiveSection))

_TMETT_ReadAtPress(Fixture) {
	global ConfigurationFile
	Path := ConfigKey.LAYOUT_EMULATE_TOP_ROW
	Now := !MenuFeatureRowChecked(Path) ? "enabled" : "disabled"
	Answer := ""
	Seen := _TMCR_Observe(() => Answer := ToggleFeatureV2(Path, "Top row probe", () => 0))
	AssertEqual(true, Answer, "the switch is committed")
	AssertContains(Seen.log, "[INFO] [Menu] Feature '" . Path . "' toggled to " . Now . "; applied live, without a reload.")
	AssertContains(Seen.log, "[ERROR] [Menu] The setting changed live, but the tray rebuild was refused",
		"a refused rebuild is logged by the menu")
	AssertTrue(_TMETT_Said(Seen, "Top row probe"), "the user is told by the row's label")
	Good := ConfigurationFile
	ConfigurationFile := Fixture.directory
	try Seen := _TMCR_Observe(() => Answer := ToggleFeatureV2(Path, "Top row probe", () => 1))
	finally ConfigurationFile := Good
	AssertEqual(false, Answer, "a refused write answers false")
	AssertContains(Seen.log, "Could not persist the feature toggle '" . Path . "'", "the log names it")
	AssertFalse(_TMETT_Said(Seen, "Top row probe"), "and no notice claims the switch moved")
}
Test("menu engine: a switch read at the press is logged, told, and refused by name", _TMER_Live.Bind(_TMETT_ReadAtPress))

_TMETT_EmulationReloads(Fixture) {
	Path := ConfigKey.LAYOUT_ERGOPTI_BASE
	Seen := _TMCR_Observe(() => ToggleFeatureV2(Path, "Emulation probe", () => 1, () => false))
	AssertContains(Seen.log, "Feature '" . Path . "' could not follow live: reloading.",
		"emulation hotkeys that cannot follow say why the driver reloads")
	ToggleFeatureV2(Path, "Emulation probe", () => 1, () => true)
}
Test("menu engine: an emulation that cannot follow says it reloads", _TMER_Live.Bind(_TMETT_EmulationReloads))
