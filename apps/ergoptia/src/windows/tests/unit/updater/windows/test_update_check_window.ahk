; tests/unit/updater/windows/test_update_check_window.ahk

; ==============================================================================
; MODULE: Update Check Window Lifetime Tests
; DESCRIPTION:
; Opens the update-check window over a browser double: what it shows, what its
; page receives, and what is left when it is closed or refused while it opens.
;
; FEATURES & RATIONALE:
; 1. The window and its events are the real ones. A click that closes it can
;    arrive at any request it makes to its browser, so each one is tried.
; ==============================================================================

#Requires AutoHotkey v2.0
#Include %A_LineFile%\..\..\..\..\support\updater\scripted_request.ahk
#Include %A_LineFile%\..\..\..\..\support\updater\webview_double.ahk





; ===========================
; ===========================
; ======= 1/ Fixtures =======
; ===========================
; ===========================

_UUC_Test(Name, Body) {
	Test("update-check window: " . Name, (*) => _UUC_Scope(Body))
}

; Runs one case with no check begun and no window open, and leaves it so.
_UUC_Scope(Body) => _UTF_Scope((State, Browser) => _UUC_Case(Body, State, Browser))

_UUC_Case(Body, State, Browser) {
	global _UC_PresentFn, _UC_RetiredHosts, _UC_PendingHost, _UC_Gui, _UpdaterCheckState
	Saved := _UpdaterTest_SaveRequestState()
	SavedPresent := _UC_PresentFn, SavedRecord := _UpdaterCheckState
	State["presented"] := 0
	try {
		_UpdaterTest_ResetRequestState()
		_UC_PresentFn := 0
		_UpdaterCheckState := Map("seed", "ab12")
		UpdaterDoubles_With([[WMPresentWindow, (Window) => State["presented"] += 1]], () => Body.Call(State, Browser))
	} finally {
		_UpdateCheck_CloseWindow()
		_UUC_ClearState()
		_UC_PresentFn := SavedPresent, _UpdaterCheckState := SavedRecord
		_UpdaterTest_RestoreRequestState(Saved)
	}
	AssertTrue(_UC_RetiredHosts.Length == 0 && _UC_PendingHost == 0 && !IsSet(_UC_Gui), "no window is left behind")
}

_UUC_ClearState() {
	global _UC_RequestId, _UC_State, _UC_Release
	_UC_RequestId := 0, _UC_State := 0, _UC_Release := 0
}

_UUC_Request() {
	global UPDATER_REQUEST_ORIGIN_MANUAL
	return _Updater_NewRequestContext(UPDATER_REQUEST_ORIGIN_MANUAL, false, "dev")
}

; Opens the window for a new check whose page has asked for its state.
_UUC_Open(Browser) {
	Request := _UUC_Request()
	AssertTrue(UpdateCheck_Begin(Request, "1.0.0"))
	Browser.Page.Post("ready")
	return Request
}

_UUC_Release() => {Tag: "v2.0.0-dev.1", RawJson: "{}", Body: "- a fix"}

; Answers a check with a release to install, and one on another channel.
_UUC_Offer(Request, Others := [Map("channel", "main", "tag", "v1.5.0")]) {
	Release := _UUC_Release()
	AssertTrue(UpdateCheck_ShowResult(Request, Map("state", "available", "current", "1.0.0",
		"latest", Release.Tag, "others", Others, "release", Release)))
	return Release
}

; The last message the page received.
_UUC_Received(Page) {
	Script := Page.Scripts[Page.Scripts.Length]
	Head := "if(window.receiveUpdateCheck)window.receiveUpdateCheck("
	AssertEqual(Head, SubStr(Script, 1, StrLen(Head)))
	AssertEqual(")", SubStr(Script, -1))
	return JsonParse(SubStr(Script, StrLen(Head) + 1, -1))
}

_UUC_Refuse(*) {
	throw ValueError("The browser refused")
}

