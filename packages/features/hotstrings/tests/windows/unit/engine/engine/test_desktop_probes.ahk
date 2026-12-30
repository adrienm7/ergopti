; tests/unit/hotstrings/engine/engine/test_desktop_probes.ahk

; ==============================================================================
; MODULE: Desktop Probes of the Hotstring Engine
; DESCRIPTION:
; What the engine reads of the window in front before it types: its program, its
; class and its title, and in a browser the completion its address bar selected.
; The window is this test's own; a fake worker answers for the browser.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include %A_ScriptDir%/support/core/timers_due.ahk





; ===========================================
; ===========================================
; ======= 1/ The application in front =======
; ===========================================
; ===========================================

; Runs Body(Window) with the resolver on the real desktop and a window in front.
_TDK_WithDesktop(Title, Body) {
	global _OUTPUT_HOST_IDENTITY_PROBE, _OUTPUT_HOST_METADATA_PROBE, _OUTPUT_HOST_TITLE_PROBE
	Saved := [_OUTPUT_HOST_IDENTITY_PROBE, _OUTPUT_HOST_METADATA_PROBE, _OUTPUT_HOST_TITLE_PROBE]
	OutputHostResolverConfigure()
	try _TDS_WithWindow(Title, Body)
	finally OutputHostResolverConfigure(Saved*)
}

_TDK_ReadsTheWindowInFront() {
	_TDK_WithDesktop("Minutes of the meeting", Body)
	Body(Window) {
		Host := OutputHostResolve(true)
		SplitPath(A_AhkPath, &Program)
		AssertTrue(Host["Valid"], "the window in front is read: " . Host["Failure"])
		AssertEqual(Window.Hwnd, Host["Hwnd"])
		AssertEqual(ProcessExist(), Host["Pid"])
		AssertEqual(Program, Host["Exe"], "its program")
		AssertEqual(WinGetClass("ahk_id " . Window.Hwnd), Host["Class"], "its class")
		AssertEqual("Minutes of the meeting", Host["Title"], "its title")
		AssertFalse(Host["TimedOut"])
		AssertEqual("", OutputHostResolve()["Title"], "the title is read only when asked")
	}
}
Test("desktop probes: the program, class and title of the window in front (desktop-probes)",
	_TDK_ReadsTheWindowInFront)

; A window that changed owner or closed is an error, never another window's data.
_TDK_RefusesAnotherProcess() {
	_TDK_WithDesktop("Mine", Body)
	Body(Window) {
		AssertEqual(ProcessExist(), _OutputHostForegroundIdentity()["Pid"])
		AssertThrows(() => _OutputHostReadMetadata(Window.Hwnd, ProcessExist() + 1), "the window belongs to another process")
		AssertThrows(() => _OutputHostReadMetadata(0, ProcessExist()), "no such window")
		OutputHostResolverConfigure(() => Map("Hwnd", Window.Hwnd, "Pid", ProcessExist() + 1))
		Host := OutputHostResolve()
		AssertFalse(Host["Valid"], "so nothing is typed there")
		AssertEqual("metadata_error", Host["Failure"])
	}
}
Test("desktop probes: a window that is no longer the same is refused (desktop-probes)", _TDK_RefusesAnotherProcess)





; ===============================================
; ===============================================
; ======= 2/ The address bar's completion =======
; ===============================================
; ===============================================

