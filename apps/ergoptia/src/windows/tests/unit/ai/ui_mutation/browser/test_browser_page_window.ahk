; tests/unit/ai/ui_mutation/test_browser_page_window.ahk

; ==============================================================================
; MODULE: AI Window Mutation Tests: model browser window
; DESCRIPTION:
; The public opening and the WebView construction against passive window, page
; and controller objects: what each step receives, and where a Close that lands
; during a step stops the construction.
; ==============================================================================

#Requires AutoHotkey v2.0

class _BrowserMutWindowWorld {
	__New(Scope) {
		this.Scope := Scope
		this.Log := []
		this.Withdraw := ""
		this.FactoryFails := false
		this.SettingsFail := false
		this.Events := Map()
		this.Titles := []
		this.View := _BrowserMutPage(this)
		this.Controller := _BrowserMutController(this)
		this.Window := _BrowserMutWindow(this)
		this.Focused := []
		Scope.Stub(Gui_Create, ObjBindMethod(this, "Create"))
		Scope.Stub(WebView_DressWindow, (Window, *) => this.Step("dress"))
		Scope.Stub(WebView_SharedEnvironment, ObjBindMethod(this, "Environment"))
		Scope.Stub(WebView_TakeFocus, ObjBindMethod(this, "Focus"))
		Scope.Stub(WMPresentWindow, (Window, *) => this.Step("present"))
		Scope.Stub(ReadingPrefs_SeedScript, (*) => "prefs();")
		Scope.Stub(ReadingPrefs_Track, (View) => this.Step("track"))
		this.Timing := []
		Scope.Stub(TimingsGet, (Section, Key) => (this.Timing.Push(Section . "." . Key), 1))
		Scope.Stub(_LLM_MBW_SafetyFlush, (Epoch) => this.Log.Push("flush:" . Epoch))
		Scope.Stub(_LLM_MBW_I18nApplyScript, (*) => "i18n()")
		Scope.Stub(_LLM_MBW_Eval, (Js, Epoch := "") => this.Log.Push("eval:" . Js . ":" . Epoch))
		Scope.Stub(_LLM_MBW_InjectCatalogue, (Epoch) => this.Log.Push("inject:" . Epoch))
		Scope.Stub(t, (Key) => "T:" . Key)
		Scope.Spy(LoggerError, "error")
		global _VendorDir, _SharedDir, _I18nLocale, WebView2
		Old := [_VendorDir, _SharedDir, _I18nLocale, IsSet(WebView2) ? [WebView2] : []]
		Scope.Cleanup(_BrowserMutRestoreDirs.Bind(Old))
		_VendorDir := "V:\vendor", _SharedDir := "S:\shared", _I18nLocale := "xx"
		WebView2 := _BrowserMutFactory(this)
	}

	Create(Options := "", Title := "") {
		this.Titles.Push([Options, Title])
		this.Step("gui")
		return this.Window
	}

	Environment(Loader, *) {
		this.Loader := Loader
		this.Step("environment")
		return "env-token"
	}

	Focus(Controller) {
		this.Focused.Push(Controller)
		this.Step("focus")
		return true
	}

	/** Records a step and delivers a native Close during it when armed. */
	Step(Name) {
		this.Log.Push(Name)
		if this.Withdraw == Name {
			this.Withdraw := ""
			_LLM_MBW_Reset()
		}
	}

	Saw(Name) {
		for Item in this.Log
			if Item == Name
				return true
		return false
	}

	Open(&Refusal := 0) => _LLM_ModelBrowser_ShowWeb(&Refusal)
}

_BrowserMutRestoreDirs(Old) {
	global _VendorDir, _SharedDir, _I18nLocale, WebView2
	_VendorDir := Old[1], _SharedDir := Old[2], _I18nLocale := Old[3]
	if Old[4].Length
		WebView2 := Old[4][1]
	else
		WebView2 := unset
}

