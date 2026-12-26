; tests/fixtures/settings/paths_editor_startup_window_checks.ahk

; ==============================================================================
; MODULE: Paths Editor Startup Window Checks
; DESCRIPTION:
; The ports and checks of the owned editor child that look at what the person at
; the window gets: its frame, its page, its folder picker and its refusals.
; ==============================================================================

#Requires AutoHotkey v2.0





; ============================
; ============================
; ======= 1/ Ports ===========
; ============================
; ============================

WebView_SharedEnvironment(Loader) {
	global _PWSO
	; The environment wait pumps messages: the user's close can land in it.
	if _PWSO.Mode == "close-environment" {
		_PWSO.CloseSent := 1
		_PathsEdWeb_Close(_PWSO.Windows[1])
	}
	return { Passive: true }
}

; Ports the current page's messages reach: the folder picker and the page.
Ui_DirSelect(RootDir, Options, Prompt, Title, OwnerHwnd) {
	global _PWSO
	_PWSO.PickRoots.Push(RootDir)
	return "E:\Picked"
}
LoggerLogsDir() => "D:\logs\mine\"

class _PWSO_Message {
	__New(Text) {
		this.Text := Text
	}
	TryGetWebMessageAsString() => this.Text
}

class WebView2 {
	static create(Hwnd, Callback?, Environment := 0) {
		_PWSO_Require(!IsSet(Callback) && Environment.Passive,
			"The production call must use its synchronous constructor contract.")
		return _PWSO_Create(Hwnd)
	}
}




; =============================
; =============================
; ======= 2/ Checks ===========
; =============================
; =============================

; What the person at the open editor gets: a resizable window, a page without
; developer tools that holds the keyboard, and a picker for the folder asked.
_PWSO_CheckCurrentWindow() {
	global _PWSO, _PathsEdWeb_SessionEpoch
	Controller := _PWSO.Controllers[1], View := Controller.CoreWebView2
	_PWSO_Require(WinGetStyle("ahk_id " . _PWSO.Hwnds[1]) & 0x40000, "The editor window can be resized.")
	_PWSO_Require(View.Settings.HasOwnProp("AreDevToolsEnabled") && !View.Settings.AreDevToolsEnabled,
		"The page offers no developer tools.")
	_PWSO_Require(Controller.Focuses == 1, "The page holds the keyboard without a click.")
	_PathsEdWeb_OnWebMessage(_PathsEdWeb_SessionEpoch, 0,
		_PWSO_Message('{"action":"browse","target":"logs"}'))
	Started := A_TickCount
	while !View.Scripts.Length && A_TickCount - Started < EnvGet("ERGOPTI_TEST_SETTLE_MS")
		Sleep(10) ; host-bound: the deferred picker runs from its own one-shot timer
	_PWSO_Require(_PWSO.PickRoots.Length == 1 && _PWSO.PickRoots[1] == "*D:\logs\mine\",
		"Browsing the logs folder opens the picker on the logs folder.")
	_PWSO_Require(View.Scripts.Length == 1 && InStr(View.Scripts[1], '"E:/Picked/","logs"'),
		"The page receives the pick for the logs field.")
}

; The loader vanished: the editor refuses before it creates any window.
_PWSO_CheckUnavailable() {
	global _PWSO, _PWSO_Refusals, _VendorDir
	FileDelete(_VendorDir . "\64bit\WebView2Loader.dll")
	Opened := _PathsEdWeb_TryOpen()
	_PWSO_Require(!Opened && _PWSO.Windows.Length == 0 && _PWSO_Refusals.Length == 1,
		"Without WebView2 the editor says so and shows no window.")
}

; A close that lands before any browser exists is the user's answer, not a
; failure to refuse.
_PWSO_CheckCloseOnEnvironment() {
	global _PWSO, _PWSO_Refusals
	Opened := _PathsEdWeb_TryOpen()
	_PWSO_Require(_PWSO.CloseSent == 1 && Opened == 1 && _PWSO_Refusals.Length == 0
		&& _PWSO.Controllers.Length == 0 && !DllCall("IsWindow", "Ptr", _PWSO.Hwnds[1], "Int"),
		"A window closed while it opens is consumed: no browser and no refusal.")
}

; A close that lands while the browser is being set up publishes nothing.
_PWSO_CheckCloseOnMapping() {
	global _PWSO, _PathsEdWeb_Gui, _PathsEdWeb_Controller, _PathsEdWeb_WebView
	global _PathsEdWeb_MsgSub, _PathsEdWeb_NavSub
	_PWSO_Require(!IsSet(_PathsEdWeb_Controller) && !IsSet(_PathsEdWeb_WebView)
		&& !IsSet(_PathsEdWeb_MsgSub) && !IsSet(_PathsEdWeb_NavSub) && !IsObject(_PathsEdWeb_Gui)
		&& _PWSO.Controllers[1].Closed == 1 && _PWSO.Controllers[1].CoreWebView2.Navigations == 0,
		"A window closed while the browser is being set up publishes no browser.")
}

; Reset is plumbing-only: the HWND survives until an explicit later Close.
_PWSO_CheckResetRetain() {
	global _PWSO, _PathsEdWeb_Gui
	Ready := _PWSO.ResetRetained && _PWSO.AliveAtReturn && _PWSO.Windows.Length == 1
		&& _PWSO.Controllers.Length == 1 && _PathsEdWeb_Gui == _PWSO.Windows[1]
		&& DllCall("IsWindow", "Ptr", _PWSO.Hwnds[1], "Int")
		&& _PWSO.CloseCalls == 1 && _PWSO.ActiveAtClose == 0 && _PWSO.AliveAtClose
		&& _PWSO.CreatedSubscriptions == 1 && _PWSO.ReleasedSubscriptions == 1 && !_PWSO.ReleasedInFlight
	FileAppend("OBSERVATION paths-subscription-retain ready=" . Ready . " reset=" . _PWSO.ResetRetained
		. " add_alive=" . _PWSO.AliveAtReturn . " closed=" . _PWSO.CloseCalls
		. " active_at_close=" . _PWSO.ActiveAtClose . "`n", "*", "UTF-8")
	_PWSO_Require(Ready, "Reset during add must retain this GUI after the returned handle and controller retire")
	_PathsEdWeb_Close(_PWSO.Windows[1])
	_PWSO_Require(!IsObject(_PathsEdWeb_Gui) && !DllCall("IsWindow", "Ptr", _PWSO.Hwnds[1], "Int")
		&& _PWSO.CloseCalls == 1, "later exact Close must destroy the retained GUI without a second controller close")
}
