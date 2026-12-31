; tests/unit/updater/versions/test_versions_window.ahk

; ==============================================================================
; MODULE: Versions Window Lifetime Tests
; DESCRIPTION:
; Opens the Versions window over a browser double: what it shows, what its page
; is given before it draws, and what remains when it is closed, refused or
; replaced while it opens.
;
; FEATURES & RATIONALE:
; 1. The window, its events and its timers are the real ones, and the release
;    list comes from a request that never leaves the process.
; 2. A click that closes the window can arrive at any request it makes to its
;    browser, so a closure is tried at each one.
; ==============================================================================

#Requires AutoHotkey v2.0
#Include %A_LineFile%\..\..\..\..\support\updater\scripted_request.ahk
#Include %A_LineFile%\..\..\..\..\support\updater\webview_double.ahk





; ===========================
; ===========================
; ======= 1/ Fixtures =======
; ===========================
; ===========================

_UVW_Test(Name, Body) {
	Test("Versions window: " . Name, (*) => _UVW_Scope(Body))
}

; Runs one case with no Versions window open and GitHub answering with a list of
; one release; State["http"] is the request the window builds.
_UVW_Scope(Body) => _UTF_Scope((State, Browser) => _UVW_Case(Body, State, Browser))

_UVW_Case(Body, State, Browser) {
	global _CLW_LastList, _CLW_Channel, _CLW_FeedStarter
	Saved := _UpdaterTest_SaveRequestState()
	SavedList := _CLW_LastList, SavedChannel := _CLW_Channel, SavedStarter := _CLW_FeedStarter
	State["presented"] := []
	State["http"] := ScriptedUpdaterRequest({Status: 200, Text: _UVW_List()})
	try {
		_UpdaterTest_ResetRequestState()
		_CLW_FeedStarter := 0, _CLW_LastList := 0
		UpdaterDoubles_With([[WMPresentWindow, (Window) => State["presented"].Push(Window)]],
			() => ScriptedUpdaterRequest_Serve(State["http"], () => Body.Call(State, Browser)))
	} finally {
		Changelog_Close()
		TestTimerTurn()
		_CLW_LastList := SavedList, _CLW_Channel := SavedChannel, _CLW_FeedStarter := SavedStarter
		_UpdaterTest_RestoreRequestState(Saved)
	}
}

_UVW_List() => '[{"tag_name":"v2.0.0","body":"- a fix"}]'

; Opens the window on the main channel and says that its page is ready.
; @returns {Object} The page.
_UVW_Open(Browser, Channel := "main") {
	global _CLW_Gui
	Changelog_Open(Channel)
	AssertTrue(IsSet(_CLW_Gui), "the window opens")
	_UVW_Post(Browser.Page, "ready")
	return Browser.Page
}

; The page's own message for an action, Fields as JSON after it.
_UVW_Message(Action, Fields := "") {
	global _CLW_BridgeSessionToken
	return '{"action":"' . Action . '","session":"' . _CLW_BridgeSessionToken . '"' . (Fields == "" ? "" : "," . Fields) . "}"
}

_UVW_Post(Page, Action, Fields := "") => Page.Post(_UVW_Message(Action, Fields))

; The scripts a page received that begin with Head.
_UVW_Received(Page, Head) {
	Found := []
	for Script in Page.Scripts
		if SubStr(Script, 1, StrLen(Head)) == Head
			Found.Push(Script)
	return Found
}

_UVW_PressCross() {
	global _CLW_Gui
	PostMessage(0x10, 0, 0, , _CLW_Gui)
	TestTimerTurn()
}

; Nothing of the window is left, neither on screen nor held.
_UVW_AssertClosed(Browser, Label := "") {
	global _CLW_Gui, _CLW_Controller, _CLW_WebView, _CLW_MsgSub, _CLW_Request, _CLW_Queue, _CLW_Ready
	global _CLW_ActiveRequest, _CLW_ActiveRequestEpoch, _CLW_BridgeSessionToken, _CLW_ResetDone
	AssertEqual(false, IsSet(_CLW_Gui) || IsSet(_CLW_Controller) || IsSet(_CLW_WebView) || IsSet(_CLW_MsgSub)
		|| IsSet(_CLW_Request), Label . ": nothing of the window is held")
	AssertTrue(_CLW_Queue.Length == 0 && !_CLW_Ready && _CLW_ActiveRequest == 0 && _CLW_ActiveRequestEpoch == 0,
		Label . ": no work is left")
	AssertTrue(_CLW_BridgeSessionToken == "" && _CLW_ResetDone, Label . ": its page has no authority left")
	for Controller in Browser.Controllers
		AssertEqual(false, DllCall("IsWindow", "Ptr", Controller.ParentWindow, "Int"), Label . ": nothing stays on screen")
}





