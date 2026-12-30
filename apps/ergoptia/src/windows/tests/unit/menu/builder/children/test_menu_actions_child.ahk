; tests/unit/menu/builder/children/test_menu_actions_child.ahk

; ==============================================================================
; MODULE: Tray Actions With Their Production Ports
; DESCRIPTION:
; What the personal shortcuts row, the three log rows, the two application
; list rows and a disabled-entry row do once nothing replaces their production
; calls: Notepad on the created file, each opener's own answer, the picker on
; the saved list, and a save published to the watcher, the hotstrings and the
; tray. The process of
; fixtures/menu/tray_actions_body.ahk holds recorded doubles of those calls.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include %A_ScriptDir%/support/filesystem_write_lock.ahk

_TMACH_Cases() {
	Report := _FSWL_Path()
	try {
		Code := RunWait('"' . A_AhkPath . '" /ErrorStdOut "' . _DriverDir . '\tests\fixtures\menu\tray_actions_body.ahk" "'
			. Report . '"', , "Hide")
		AssertEqual(0, Code, "the process ends by itself")
		Lines := StrSplit(RTrim(FileRead(Report, "UTF-8"), "`n"), "`n")
		for Line in Lines
			AssertFalse(InStr(Line, "FAIL ", true), Line)
		AssertEqual("10 end", Lines.Length . " " . Lines[Lines.Length], "every case ran")
	} finally {
		if FileExist(Report)
			FileDelete(Report)
	}
}
Test("tray actions: each row reaches its production call and answers for it", _TMACH_Cases)
