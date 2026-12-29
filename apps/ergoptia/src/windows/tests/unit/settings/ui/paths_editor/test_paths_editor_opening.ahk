; tests/unit/settings/ui/paths_editor/test_paths_editor_opening.ahk

; ==============================================================================
; MODULE: Folders Editor Opening Tests
; DESCRIPTION:
; What the folders editor asks of the browser when it opens, in which order, what
; its messages then do, and what a second request or a refusal leaves.
;
; FEATURES & RATIONALE:
; 1. The window is the editor's own native one; the browser is a recording
;    controller given by the variable the vendored binding fills in the driver.
; ==============================================================================

#Requires AutoHotkey v2.0





; ==========================
; ==========================
; ======= 1/ Harness =======
; ==========================
; ==========================

class _PEO_Settings {
	__New(Steps) {
		this.DefineProp("Steps", { Value: Steps })
	}
	__Set(Name, Params, Value) {
		this.Steps.Push(Name . "=" . Value)
	}
}

class _PEO_View {
	__New(Steps) {
		this.Steps := Steps, this.Settings := _PEO_Settings(Steps), this.Handlers := Map()
	}
	WebMessageReceived(Handler) => this._Keep("message", Handler)
	NavigationCompleted(Handler) => this._Keep("navigation", Handler)
	_Keep(Kind, Handler) {
		this.Steps.Push(Kind)
		this.Handlers[Kind] := Handler
		return "token-" . Kind
	}
	SetVirtualHostNameToFolderMapping(Host, Folder, Access) => this.Steps.Push("map " . Host . "|" . Folder . "|" . Access)
	AddScriptToExecuteOnDocumentCreated(Script) => this.Steps.Push("seed " . Script)
	Navigate(Url) => this.Steps.Push("go " . Url)
	ExecuteScriptAsync(Script) => (this.Steps.Push("run " . Script), { onSettled: (*) => 0 })
}

class _PEO_Controller {
	__New(Steps, CloseFails := false) {
		this.Steps := Steps, this.CloseFails := CloseFails, this.CoreWebView2 := _PEO_View(Steps)
	}
	Fill() => this.Steps.Push("fill")
	MoveFocus(Reason) => this.Steps.Push("focus")
	Close() {
		this.Steps.Push("close")
		if this.CloseFails
			throw Error("the browser is gone")
	}
}

; Runs Body(World) with Create(World, Hwnd, Environment) standing for the browser.
_PEO_With(Create, Body) {
	; The folders of the page's data, then no editor open.
	_PEB_World((View) => _PET_World(() => _PEO_Isolated(Create, Body)))
}
_PEO_Isolated(Create, Body) {
	global WebView2, _PathsEdWeb_Gui
	World := { steps: [], lines: [], said: [], seams: _TXM_Seams(), controller: 0, placeholder: 0, environment: 0 }
	Make(Self, Hwnd, Extra := unset, Environment := unset) {
		World.placeholder := Hwnd, World.environment := Environment
		World.controller := Create.Call(World)
		return World.controller
	}
	PreviousCritical := Critical("Off")
	try {
		World.seams.Stub(WebView_UnavailableReason, (*) => "")
		World.seams.Stub(WebView_SharedEnvironment, (Loader) => "environment of " . Loader)
		World.seams.Stub(LoggerSuccess, (Tag, Text, *) => World.lines.Push("SUCCESS|" . Tag . "|" . Text))
		World.seams.Logs(World.lines)
		TestMsgBoxResponder((Text, Title, Options) => (World.said.Push(Title . "|" . Text . "|" . Options), "OK"))
		WebView2 := { create: 0 }
		WebView2.DefineProp("create", { Call: Make })
		Body.Call(World)
	} finally {
		_PathsEdWeb_Close()
		TestMsgBoxResponder("")
		World.seams.Restore()
		WebView2 := unset
		Critical(PreviousCritical)
	}
}

_PEO_Browser(World) => _PEO_Controller(World.steps)
_PEO_NoBrowser(World) {
	throw Error("no browser process")
}

_PEO_Join(Steps) {
	Text := ""
	for Step in Steps
		Text .= Step . "`n"
	return Text
}





; =============================
; =============================
; ======= 2/ An opening =======
; =============================
; =============================

