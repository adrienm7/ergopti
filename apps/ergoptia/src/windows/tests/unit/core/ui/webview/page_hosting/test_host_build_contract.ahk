; tests/unit/core/ui/webview/page_hosting/test_host_build_contract.ahk

; ==============================================================================
; MODULE: WebView Host Build Contract Tests
; DESCRIPTION:
; What a page window is built with: its size, place and caption, the page's
; address, folders, seed and hardened settings, who gets the keyboard, what a
; refused or closed build leaves, and how its messages and scripts travel. Only
; the browser is replaced; every window stays hidden.
; ==============================================================================

#Requires AutoHotkey v2.0
#Include %A_LineFile%\..\..\..\..\..\..\support\core\timers_due.ahk

#Include %A_LineFile%\..\page_host_double.ahk

_HBCT_DefaultBuild(Host) {
	global _VendorDir, _SharedDir, _ReadingPrefsViews
	AssertTrue(Host._Build(), "the page opens")
	AssertEqual(_VendorDir . "\64bit\WebView2Loader.dll", Host.Loader)
	AssertEqual("220x120", Host.MinSize, "the manifest's smallest size")
	AssertEqual("show w300 h200 Center", Host.Log[1], "the manifest's size, centred")
	AssertEqual("create", Host.Log[2], "the window is shown before the browser reads its size")
	AssertEqual("map page.custom=" . _SharedDir . "/1", Host.Log[3])
	AssertEqual("seed window.__i18n_base='https://page.custom/core/i18n/data/locales/';window._i18n_locale='de';"
		. "window.__ergopti_reading={};", Host.Log[4], "the page starts in the driver's language")
	AssertTrue(RegExMatch(Host.Log[5], "^go https://page\.custom/ui/private/index\.html\?cb=\d+$") > 0, Host.Log[5])
	AssertEqual("fill", Host.Log[6])
	AssertEqual("focus 0", Host.Log[7], "the page takes the keyboard")
	AssertEqual(7, Host.Log.Length)
	AssertTrue(_ReadingPrefsViews.Has(ObjPtr(Host.WebView)), "a later reading choice reaches the open page")
	Settings := Host.WebView.Settings
	for Name in ["AreDevToolsEnabled", "AreDefaultContextMenusEnabled", "IsStatusBarEnabled",
			"AreBrowserAcceleratorKeysEnabled", "IsSwipeNavigationEnabled"]
		AssertTrue(Settings.%Name% == false && Settings.%Name% is Integer, Name . " is off")
	AssertEqual(WindowTitle(t("button.ok")), Host.Gui.Title)
	AssertEqual(StrUpper(SubStr(PageBackgroundOf(WebView_AppsAreDark()), 3)), StrUpper(Host.Gui.BackColor),
		"the window waits in the page's colour")
	for Control in Host.Gui {
		Control.GetPos(&X, &Y)
		AssertEqual("0,0", X . "," . Y, "the page has no margin")
		AssertEqual(Control.Hwnd, Host.Controller.ParentWindow)
	}
	AssertEqual(0, Host.Gui.MarginX)
	AssertEqual(0, Host.Gui.MarginY)
	AssertTrue(IsObject(Host.SafetyTimer), "a silent page is flushed after a delay")
	AssertFalse(Host.BuildActive)
	AssertThrows(() => (Host.BuildActive := true, Host._Build()), "an active build is not entered twice")
	Host.BuildActive := false
}
Test("page host: a window is built from the manifest (host-build-contract)", (*) => _HBCT_With(_HBCT_Entry(), Map(), _HBCT_DefaultBuild))

_HBCT_OptionBuild(Host) {
	global _SharedDir
	AssertTrue(Host._Build())
	AssertEqual("250x150", Host.MinSize, "the caller's smallest size")
	AssertEqual("show NoActivate w220 h120 x15 y25", Host.Log[1], "at its smallest size, where told")
	AssertEqual(WindowTitle("Contextual"), Host.Gui.Title)
	AssertEqual("", Host.Has("focus"), "a window shown without activation leaves the keyboard alone")
	AssertEqual("", Host.Has("seed"), "a page with its own seed is not seeded")
	AssertEqual("map page.second=C:\static/1", Host.Has("map page.second"))
	AssertEqual("", Host.Has("map incomplete"))
	AssertTrue(InStr(Host.Has("go "), "go https://page.custom/apps/other.html?cb=") == 1, "the caller's page")
}
Test("page host: the caller's options change the window and the page (host-build-contract)", (*) => _HBCT_With(_HBCT_Entry(),
	Map("Title", "Contextual", "MinSize", "250x150", "NoActivate", true, "SkipI18nSeed", true,
		"CustomHtmlPath", "/apps/other.html", "Place", (W, H) => { X: W - 205, Y: H - 95 },
		"ExtraVhosts", [Map("host", "page.second", "path", "C:\static"), Map("host", "incomplete"), Map("path", "C:\x"), 5]),
	_HBCT_OptionBuild))

