; tests/unit/updater/windows/test_update_check_ends.ahk

; ==============================================================================
; MODULE: Update Check Window Ends Tests
; DESCRIPTION:
; How the update-check window opens, answers and goes: what the user sees of its
; host window, what an action reports, and what is freed when it closes.
;
; FEATURES & RATIONALE:
; 1. The browser and the host window go in two steps that can each be refused or
;    interrupted, so a case refuses one step and looks at the other.
; ==============================================================================

#Requires AutoHotkey v2.0





; ==========================
; ==========================
; ======= 1/ Opening =======
; ==========================
; ==========================

_UUE_Test(Name, Body) {
	Test("update-check ends: " . Name, (*) => _UUC_Scope(Body))
}

_UUE_OnScreen(State, Browser) {
	global _UC_Gui
	Loaders := []
	UpdaterDoubles_With([[WebView_SharedEnvironment, (Loader) => (Loaders.Push(Loader), Browser)]], () => _UUC_Open(Browser))
	AssertTrue(FileExist(Loaders[1]) && !DirExist(Loaders[1]), "the shipped loader starts the browser: " . Loaders[1])
	AssertTrue(DllCall("IsWindowVisible", "Ptr", _UC_Gui.Hwnd, "Int"), "the window stays on screen once open")
	AssertEqual("", GuiCtrlFromHwnd(Browser.Controller.ParentWindow).Text, "no text shows behind the page")
}
_UUE_Test("it stays on screen, empty until its page draws", _UUE_OnScreen)

_UUE_InOneStep(State, Browser) {
	ChosenInstall_Undivided(() => AssertTrue(UpdateCheck_Begin(_UUC_Request(), "1.0.0")))
	ChosenInstall_Undivided(() => AssertTrue(_UpdateCheck_CloseWindow()))
	_UUC_AssertClosed(Browser)
}
_UUE_Test("it is taken and given back in one step", _UUE_InOneStep)

_UUE_BrokenAtTheEnd(State, Browser) {
	; By then the window holds its browser, its page and its messages.
	UpdaterDoubles_With([[WebView_TakeFocus, _UUC_Refuse]],
		() => AssertEqual(false, UpdateCheck_Begin(_UUC_Request(), "1.0.0")))
	_UUC_AssertClosed(Browser, "broken at its last step")
	AssertEqual(1, State["boxes"].Length)
}
_UUE_Test("a window that breaks at its last step is forgotten whole", _UUE_BrokenAtTheEnd)

_UUE_StillClosing(State, Browser) {
	global _UC_RetiredHosts
	RefuseOnce(Controller) {
		Controller.DeleteProp("Close")
		throw Error("The browser stays")
	}
	Browser.Hooks["create"] := () => Browser.Controller.DefineProp("Close", {Call: RefuseOnce})
	Browser.Hooks["messages"] := _UUC_Refuse
	AssertEqual(false, UpdateCheck_Begin(_UUC_Request(), "1.0.0"))
	AssertEqual(1, _UC_RetiredHosts.Length, "a window whose browser stays is kept, to be closed later")
	AssertEqual(0, State["boxes"].Length, "and no message opens over it")
	AssertTrue(_UpdateCheck_CloseWindow())
	_UUC_AssertClosed(Browser)
}
_UUE_Test("a window that cannot close yet is kept", _UUE_StillClosing)

_UUE_ClosingOrder(State, Browser) {
	global _UC_MsgSub
	_UUC_Open(Browser)
	Events := []
	_UC_MsgSub := _UVW_Part(Events, "subscription")
	Browser.Hooks["close"] := () => Events.Push("browser")
	AssertTrue(_UpdateCheck_CloseWindow())
	AssertEqual("subscription browser", _UUC_Joined(Events), "its page is no longer heard before its browser closes, in an interruptible thread")
}
_UUE_Test("it is taken apart in order", _UUE_ClosingOrder)





; ==========================
; ==========================
; ======= 2/ Answers =======
; ==========================
; ==========================