; The window is gone, with its check.
_UUC_AssertClosed(Browser, Label := "") {
	global _UC_ResetDone, _UC_Gui, _UC_Controller, _UC_WebView, _UC_MsgSub, _UC_State, _UC_Release, _UC_RequestId
	global _UC_RetiredHosts, _UC_PendingHost
	AssertTrue(_UC_ResetDone, Label)
	AssertEqual(false, IsSet(_UC_Gui) || IsSet(_UC_Controller) || IsSet(_UC_WebView) || IsSet(_UC_MsgSub),
		Label . ": nothing of the window is held")
	AssertTrue(_UC_State == 0 && _UC_Release == 0 && _UC_RequestId == 0, Label . ": its check is over")
	AssertTrue(_UC_RetiredHosts.Length == 0 && _UC_PendingHost == 0, Label . ": nothing is left to close")
	AssertEqual(false, DllCall("IsWindow", "Ptr", Browser.Controller.ParentWindow, "Int"), Label . ": nothing stays on screen")
}





; ==========================
; ==========================
; ======= 2/ Opening =======
; ==========================
; ==========================

_UUC_Opens(State, Browser) {
	global _SharedDir, _UC_Gui, _I18nLocale
	Request := _UUC_Request()
	Log := UpdaterLog_Of(() => AssertTrue(UpdateCheck_Begin(Request, "1.0.0")))
	AssertContains(Log, "[START] [UpdateCheck] Opening the update-check window…")
	AssertContains(Log, "[SUCCESS] [UpdateCheck] Update-check window opened.")
	AssertEqual(WindowTitle(t("update_check.window_title")), _UC_Gui.Title)
	_UC_Gui.GetClientPos(, , &Width, &Height)
	AssertTrue(Width == 480 && Height == 440, "the window has the size of the shared manifest")
	GuiCtrlFromHwnd(Browser.Controller.ParentWindow).GetPos(&X, &Y, &Width, &Height)
	AssertTrue(X == 0 && Y == 0 && Width == 480 && Height == 440, "the page covers it")
	AssertEqual(1, Browser.Controller.Fills)
	AssertEqual(Integer(PageBackgroundOf(WebView_AppsAreDark())), Integer("0x" . _UC_Gui.BackColor),
		"it has the page's color while the page loads")
	AssertEqual(1, Browser.Controller.Focused.Length, "the page takes the keyboard")
	Page := Browser.Page
	for Name in ["AreDevToolsEnabled", "AreDefaultContextMenusEnabled", "IsStatusBarEnabled", "AreBrowserAcceleratorKeysEnabled"]
		AssertEqual(false, Page.Options.%Name%, Name)
	AssertEqual(_SharedDir . "|1", Page.Folders["ergopti.updatecheck"])
	AssertTrue(RegExMatch(Page.Address, "^https://ergopti\.updatecheck/ui/update_check/index\.html\?cb=\d+$"), Page.Address)
	AssertEqual("window.__i18n_base='https://ergopti.updatecheck/core/i18n/data/locales/';window._i18n_locale='"
		. (IsSet(_I18nLocale) ? _I18nLocale : "en") . "';" . ReadingPrefs_SeedScript(), Page.Seeds[1],
		"the page speaks the user's language from its first paint")
	AssertEqual(1, ReadingPrefs_PushToOpen(), "and follows a change of the reading preferences")
	Page.Scripts.Length := 0
	TestTimerTurn()
	AssertEqual(0, Page.Scripts.Length)
	Page.Post("ready")
	AssertEqual("checking", _UUC_Received(Page)["state"])
	AssertEqual("dev", _UUC_Received(Page)["channel"])
	AssertEqual("1.0.0", _UUC_Received(Page)["current"])
	AssertTrue(_UUC_Received(Page)["latest"] == "" && _UUC_Received(Page)["others"].Length == 0)
	AssertEqual(0, State["presented"], "a window that opens needs no other push forward")
}
_UUC_Test("it opens on the shared page and tells what it checks", _UUC_Opens)