_PEO_Opens(World) {
	global _PathsEdWeb_Gui, _PathsEdWeb_Controller, _PathsEdWeb_WebView, _SharedDir, _VendorDir
	global _PathsEdWeb_MsgSub, _PathsEdWeb_NavSub
	AssertEqual(true, _PathsEdWeb_TryOpen())
	Go := World.steps.RemoveAt(10)
	Assert(RegExMatch(Go, "^go https://ergopti\.paths/ui/paths_editor/index\.html\?cb=\d+$"), Go)
	AssertEqual("AreDevToolsEnabled=0`nAreDefaultContextMenusEnabled=0`nIsStatusBarEnabled=0`n"
		. "AreBrowserAcceleratorKeysEnabled=0`nIsSwipeNavigationEnabled=0`nmessage`nnavigation`n"
		. "map ergopti.paths|" . _SharedDir . "|1`nseed " . _PathsEdWeb_SeedScript() . "`nfill`nfocus`n",
		_PEO_Join(World.steps), "the page is closed to everything else before it is loaded")
	AssertEqual("environment of " . _VendorDir . "\64bit\WebView2Loader.dll", World.environment)
	AssertEqual("SUCCESS|PathsEditor|Config-folder editor shown via WebView2.`n", _PEO_Join(World.lines))
	Window := _PathsEdWeb_Gui
	AssertEqual(WindowTitle(t("menu.paths.window_title")), Window.Title)
	AssertTrue(DllCall("IsWindowVisible", "Ptr", Window.Hwnd))
	Window.GetClientPos(, , &Width, &Height)
	AssertTrue(Width == 720 && Height == 440, "the editor has its size: " . Width . "x" . Height)
	ControlGetPos(&X, &Y, &W, &H, World.placeholder)
	AssertTrue(X == 0 && Y == 0, "the page fills the window")
	AssertEqual(Round(720 * A_ScreenDPI / 96), W)
	AssertEqual(Round(440 * A_ScreenDPI / 96), H)
	AssertTrue(WinGetStyle("ahk_id " . Window.Hwnd) & 0x40000, "it can be resized")
	Window.Move(, , 100, 100)
	Window.GetClientPos(, , &Width, &Height)
	AssertTrue(Width == 560 && Height == 200, "never below its smallest size: " . Width . "x" . Height)
	AssertTrue(_PathsEdWeb_Controller == World.controller && _PathsEdWeb_WebView == World.controller.CoreWebView2)
	AssertTrue(_PathsEdWeb_MsgSub == "token-message" && _PathsEdWeb_NavSub == "token-navigation")
}
Test("paths opening: the page is prepared, loaded, then given the keyboard",
	_PEO_With.Bind(_PEO_Browser, _PEO_Opens))

_PEO_Answers(World) {
	global _PathsEdWeb_Gui
	_PathsEdWeb_TryOpen()
	View := World.controller.CoreWebView2
	World.steps.Length := 0
	View.Handlers["navigation"].Call(0, 0)
	_PEB_Flush()
	View.Handlers["message"].Call(0, _PEB_Args('{"action":"ready"}'))
	_PEB_Flush()
	AssertEqual("run " . _PathsEdWeb_InitDataJs() . "`nrun " . _PathsEdWeb_InitDataJs() . "`n", _PEO_Join(World.steps))
	Hwnd := _PathsEdWeb_Gui.Hwnd
	; A second request shows the same window and starts no other browser.
	Shown := []
	World.seams.Stub(WMPresentWindow, (Window) => Shown.Push(Window.Hwnd))
	World.steps.Length := 0
	AssertEqual(true, _PathsEdWeb_TryOpen())
	AssertTrue(Shown.Length == 1 && Shown[1] == Hwnd && World.steps.Length == 0)
	; The window's own close button releases the browser, then the window.
	SendMessage(0x10, 0, 0, , "ahk_id " . Hwnd)
	_PEB_Flush()
	AssertEqual("close`n", _PEO_Join(World.steps))
	AssertFalse(DllCall("IsWindow", "Ptr", Hwnd))
	AssertEqual(0, _PathsEdWeb_Gui)
}
Test("paths opening: the open editor answers its page, once, until it is closed",
	_PEO_With.Bind(_PEO_Browser, _PEO_Answers))

; Each folder button of the page browses its own folder.
_PEO_BrowseTargets(World) {
	_PathsEdWeb_TryOpen()
	Asked := []
	World.seams.Stub(_PathsEdWeb_Browse, (Target) => Asked.Push(Target))
	Post(Json) => (World.controller.CoreWebView2.Handlers["message"].Call(0, _PEB_Args(Json)), _PEB_Flush())
	for Json in ['{"action":"browse","target":"logs"}', '{"action":"browse","target":"config"}',
			'{"action":"browse"}', '{"action":"browse","target":"other"}']
		Post(Json)
	AssertEqual("logs`nconfig`nconfig`nconfig`n", _PEO_Join(Asked))
	Saved := []
	World.seams.Stub(_PathsEdWeb_Save, (Dir, Logs) => Saved.Push(Dir . "|" . Logs . "|" . Type(Logs)))
	for Json in ['{"action":"save","configDir":"C:/a","logsDir":"C:/b"}', '{"action":"save","logsDir":""}',
			'{"action":"save","configDir":"C:/a"}', '{"action":"save","configDir":"C:/a","logsDir":[1]}']
		Post(Json)
	AssertEqual("C:/a|C:/b|String`n||String`nC:/a|0|Integer`nC:/a|0|Integer`n", _PEO_Join(Saved))
}
Test("paths opening: each button of the page names what it asks",
	_PEO_With.Bind(_PEO_Browser, _PEO_BrowseTargets))





