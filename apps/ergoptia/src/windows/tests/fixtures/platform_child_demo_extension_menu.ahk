; tests/fixtures/platform_child_demo_extension_menu.ahk

; ==============================================================================
; MODULE: Demo Extension Menu Fixture
; DESCRIPTION:
; Loads the demo extension's shortcuts menu over recorders: the menu rows it
; registers, the dialogs it shows and the address it opens. In a process of its
; own because Run is a built-in the suite must keep.
; ==============================================================================

#Include %A_LineFile%\..\platform_child_common.ahk
#Include %A_LineFile%\..\..\..\..\common\extensions\ergopti-demo\shortcuts\menu.ahk

global Rows := []

t(Key) => "<" . Key . ">"

; The extension's submenu: only the separator is added on it directly.
class RecordingMenu {
	Add(Args*) {
		Out("separator " . Args.Length)
	}
}

global TheMenu := RecordingMenu()

RegisterMenuItem(MenuObj, ItemName, Callback, *) {
	global Rows, TheMenu
	Out((MenuObj == TheMenu ? "row " : "foreign row ") . ItemName)
	Rows.Push(Callback)
	return 1
}

MsgBox(Text := "", Title := "", Options := "") {
	Out("box text=" . StrReplace(Text, "`n", " / ") . " title=" . Title . " options=" . Options)
	return "OK"
}

Run(Target, *) {
	Out("run " . Target)
}

; A tray click passes the item name, its position and the menu to the callback.
_Click(Index) {
	global Rows, TheMenu
	Out("click " . Index)
	Rows[Index].Call("label", Index, TheMenu)
}

_Menu() {
	global TheMenu
	BuildExtMenu_ergopti_demo(TheMenu, "Demo name")
	loop 3
		_Click(A_Index)
}

ChildMain(Map("menu", _Menu))
