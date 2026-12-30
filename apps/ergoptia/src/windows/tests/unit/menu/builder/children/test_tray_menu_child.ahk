; tests/unit/menu/builder/children/test_tray_menu_child.ahk

; ==============================================================================
; MODULE: Tray Menu Tables As Declared
; DESCRIPTION:
; The category tables menu/ui/tray_menu.ahk declares as the boot loads it, what it
; takes from the manifest, and its touchpad row. The process of
; fixtures/menu/tray_menu_body.ahk holds recorded doubles of the manifest and of the
; registry owner.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include %A_ScriptDir%/support/filesystem_write_lock.ahk

_TTMCH_Cases() {
	Report := _FSWL_Path()
	try {
		Code := RunWait('"' . A_AhkPath . '" /ErrorStdOut "' . _DriverDir . '\tests\fixtures\menu\tray_menu_body.ahk" "'
			. Report . '"', , "Hide")
		AssertEqual(0, Code, "the process ends by itself")
		Lines := StrSplit(RTrim(FileRead(Report, "UTF-8"), "`n"), "`n")
		for Line in Lines
			AssertFalse(InStr(Line, "FAIL ", true), Line)
		AssertEqual("4 end", Lines.Length . " " . Lines[Lines.Length], "every case ran")
	} finally {
		if FileExist(Report)
			FileDelete(Report)
	}
}
Test("tray tables: each category is declared once and the touchpad row tells its failures", _TTMCH_Cases)