; ==========================
; ==========================
; ======= 2/ Opening =======
; ==========================
; ==========================

_UVW_Opens(State, Browser) {
	global _SharedDir, _CLW_Gui, _CLW_Queue
	Log := UpdaterLog_Of(() => Changelog_Open("dev"))
	Page := Browser.Page
	AssertTrue(RegExMatch(Page.Address, "^https://ergopti\.changelog/ui/changelog/index\.html\?cb=\d+$"), Page.Address)
	AssertContains(Log, "[START] [Changelog] Navigating to " . Page.Address . "…")
	AssertContains(Log, "[SUCCESS] [Changelog] Navigation issued for " . Page.Address . ".")
	AssertEqual(WindowTitle(t("changelog_window.window_title")), _CLW_Gui.Title)
	_CLW_Gui.GetClientPos(, , &Width, &Height)
	AssertTrue(Width == 860 && Height == 620, "the window has its shared size")
	AssertTrue(WinGetStyle(_CLW_Gui) & 0x40000, "the user can resize it")
	GuiCtrlFromHwnd(Browser.Controller.ParentWindow).GetPos(&X, &Y, &Width, &Height)
	AssertTrue(X == 0 && Y == 0 && Width == 860 && Height == 620, "the page covers it")
	AssertEqual(Integer(PageBackgroundOf(WebView_AppsAreDark())), Integer("0x" . _CLW_Gui.BackColor))
	AssertEqual(1, Browser.Controller.Focused.Length, "the page takes the keyboard")
	AssertTrue(Browser.Controller.Fills > 0)
	for Name in ["AreDevToolsEnabled", "AreDefaultContextMenusEnabled", "IsStatusBarEnabled",
		"AreBrowserAcceleratorKeysEnabled", "IsSwipeNavigationEnabled"]
		AssertEqual(false, Page.Options.%Name%, Name)
	AssertEqual(_SharedDir . "|1", Page.Folders["ergopti.changelog"])
	AssertEqual(1, ReadingPrefs_PushToOpen(), "it follows a change of the reading preferences")
	Page.Scripts.Length := 0
	TestTimerTurn()
	AssertEqual(0, Page.Scripts.Length, "nothing is sent to a page that is not ready")
	AssertEqual(0, State["http"].Sends)
	AssertEqual(0, State["presented"].Length)
}
_UVW_Test("it opens on the shared page", _UVW_Opens)

_UVW_Seeded(State, Browser) {
	global _I18nLocale, _CLW_BridgeSessionToken, UPDATER_CHANNEL
	Changelog_Open("dev")
	Token := _CLW_BridgeSessionToken
	AssertTrue(RegExMatch(Token, "^[0-9a-f]{32}$"), Token)
	Expected := "window.__i18n_base='https://ergopti.changelog/core/i18n/data/locales/';window._i18n_locale='" . _I18nLocale . "';"
		. ReadingPrefs_SeedScript() . "window.__changelog_gh_owner='adrienm7';window.__changelog_gh_repo='ergopti';"
		. 'window.__changelog_channel="dev";window.__subscribed_channel="' . UPDATER_CHANNEL . '";'
		. 'window.__channel_switch_restarts=true;window.__changelog_session="' . Token . '";' . _CLW_InstallSeed()
	AssertEqual(Expected, Browser.Page.Seeds[1])
	Changelog_Close()
	Changelog_Open("dev")
	AssertTrue(_CLW_BridgeSessionToken != Token, "each opening has a session of its own")
}
_UVW_Test("its page knows the repository, the channels and the session", _UVW_Seeded)

