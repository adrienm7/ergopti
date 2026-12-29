; tests/unit/menu/builder/children/test_menu_rebuild_child.ahk

; ==============================================================================
; MODULE: Tray Rebuild With Recorded Neighbors
; DESCRIPTION:
; What a tray rebuild does from its first request on: the full root and its
; leaves, an AI menu lent by a request, the requests that wait for a busy owner,
; the publication, the live hotstring pass and the log level. The process of
; fixtures/menu/tray_rebuild_body.ahk holds recorded doubles of the menus, the
; registry and the settings file.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include %A_ScriptDir%/support/filesystem_write_lock.ahk

_TMRBCH_Cases() {
	Report := _FSWL_Path()
	try {
		Code := RunWait('"' . A_AhkPath . '" /ErrorStdOut "' . _DriverDir . '\tests\fixtures\menu\tray_rebuild_body.ahk" "'
			. Report . '"', , "Hide")
		AssertEqual(0, Code, "the process ends by itself")
		Lines := StrSplit(RTrim(FileRead(Report, "UTF-8"), "`n"), "`n")
		for Line in Lines
			AssertFalse(InStr(Line, "FAIL ", true), Line)
		AssertEqual("20 end", Lines.Length . " " . Lines[Lines.Length], "every case ran")
	} finally {
		if FileExist(Report)
			FileDelete(Report)
	}
}
Test("tray rebuild: the root, the live hotstrings and the log level each reach their neighbors", _TMRBCH_Cases)