class _BrowserMutFactory {
	__New(World) => this.World := World
	create(Hwnd, Callback?, Environment := 0) {
		this.World.Created := [Hwnd, Environment]
		this.World.Step("factory")
		if this.World.FactoryFails
			throw Error("factory refused")
		return this.World.Controller
	}
}

class _BrowserMutWindow {
	__New(World) {
		this.World := World
		this.MarginX := 9
		this.MarginY := 9
		this.Destroyed := 0
		this.Added := []
		this.Shown := []
	}
	Add(Type, Options, Text) {
		this.Added.Push([Type, Options, Text])
		return {Hwnd: 4321}
	}
	OnEvent(Name, Callback) => this.World.Events[Name] := Callback
	Show(Options) {
		this.Shown.Push(Options)
		this.World.Step("show")
	}
	Hide() => this.World.Log.Push("hide")
	Destroy() {
		this.Destroyed += 1
		this.World.Log.Push("destroy")
	}
}

class _BrowserMutSettings {
	__New(World) {
		this.World := World
		this.AreDevToolsEnabled := true
		this.AreDefaultContextMenusEnabled := true
		this.IsStatusBarEnabled := true
		this.AreBrowserAcceleratorKeysEnabled := true
		this.IsSwipeNavigationEnabled := true
	}
}

class _BrowserMutPage {
	__New(World) {
		this.World := World
		this.Stored := _BrowserMutSettings(World)
	}
	Settings {
		get {
			this.World.Step("settings")
			return this.Stored
		}
	}
	WebMessageReceived(Callback) {
		this.Handler := Callback
		this.World.Step("subscription")
		return "subscription-handle"
	}
	SetVirtualHostNameToFolderMapping(Host, Folder, Access) {
		this.Mapping := [Host, Folder, Access]
		this.World.Step("mapping")
	}
	AddScriptToExecuteOnDocumentCreated(Script) {
		this.Seed := Script
		this.World.Step("seed")
	}
	Navigate(Url) {
		this.Url := Url
		this.World.Step("navigate")
	}
}

class _BrowserMutController {
	__New(World) {
		this.World := World
		this.Closed := 0
	}
	CoreWebView2 {
		get {
			this.World.Step("view")
			return this.World.View
		}
	}
	Fill() => this.World.Step("fill")
	Close() {
		this.Closed += 1
		this.World.Log.Push("close")
	}
}





; =====================================
; =====================================
; ======= 1/ A Complete Opening =======
; =====================================
; =====================================

