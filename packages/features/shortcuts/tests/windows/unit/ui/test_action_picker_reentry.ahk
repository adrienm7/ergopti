; tests/unit/shortcuts/ui/test_action_picker_reentry.ahk

; ==============================================================================
; MODULE: Action Picker Reentrant Opening Tests
; DESCRIPTION:
; A close or a new request that arrives while the window shows, while a failure
; is logged or while a failed opening is cleaned up, and cleanups that fail.
; ==============================================================================

#Requires AutoHotkey v2.0

; The user closes the picker while its window is being shown.
_TAPE_ClosedInShow(F) {
	global _ActPickWeb_Gui
	Hwnds := []
	OnShow(Shown, lParam, Message, Hwnd) {
		global _ActPickWeb_Gui
		if Shown && IsObject(_ActPickWeb_Gui) && Hwnd == _ActPickWeb_Gui.Hwnd {
			Hwnds.Push(Hwnd)
			_ActPickWeb_Close()
		}
	}
	OnMessage(0x18, OnShow)
	try AssertTrue(F.Open())
	finally OnMessage(0x18, OnShow, 0)
	AssertEqual(1, Hwnds.Length, "the close arrived during the show")
	AssertEqual(0, F.Creations.Length, "no browser is built for a closed window")
	AssertFalse(DllCall("IsWindow", "Ptr", Hwnds[1]))
}
Test("action picker reentry: closed while showing builds no browser (action-picker-ui-reentry)",
	(*) => TAPW_With(TAPW_Host(), _TAPE_ClosedInShow))

_TAPE_ClosedWhileLogging(F) {
	Shown := []
	Sink(Line) {
		global _ActPickWeb_Gui
		F.Logs.Push(Line)
		if InStr(Line, "WebView2 create failed") && IsObject(_ActPickWeb_Gui)
			_ActPickWeb_Close()
	}
	F.CreateHook := () => _TAPE_Throw("slow failure")
	LoggerSetTestSink(Sink)
	TestMsgBoxResponder((Text, Title, Options) => (Shown.Push(Text), ""))
	try AssertTrue(F.Open())
	finally TestMsgBoxResponder("")
	AssertEqual(0, Shown.Length, "a picker the user closed refuses nothing")
}
_TAPE_Throw(Message) {
	throw Error(Message)
}
Test("action picker reentry: closed while the failure is logged stays silent (action-picker-ui-reentry)",
	(*) => TAPW_With(TAPW_Host(), _TAPE_ClosedWhileLogging))

; Runs a fixture body with a scripted program discovery retirement.
_TAPE_WithInvalidate(Body, Invalidate) {
	Saved := ProgramProviderSession.Prototype.GetOwnPropDesc("Invalidate")
	ProgramProviderSession.Prototype.DefineProp("Invalidate", {Call: (Self) => Invalidate.Call()})
	try TAPW_With(TAPW_Host(), Body)
	finally ProgramProviderSession.Prototype.DefineProp("Invalidate", Saved)
}

; A newer request admitted while the failed opening is cleaned up speaks for itself.
_TAPE_SuccessorInCleanup() {
	State := {Fixture: 0, Armed: false}
	Newer := (Id) => 1
	Invalidate() {
		if State.Armed {
			State.Armed := false
			State.Fixture.CreateHook := 0
			AssertTrue(State.Fixture.Open(Map("confirm", Newer)))
		}
		return true
	}
	Fail() {
		State.Armed := true
		throw Error("first opening")
	}
	Body(F) {
		global _ActPickWeb_OnConfirm
		State.Fixture := F
		F.CreateHook := Fail
		Shown := []
		TestMsgBoxResponder((Text, Title, Options) => (Shown.Push(Text), ""))
		try AssertTrue(F.Open(), "the older request is consumed, not refused")
		finally TestMsgBoxResponder("")
		AssertEqual(0, Shown.Length)
		AssertEqual(Newer, _ActPickWeb_OnConfirm)
	}
	_TAPE_WithInvalidate(Body, Invalidate)
}
Test("action picker reentry: a successor admitted during cleanup is not refused over (action-picker-ui-reentry)",
	(*) => _TAPE_SuccessorInCleanup())

; The browser of a revoked opening refuses to close: said in the log.
_TAPE_RevokedCloseFails(F) {
	F.CreateHook := () => _ActPickWeb_Close()
	F.Browser.Fail["close controller"] := Error("stuck")
	AssertTrue(F.Open())
	AssertEqual(1, F.Logged("ERROR", "Retired browser cleanup failed: stuck."))
}
Test("action picker reentry: a revoked browser that will not close is logged (action-picker-ui-reentry)",
	(*) => TAPW_With(TAPW_Host(), _TAPE_RevokedCloseFails))

; The cleanup of a half-built picker fails: logged, and the browser's own error
; still reaches the caller.
_TAPE_CleanupFails() {
	Failure := Error("no subscription")
	Invalidate() {
		global _ActPickWeb_SubscriptionOwner
		if IsObject(_ActPickWeb_SubscriptionOwner) || _ActPickWeb_ResetDone
			throw ValueError("retirement broke")
		return true
	}
	Body(F) {
		global _ActPickWeb_RetiredHosts
		F.Browser.Fail["subscribe message"] := Failure
		Caught := 0
		try F.Open()
		catch Error as Seen
			Caught := Seen
		AssertEqual(Failure, Caught)
		AssertEqual(1, F.Logged("WARNING", "Failed browser cleanup remains pending (error_type=ValueError)."))
		AssertEqual(0, _ActPickWeb_RetiredHosts.Length, "the browser is still retired")
		AssertEqual(1, F.Browser.Count("close controller"))
	}
	_TAPE_WithInvalidate(Body, Invalidate)
}
Test("action picker reentry: a failed cleanup keeps the original error (action-picker-ui-reentry)",
	(*) => _TAPE_CleanupFails())
