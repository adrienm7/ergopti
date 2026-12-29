; tests/unit/shortcuts/engine/workflows/test_editor_host_closed_binding.ahk

; ==============================================================================
; MODULE: User Workflows Editor, a binding left waiting (Windows)
; DESCRIPTION:
; The action picker's « New workflow… » waits for the workflow the user saves in
; the editor. A real WebViewHost that was never built stands for the window, so
; each way of closing it runs the host's own teardown.
;
; ROOT CAUSE ENCODED:
; Closing the editor without saving kept the waiting binding: a workflow created
; later, from the menu, was bound to a shortcut the user had given up on.
; ==============================================================================

#Requires AutoHotkey v2.0




; ============================================
; ============================================
; ======= 1/ A closed window =================
; ============================================
; ============================================

; Runs Body with the editor opening an unbuilt WebViewHost, or none at all.
_A5B_WithWindow(Opens, Body) {
	Windows := []
	Saved := WebViewHost.GetOwnPropDesc("TryOpen")
	Slot := _WorkflowEditorCreationSlot()
	Pending := Slot.Pending
	Slot.Pending := 0
	WebViewHost.DefineProp("TryOpen", { Call: (This, AppId, Opts) => Opens ? _A5B_Window(Windows, AppId, Opts) : "" })
	try _A5O_WithOwner(Map(), (Owner, *) => Body.Call(Windows))
	finally {
		WebViewHost.DefineProp("TryOpen", Saved)
		Slot.Pending := Pending
	}
}
_A5B_Window(Windows, AppId, Opts) {
	Window := WebViewHost()
	Window.AppId := AppId
	Window.Opts := Opts
	Windows.Push(Window)
	return Window
}

; A workflow saved from a window opened later, as from the menu.
_A5B_CreateLater() {
	WorkflowEditorSettleCreation(Map("workflows", [Map("id", "wf_later")]))
}

_A5B_Closed() {
	_A5B_WithWindow(true, _A5B_ClosedBody)
}
_A5B_ClosedBody(Windows) {
	Bound := []
	; The window's own cross, then the page's close button.
	for Way in [(Window) => Window.Close(), (Window) => Window.Opts["OnMessage"].Call(Window, Map("action", "close"))] {
		AssertTrue(WorkflowsEditorOpenForBinding((Id) => Bound.Push(Id)))
		Way.Call(Windows[Windows.Length])
		AssertTrue(WorkflowsEditorOpen())
		_A5B_CreateLater()
		AssertEqual(0, Bound.Length, "a closed window leaves nothing waiting")
	}
	AssertTrue(WorkflowsEditorOpenForBinding((Id) => Bound.Push(Id)))
	_A5B_CreateLater()
	AssertEqual(1, Bound.Length, "an open window still binds what is created")
}
Test("workflows window: closing the editor forgets the waiting binding (a5-window)", _A5B_Closed)

_A5B_NoWindow() {
	_A5B_WithWindow(false, _A5B_NoWindowBody)
}
_A5B_NoWindowBody(Windows) {
	Bound := []
	AssertFalse(WorkflowsEditorOpenForBinding((Id) => Bound.Push(Id)))
	_A5B_CreateLater()
	AssertEqual(0, Bound.Length, "a window that could not open leaves nothing waiting")
}
Test("workflows window: an editor that cannot open forgets the waiting binding (a5-window)", _A5B_NoWindow)