_BrowserMutOpening(Scope) {
	global _LLM_MBW_Gui, _LLM_MBW_Controller, _LLM_MBW_WebView, _LLM_MBW_MsgSub
	global _LLM_MBW_SessionEpoch, _LLM_MBW_ResetDone, _LLM_MBW_Ready, _LLM_MBW_Queue
	_LLM_MBW_ResetDone := true, _LLM_MBW_Ready := true, _LLM_MBW_Queue := [1]
	W := _BrowserMutWindowWorld(Scope)
	PreviousCritical := Critical("Off")
	try {
		Result := W.Open(&Refusal)
		Restored := A_IsCritical == 0
	} finally Critical(PreviousCritical)
	BrowserMutDrain()
	AssertTrue(Restored, "the construction leaves interruptibility as it found it")
	AssertTrue(Result == W.Window)
	AssertEqual(0, Refusal)
	AssertEqual(501, _LLM_MBW_SessionEpoch)
	AssertEqual(false, _LLM_MBW_ResetDone)
	AssertEqual(false, _LLM_MBW_Ready)
	AssertEqual(0, _LLM_MBW_Queue.Length)
	AssertEqual("+Resize +MinSize780x460", W.Titles[1][1])
	AssertEqual("T:model_browser.window_title", W.Titles[1][2])
	AssertEqual(0, W.Window.MarginX)
	AssertEqual(0, W.Window.MarginY)
	AssertEqual("Text", W.Window.Added[1][1])
	AssertEqual("x0 y0 w900 h580", W.Window.Added[1][2])
	AssertEqual("w900 h580", W.Window.Shown[1])
	AssertEqual("V:\vendor\64bit\WebView2Loader.dll", W.Loader)
	AssertEqual(4321, W.Created[1])
	AssertEqual("env-token", W.Created[2])
	for Name in ["AreDevToolsEnabled", "AreDefaultContextMenusEnabled", "IsStatusBarEnabled",
		"AreBrowserAcceleratorKeysEnabled", "IsSwipeNavigationEnabled"]
		AssertEqual(false, W.View.Stored.%Name%, Name)
	AssertEqual("ergopti.modelbrowser", W.View.Mapping[1])
	AssertEqual("S:\shared", W.View.Mapping[2])
	AssertEqual(1, W.View.Mapping[3])
	AssertEqual("window.__i18n_base='https://ergopti.modelbrowser/core/i18n/data/locales/';"
		. "window._i18n_locale='xx';prefs();", W.View.Seed)
	AssertContains(W.View.Url, "https://ergopti.modelbrowser/ui/model_browser/index.html?cb=")
	AssertTrue(_LLM_MBW_Gui == W.Window)
	AssertTrue(_LLM_MBW_Controller == W.Controller)
	AssertTrue(_LLM_MBW_WebView == W.View)
	AssertEqual("subscription-handle", _LLM_MBW_MsgSub)
	AssertTrue(W.Focused[1] == W.Controller)
	for Step in ["gui", "dress", "show", "environment", "factory", "view", "subscription", "mapping",
		"track", "seed", "navigate", "fill", "focus", "eval:i18n():501", "flush:501"]
		AssertTrue(W.Saw(Step), Step)
	AssertEqual(0, W.Window.Destroyed)
	AssertEqual(0, W.Controller.Closed)
	AssertEqual(1, W.Timing.Length)
	AssertEqual("ui.webview_page_safety_flush_ms", W.Timing[1])
	BrowserMutDrain()
	AssertEqual(1, _BrowserMutCount(_BrowserMutJoin(W.Log), "flush:501"), "the safety flush fires once")
	for Name in ["Close", "Escape", "Size"]
		AssertTrue(W.Events.Has(Name), Name)
}
Test("browser mutation: a complete opening configures and publishes the page", BrowserMutRun.Bind(_BrowserMutOpening))

_BrowserMutWindowEvents(Scope) {
	global _LLM_MBW_SessionEpoch
	W := _BrowserMutWindowWorld(Scope)
	W.Open()
	Scope.Spy(_LLM_MBW_OnClose, "close")
	Scope.Spy(_LLM_MBW_OnResize, "resize")
	W.Events["Close"].Call(W.Window)
	W.Events["Escape"].Call(W.Window)
	W.Events["Size"].Call(W.Window, 0, 5, 6)
	AssertEqual(2, Scope.Of("close").Length)
	Args := Scope.Of("resize")[1].args
	AssertEqual(4, Args.Length)
	AssertEqual(6, Args[4])
	_LLM_MBW_SessionEpoch += 1
	W.Events["Close"].Call(W.Window)
	W.Events["Size"].Call(W.Window, 0, 5, 6)
	AssertEqual(2, Scope.Of("close").Length, "an old window's events are inert")
	AssertEqual(1, Scope.Of("resize").Length)
	W.View.Handler.Call(0, _BrowserMutMessage("ready"))
}
Test("browser mutation: window events close and resize their own session", BrowserMutRun.Bind(_BrowserMutWindowEvents))

_BrowserMutBoundHandler(Scope) {
	W := _BrowserMutWindowWorld(Scope)
	W.Open()
	Scope.Spy(_LLM_MBW_OnPageReady, "ready")
	W.View.Handler.Call(0, _BrowserMutMessage("ready"))
	AssertEqual(501, Scope.Of("ready")[1].args[1], "the subscription is bound to its session")
}
Test("browser mutation: the subscribed handler serves its session", BrowserMutRun.Bind(_BrowserMutBoundHandler))

