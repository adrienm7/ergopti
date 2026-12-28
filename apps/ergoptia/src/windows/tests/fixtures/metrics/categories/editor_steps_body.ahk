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

; Another thread closes the page after it was read, just before the step that writes.
Case_ClosedBetween() {
	Reset(), View.lost := 3
	Same("0  0", _KLWAE_Refresh(Entry, 3, Request) . " " . Calls() . " " . Entry.Has("full_build_done"), "no new image is asked for a page that is gone")
	Reset(), View.lost := 3
	Window := Dialog(), Calls()
	Same("0 0 0", _KLWAE_TrackPicker(Entry, 3, Request, Window, Map("name", "list")) . " " . Request.Has("native_gui") . " " . Request.Has("receipt"))
	Window.Destroy()
}

Child_RunCases(Reset, Case_OwnRequest, Case_NoWindow, Case_ClosedBetween)
