; tests/fixtures/metrics/categories/editor_steps_body.ahk

; ==============================================================================
; MODULE: Application Editor Steps Child
; DESCRIPTION:
; Which question a closing page takes back, and what a question that has no window
; ends with.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include apps_editor_doubles.ahk

Case_OwnRequest() {
	Asked := Map("active", true, "ports", Map()), Closing := Map("apps_editor_request", Asked)
	KLWV_RetireAppsEditor(Closing)
	Same("0 1", Asked["active"] . " " . Request["active"], "a page takes back its own question, not another page's")
	KLWV_RetireAppsEditor(Map())
	Same(1, Request["active"])
}

Case_NoWindow() {
	Child.answers["window"] := Refuse
	try _KLWAE_NativeDialog(Entry, 3, Request, "prompt", "title")
	catch Error as Failure
		Said := Failure.Message
	Same("it broke", Said)
	Same("window +OwnerN title", Calls())
}

Child_RunCases(Reset, Case_OwnRequest, Case_NoWindow)