_UVW_FirstList(State, Browser) {
	global _I18nLocale, _SharedDir
	Page := _UVW_Open(Browser)
	AssertEqual(1, State["http"].Sends, "a page that is ready gets the releases")
	Words := FileRead(_SharedDir . "\core\i18n\data\locales\" . _I18nLocale . ".json", "UTF-8")
	AssertEqual(1, _UVW_Received(Page, "window._i18n_strings=" . Words
		. ";if(typeof window.i18n_apply==='function')window.i18n_apply(window._i18n_strings);").Length)
	AssertEqual(1, _UVW_Received(Page, "injectReleasesJson(" . JsonStringLiteral(_UVW_List()) . ',"main")').Length)
	AssertEqual(2, Page.Scripts.Length)
	Changelog_Close()
	SavedLocale := _I18nLocale
	try {
		_I18nLocale := "none"
		AssertEqual("window._i18n_strings={};if(typeof window.i18n_apply==='function')window.i18n_apply(window._i18n_strings);",
			_CLW_I18nApplyScript(), "a missing language leaves the page its own words")
	} finally _I18nLocale := SavedLocale
}
_UVW_Test("a page that is ready gets its words and the releases", _UVW_FirstList)

_UVW_SilentPage(State, Browser) {
	Delay := TimingsGet("ui", "webview_page_safety_flush_ms")
	AssertTrue(Delay > 100)
	UpdaterDoubles_With([[TimingsGet, (Section, Name) => (AssertEqual("ui webview_page_safety_flush_ms", Section . " " . Name), 5)]],
		() => _UVW_SilentCase(State, Browser))
}
_UVW_SilentCase(State, Browser) {
	Log := UpdaterLog_Of(() => (Changelog_Open("main"), _UVW_Until(() => Browser.Page.Scripts.Length >= 2, "the page is served")))
	Page := Browser.Page
	AssertContains(Log, "[WARNING] [Changelog] No 'ready' message from the page after the safety delay — flushing and fetching anyway.")
	AssertEqual(1, State["http"].Sends)
	AssertEqual(2, Page.Scripts.Length, "a page that never says it is ready is served all the same")
	AssertEqual("", UpdaterLog_Of(() => _CLW_SafetyFlush(_CLW_WindowEpoch)), "a page that is served is not waited for")
	TestTimerTurn()
	AssertEqual(1, State["http"].Sends, "once is enough")
}
; Waits for what the window's own timers do, then for what they armed.
_UVW_Until(Done, Message) {
	UpdaterWait_Until(Done, Message)
	TestTimerTurn()
}
_UVW_Test("a page that never says it is ready is served", _UVW_SilentPage)

_UVW_ReopenedPage(State, Browser) {
	global _CLW_WindowEpoch
	Changelog_Open("main")
	Closed := _CLW_WindowEpoch
	Changelog_Close()
	Changelog_Open("main")
	AssertEqual("", UpdaterLog_Of(() => _CLW_SafetyFlush(Closed)), "the new page is not said to be late")
	TestTimerTurn()
	AssertEqual(0, State["http"].Sends, "the new page is still waited for")
	AssertEqual(0, Browser.Page.Scripts.Length)
}
_UVW_Test("the delay of a closed window says nothing of the next one", _UVW_ReopenedPage)

_UVW_NavigationRefused(State, Browser) {
	Browser.Hooks["navigate"] := _UVW_Refuse
	Log := UpdaterLog_Of(() => Changelog_Open("main"))
	AssertContains(Log, "[ERROR] [Changelog] Navigate failed for " . Browser.Page.Address . ": The browser refused.")
	AssertEqual(0, InStr(Log, "Navigation issued"))
}
_UVW_Refuse(*) {
	throw ValueError("The browser refused")
}
_UVW_Test("a page that cannot be opened is logged", _UVW_NavigationRefused)

_UVW_NoBrowser(State, Browser) {
	global WebView2, _CLW_Gui
	WebView2 := unset
	Built := []
	UpdaterDoubles_With([[_CLW_BuildWindow, (*) => Built.Push(1)]], () => Changelog_Open("main"))
	AssertEqual(0, Built.Length, "no window flashes on the screen")
	AssertEqual(1, State["boxes"].Length, "without a browser the user learns how to get one")
	AssertEqual(t("webview.required"), State["boxes"][1])
	AssertEqual(false, IsSet(_CLW_Gui))
}
_UVW_Test("without a browser it refuses in words", _UVW_NoBrowser)

_UVW_Refused(State, Browser) {
	Browser.Hooks["create"] := _UVW_Refuse
	Log := UpdaterLog_Of(() => Changelog_Open("main"))
	AssertContains(Log, "[ERROR] [Changelog] WebView2 create failed: The browser refused.")
	AssertContains(Log, "The Versions window cannot open: WebView2 is required (The browser refused).")
	AssertEqual(1, State["boxes"].Length)
	Browser.Controller.Close()
	_UVW_AssertClosed(Browser, "refused")
	Browser.Hooks["create"] := () => (_UVW_PressCross(), _UVW_Refuse())
	Changelog_Open("main")
	AssertEqual(1, State["boxes"].Length, "a user who closed the window is told nothing")
	Browser.Controller.Close()
	_UVW_AssertClosed(Browser, "closed, then refused")
	; The window's disposal runs the message queue: another one can open there.
	Browser.Hooks["create"] := () => (_UVW_OpenAtDestroy(), _UVW_Refuse())
	Changelog_Open("main")
	AssertEqual(1, State["boxes"].Length, "the window that opened meanwhile speaks for itself")
	AssertEqual(4, Browser.Controllers.Length)
	AssertTrue(IsSet(_CLW_Gui) && _CLW_Controller == Browser.Controller)
	Browser.Controllers[3].Close()
}
; Opens another window when the current one is destroyed.
_UVW_OpenAtDestroy() {
	global _CLW_Gui
	Window := _CLW_Gui
	Window.DefineProp("Destroy", {Call: (This) => (This.DeleteProp("Destroy"), This.Destroy(), Changelog_Open("dev"))})
}
_UVW_Test("a browser that cannot start is explained once", _UVW_Refused)





; ==============================
; ==============================
; ======= 3/ Interrupted =======
; ==============================
; ==============================

_UVW_ClosedWhileOpening(State, Browser) {
	for Step in ["create", "page", "settings", "folder", "seed", "messages", "navigate", "fill", "focus"]
		_UVW_ClosedAt(State, Browser, Step)
	AssertEqual(0, State["boxes"].Length)
	AssertEqual(0, State["http"].Sends)
}
_UVW_ClosedAt(State, Browser, Step) {
	Browser.Asked.Length := 0
	Browser.Hooks[Step] := _UVW_PressCross
	Log := UpdaterLog_Of(() => Changelog_Open("main"))
	_UVW_AssertClosed(Browser, Step)
	AssertEqual(1, Browser.Count("close"), Step)
	Steps := ["create", "page", "settings", "folder", "seed", "messages", "navigate", "fill", "focus"]
	for Name in Steps {
		Reached := IsSet(Reached) ? Reached : true
		if !Reached
			AssertEqual(0, Browser.Count(Name), "closed at " . Step . ", it does not go on to " . Name)
		if Name == Step
			Reached := false
	}
	AssertEqual(Step == "create", InStr(Log,
		"[INFO] [Changelog] Changelog opening cancelled after its window was closed or replaced.") > 0, Step)
	AssertEqual(0, InStr(Log, "[ERROR]"), Step . "`n" . Log)
}
_UVW_Test("closing it while it opens ends it silently", _UVW_ClosedWhileOpening)

_UVW_ReplacedWhileOpening(State, Browser) {
	for Step in ["create", "page", "settings", "folder", "seed", "messages", "navigate", "fill", "focus"]
		_UVW_ReplacedAt(State, Browser, Step)
	AssertEqual(0, State["boxes"].Length)
}
_UVW_ReplacedAt(State, Browser, Step) {
	global _CLW_Gui, _CLW_Controller, _CLW_WebView, _CLW_MsgSub
	Browser.Hooks[Step] := () => (_UVW_PressCross(), Changelog_Open("dev"))
	Changelog_Open("main")
	New := Browser.Controller
	AssertTrue(_CLW_Controller == New && _CLW_WebView == New.Page && _CLW_MsgSub.Page == New.Page
		&& _CLW_Gui.Hwnd == DllCall("GetParent", "Ptr", New.ParentWindow, "Ptr"), Step . ": the new window holds its own parts")
	AssertEqual(0, New.Closes, Step)
	Page := New.Page
	State["http"].Sends := 0
	_UVW_Post(Page, "ready")
	AssertEqual(1, State["http"].Sends, Step . ": and its page is served")
	AssertContains(Page.Scripts[Page.Scripts.Length], '"dev"')
	Changelog_Close()
	_UVW_AssertClosed(Browser, Step)
}
_UVW_Test("a window opened while another one opens keeps its own", _UVW_ReplacedWhileOpening)

_UVW_ClosedWhileAppearing(State, Browser) {
	Show := Gui.Prototype.GetOwnPropDesc("Show")
	Replace(Then) => Gui.Prototype.DefineProp("Show", {Call: (Window, Options*) => (Show.Call.Call(Window, Options*), Then.Call())})
	try {
		Replace(_UVW_PressCross)
		Changelog_Open("main")
		AssertEqual(0, Browser.Asked.Length, "no browser starts for a window that closed")
		_UVW_AssertClosed(Browser, "while it appears")
		Replace(() => (_UVW_PressCross(), _UVW_Refuse()))
		Changelog_Open("main")
		_UVW_AssertClosed(Browser, "closed, then lost")
		Replace(_UVW_Refuse)
		AssertThrows(() => Changelog_Open("main"), "a window that cannot appear is an error")
		_UVW_AssertClosed(Browser, "a window that cannot appear")
	} finally Gui.Prototype.DefineProp("Show", Show)
	AssertEqual(0, State["boxes"].Length)
}
_UVW_Test("closing it while it appears starts no browser", _UVW_ClosedWhileAppearing)

_UVW_ReplacedAtStart(State, Browser) {
	global _CLW_ActiveRequest, _CLW_ActiveRequestEpoch, _CLW_Channel
	; A request a former window left is stopped first, which runs the queue.
	Left := {Abort: (This) => Changelog_Open("dev")}
	_CLW_ActiveRequest := Left
	Changelog_Open("main")
	AssertEqual(1, Browser.Controllers.Length, "one window opens, the last one asked")
	AssertTrue(_CLW_Controller == Browser.Controller)
	AssertContains(Browser.Page.Seeds[1], '__changelog_channel="dev"')
	Windows := 0
	for Hwnd in WinGetList("ahk_class AutoHotkeyGUI ahk_pid " . ProcessExist())
		Windows += WinGetTitle(Hwnd) == WindowTitle(t("changelog_window.window_title"))
	AssertEqual(1, Windows)
}
_UVW_Test("a second opening replaces one that has not appeared", _UVW_ReplacedAtStart)

_UVW_ChannelChanged(State, Browser) {
	global _UpdaterChannelEpoch, UPDATER_REQUEST_ORIGIN_MANUAL
	Stale() {
		_UpdaterChannelEpoch += 1
	}
	Request := _Updater_NewRequestContext(UPDATER_REQUEST_ORIGIN_MANUAL)
	Stale()
	_CLW_OpenCapturedRequest("main", Request)
	AssertEqual(0, Browser.Asked.Length, "a click of a former channel opens nothing")
	Browser.Hooks["create"] := Stale
	Changelog_Open("main")
	_UVW_AssertClosed(Browser, "the channel changed while the browser started")
	Show := Gui.Prototype.GetOwnPropDesc("Show")
	Browser.Asked.Length := 0
	try {
		Gui.Prototype.DefineProp("Show", {Call: (Window, Options*) => (Show.Call.Call(Window, Options*), Stale())})
		Changelog_Open("main")
	} finally Gui.Prototype.DefineProp("Show", Show)
	AssertEqual(0, Browser.Asked.Length)
	_UVW_AssertClosed(Browser, "the channel changed while the window appeared")
}
_UVW_Test("a channel change ends an opening of the former one", _UVW_ChannelChanged)





; ==============================
; ==============================
; ======= 4/ Open Window =======
; ==============================
; ==============================

_UVW_Again(State, Browser) {
	global _CLW_Gui, _UpdaterChannelEpoch, _CLW_Channel
	Page := _UVW_Open(Browser)
	Changelog_Open("dev")
	TestTimerTurn()
	AssertTrue(State["presented"].Length == 1 && State["presented"][1] == _CLW_Gui, "the open window comes forward")
	AssertEqual(1, Browser.Controllers.Length)
	AssertEqual(2, State["http"].Sends)
	AssertEqual("injectReleasesJson(" . JsonStringLiteral(_UVW_List()) . ',"dev")', Page.Scripts[Page.Scripts.Length],
		"on the channel asked for")
	UpdaterDoubles_With([[WMPresentWindow, (Window) => _UpdaterChannelEpoch += 1]], () => Changelog_Open("main"))
	TestTimerTurn()
	AssertEqual(2, State["http"].Sends, "a channel that changed meanwhile fetches nothing")
	AssertEqual("dev", _CLW_Channel)
}
_UVW_Test("opening it again shows the channel asked for", _UVW_Again)

_UVW_NativeEvents(State, Browser) {
	global _CLW_Gui, _CLW_WindowEpoch
	; Escape reaches a window as the command 2, the title bar's cross as WM_CLOSE.
	for Name, Sent in Map("Escape", [0x111, 2], "cross", [0x10, 0]) {
		_UVW_Open(Browser)
		Epoch := _CLW_WindowEpoch
		PostMessage(Sent[1], Sent[2], 0, , _CLW_Gui)
		TestTimerTurn()
		_UVW_AssertClosed(Browser, Name)
		AssertEqual(Epoch + 1, _CLW_WindowEpoch, Name)
	}
	Page := _UVW_Open(Browser)
	Fills := Browser.Controller.Fills
	Former := Gui()
	_CLW_OnClose(Former)
	AssertTrue(IsSet(_CLW_Gui), "the event of a former window closes nothing")
	Former.Destroy()
	_CLW_Gui.Move(, , 900, 700)
	TestTimerTurn()
	AssertTrue(Browser.Controller.Fills > Fills, "the page follows the window's size")
	Fills := Browser.Controller.Fills
	_CLW_OnResize(_CLW_Gui, -1, 0, 0)
	AssertEqual(Fills, Browser.Controller.Fills, "a minimized window has no size to follow")
	Window := _CLW_Gui
	Changelog_Close()
	_CLW_OnResize(Window, 0, 10, 10)
	AssertEqual(Fills, Browser.Controller.Fills, "nor has a closed one")
	Changelog_Close()
	_CLW_OnClose()
	_UVW_AssertClosed(Browser)
}
_UVW_Test("Escape and the cross close it, and its page fills it", _UVW_NativeEvents)

; A part of the window that notes when it goes, and whether it could be interrupted.
class _UVW_Part {
	__New(Events, Name) => (this.Events := Events, this.Name := Name)
	Close() => this.Events.Push(this.Name . (A_IsCritical ? " critical" : ""))
	Destroy() => this.Close()
	Abort() => this.Close()
	__Delete() => this.Close()
}

_UVW_ClosingOrder(State, Browser) {
	global _CLW_Gui, _CLW_Controller, _CLW_WebView, _CLW_MsgSub, _CLW_ActiveRequest, _CLW_WindowEpoch, _CLW_RequestEpoch
	global _CLW_ResetDone
	Events := []
	_CLW_ResetDone := false
	_CLW_Gui := {Destroy: (This) => Events.Push("window")}
	_CLW_Controller := {Close: (This) => Events.Push("browser")}
	_CLW_ActiveRequest := {Abort: (This) => Events.Push("request")}
	_CLW_MsgSub := _UVW_Part(Events, "subscription")
	_CLW_WebView := _UVW_Part(Events, "page")
	WindowEpoch := _CLW_WindowEpoch, RequestEpoch := _CLW_RequestEpoch
	Changelog_Close()
	AssertEqual("request subscription browser page window", _UUC_Joined(Events),
		"the page is no longer heard before its browser closes, and the window goes last")
	AssertEqual(WindowEpoch + 1, _CLW_WindowEpoch)
	AssertEqual(RequestEpoch + 1, _CLW_RequestEpoch)
	AssertEqual(0, A_IsCritical)
}
_UVW_Test("it is taken apart in order", _UVW_ClosingOrder)