_BrowserMutReopen(Scope) {
	global _LLM_MBW_Ready, _LLM_MBW_SessionEpoch
	W := _BrowserMutWindowWorld(Scope)
	W.Open()
	W.Log.Length := 0, W.Focused := []
	Result := W.Open(&Refusal)
	AssertTrue(Result == W.Window)
	AssertEqual(501, _LLM_MBW_SessionEpoch, "an open page starts no new session")
	AssertEqual(1, W.Titles.Length)
	AssertTrue(W.Saw("present"))
	AssertTrue(W.Focused[1] == W.Controller)
	AssertFalse(W.Saw("inject:501"), "a loading page waits for its ready handler")
	_LLM_MBW_Ready := true
	W.Open()
	AssertTrue(W.Saw("inject:501"))
	W.Log.Length := 0
	W.Withdraw := "present"
	W.Open()
	AssertFalse(W.Saw("inject:501"), "a page closed while it was presented is not repainted")
}
Test("browser mutation: a second opening presents and repaints the same page", BrowserMutRun.Bind(_BrowserMutReopen))

_BrowserMutReopenWithoutController(Scope) {
	global _LLM_MBW_Gui
	W := _BrowserMutWindowWorld(Scope)
	_LLM_MBW_Gui := W.Window
	AssertTrue(W.Open() == W.Window)
	AssertTrue(W.Saw("present"))
	AssertEqual(0, W.Focused.Length)
}
Test("browser mutation: a page still building takes no focus", BrowserMutRun.Bind(_BrowserMutReopenWithoutController))





; ======================================
; ======================================
; ======= 2/ Failure And Closing =======
; ======================================
; ======================================

_BrowserMutFactoryFailure(Scope) {
	global _LLM_MBW_SessionEpoch, _LLM_MBW_ResetDone, _LLM_MBW_Gui
	W := _BrowserMutWindowWorld(Scope)
	W.FactoryFails := true
	Result := W.Open(&Refusal)
	AssertEqual("", Result, "only a failed factory asks the caller to refuse")
	AssertEqual(502, Refusal)
	AssertEqual(502, _LLM_MBW_SessionEpoch)
	AssertEqual(true, _LLM_MBW_ResetDone)
	AssertFalse(IsSet(_LLM_MBW_Gui))
	AssertEqual(1, W.Window.Destroyed)
	AssertEqual(0, W.Controller.Closed)
	AssertEqual("factory refused", Scope.Of("error")[1].args[3])
	AssertFalse(W.Saw("view"))
}
Test("browser mutation: a refused factory destroys the window and asks for refusal", BrowserMutRun.Bind(_BrowserMutFactoryFailure))

_BrowserMutFactoryClosed(Scope) {
	W := _BrowserMutWindowWorld(Scope)
	W.FactoryFails := true
	W.Withdraw := "factory"
	Result := W.Open(&Refusal)
	AssertTrue(Result == W.Window, "a canceled opening is handled, not refused")
	AssertEqual(-1, Refusal)
	AssertEqual(0, Scope.Of("error").Length)
}
Test("browser mutation: a factory failing after Close stays silent", BrowserMutRun.Bind(_BrowserMutFactoryClosed))

_BrowserMutClosedDuringLog(Scope) {
	W := _BrowserMutWindowWorld(Scope)
	W.FactoryFails := true
	Scope.Stub(LoggerError, (*) => _LLM_MBW_Reset())
	Result := W.Open(&Refusal)
	AssertTrue(Result == W.Window)
	AssertEqual(-1, Refusal)
}
Test("browser mutation: a Close during the failure log cancels the refusal", BrowserMutRun.Bind(_BrowserMutClosedDuringLog))

