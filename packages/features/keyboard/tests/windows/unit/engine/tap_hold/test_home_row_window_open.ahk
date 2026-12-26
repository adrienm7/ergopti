; tests/unit/keyboard/engine/tap_hold/test_home_row_window_open.ahk

; ==============================================================================
; MODULE: Opening the home row window
; DESCRIPTION:
; The window with the driver's own ports behind it, over a tap_hold.toml of its own.
; The browser alone is played: a host that keeps what the page would run.
; ==============================================================================

#Requires AutoHotkey v2.0





; ===========================================
; ===========================================
; ======= 1/ A window with no browser =======
; ===========================================
; ===========================================

; keyboard/adapters/home_row_keys.ahk, which hooks the keyboard, is not in the suite.
global _THHI_NeedsReload := false
HomeRowKeysNeedReload() => _THHI_NeedsReload

; Opens the window over Text in a configuration folder of its own and runs
; Body(Window), whatever happens restored. Window.Say(Message) is the page speaking;
; it returns what the page got back, "" for nothing.
_THHI_WithWindow(Text, Body) {
	Fixture(TargetPath) {
		global CategoryEnabled, _THHI_NeedsReload
		SplitPath(TargetPath, , &Folder)
		DirCreate(Folder)
		FileAppend(Text, TargetPath, "UTF-8-RAW")
		Window := { Path: TargetPath, Folder: Folder, Ran: [], Closed: 0, Lines: [], Opts: 0 }
		Host := { Eval: (This, Script) => Window.Ran.Push(Script), Close: (This) => Window.Closed += 1 }
		Window.Host := Host
		Window.Say := (This, Message) => _THHI_Say(Window, () => Window.Opts["OnMessage"].Call(Host, Message))
		Window.Ready := (This) => _THHI_Say(Window, () => Window.Opts["OnReady"].Call(Host))
		LoggerSetTestSink((Line) => Window.Lines.Push(Line))
		try {
			AssertEqual(true, HomeRowWindow_Open((Opts) => (Window.Opts := Opts, Host)), "the window is open")
			Body.Call(Window)
		} finally {
			LoggerClearTestSink()
			CategoryEnabled["TapHolds"] := true, _THHI_NeedsReload := false
			_HomeRowState()["trace"] := 0
			HomeRowInstall("")
			DirDelete(Folder, true)
		}
	}
	_THHS_WithNativeFixture(Fixture)
}

; What the page receives while Speak runs, decoded, "" when nothing comes.
_THHI_Say(Window, Speak) {
	Before := Window.Ran.Length
	Speak.Call()
	if (Window.Ran.Length == Before)
		return ""
	AssertEqual(Before + 1, Window.Ran.Length, "one answer a message")
	return _THHI_Received(Window.Ran[Window.Ran.Length])
}

; The object a script hands the page, which may have left its receiver out.
_THHI_Received(Script) {
	Head := "if(window.receiveHomeRow)window.receiveHomeRow(", Tail := ")"
	AssertEqual(Head, SubStr(Script, 1, StrLen(Head)))
	AssertEqual(Tail, SubStr(Script, -1))
	Received := JsonParse(SubStr(Script, StrLen(Head) + 1, StrLen(Script) - StrLen(Head) - 1))
	AssertTrue(Received is Map, "the page is only handed something to draw")
	return Received
}

_THHI_Logged(Window, Text) {
	for Line in Window.Lines
		if InStr(Line, Text, true)
			return true
	return false
}





; ===============================
; ===============================
; ======= 2/ What it does =======
; ===============================
; ===============================

_THHI_OpensAndDraws() {
	Body(Window) {
		AssertEqual(t("home_row.title"), Window.Opts["Title"])
		AssertEqual(true, Window.Opts["RunsWhilePaused"], "a configuration window opens while the driver is paused")
		AssertTrue(_THHI_Logged(Window, "Opening the home row window."))
		State := Window.Ready()
		AssertEqual(300, State["settings"]["hold_ms"], "the user's own file")
		AssertTrue(State["board"].Has("presets"))
		AssertEqual(LayoutManager_ActiveId(), State["layout"])
		AssertEqual(_LayMgrWeb_Json(_KeyboardMap_Levels()), _LayMgrWeb_Json(State["levels"]), "the letters of the keyboard")
		AssertFalse(State["needs_restart"])
		AssertFalse(State.Has("fingering") || State.Has("reason"), "nothing to say of either")
	}
	_THHI_WithWindow("[home_row]`nhold_ms = 300`n", Body)
}
Test("home row window: it opens and draws the settings in force (home-row-window)", _THHI_OpensAndDraws)

