; tests/unit/menu/builder/children/test_menu_init_child.ahk

; ==============================================================================
; MODULE: Tray Root With Recorded Neighbors
; DESCRIPTION:
; What each row of the tray root hands to its neighbors: the lists, commands and
; states of the submenus, the refusals, the boot marks and the deferred language
; menu. The process of fixtures/menu/tray_root_body.ahk holds recorded doubles of
; the renderer, the stage and every command.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include %A_ScriptDir%/support/filesystem_write_lock.ahk

_TMICH_Cases() {
	Report := _FSWL_Path()
	try {
		Code := RunWait('"' . A_AhkPath . '" /ErrorStdOut "' . _DriverDir . '\tests\fixtures\menu\tray_root_body.ahk" "'
			. Report . '"', , "Hide")
		AssertEqual(0, Code, "the process ends by itself")
		Lines := StrSplit(RTrim(FileRead(Report, "UTF-8"), "`n"), "`n")
		for Line in Lines
			AssertFalse(InStr(Line, "FAIL ", true), Line)
		AssertEqual("28 end", Lines.Length . " " . Lines[Lines.Length], "every case ran")
	} finally {
		if FileExist(Report)
			FileDelete(Report)
	}
}
Test("tray root: each row reaches its own lists, commands and states", _TMICH_Cases)