_BrowserMutSuccessorDuringCleanup(Scope) {
	global _LLM_MBW_SessionEpoch, _LLM_MBW_Gui
	W := _BrowserMutWindowWorld(Scope)
	W.FactoryFails := true
	W.Window.DefineProp("Destroy", {Call: (*) => (_LLM_MBW_SessionEpoch += 1)})
	AssertTrue(W.Open() == W.Window, "a newer session keeps the old failure silent")
	_LLM_MBW_SessionEpoch := 500
	Successor := {}
	W.Window.DefineProp("Destroy", {Call: (*) => (_LLM_MBW_Gui := Successor)})
	AssertTrue(W.Open() == W.Window, "a newer window keeps the old failure silent")
}
Test("browser mutation: a successor admitted during cleanup owns the outcome",
	BrowserMutRun.Bind(_BrowserMutSuccessorDuringCleanup))

_BrowserMutCloseBoundary(Scope, Boundary, Absent, Closes) {
	global _LLM_MBW_Gui, _LLM_MBW_Controller, _LLM_MBW_WebView, _LLM_MBW_MsgSub, _LLM_MBW_SessionEpoch
	W := _BrowserMutWindowWorld(Scope)
	W.Withdraw := Boundary
	Result := W.Open(&Refusal)
	BrowserMutDrain()
	AssertTrue(Result == W.Window, Boundary . " is handled")
	AssertEqual(502, _LLM_MBW_SessionEpoch)
	for Step in Absent
		AssertFalse(W.Saw(Step), "after Close during " . Boundary . " there is no " . Step)
	AssertTrue(W.Window.Destroyed >= 1, "the window is destroyed")
	AssertEqual(Closes, W.Controller.Closed)
	AssertFalse(IsSet(_LLM_MBW_Gui))
	if Boundary == "settings"
		AssertEqual(true, W.View.Stored.AreDevToolsEnabled, "a closed page is not configured")
	if Boundary != "fill" && Boundary != "focus" && Boundary != "navigate"
		AssertFalse(IsSet(_LLM_MBW_Controller))
}

for _BrowserMutCase in [
	["gui", ["dress", "show", "environment"], 0],
	["dress", ["show", "environment"], 0],
	["show", ["environment", "factory"], 0],
	["environment", ["factory", "view"], 0],
	["factory", ["view", "subscription"], 1],
	["view", ["settings", "subscription"], 1],
	["settings", ["subscription", "mapping"], 1],
	["subscription", ["mapping", "seed", "navigate"], 1],
	["mapping", ["seed", "navigate"], 1],
	["track", ["navigate", "fill"], 1],
	["seed", ["navigate", "fill"], 1],
	["navigate", ["fill", "focus", "eval:i18n():501", "flush:501"], 1],
	["fill", ["focus", "eval:i18n():501", "flush:501"], 1],
	["focus", ["eval:i18n():501", "flush:501"], 1]
]
	Test("browser mutation: Close during " . _BrowserMutCase[1] . " stops the construction",
		BrowserMutRun.Bind(_BrowserMutBoundaryBind(_BrowserMutCase)))

_BrowserMutBoundaryBind(Row) {
	return (Scope) => _BrowserMutCloseBoundary(Scope, Row[1], Row[2], Row[3])
}

_BrowserMutRetiringFirst(Scope) {
	global _LLM_MBW_SessionEpoch
	W := _BrowserMutWindowWorld(Scope)
	Scope.Stub(_LLM_MBW_RetryRetiredHosts, (*) => (_LLM_MBW_SessionEpoch := 777))
	Result := W.Open(&Refusal)
	AssertEqual(0, Result)
	AssertEqual(-1, Refusal)
	AssertEqual(0, W.Titles.Length, "a retirement that consumed the request opens nothing")
}
Test("browser mutation: a retirement that admits a successor ends the older opening", BrowserMutRun.Bind(_BrowserMutRetiringFirst))





; =====================================
; =====================================
; ======= 3/ Public Entry =============
; =====================================
; =====================================

