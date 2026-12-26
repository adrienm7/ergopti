; tests/unit/core/text/toml/steps/test_config_guards.ahk

; ==============================================================================
; MODULE: Configuration Checks Behind Other Checks
; DESCRIPTION:
; The reader and the writer of the settings file check again what an earlier step
; already ensures. These lines come from config_guards_body.ahk, where that earlier
; step fails.
; ==============================================================================

#Requires AutoHotkey v2.0
#Include %A_LineFile%\..\..\..\..\..\..\support\core\report_child.ahk

; Texts several lines share.
class ConfigGuardsPiece {
	static NoOwner := "raised ValueError Configuration table-array header has no array owner |"
	static Slots := "raised ValueError gestures: invalid published slot catalogue |"
}

; What each check answers.
_ConfigGuards_Lines() {
	P := ConfigGuardsPiece
	return ["two slots counted 1", P.Slots,
		"two slots counted 2", "2 |",
		"two slots counted 3", P.Slots,
		"type of hotstrings.personal.mine enabled", "boolean/0 |",
		"type of hotstrings.personal.mine time_activation_seconds", "non-negative number/0 |",
		"type of hotstrings.personal.mine other", "/0 |",
		"type of Hotstrings.personal.mine enabled", "boolean/0 |",
		"type of Hotstrings.personal.mine time_activation_seconds", "non-negative number/0 |",
		"type of Hotstrings.personal.mine other", "/0 |",
		"type of x.hotstrings.personal.mine enabled", "/0 |",
		"type of x.hotstrings.personal.mine time_activation_seconds", "/0 |",
		"type of x.hotstrings.personal.mine other", "/0 |",
		"type of hotstrings.other.mine enabled", "/0 |",
		"type of hotstrings.other.mine time_activation_seconds", "/0 |",
		"type of hotstrings.other.mine other", "/0 |",
		"a list of tables found as a list", "1 |",
		"a list of tables found as a number", P.NoOwner,
		"a list of tables found as a table", P.NoOwner,
		"a record that is trivia", "# note¶a = 2¶ |",
		"a record that is opaque", "raised ValueError Cannot retain an unclassified configuration source record |"]
}

_ConfigGuards_All() {
	Expected := _ConfigGuards_Lines()
	AssertChildReport(Expected, TestReportOfChild("fixtures\core\text\config_guards_body.ahk"))
}
Test("configuration guards: a check still refuses what the step before it let through (config-guards)", _ConfigGuards_All)
