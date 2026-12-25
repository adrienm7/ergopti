; tests/unit/diagnostics/ui/test_error_dialog_window.ahk

; ==============================================================================
; MODULE: Error Window Lifecycle Tests (Windows)
; DESCRIPTION:
; Which window a late event may touch, what closing releases and in which order,
; what the page is sent and what its messages may make the host do.
; ==============================================================================

#Requires AutoHotkey v2.0





; ========================
; ========================
; ======= 1/ Fakes =======
; ========================
; ========================

; A host window, its content control and its controller, recording what is asked.
class _EDW_Window {
	__New(Calls) {
		this.Calls := Calls, this.WVC := 1
	}
	Hide() {
		this.Calls.Push("hide")
	}
	Destroy() {
		this.Calls.Push("destroy")
	}
	__Item[Name] => this.Control(Name)
	Control(Name) {
		this.Calls.Push(Name)
		return this
	}
	Move(X, Y, W, H) {
		this.Calls.Push("move " . X . " " . Y . " " . W . " " . H)
	}
}

class _EDW_Controller {
	__New(Calls) {
		this.Calls := Calls, this.Refuse := false
	}
	Close() {
		if this.Refuse
			throw Error("controller refused")
		this.Calls.Push("close")
	}
	Fill() {
		this.Calls.Push("fill")
	}
}

_EDW_Join(Calls) {
	Text := ""
	for Call in Calls
		Text .= Call . ";"
	return Text
}

; Publishes a fake open window.
_EDW_Open(Calls) {
	global _ED_Gui, _ED_Controller, _ED_WebView, _ED_Session, _ED_ResetDone, _ED_WindowEpoch, _ED_Busy, _ED_Folded
	_ED_Gui := _EDW_Window(Calls), _ED_Controller := _EDW_Controller(Calls), _ED_WebView := _EDX_Page()
	_ED_Session := Map("epoch", _ED_WindowEpoch), _ED_ResetDone := false, _ED_Busy := true, _ED_Folded := 3
	return _ED_Gui
}





; ========================================
; ========================================
; ======= 2/ Ownership And Closing =======
; ========================================
; ========================================

_EDW_CurrentBody() {
	global _ED_WindowEpoch, _ED_Session, _ED_ResetDone
	Window := _EDW_Open([])
	Epoch := _ED_WindowEpoch
	AssertTrue(_ErrorDialog_IsCurrent(Epoch))
	AssertTrue(_ErrorDialog_IsCurrent(Epoch, Window, _ED_Session))
	AssertFalse(_ErrorDialog_IsCurrent(Epoch - 1), "an earlier window")
	AssertFalse(_ErrorDialog_IsCurrent(Epoch, _EDW_Window([])), "another host")
	AssertFalse(_ErrorDialog_IsCurrent(Epoch, 0, Map()), "another session")
	AssertTrue(_ErrorDialog_SessionCurrent(Epoch, _ED_Session))
	AssertFalse(_ErrorDialog_SessionCurrent(Epoch - 1, _ED_Session))
	AssertFalse(_ErrorDialog_SessionCurrent(Epoch, Map()))
	AssertFalse(_ErrorDialog_SessionCurrent(Epoch, 0))
	_ED_ResetDone := true
	AssertFalse(_ErrorDialog_IsCurrent(Epoch), "a closed window")
}
Test("error window: late events of another window are refused (error-dialog-current)", _EDX_Isolated.Bind(_EDW_CurrentBody))

_EDW_CloseBody() {
	global _ED_WindowEpoch, _ED_Session, _ED_ResetDone, _ED_Busy, _ED_Folded, _ED_RetiredHosts, _ED_Gui
	Calls := []
	Window := _EDW_Open(Calls)
	Epoch := _ED_WindowEpoch
	AssertFalse(_ErrorDialog_CloseWindow(Epoch - 1), "a stale close does nothing")
	AssertFalse(_ErrorDialog_CloseWindow(Epoch, _EDW_Window([])), "nor one of another host")
	AssertEqual("", _EDW_Join(Calls))
	AssertEqual(true, _ED_Busy)
	AssertTrue(_ErrorDialog_CloseWindow(Epoch, Window))
	AssertEqual("hide;close;destroy;", _EDW_Join(Calls), "the controller closes while its window lives")
	AssertEqual(0, Window.WVC)
	AssertEqual(Epoch + 1, _ED_WindowEpoch)
	AssertEqual(0, _ED_Session)
	AssertEqual(true, _ED_ResetDone)
	AssertEqual(false, _ED_Busy)
	AssertEqual(0, _ED_Folded)
	AssertFalse(IsSet(_ED_Gui))
	AssertEqual(0, _ED_RetiredHosts.Length)
}
Test("error window: closing releases the controller before its window (error-dialog-close)", _EDX_Isolated.Bind(_EDW_CloseBody))