class _BrowserMutEntryWorld {
	__New(Scope) {
		this.Scope := Scope
		this.Available := true
		this.Result := ""
		this.Refusal := 0
		this.Fails := ""
		this.Opened := 0
		this.After := ""
		Scope.Stub(WebView_RequireAvailable, (Surface, *) => (Scope.Calls.Push({name: "require", args: [Surface]}), this.Available))
		Scope.StubByRef(_LLM_ModelBrowser_ShowWeb, ObjBindMethod(this, "ShowWeb"))
		Scope.Spy(WebView_RefuseUnavailable, "refuse")
		Scope.Spy(LoggerError, "error")
	}

	ShowWeb(&Refusal) {
		this.Opened += 1
		Refusal := this.Refusal
		if this.After != ""
			this.After.Call()
		if this.Fails != ""
			throw Error(this.Fails)
		return this.Result
	}
}

_BrowserMutEntry1(Scope) {
	W := _BrowserMutEntryWorld(Scope)
	W.Available := false
	AssertEqual(0, LLM_ModelBrowser_Show())
	AssertEqual(0, W.Opened)
	AssertEqual("model browser", Scope.Of("require")[1].args[1])
	AssertEqual(0, Scope.Of("refuse").Length)
	W.Available := true
	Window := {}
	W.Result := Window
	AssertTrue(LLM_ModelBrowser_Show() == Window)
	AssertEqual(0, Scope.Of("refuse").Length)
	for Answer in ["", 0] {
		Scope.Calls := [], W.Result := Answer
		AssertEqual(0, LLM_ModelBrowser_Show())
		AssertEqual(1, Scope.Of("refuse").Length)
		AssertEqual("model browser", Scope.Of("refuse")[1].args[1])
		AssertEqual("WebView2 could not create the browser", Scope.Of("refuse")[1].args[2])
	}
	Scope.Calls := [], W.Fails := "kaput"
	AssertEqual(0, LLM_ModelBrowser_Show())
	AssertEqual("the browser failed: kaput", Scope.Of("refuse")[1].args[2])
	AssertEqual(0, Scope.Of("error").Length)
}
Test("browser mutation: the public opening returns the window or refuses once", BrowserMutRun.Bind(_BrowserMutEntry1))

_BrowserMutEntryOwner(Scope) {
	global _LLM_MBW_SessionEpoch, _LLM_MBW_ResetDone, _LLM_MBW_Gui
	W := _BrowserMutEntryWorld(Scope)
	W.Refusal := 500, _LLM_MBW_ResetDone := true
	AssertEqual(0, LLM_ModelBrowser_Show())
	AssertEqual(1, Scope.Of("refuse").Length, "the old attempt still owns a torn-down session")
	Scope.Calls := [], W.Refusal := 499
	AssertEqual(0, LLM_ModelBrowser_Show())
	AssertEqual(0, Scope.Of("refuse").Length)
	AssertEqual(0, Scope.Of("error").Length)
	Scope.Calls := [], W.Refusal := 500, _LLM_MBW_ResetDone := false
	LLM_ModelBrowser_Show()
	AssertEqual(0, Scope.Of("refuse").Length, "a live newer page keeps the outcome")
	Scope.Calls := [], _LLM_MBW_ResetDone := true, _LLM_MBW_Gui := {}
	LLM_ModelBrowser_Show()
	AssertEqual(0, Scope.Of("refuse").Length)
	Scope.Calls := [], W.Fails := "late", W.Refusal := -1
	_LLM_MBW_Gui := unset
	AssertEqual(0, LLM_ModelBrowser_Show())
	AssertEqual(0, Scope.Of("refuse").Length)
	AssertEqual(1, Scope.Of("error").Length)
	AssertEqual("late", Scope.Of("error")[1].args[3])
}
Test("browser mutation: a superseded opening stays silent", BrowserMutRun.Bind(_BrowserMutEntryOwner))
