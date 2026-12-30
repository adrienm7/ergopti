; tests/unit/menu/builder/children/test_menu_engine_child.ahk

; ==============================================================================
; MODULE: Tray Feature Rows With Recorded Neighbors
; DESCRIPTION:
; What the feature rows show and what their clicks write: rows of features that do
; not exist, ticks, dates, letter titles, counts, and the live switch of a hotstring section, of a
; dynamic family and of the programmable hotstrings. The process of
; fixtures/menu/tray_feature_rows_body.ahk holds recorded doubles of the renderer,
; the manifest and the settings.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include %A_ScriptDir%/support/filesystem_write_lock.ahk

_TMENCH_Cases() {
	Report := _FSWL_Path()
	try {
		Code := RunWait('"' . A_AhkPath . '" /ErrorStdOut "' . _DriverDir . '\tests\fixtures\menu\tray_feature_rows_body.ahk" "'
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
Test("tray features: each row and click reaches its neighbors in order", _TMENCH_Cases)