_UUC_Answers(State, Browser) {
	global _UC_Gui
	Request := _UUC_Open(Browser)
	Window := _UC_Gui
	_UUC_Offer(Request)
	AssertEqual(2, Browser.Page.Scripts.Length)
	AssertEqual("available", _UUC_Received(Browser.Page)["state"])
	AssertEqual(0, State["presented"], "an answer does not bring a covered window back")
	Next := _UUC_Request()
	AssertTrue(UpdateCheck_Begin(Next, "1.0.0"))
	AssertEqual(1, State["presented"], "a new check does")
	AssertTrue(_UC_Gui == Window && Browser.Controllers.Length == 1, "in the same window")
	AssertEqual("checking", _UUC_Received(Browser.Page)["state"])
	AssertEqual(false, UpdateCheck_ShowResult(Request, Map("state", "up_to_date")), "the former check's answer comes too late")
	AssertEqual(3, Browser.Page.Scripts.Length)
}
_UUC_Test("answers and new checks share one window", _UUC_Answers)

_UUC_ReplacedWhileShown(State, Browser) {
	Request := _UUC_Open(Browser)
	; Handing a script over runs the message queue: a click can come first.
	Newer := []
	Browser.Hooks["script"] := () => (Newer.Push(_UUC_Request()), UpdateCheck_Begin(Newer[1], "1.0.0"))
	AssertEqual(false, UpdateCheck_ShowResult(Request, Map("state", "up_to_date", "current", "1.0.0")),
		"an answer replaced by a new check was not shown")
	AssertEqual("checking", _UUC_Received(Browser.Page)["state"])
	Browser.Hooks["script"] := () => _UpdateCheck_CloseWindow()
	AssertEqual(false, UpdateCheck_ShowResult(Newer[1], Map("state", "up_to_date", "current", "1.0.0")),
		"nor was an answer whose window closed")
	_UUC_AssertClosed(Browser)
	AssertEqual(1, State["presented"])
	_UUC_Open(Browser)
	Browser.Hooks["script"] := () => _UpdateCheck_CloseWindow()
	UpdateCheck_Begin(_UUC_Request(), "1.0.0")
	_UUC_AssertClosed(Browser, "closed as a new check begins")
	AssertEqual(1, State["presented"])
}
_UUC_Test("an answer that was not shown says so", _UUC_ReplacedWhileShown)

_UUC_ClosedWhileOpening(State, Browser) {
	for Step in ["create", "page", "settings", "seed", "messages", "folder", "navigate", "fill", "focus"]
		_UUC_ClosedAt(State, Browser, Step)
	Browser.Asked.Length := 0
	Environment(Loader) {
		AssertTrue(FileExist(Loader) != "", "the shipped loader starts the browser")
		_UUC_PressCross()
		return Browser
	}
	UpdaterDoubles_With([[WebView_SharedEnvironment, Environment]],
		() => AssertEqual(false, UpdateCheck_Begin(_UUC_Request(), "1.0.0"), "while the browser starts"))
	AssertEqual(0, Browser.Asked.Length, "no page is opened for a window that closed")
	Show := Gui.Prototype.GetOwnPropDesc("Show")
	Started := []
	try {
		Gui.Prototype.DefineProp("Show", {Call: (Window, Options*) => (Show.Call.Call(Window, Options*), _UUC_PressCross())})
		UpdaterDoubles_With([[WebView_SharedEnvironment, (Loader) => (Started.Push(1), Browser)]],
			() => AssertEqual(false, UpdateCheck_Begin(_UUC_Request(), "1.0.0"), "while it appears"))
	} finally Gui.Prototype.DefineProp("Show", Show)
	AssertEqual(0, Started.Length, "no browser starts for a window that closed")
	AssertEqual(0, State["boxes"].Length)
}
_UUC_PressCross() {
	global _UC_Gui
	PostMessage(0x10, 0, 0, , _UC_Gui)
	TestTimerTurn()
}
_UUC_ClosedAt(State, Browser, Step) {
	Browser.Asked.Length := 0
	Visible := []
	Browser.Hooks[Step] := () => (Hwnd := _UC_Gui.Hwnd, _UUC_PressCross(),
		Visible.Push(DllCall("IsWindowVisible", "Ptr", Hwnd, "Int")))
	AssertEqual(false, UpdateCheck_Begin(_UUC_Request(), "1.0.0"), Step)
	AssertEqual(0, Visible[1], Step . ": the window leaves the screen at once")
	AssertEqual("close", Browser.Asked[Browser.Asked.Length], Step)
	AssertEqual(Step, Browser.Asked[Browser.Asked.Length - 1], Step . ": the opening stops there")
	_UUC_AssertClosed(Browser, Step)
}
_UUC_Test("closing it while it opens ends it silently", _UUC_ClosedWhileOpening)