_UUE_NoOffer(State, Browser) {
	global _UC_Release
	Request := _UUC_Open(Browser)
	_UUC_Offer(Request)
	Log := UpdaterLog_Of(() => AssertTrue(UpdateCheck_ShowResult(Request, Map("state", "up_to_date"))))
	AssertEqual(0, _UC_Release, "an answer without a release offers none")
	AssertContains(Log, "UpdateCheck: native script", "its scripts are logged under its name")
}
_UUE_Test("an answer without a release offers none", _UUE_NoOffer)

_UUE_NotPresented(State, Browser) {
	global _UC_PresentFn
	_UC_PresentFn := (*) => false
	Request := _UUC_Request()
	AssertEqual(false, UpdateCheck_Begin(Request, "1.0.0"))
	AssertEqual(false, UpdateCheck_ShowResult(Request, Map("state", "up_to_date")), "an answer that was refused is not said to be shown")
	_UC_PresentFn := (*) => true
	AssertTrue(UpdateCheck_ShowResult(Request, Map("state", "up_to_date")))
}
_UUE_Test("an answer that was refused is not shown", _UUE_NotPresented)

_UUE_SwitchWhileChecking(State, Browser) {
	_UUC_Open(Browser)
	Log := UpdaterLog_Of(() => Browser.Page.Post('{"action":"switch_channel","channel":"main"}'))
	AssertContains(Log, "[WARNING] [UpdateCheck] Refused a switch to 'main': the answer did not list it.")
	AssertEqual(0, InStr(Log, "[ERROR]"), Log)
}
_UUE_Test("a check that runs lists no other channel yet", _UUE_SwitchWhileChecking)

_UUE_ActionOutcomes(State, Browser) {
	global _UC_Gui, _UC_WindowEpoch
	Request := _UUC_Open(Browser)
	Release := _UUC_Offer(Request)
	Calls := []
	Effects := Map("open_url", (Url) => (Calls.Push("url:" . Url), true), "install", (Offered) => (Calls.Push(Offered.Tag), true),
		"close", () => Calls.Push("close"), "refuse_paused", () => Calls.Push("refuse"))
	AssertTrue(UpdateCheck_Perform("open_url", , Effects)["ok"])
	Outcome := UpdateCheck_Perform("update", , Effects)
	AssertTrue(Outcome["ok"] && Outcome["closed"])
	_UpdateCheck_HandleMessage(_UC_WindowEpoch, '{"action":"update"}', , Effects)
	AssertEqual("url: " . Release.Tag . " close " . Release.Tag . " close", _UUC_Joined(Calls), "a click made while running installs, then closes")
	AssertTrue(IsSet(_UC_Gui))
	Outcome := UpdateCheck_Perform("close")
	AssertTrue(Outcome["ok"] && Outcome["closed"], "closing is an action done")
	_UUC_AssertClosed(Browser)
}
_UUE_Test("each action says what it did", _UUE_ActionOutcomes)

; The user closed the window, or asked again, while an answer was being written.
_UUE_LateAnswer(State, Browser) {
	global _UC_State, _UC_Gui
	Late := Map("state", "available", "channel", "main", "current", "1.0.0", "latest", "2.0.0", "others", [])
	Present() => AssertEqual(false, _UpdateCheck_Present(Late, false, () => false), "a late answer is not shown")
	_UUC_Open(Browser)
	Shown := _UC_State, Sent := Browser.Page.Scripts.Length
	Present()
	AssertEqual(ObjPtr(Shown), ObjPtr(_UC_State), "the new check keeps its own state")
	AssertEqual(Sent, Browser.Page.Scripts.Length, "its page is told nothing")
	AssertTrue(_UpdateCheck_CloseWindow())
	Present()
	AssertEqual(0, _UC_State)
	_UUC_AssertClosed(Browser, "a closed window stays closed")
}
_UUE_Test("an answer that comes too late changes nothing", _UUE_LateAnswer)
