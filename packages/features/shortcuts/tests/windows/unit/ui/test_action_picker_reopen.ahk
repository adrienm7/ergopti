; tests/unit/shortcuts/ui/test_action_picker_reopen.ahk

; ==============================================================================
; MODULE: Action Picker Singleton And Window Tests
; DESCRIPTION:
; One picker only: a new request replaces the open one, and a request overtaken
; while it was being built gives way. The window's close button and resizing.
; ==============================================================================

#Requires AutoHotkey v2.0

_TAPR_Replaces(F) {
	global _ActPickWeb_Gui, _ActPickWeb_OnConfirm, _ActPickWeb_SessionEpoch
	First := (Id) => 1, Second := (Id) => 1
	AssertTrue(F.Open(Map("confirm", First)))
	OldWindow := _ActPickWeb_Gui.Hwnd, Epoch := _ActPickWeb_SessionEpoch
	AssertTrue(F.Open(Map("confirm", Second, "title", "Second")))
	AssertFalse(DllCall("IsWindow", "Ptr", OldWindow), "only one picker ever shows")
	AssertEqual(Second, _ActPickWeb_OnConfirm)
	AssertEqual(Epoch + 2, _ActPickWeb_SessionEpoch)
	AssertEqual(1, F.Browser.Count("close controller"), "the replaced browser is closed")
	AssertEqual(WindowTitle("Second"), WinGetTitle("ahk_id " . _ActPickWeb_Gui.Hwnd))
}
Test("action picker singleton: a second open replaces the first (action-picker-ui-reopen)",
	(*) => TAPW_With(TAPW_Host(), _TAPR_Replaces))

; A reset keeps its window; the next request still replaces it.
_TAPR_AfterReset(F) {
	global _ActPickWeb_Gui, _ActPickWeb_OnConfirm
	AssertTrue(F.Open())
	OldWindow := _ActPickWeb_Gui.Hwnd
	_ActPickWeb_Reset()
	Next := (Id) => 1
	AssertTrue(F.Open(Map("confirm", Next)))
	AssertFalse(DllCall("IsWindow", "Ptr", OldWindow))
	AssertEqual(Next, _ActPickWeb_OnConfirm, "the new request opens")
	AssertEqual(2, F.Creations.Length)
}
Test("action picker singleton: a reset window is still replaced (action-picker-ui-reopen)",
	(*) => TAPW_With(TAPW_Host(), _TAPR_AfterReset))

; A request made while the older browser is being built wins.
_TAPR_OvertakenBuild(F) {
	global _ActPickWeb_Gui, _ActPickWeb_OnConfirm
	Older := (Id) => 1, Newer := (Id) => 1
	Once() {
		if F.Creations.Length == 1
			AssertTrue(F.Open(Map("confirm", Newer, "title", "Newer")))
	}
	F.CreateHook := Once
	AssertTrue(F.Open(Map("confirm", Older, "title", "Older")))
	AssertEqual(Newer, _ActPickWeb_OnConfirm)
	AssertEqual(WindowTitle("Newer"), WinGetTitle("ahk_id " . _ActPickWeb_Gui.Hwnd))
	AssertEqual(2, F.Creations.Length)
}
Test("action picker singleton: an opening overtaken in its browser gives way (action-picker-ui-reopen)",
	(*) => TAPW_With(TAPW_Host(), _TAPR_OvertakenBuild))

; The same while the old picker is being closed to make room.
_TAPR_OvertakenClose(F) {
	global _ActPickWeb_Gui, _ActPickWeb_OnConfirm
	AssertTrue(F.Open())
	Newer := (Id) => 1
	Once() {
		F.Browser.Hooks.Delete("close controller")
		AssertTrue(F.Open(Map("confirm", Newer, "title", "Newer")))
	}
	F.Browser.Hooks["close controller"] := Once
	AssertTrue(F.Open(Map("title", "Older")))
	AssertEqual(Newer, _ActPickWeb_OnConfirm)
	AssertEqual(2, F.Creations.Length, "the older request builds nothing over its successor")
	AssertEqual(WindowTitle("Newer"), WinGetTitle("ahk_id " . _ActPickWeb_Gui.Hwnd))
}
Test("action picker singleton: an opening overtaken while replacing gives way (action-picker-ui-reopen)",
	(*) => TAPW_With(TAPW_Host(), _TAPR_OvertakenClose))

