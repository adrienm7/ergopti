; tests/unit/menu/builder/test_demo_extension_menu.ahk

; ==============================================================================
; MODULE: Demo Extension Shortcuts Menu Tests
; DESCRIPTION:
; What the demo extension puts in the Shortcuts menu and what each row does: two
; dialogs titled from the extension's manifest name, a separator, and the
; project page opened in the browser. The extension runs in a child process
; (fixtures/platform_child_demo_extension_menu.ahk).
; ==============================================================================

#Requires AutoHotkey v2.0
#Include %A_LineFile%\..\..\..\..\support\platform_child.ahk

_TDEM_RowsAndWhatTheyDo() {
	PlatformChildExpect("demo_extension_menu.ahk", "menu",
		"row <ext.demo.open_demo_gui>",
		"row <ext.demo.show_info>",
		"separator 0",
		"row <ext.demo.visit_docs>",
		"click 1",
		"box text=<ext.demo.gui_message> title=Demo name options=OK",
		"click 2",
		"box text=Extension : Demo name / Version : 1.0.0 title=Info options=OK",
		"click 3",
		"run https://github.com/adrienm7/ergopti")
}
Test("demo extension menu: two dialogs, a separator and the project page", _TDEM_RowsAndWhatTheyDo)