_HBCT_MaximizedBuild(Host) {
	Host._Build()
	AssertEqual("show w300 h200 Center Maximize", Host.Log[1], "it restores to its own size")
	AssertTrue(Host.Has("seed ") != "", "an option set to false still seeds the page")
}
Test("page host: a maximized app keeps its size for the restore (host-build-contract)", (*) => _HBCT_With(
	Map("width", 300, "height", 200, "maximized", true, "title_key", "button.ok"), Map("SkipI18nSeed", false), _HBCT_MaximizedBuild))

_HBCT_UnavailableBuild(Host) {
	Host.Available := false
	AssertFalse(Host._Build())
	AssertEqual(0, Host.Log.Length, "no window flashes before the refusal")
	AssertEqual(0, Host.Gui)
	AssertTrue(Host.ResetDone, "a refused host is retired")
	AssertThrows(() => Host._Build(), "and never built again")
}
Test("page host: an unavailable browser opens no window (host-build-contract)",
	(*) => _HBCT_With(_HBCT_Entry(), Map(), _HBCT_UnavailableBuild))

_HBCT_FailedBuild(Host) {
	Shown := []
	Before := _Gui_ListOwn().Length
	Host.CreateError := "no controller"
	TestMsgBoxResponder((Text, *) => (Shown.Push(Text), ""))
	try AssertFalse(Host._Build())
	finally TestMsgBoxResponder("")
	AssertEqual(1, Shown.Length, "the user is told once")
	AssertEqual("show w300 h200 Center,create", ArrayJoin(Host.Log, ","), "nothing follows a refused browser")
	AssertEqual(0, Host.Gui)
	AssertEqual(Before, _Gui_ListOwn().Length, "its window is destroyed")
	AssertFalse(Host.BuildActive)
}
Test("page host: a refused browser is told and leaves no window (host-build-contract)",
	(*) => _HBCT_With(_HBCT_Entry(), Map(), _HBCT_FailedBuild))

_HBCT_CloseTellsOnce(Host) {
	Told := 0
	Host.Opts["OnClosed"] := () => Told += 1
	Host._Build()
	WebViewHost._Instances["private"] := Host
	Hwnd := Host.Gui.Hwnd, Epoch := Host.Epoch
	AssertTrue(WebViewHost.IsOpen("private"))
	AssertTrue(Host._OnClose(Host.Gui) == true, "the native close is handled here")
	AssertEqual("controller closed", Host.Log[Host.Log.Length])
	AssertFalse(DllCall("IsWindow", "Ptr", Hwnd, "Int"))
	AssertEqual(Epoch + 1, Host.Epoch, "its late callbacks are stale")
	AssertFalse(Host.HasOwnProp("Controller") || Host.HasOwnProp("WebView"), "the browser is let go")
	AssertFalse(Host.Ready || Host.ReadyFired)
	AssertEqual(0, Host.SafetyTimer)
	AssertFalse(WebViewHost.IsOpen("private"))
	Lines := Host.Log.Length
	Host.Close()
	AssertEqual(Lines, Host.Log.Length, "a second close does nothing")
	AssertEqual(1, Told, "the owner is told once")
}
Test("page host: closing gives everything back and tells its owner once (host-build-contract)",
	(*) => _HBCT_With(_HBCT_Entry(), Map(), _HBCT_CloseTellsOnce))

_HBCT_ResizeFillsThePage(Host) {
	Host._Build()
	Fills() {
		Count := 0
		for Line in Host.Log
			Count += Line == "fill"
		return Count
	}
	AssertEqual(1, Fills())
	Host._OnResize(Host.Gui, 0, 500, 400)
	AssertEqual(2, Fills())
	Host._OnResize(Host.Gui, 1, 900, 700)
	AssertEqual(3, Fills(), "maximizing too")
	Host._OnResize(Host.Gui, -1, 0, 0)
	AssertEqual(3, Fills(), "a minimized window has no size to fill")
	Host.CloseRequested := true
	Host._OnResize(Host.Gui, 0, 500, 400)
	Host.CloseRequested := false
	AssertEqual(3, Fills())
	Host.Close()
	Host._OnResize(0, 0, 500, 400)
	AssertEqual(3, Fills(), "nor has a closed one")
}
Test("page host: the page follows its window's size (host-build-contract)",
	(*) => _HBCT_With(_HBCT_Entry(), Map(), _HBCT_ResizeFillsThePage))





; ==================================================
; ==================================================
; ======= 1/ Messages, readiness and scripts =======
; ==================================================
; ==================================================

_HBCT_Message(Text) => { TryGetWebMessageAsString: (*) => Text }

