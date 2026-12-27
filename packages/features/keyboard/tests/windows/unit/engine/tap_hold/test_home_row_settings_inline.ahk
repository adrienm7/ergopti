; tests/unit/keyboard/engine/tap_hold/test_home_row_settings_inline.ahk

; ==============================================================================
; MODULE: The home row's two tables of keys, written inside [home_row]
; DESCRIPTION:
; keys and hands may be written as sections or as inline tables, which mean the same
; in TOML and to macOS and Linux. Windows read the sections only and dropped the
; inline tables without a word; both now go through HomeRowSections.
; ==============================================================================

#Requires AutoHotkey v2.0





; ==================================
; ==================================
; ======= 1/ The inline form =======
; ==================================
; ==================================

; What Body, the lines of [home_row], means: "keys | preset | hand of B | told".
_THHR_InlineText(Body) {
	Told := ""
	Board := ParseTomlFile(A_ScriptDir . "\..\..\_shared\tap_hold\data\home_row.toml")
	Settings := HomeRowReadSettings(HomeRowSections(TOML_ParseDocument("[home_row]`n" . Body . "`n")), Board, "windows",
		(Path, Detail) => Told .= Path . ": " . Detail)
	Keys := ""
	for Code, Modifier in Settings["keys"]
		Keys .= (Keys == "" ? "" : " ") . Code . "=" . Modifier
	return Keys . " | " . Settings["preset"] . " | " . Settings["hands"]["KeyB"] . " | " . Told
}

_THHR_InlineTables() {
	Order := "KeyA=super KeyD=ctrl KeyF=shift KeyJ=shift KeyK=ctrl KeyL=alt KeyS=alt Semicolon=super"
	NotATable := ": it must be a table of keys"
	Rows := [
		["", Order . " | gacs | left | "],
		['keys = { KeyF = "ctrl", KeyJ = "super" }', "KeyF=ctrl KeyJ=super |  | left | "],
		["keys = {}", " |  | left | "],
		['keys = { KeyG = "alt" }', " |  | left | home_row.keys.KeyG: it is not a key of the home row"],
		['hands = { KeyB = "right" }', Order . " | gacs | right | "],
		["keys = 3", Order . " | gacs | left | home_row.keys" . NotATable],
		['hands = "left"', Order . " | gacs | left | home_row.hands" . NotATable],
		['keys = ["KeyF"]', Order . " | gacs | left | home_row.keys" . NotATable],
	]
	for Row in Rows
		AssertEqual(Row[2], _THHR_InlineText(Row[1]), Row[1] == "" ? "nothing stored" : Row[1])
}
Test("home row settings: an inline table of keys is read as its section is (home-row-inline-tables)", _THHR_InlineTables)
