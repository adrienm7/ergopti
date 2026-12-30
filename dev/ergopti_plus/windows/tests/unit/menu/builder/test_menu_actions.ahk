; tests/unit/menu/builder/test_menu_actions.ahk

; ==============================================================================
; MODULE: Tray Action Files
; DESCRIPTION:
; The starter personal shortcuts file a first launch writes: what a user reads
; and fills in.
; ==============================================================================

#Requires AutoHotkey v2.0

_TMAC_StarterFile() {
	Text := PersonalShortcutsTemplate()
	AssertEqual(1, InStr(Text, "; personal_shortcuts.ahk`n;`n"), "the file opens with its own name")
	AssertContains(Text, "`n#Requires AutoHotkey v2.0`n", "it is a script of its own")
	AssertContains(Text, "; ======= 1/ Feature Registration =======")
	AssertContains(Text, "; ======= 2/ Hotkey Bindings =======")
	AssertEqual("`n", SubStr(Text, -1), "it ends with a newline, so an added line starts its own")
	loop parse, Text, "`n"
		Assert(A_LoopField == "" || SubStr(A_LoopField, 1, 1) == ";" || A_LoopField == "#Requires AutoHotkey v2.0",
			"nothing runs until the user writes it: " . A_LoopField)
}
Test("menu actions: the starter personal shortcuts file explains itself and runs nothing", _TMAC_StarterFile)
