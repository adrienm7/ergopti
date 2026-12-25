; tests/fixtures/metrics/categories/category_model_body.ahk

; ==============================================================================
; MODULE: Application Category Model Child
; DESCRIPTION:
; What the open store knows of its file: the spelling of its names after it was read
; again, and whether something is still to be written after an edit.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include category_doubles.ahk

; The user's own editor wrote the file again, with another spelling.
Case_ReadAgain() {
	Files[STORE] := Text("CoDe.EXE work 2")
	Same(true, KL_AppCat_Reload())
	Same(true, KL_AppCat_Set("code.exe", "home"))
	Same(true, InStr(Files[STORE], '"CoDe.EXE":{"type":"home","score":2}', true) > 0, "the file keeps the names it was given")
}

Case_NothingLeft() {
	KL_AppCat_Get("late.exe")
	Same(1, KLAppCat.dirty, "an application seen for the first time waits for the next write")
	Same(true, KL_AppCat_Set("code.exe", "home"))
	Same("unknown 0, unknown 0", Record("late.exe"), "an edit writes it too")
	Same(0, KLAppCat.dirty, "nothing waits any more")
}

Child_RunCases(Reset, Case_ReadAgain, Case_NothingLeft)