; =============================
; =============================
; ======= 3/ No opening =======
; =============================
; =============================

_PEO_Unavailable(World) {
	World.seams.Stub(WebView_UnavailableReason, (*) => "no runtime")
	AssertEqual(false, _PathsEdWeb_TryOpen())
	AssertEqual("ERROR|WebView|The paths editor cannot open: WebView2 is required (no runtime).`n", _PEO_Join(World.lines))
	AssertEqual(1, World.said.Length, "the user is told how to recover")
	AssertEqual(0, World.placeholder, "no window flashes on the screen")
}
Test("paths opening: without WebView2 no window is made", _PEO_With.Bind(_PEO_Browser, _PEO_Unavailable))

_PEO_Refused(World) {
	global _PathsEdWeb_Gui
	AssertEqual(false, _PathsEdWeb_TryOpen())
	AssertEqual("ERROR|PathsEditor|WebView2 create failed: no browser process.`n"
		. "ERROR|WebView|The paths editor cannot open: WebView2 is required (no browser process).`n",
		_PEO_Join(World.lines))
	AssertEqual(1, World.said.Length)
	AssertEqual(0, _PathsEdWeb_Gui)
	AssertFalse(DllCall("IsWindow", "Ptr", World.placeholder), "the empty window does not stay")
}
Test("paths opening: a browser that cannot start is explained once", _PEO_With.Bind(_PEO_NoBrowser, _PEO_Refused))

; The user closes the window while the browser starts: what comes back late is
; closed, and a browser that is already gone is only logged.
_PEO_ClosedWhileStarting(CloseFails, World) {
	AssertEqual(true, _PathsEdWeb_TryOpen())
	AssertEqual("close`n", _PEO_Join(World.steps), "the late browser is closed and prepared for nothing")
	AssertEqual(CloseFails ? "ERROR|PathsEditor|Retired browser cleanup failed: the browser is gone.`n" : "",
		_PEO_Join(World.lines))
	AssertEqual(0, World.said.Length, "a closed window needs no explanation")
}
_PEO_LateBrowser(CloseFails, World) {
	_PathsEdWeb_Close()
	return _PEO_Controller(World.steps, CloseFails)
}
for _PEO_Fails in [false, true]
	Test("paths opening: a window closed while its browser starts, " . (_PEO_Fails ? "the browser gone" : "the browser late"),
		_PEO_With.Bind(_PEO_LateBrowser.Bind(_PEO_Fails), _PEO_ClosedWhileStarting.Bind(_PEO_Fails)))

; The window closes during a call to the browser: nothing of it is published.
_PEO_ClosedWhilePrepared(World) {
	global _PathsEdWeb_Gui, _PathsEdWeb_Controller, _PathsEdWeb_WebView
	AssertEqual(true, _PathsEdWeb_TryOpen())
	AssertFalse(IsSet(_PathsEdWeb_Controller) || IsSet(_PathsEdWeb_WebView))
	AssertEqual(0, _PathsEdWeb_Gui)
	AssertEqual("close", World.steps[World.steps.Length], "the page is never loaded")
}
_PEO_ClosingMap(World) {
	Controller := _PEO_Controller(World.steps)
	Controller.CoreWebView2.DefineProp("SetVirtualHostNameToFolderMapping", { Call: (*) => _PathsEdWeb_Close() })
	return Controller
}
Test("paths opening: a window closed while its page is prepared publishes nothing",
	_PEO_With.Bind(_PEO_ClosingMap, _PEO_ClosedWhilePrepared))

_PEO_MuteBrowser(World) {
	Controller := _PEO_Controller(World.steps)
	Refuse(*) {
		throw Error("no messages")
	}
	Controller.CoreWebView2.DefineProp("WebMessageReceived", { Call: Refuse })
	return Controller
}
_PEO_Mute(World) {
	global _PathsEdWeb_Gui
	Said := ""
	try _PathsEdWeb_TryOpen()
	catch as Err
		Said := Err.Message
	AssertEqual("no messages", Said)
	AssertEqual(0, _PathsEdWeb_Gui, "the next request opens another window")
	AssertFalse(DllCall("IsWindow", "Ptr", World.placeholder))
}
Test("paths opening: a page that could not answer is not left open", _PEO_With.Bind(_PEO_MuteBrowser, _PEO_Mute))

_PEO_Resizes(World) {
	global _PathsEdWeb_Gui
	_PathsEdWeb_TryOpen()
	World.controller.ParentWindow := _PathsEdWeb_Gui.Hwnd
	World.steps.Length := 0
	_PathsEdWeb_Gui.Move(, , 900, 700)
	_PEB_Flush()
	AssertTrue(World.steps.Length > 0 && World.steps[1] == "fill", "the page follows its window")
}
Test("paths opening: resizing the window resizes the page", _PEO_With.Bind(_PEO_Browser, _PEO_Resizes))