; A browser still waiting to be closed is retried first, and a request admitted
; during that retry wins.
_TAPR_OvertakenRetry(F) {
	global _ActPickWeb_RetiredHosts, _ActPickWeb_OnConfirm
	Newer := (Id) => 1
	Admit() {
		AssertTrue(F.Open(Map("confirm", Newer)))
	}
	Window := Gui()
	_ActPickWeb_RetiredHosts.Push({epoch: 0, gui: Window, controller: {Close: (Self) => Admit()}, view: 0,
		message: 0, navigation: 0, in_flight: false, retired: true, closing: false, closed: false, destroy: true})
	AssertTrue(F.Open(Map("confirm", (Id) => 1)))
	AssertEqual(Newer, _ActPickWeb_OnConfirm)
	AssertEqual(1, F.Creations.Length)
	AssertEqual(0, _ActPickWeb_RetiredHosts.Length)
}
Test("action picker singleton: a request admitted by a pending cleanup wins (action-picker-ui-reopen)",
	(*) => TAPW_With(TAPW_Host(), _TAPR_OvertakenRetry))

_TAPR_WindowClose(F) {
	global _ActPickWeb_Gui, _ActPickWeb_ResetDone
	AssertTrue(F.Open())
	Hwnd := _ActPickWeb_Gui.Hwnd
	PostMessage(0x10, 0, 0, , "ahk_id " . Hwnd)
	TAPW_Drain()
	AssertEqual(0, _ActPickWeb_Gui)
	AssertTrue(_ActPickWeb_ResetDone)
	AssertFalse(DllCall("IsWindow", "Ptr", Hwnd))
	AssertEqual(1, F.Browser.Count("close controller"))
}
Test("action picker window: its close button closes the picker (action-picker-ui-reopen)",
	(*) => TAPW_With(TAPW_Host(), _TAPR_WindowClose))

_TAPR_Resize(F) {
	global _ActPickWeb_Gui, _ActPickWeb_Controller
	AssertTrue(F.Open())
	for _, Control in _ActPickWeb_Gui
		F.Browser.ParentWindow := Control.Hwnd
	Fills := F.Browser.Count("fill")
	_ActPickWeb_Gui.Move(, , 700, 640)
	TAPW_Drain()
	AssertTrue(F.Browser.Count("fill") > Fills, "the page follows the window")
	for _, Control in _ActPickWeb_Gui {
		Control.GetPos(, , &Width)
		AssertTrue(Width > 600, "the host control was widened: " . Width)
	}
	_ActPickWeb_Gui.Move(, , 100, 100)
	TAPW_Drain()
	_ActPickWeb_Gui.GetClientPos(, , &Width, &Height)
	AssertEqual(360, Width, "the window keeps a readable width")
	AssertEqual(360, Height, "and height")

	Fills := F.Browser.Count("fill")
	_ActPickWeb_OnResize(_ActPickWeb_Gui, -1, 0, 0)
	AssertEqual(Fills, F.Browser.Count("fill"), "a minimized window lays nothing out")
	_ActPickWeb_OnResize(_ActPickWeb_Gui, 0, 400, 400)
	AssertEqual(Fills + 1, F.Browser.Count("fill"))
	_ActPickWeb_OnResize(_ActPickWeb_Gui, 1, 400, 400)
	AssertEqual(Fills + 2, F.Browser.Count("fill"), "a maximized one does")
	_ActPickWeb_Controller := unset
	_ActPickWeb_OnResize(_ActPickWeb_Gui, 0, 400, 400)
	AssertEqual(Fills + 2, F.Browser.Count("fill"), "no browser, nothing to lay out")
}
Test("action picker window: resizing lays the page out, down to a minimum size (action-picker-ui-reopen)",
	(*) => TAPW_With(TAPW_Host(), _TAPR_Resize))