_EDW_RefusedReleaseBody() {
	global _ED_RetiredHosts, _ED_Controller
	Calls := []
	_EDW_Open(Calls)
	Controller := _ED_Controller
	Controller.Refuse := true
	AssertFalse(_ErrorDialog_CloseWindow(), "an unreleased controller is not a closed window")
	AssertEqual("hide;", _EDW_Join(Calls), "its window is not destroyed under it")
	AssertEqual(1, _ED_RetiredHosts.Length, "ownership is kept")
	AssertContains(_EDX_Logged(), "Retired host cleanup failed; exact ownership retained: controller refused.")
	_ErrorDialog_QueueHost(_ED_RetiredHosts[1])
	AssertEqual(1, _ED_RetiredHosts.Length, "a retained host is queued once")
	Controller.Refuse := false
	AssertTrue(_ErrorDialog_RetireHosts(), "a later drain releases it")
	AssertEqual("hide;close;destroy;", _EDW_Join(Calls))
	AssertEqual(0, _ED_RetiredHosts.Length)
}
Test("error window: a refused release is retained and retried (error-dialog-retire)", _EDX_Isolated.Bind(_EDW_RefusedReleaseBody))

_EDW_BuildingBody() {
	global _ED_RetiredHosts, _ED_OpeningHost, _ED_WindowEpoch
	Calls := []
	Window := _EDW_Open(Calls)
	Host := {Window: Window, Controller: 0, WebView: 0, Subscription: 0, Session: 0, Pending: 0,
		Building: true, Closing: false, Cancelled: false, Epoch: _ED_WindowEpoch}
	_ED_OpeningHost := Host
	AssertFalse(_ErrorDialog_CloseWindow(), "a window still being built is not released yet")
	AssertEqual(true, Host.Cancelled, "the opening is told it was closed")
	AssertEqual(0, _ED_OpeningHost)
	AssertEqual("hide;", _EDW_Join(Calls))
	AssertTrue(_ED_RetiredHosts.Length == 1 && _ED_RetiredHosts[1] == Host)
	Host.Building := false
	AssertTrue(_ErrorDialog_RetireHosts())
	AssertEqual("hide;destroy;", _EDW_Join(Calls))
}
Test("error window: closing during the opening leaves the release to it (error-dialog-building)", _EDX_Isolated.Bind(_EDW_BuildingBody))

_EDW_EventsBody() {
	global _ED_WindowEpoch, _ED_Controller
	Calls := []
	Window := _EDW_Open(Calls)
	Epoch := _ED_WindowEpoch
	_ErrorDialog_OnSize(Epoch, Window, -1, 700, 500)
	_ErrorDialog_OnSize(Epoch - 1, Window, 0, 700, 500)
	AssertEqual("", _EDW_Join(Calls), "a minimise or a stale resize moves nothing")
	_ErrorDialog_OnSize(Epoch, Window, 0, 700, 500)
	AssertEqual("ErrorDialogContent;move 0 0 700 500;fill;", _EDW_Join(Calls))
	Calls.Length := 0
	_ED_Controller := 0
	_ErrorDialog_OnSize(Epoch, Window, 1, 80, 60)
	AssertEqual("ErrorDialogContent;move 0 0 80 60;", _EDW_Join(Calls))
	Calls.Length := 0
	AssertEqual(true, _ErrorDialog_OnClose(Epoch - 1, Window))
	AssertEqual("", _EDW_Join(Calls), "a stale Close event closes nothing")
	AssertEqual(true, _ErrorDialog_OnClose(Epoch, Window), "the event is answered: the host closes itself")
	AssertEqual(Epoch + 1, _ED_WindowEpoch)
}
Test("error window: resize and close events follow only the current window (error-dialog-events)", _EDX_Isolated.Bind(_EDW_EventsBody))