_TDK_InlineCompletionIsRead() {
	HSE_InlineCompletionConfigure(0)
	_TDS_WithBrowser(Body)
	Body(Window, Posted) {
		SplitPath(A_AhkPath, &Program)
		Host := Map("Exe", Program, "Hwnd", Window.Hwnd, "Title", "")
		AssertTrue(HSE_InlineCompletionWanted(Host, 3), "a browser with an idle worker is asked")
		AssertFalse(HSE_InlineCompletionWanted(Host, 0), "an expansion that erases nothing is not")
		for Row in [["ok", Map("Text", "def.com"), 4], ["ok", Map("Text", ""), 3], ["ok", Map(), 3],
				["failed", Map("Text", "def.com"), 3]] {
			Owner := Map("Backspaces", 3)
			Ran := { Count: 0 }
			; The worker's 60 ms are not spent by these checks.
			TestTimersHeld(AskThenAnswer.Bind(Row, Owner, Ran))
			Deadline := A_TickCount + TEST_NATIVE_SETTLE_TIMEOUT_MS
			while Ran.Count == 0 && A_TickCount < Deadline
				Sleep(5)
			AssertEqual(1, Ran.Count, "then is typed once")
			AssertEqual(Row[3], Owner["Backspaces"], "one more Backspace only for a selected completion")
		}
		UIASWState.post_fn := (*) => false
		AssertFalse(HSE_InlineCompletionSchedule(Map("Backspaces", 3), Host, (*) => 0, 0), "a refused request says so")

		AskThenAnswer(Row, Owner, Ran) {
			AssertTrue(HSE_InlineCompletionSchedule(Owner, Host, () => Ran.Count += 1, 0), "the worker is asked")
			Context := UIASWState.pending["context"]
			AssertEqual(Window.Hwnd, Context["Hwnd"], "about the browser's window")
			AssertEqual(WIGetFocusedControlToken(), Context["Control"], "and its focused field")
			AssertEqual(Program, Context["ProcName"])
			AssertEqual(0, Ran.Count, "the expansion waits for the answer")
			UIASW_Complete(Posted[Posted.Length][2], UIASWState.worker_generation, Row[1], Row[2])
		}
	}
}
Test("desktop probes: the worker reads what the address bar completed (desktop-probes)", _TDK_InlineCompletionIsRead)

; A browser too slow to answer is left alone for a while.
_TDK_SlowBrowserIsLeftAlone() {
	HSE_InlineCompletionConfigure(0)
	_TDS_WithBrowser(Body)
	HSE_InlineCompletionConfigure(0)
	Body(Window, Posted) {
		global _HSE_INLINE_BACKOFF_MS
		SplitPath(A_AhkPath, &Program)
		Host := Map("Exe", Program, "Hwnd", Window.Hwnd, "Title", "")
		Owner := Map("Backspaces", 2)
		HSE_InlineCompletionSchedule(Owner, Host, (*) => 0, 0)
		UIASW_Complete(Posted[1][2], UIASWState.worker_generation, "timeout", Map())
		AssertEqual(2, Owner["Backspaces"], "the exact count is typed")
		AssertFalse(HSE_InlineCompletionWanted(Host, 2), "it is not asked again at once")
		_HSE_InlineBackoff()[StrLower(Program)] := A_TickCount - _HSE_INLINE_BACKOFF_MS - 1
		AssertTrue(HSE_InlineCompletionWanted(Host, 2), "but it is after the pause")
		AssertFalse(_HSE_InlineBackoff().Has(StrLower(Program)), "which is then forgotten")
	}
}
Test("desktop probes: a browser that answered too late is left alone for a while (desktop-probes)",
	_TDK_SlowBrowserIsLeftAlone)

; Without a worker the expansion is typed at once, and one is started for the next.
_TDK_NoWorkerYet() {
	HSE_InlineCompletionConfigure(0)
	_TDS_WithBrowser(Body)
	Body(Window, Posted) {
		SplitPath(A_AhkPath, &Program)
		Host := Map("Exe", Program, "Hwnd", Window.Hwnd, "Title", "")
		UIASWState.pending := Map("deadline_fn", (*) => 0)
		AssertFalse(HSE_InlineCompletionWanted(Host, 2), "a busy worker is not waited for")
		UIASWState.pending := 0
		AssertEqual(WinGetClass("ahk_id " . WIGetFocusedControlToken()), _HSE_InlineFocusedClass(),
			"the focused field's class decides whether it is an address bar")
	}
}
Test("desktop probes: a busy worker leaves the expansion immediate (desktop-probes)", _TDK_NoWorkerYet)