_UUC_RefusedAt(State, Browser, Step, Told) {
	Request := _UUC_Request()
	Browser.Hooks[Step] := _UUC_Refuse
	Log := UpdaterLog_Of(() => AssertEqual(false, UpdateCheck_Begin(Request, "1.0.0"), Step))
	AssertContains(Log, "[ERROR] [UpdateCheck] WebView2 could not be created for the update-check window: The browser refused")
	AssertContains(Log, "The update-check window cannot open: WebView2 is required (The browser refused).")
	AssertEqual(Told, State["boxes"].Length, Step . ": the user learns how to repair it, once")
	_UUC_AssertClosed(Browser, Step)
	AssertEqual(false, UpdateCheck_ShowResult(Request, Map("state", "up_to_date")), Step . ": its answer opens nothing")
	AssertEqual(Told, State["boxes"].Length, Step)
}
_UUC_Refused(State, Browser) {
	for Step in ["create", "messages"]
		_UUC_RefusedAt(State, Browser, Step, A_Index)
	; The controller of the refused creation never reached the window.
	Browser.Controllers[1].Close()
	Browser.Hooks["create"] := () => (_UUC_PressCross(), _UUC_Refuse())
	AssertEqual(false, UpdateCheck_Begin(_UUC_Request(), "1.0.0"))
	AssertEqual(2, State["boxes"].Length, "a user who closed the window is told nothing")
	_UUC_AssertClosed(Browser)
	Browser.Controllers[3].Close()
}
_UUC_Test("a browser that cannot start is explained once", _UUC_Refused)

_UUC_NoBrowser(State, Browser) {
	global WebView2, _UC_RequestId
	WebView2 := unset
	Built := []
	UpdaterDoubles_With([[_UpdateCheck_NewWindow, () => Built.Push(1)]],
		() => AssertEqual(false, UpdateCheck_Begin(_UUC_Request(), "1.0.0")))
	AssertEqual(0, Built.Length, "without a browser no window flashes on the screen")
	AssertEqual(1, State["boxes"].Length)
	AssertEqual(0, _UC_RequestId)
}
_UUC_Test("without a browser it refuses in words", _UUC_NoBrowser)

_UUC_RefusedThenReopened(State, Browser) {
	global _UC_RequestId, _UC_ResetDone
	Next := _UUC_Request()
	Browser.Hooks["messages"] := _UUC_Refuse
	Browser.Hooks["close"] := () => UpdateCheck_Begin(Next, "1.0.0")
	AssertEqual(false, UpdateCheck_Begin(_UUC_Request(), "1.0.0"))
	AssertEqual(0, State["boxes"].Length, "the window that opened meanwhile speaks for itself")
	AssertTrue(_UC_RequestId == Next.RequestId && !_UC_ResetDone)
	Browser.Page.Post("ready")
	AssertEqual("checking", _UUC_Received(Browser.Page)["state"])
}
_UUC_Test("a check begun while the browser is refused stays", _UUC_RefusedThenReopened)





; ==========================
; ==========================
; ======= 3/ Closing =======
; ==========================
; ==========================

_UUC_NativeClosures(State, Browser) {
	global _UC_Gui, _UC_WindowEpoch
	; Escape reaches a window as the command 2, the title bar's cross as WM_CLOSE.
	for Name, Sent in Map("Escape", [0x111, 2], "cross", [0x10, 0]) {
		Request := _UUC_Open(Browser)
		Epoch := _UC_WindowEpoch
		AssertEqual(false, _UpdateCheck_CloseWindow(Epoch - 1), "an event of a former window closes nothing")
		AssertTrue(IsSet(_UC_Gui))
		PostMessage(Sent[1], Sent[2], 0, , _UC_Gui)
		TestTimerTurn()
		_UUC_AssertClosed(Browser, Name)
		AssertEqual(Epoch + 1, _UC_WindowEpoch, Name)
		AssertEqual(false, UpdateCheck_ShowResult(Request, Map("state", "up_to_date")), Name . ": the check's answer opens nothing")
	}
	Log := UpdaterLog_Of(() => (_UUC_Open(Browser), AssertTrue(_UpdateCheck_CloseWindow())))
	AssertContains(Log, "[INFO] [UpdateCheck] Update-check window closed.")
	Epoch := _UC_WindowEpoch
	Log := UpdaterLog_Of(() => AssertTrue(_UpdateCheck_CloseWindow()))
	AssertEqual("", Log, "closing nothing says nothing")
	AssertEqual(Epoch, _UC_WindowEpoch)
}
_UUC_Test("Escape and the cross close it", _UUC_NativeClosures)