_HBCT_MessagesReachTheOwner(Host) {
	Received := []
	Host.Opts["OnMessage"] := (Owner, Payload) => Received.Push(Payload)
	Host._Build()
	Send := (Text) => (Host.WebView.Message.Call(0, _HBCT_Message(Text)), TestTimersDue(30))
	Send('{"action":"save","on":true}')
	AssertEqual(1, Received.Length)
	AssertEqual("save", Received[1]["action"])
	AssertTrue(Received[1]["on"] == 1, "a boolean reads as a number by default")
	for Text in ["not json", "[1,2]", "5"]
		Send(Text)
	AssertEqual(1, Received.Length, "only an object is a message")
	Host.WebView.Message.Call(0, {})
	TestTimersDue(30)
	AssertEqual(1, Received.Length, "a message without a text is ignored")
	Host.Opts["LosslessJson"] := true
	Send('{"on":true}')
	AssertTrue(Received[2]["on"] == JSON_TRUE, "a lossless page keeps its booleans")
	Host.Opts.Delete("OnMessage")
	Send('{"action":"save"}')
	AssertEqual(2, Received.Length)
}
Test("page host: the page's messages reach its owner parsed (host-build-contract)",
	(*) => _HBCT_With(_HBCT_Entry(), Map(), _HBCT_MessagesReachTheOwner))

_HBCT_ReadyOnce(Host) {
	Ready := 0
	Host.Opts["OnReady"] := (Owner) => Ready += Owner == Host
	Host._Build()
	loop 201
		Host.Eval("s" . A_Index)
	AssertEqual(200, Host.Queue.Length, "a page that never answers keeps the last scripts")
	AssertEqual("s2", Host.Queue[1])
	AssertEqual("s201", Host.Queue[200])
	AssertEqual(0, Host.WebView.Scripts.Length, "nothing runs before the page is ready")
	Host.Queue := ["first", "second"]
	Host.WebView.Message.Call(0, _HBCT_Message("ready"))
	Host.WebView.Navigated.Call(0, 0)
	TestTimersDue(40)
	AssertEqual(1, Ready, "the page's own signal and its navigation count once")
	AssertEqual("first,second", ArrayJoin(Host.WebView.Scripts, ","), "the waiting scripts run in order")
	AssertEqual(0, Host.Queue.Length)
	Host.Eval("third")
	TestTimersDue(30)
	AssertEqual("third", Host.WebView.Scripts[3], "a ready page runs a script at once")
}
Test("page host: the waiting scripts run once the page is ready (host-build-contract)",
	(*) => _HBCT_With(_HBCT_Entry(), Map(), _HBCT_ReadyOnce))

_HBCT_NavigationIsEnough(Host) {
	Ready := 0
	Host.Opts["OnReady"] := (*) => Ready += 1
	Host._Build()
	Host.Eval("waiting")
	Host.WebView.Navigated.Call(0, 0)
	TestTimersDue(30)
	AssertEqual(1, Ready, "a page that says nothing is ready once loaded")
	AssertEqual("waiting", ArrayJoin(Host.WebView.Scripts, ","))
	AssertTrue(Host.Ready)
}
Test("page host: a loaded page is ready without a signal (host-build-contract)",
	(*) => _HBCT_With(_HBCT_Entry(), Map(), _HBCT_NavigationIsEnough))

_HBCT_SafetyFlush(Host) {
	Lines := []
	Host._Build()
	Host.Eval("late")
	LoggerSetTestSink((Line) => Lines.Push(Line))
	try {
		Host._SafetyFlush()
		Host._SafetyFlush()
	} finally LoggerClearTestSink()
	Told := 0
	for Line in Lines
		Told += InStr(Line, "private: page did not signal ready within timeout") > 0
	AssertEqual(1, Told, "the silent page is logged once")
	TestTimersDue(30)
	AssertEqual("late", ArrayJoin(Host.WebView.Scripts, ","))
	AssertFalse(Host.ReadyFired, "a flush does not pretend the page answered")
}
Test("page host: a silent page gets its scripts after the delay (host-build-contract)",
	(*) => _HBCT_With(_HBCT_Entry(), Map(), _HBCT_SafetyFlush))

_HBCT_ScriptResult(Host) {
	Answers := []
	Host._Build()
	Record := (Succeeded, Result) => Answers.Push(Succeeded . ":" . Result)
	AssertFalse(Host.EvalForResult("early()", Record))
	AssertEqual("0:", Answers[1], "a page not ready ran nothing")
	AssertThrows(() => Host.EvalForResult("x()", "not callable"))
	Host.Ready := true
	TestTimersHeld(() => (AssertTrue(Host.EvalForResult("now()", Record)),
		AssertEqual(1, Answers.Length, "the script runs out of the caller's callback")))
	TestTimersDue(30)
	AssertEqual('1:"page answer"', Answers[2], "the page's own answer")
	TestTimersHeld(() => (Host.EvalForResult("overtaken()", Record), Host.CloseRequested := true))
	TestTimersDue(30)
	Host.CloseRequested := false
	AssertEqual("0:", Answers[3], "a script overtaken by a close answers false")
	AssertEqual("now()", ArrayJoin(Host.WebView.Scripts, ","))
}
Test("page host: a script's answer reaches its caller (host-build-contract)",
	(*) => _HBCT_With(_HBCT_Entry(), Map(), _HBCT_ScriptResult))