_THHI_FingeringAndReason() {
	Body(Window) {
		global CategoryEnabled, _ConfigDir
		Path := StudioStore_ProfilePath(StudioStore_SharedSettings(), _ConfigDir)
		SplitPath(Path, , &Folder)
		DirCreate(Folder)
		FileAppend('{"schema":1,"profile":"{\"hands\":2}"}', Path, "UTF-8-RAW")
		CategoryEnabled["TapHolds"] := false
		State := Window.Ready()
		AssertEqual('{"hands":2}', State["fingering"], "the fingers the user set in the Studio")
		AssertEqual("home_row.off_reason", State["reason"], "why nothing happens while the Tap-Holds are off")
		FileDelete(Path)
		FileAppend("not a profile", Path, "UTF-8-RAW")
		CategoryEnabled["TapHolds"] := true
		State := Window.Say("ready")
		AssertFalse(State.Has("fingering"), "a profile that cannot be read is none")
		AssertFalse(State.Has("reason"))
		AssertEqual("", _HomeRowWindowFingering())
	}
	_THHI_WithWindow("", Body)
}
Test("home row window: it draws the user's fingering and says when nothing is on (home-row-window)", _THHI_FingeringAndReason)

_THHI_SavesAndRestarts() {
	Body(Window) {
		global _THHI_NeedsReload, _Stub_SentText
		Token := Window.Ready()["session"]
		State := Window.Say(Map("action", "set", "session", Token, "home_row", Map("enabled", 1, "hold_ms", 400)))
		AssertEqual("saved", State["notice"])
		AssertEqual(400, ParseTomlFile(Window.Path)["home_row"]["hold_ms"], "in the user's file")
		AssertTrue(HomeRowIsOn(), "and in force")
		Reloads := _Stub_SentText.Length
		AssertEqual("", Window.Say(Map("action", "restart", "session", Token)))
		AssertEqual(Reloads, _Stub_SentText.Length, "nothing to restart for")
		_THHI_NeedsReload := true
		AssertTrue(Window.Say("ready")["needs_restart"], "the letters have no hotkeys yet: the page offers a restart")
		AssertEqual("", Window.Say(Map("action", "restart", "session", Token)))
		AssertEqual(Reloads + 1, _Stub_SentText.Length)
		AssertEqual("reload_preserving_suspend", _Stub_SentText[_Stub_SentText.Length].kind, "a paused driver stays paused")
	}
	_THHI_WithWindow("", Body)
}
Test("home row window: it saves, and restarts when the letters need it (home-row-window)", _THHI_SavesAndRestarts)

_THHI_TellsThePageAndCloses() {
	Body(Window) {
		Token := Window.Ready()["session"], State := _HomeRowState()
		Window.Say(Map("action", "test", "session", Token, "on", 1))
		Before := Window.Ran.Length
		State["trace"].Call(_HomeRowScanCode("KeyF"), "modifier", "delay", 250)
		Deadline := A_TickCount + TEST_NATIVE_SETTLE_TIMEOUT_MS
		while (Window.Ran.Length == Before && A_TickCount < Deadline)
			Sleep(10)
		Decision := _THHI_Received(Window.Ran[Before + 1])["decision"]
		AssertEqual("KeyF modifier delay shift", Decision["code"] . " " . Decision["became"] . " " . Decision["why"]
			. " " . Decision["modifier"])
		AssertEqual(0, Window.Closed)
		AssertEqual("", Window.Say(Map("action", "cancel", "session", Token)))
		AssertEqual(1, Window.Closed, "the page's close closes the window")
		AssertTrue(_THHI_Logged(Window, "Home row window closed."))
		AssertEqual(0, State["trace"], "and the driver tells nobody")
	}
	_THHI_WithWindow("[home_row]`nenabled = true`n", Body)
}
Test("home row window: the page hears the driver until it closes (home-row-window)", _THHI_TellsThePageAndCloses)

_THHI_ClosedByItsFrame() {
	Body(Window) {
		Token := Window.Ready()["session"]
		Window.Say(Map("action", "test", "session", Token, "on", 1))
		AssertTrue(HasMethod(_HomeRowState()["trace"], "Call"))
		Window.Opts["OnClosed"].Call(Window.Host)
		AssertEqual(0, _HomeRowState()["trace"], "the cross of the window ends the session too")
		AssertEqual("", Window.Say("ready"), "a page on its way out is not answered")
	}
	_THHI_WithWindow("", Body)
}
Test("home row window: closing its frame ends its session (home-row-window)", _THHI_ClosedByItsFrame)

; Without a port of its own, the window is WebView2's, which may be missing.
_THHI_OpensInTheBrowser() {
	Asked := []
	Real := WebViewHost.GetOwnPropDesc("TryOpen")
	Answer := { Opened: true }
	WebViewHost.DefineProp("TryOpen", { Call: (This, AppId, Opts) => (Asked.Push(AppId, Opts["Title"]), Answer) })
	try {
		AssertEqual(true, HomeRowWindow_Open())
		Answer := ""
		AssertEqual(false, HomeRowWindow_Open(), "no window when the browser part is missing")
	} finally WebViewHost.DefineProp("TryOpen", Real)
	AssertEqual(4, Asked.Length)
	AssertEqual(WindowApp.HOME_ROW, Asked[1])
	AssertEqual(t("home_row.title"), Asked[2])
}
Test("home row window: it opens in the driver's browser window (home-row-window)", _THHI_OpensInTheBrowser)