_UUC_Abandoned(State, Browser) {
	global _UC_Gui
	Request := _UUC_Open(Browser)
	UpdateCheck_Abandon(_UUC_Request())
	AssertTrue(IsSet(_UC_Gui), "another check's end leaves the window open")
	Log := UpdaterLog_Of(() => UpdateCheck_Abandon(Request))
	AssertContains(Log, "[INFO] [UpdateCheck] The update check was cancelled; its window closes.")
	_UUC_AssertClosed(Browser)
	AssertEqual("", UpdaterLog_Of(() => UpdateCheck_Abandon(Request)))
	Request := _UUC_Request(), Visible := []
	Browser.Hooks["create"] := () => (Hwnd := _UC_Gui.Hwnd, UpdateCheck_Abandon(Request),
		Visible.Push(DllCall("IsWindowVisible", "Ptr", Hwnd, "Int")))
	AssertEqual(false, UpdateCheck_Begin(Request, "1.0.0"))
	AssertEqual(0, Visible[1], "a window that is still opening leaves the screen at once")
	_UUC_AssertClosed(Browser)
}
_UUC_Test("a canceled check closes its own window", _UUC_Abandoned)

; A window that gives way in the order of its Refusals.
class _UUC_Stubborn {
	__New(Events, Name, Refusals := 0) {
		this.Events := Events, this.Name := Name, this.Refusals := Refusals
	}
	Act() {
		this.Events.Push(this.Name)
		if this.Refusals-- > 0
			throw Error(this.Name . " refused")
	}
	Close() => this.Act()
	Destroy() => this.Act()
	Hide() => this.Events.Push("hide " . this.Name)
}

_UUC_RefusedClosures(State, Browser) {
	global _UC_RetiredHosts
	Events := []
	Host := {gui: _UUC_Stubborn(Events, "window", 1), controller: _UUC_Stubborn(Events, "browser", 1), closing: false, building: false}
	Other := {gui: _UUC_Stubborn(Events, "other"), closing: false, building: false}
	_UpdateCheck_QueueHost(Host)
	_UpdateCheck_QueueHost(Host)
	_UpdateCheck_QueueHost(Other)
	AssertEqual(2, _UC_RetiredHosts.Length, "a window waits once")
	Log := UpdaterLog_Of(() => AssertEqual(false, _UpdateCheck_RetireHosts()))
	AssertContains(Log, "[WARNING] [UpdateCheck] Window retirement failed; cleanup ownership retained: browser refused.")
	AssertEqual(2, Events.Length, "the window of a browser that stays open is kept, the next one goes")
	AssertTrue(_UC_RetiredHosts.Length == 1 && _UC_RetiredHosts[1] == Host)
	AssertEqual(false, _UpdateCheck_RetireHosts(), "then the window itself refuses")
	AssertEqual(false, Host.closing)
	Host.closing := true
	AssertEqual(false, _UpdateCheck_RetireHosts(), "a window already closing is not closed twice")
	Host.closing := false, Host.building := true
	AssertEqual(false, _UpdateCheck_RetireHosts(), "nor one that is still opening")
	AssertEqual(4, Events.Length)
	Host.building := false
	AssertTrue(_UpdateCheck_CloseWindow(), "a later closure tries again")
	AssertEqual("browser other browser window window", _UUC_Joined(Events), "and a closed browser is not closed again")
	AssertEqual(0, _UC_RetiredHosts.Length)
}
_UUC_Joined(Names) {
	Text := ""
	for Name in Names
		Text .= (A_Index == 1 ? "" : " ") . Name
	return Text
}
_UUC_Test("a window that refuses to close is tried again", _UUC_RefusedClosures)
