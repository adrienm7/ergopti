; tests/unit/menu/builder/children/test_menu_submenus_child.ahk

; ==============================================================================
; MODULE: Tray Submenus With Recorded Neighbors
; DESCRIPTION:
; Which submenus a rebuild assembles and which rows each one is given: a
; category in its file's order or in the manifest's, the dynamic hotstrings, the
; languages and their counts, and what is refused. The process of
; fixtures/menu/tray_submenus_body.ahk holds recorded doubles of the category
; files, the manifest and the renderer.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include %A_ScriptDir%/support/filesystem_write_lock.ahk

_TMSCH_Cases() {
	Report := _FSWL_Path()
	try {
		Code := RunWait('"' . A_AhkPath . '" /ErrorStdOut "' . _DriverDir . '\tests\fixtures\menu\tray_submenus_body.ahk" "'
			. Report . '"', , "Hide")
		AssertEqual(0, Code, "the process ends by itself")
		Lines := StrSplit(RTrim(FileRead(Report, "UTF-8"), "`n"), "`n")
		for Line in Lines
			AssertFalse(InStr(Line, "FAIL ", true), Line)
		AssertEqual("14 end", Lines.Length . " " . Lines[Lines.Length], "every case ran")
	} finally {
		if FileExist(Report)
			FileDelete(Report)
	}
}
Test("tray submenus: each one is given its rows, boundaries and counts", _TMSCH_Cases)
