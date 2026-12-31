; tests/unit/menu/engine/test_demo_extension_menu.ahk

; ==============================================================================
; MODULE: Demo Extension Shortcuts Menu Tests
; DESCRIPTION:
; What the demo extension puts in the Shortcuts menu and what each row does: a
; message titled from the extension's manifest name, a separator, and the
; website opened in the browser. The extension runs in a child process
; (fixtures/platform_child_demo_extension_menu.ahk).
; ==============================================================================

#Requires AutoHotkey v2.0
#Include %A_LineFile%\..\..\..\..\support\platform_child.ahk

_TDEM_RowsAndWhatTheyDo() {
	PlatformChildExpect("demo_extension_menu.ahk", "menu",
		"row Say hello",
		"separator 0",
		"row Open the website",
		"click 1",
		"box text=Hello from Demo name! title=Demo name options=OK",
		"click 2",
		"run https://ergopti.fr")
}
Test("demo extension menu: a message, a separator and the website", _TDEM_RowsAndWhatTheyDo)
