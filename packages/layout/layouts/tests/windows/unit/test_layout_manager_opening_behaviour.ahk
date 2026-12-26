; tests/unit/layouts/test_layout_manager_opening_behaviour.ahk

; ==============================================================================
; MODULE: Layout Manager Opening Tests (Windows)
; DESCRIPTION:
; The layout manager's opening: the order of its steps, its cancellation at
; every one of them, and what a refused browser leaves. The browser is a
; recorder put in place of the suite's absent WebView2, and the one native
; window is never shown. The helpers serve the two sibling files too.
; ==============================================================================

#Requires AutoHotkey v2.0





; ==========================
; ==========================
; ======= 1/ Helpers =======
; ==========================
; ==========================

; Runs Fn with no window open at session 40, then restores every global of the host.
_LMI_WithHost(Fn) {
	global _LayMgrWeb_Gui, _LayMgrWeb_Controller, _LayMgrWeb_WebView, _LayMgrWeb_MsgSub, _LayMgrWeb_NavSub
	global _LayMgrWeb_ResetDone, _LayMgrWeb_SessionEpoch, _LayMgrWeb_ReadyEpoch, _LayMgrWeb_SubscriptionOwner
	global _LayMgrWeb_RetiredHosts, _LayMgrWeb_PresentationDeps, _LayMgrWeb_Result, _LayMgrWeb_RuntimeRefresh
	Saved := [_LayMgrWeb_Gui, _LayMgrWeb_ResetDone, _LayMgrWeb_SessionEpoch, _LayMgrWeb_ReadyEpoch,
		_LayMgrWeb_SubscriptionOwner, _LayMgrWeb_RetiredHosts, _LayMgrWeb_PresentationDeps, _LayMgrWeb_Result,
		_LayMgrWeb_RuntimeRefresh]
	AssertFalse(IsSet(_LayMgrWeb_Controller), "the suite opens no layout manager of its own")
	try {
		_LayMgrWeb_Gui := 0, _LayMgrWeb_ResetDone := false, _LayMgrWeb_SessionEpoch := 40, _LayMgrWeb_ReadyEpoch := 0
		_LayMgrWeb_SubscriptionOwner := 0, _LayMgrWeb_RetiredHosts := [], _LayMgrWeb_PresentationDeps := 0
		_LayMgrWeb_Result := 0, _LayMgrWeb_RuntimeRefresh := 0
		Fn.Call()
	} finally {
		_LayMgrWeb_Controller := unset, _LayMgrWeb_WebView := unset
		_LayMgrWeb_MsgSub := unset, _LayMgrWeb_NavSub := unset
		_LayMgrWeb_Gui := Saved[1], _LayMgrWeb_ResetDone := Saved[2], _LayMgrWeb_SessionEpoch := Saved[3]
		_LayMgrWeb_ReadyEpoch := Saved[4], _LayMgrWeb_SubscriptionOwner := Saved[5], _LayMgrWeb_RetiredHosts := Saved[6]
		_LayMgrWeb_PresentationDeps := Saved[7], _LayMgrWeb_Result := Saved[8], _LayMgrWeb_RuntimeRefresh := Saved[9]
	}
}

; Runs Fn(Dir, Log, Deps) with a clean host over a scratch folder and the shipped index.
_LMI_WithPage(Fn) => _LMI_WithHost(() => _LWB_WithPage(Fn))

; The log lines written while Fn runs, one text.
_LMI_Logged(Fn) {
	Lines := ""
	LoggerSetTestSink((Line) => Lines .= Line . "`n")
	try Fn.Call()
	finally LoggerClearTestSink()
	return Lines
}

; The page's window is closed, or replaced, while something else is running.
_LMI_NextSession(*) {
	global _LayMgrWeb_SessionEpoch
	_LayMgrWeb_SessionEpoch += 1
	return []
}

; A subscription handle: dropping its last reference unsubscribes, as the SDK's does.
class _LMI_Subscription {
	__New(Log, Kind) {
		this.Log := Log, this.Kind := Kind
	}
	__Delete() {
		this.Log.Push("release " . this.Kind)
	}
}

; A window and a controller that record what is done to them, and fail while Refuse asks.
_LMI_Part(Log, Name, Methods, Refuse := 0) {
	Part := {Hwnd: 0}
	for Method in Methods
		Part.DefineProp(Method, {Call: _LMI_PartCall.Bind(Log, Name . " " . Method, Refuse)})
	return Part
}
_LMI_PartCall(Log, Call, Refuse, Self, *) {
	Log.Push(Call)
	if HasMethod(Refuse, "Call") && Refuse.Call(Call)
		throw Error("refused " . Call)
}

; A page view recording the scripts it runs.
_LMI_View() {
	View := {Scripts: []}
	View.DefineProp("ExecuteScriptAsync", {Call: (Self, Script) => (Self.Scripts.Push(Script), {onSettled: (*) => 0})})
	return View
}

_LMI_Host(Log, Name, Refuse := 0) => {epoch: 1, gui: _LMI_Part(Log, Name . " window", ["Hide", "Destroy"], Refuse),
	controller: _LMI_Part(Log, Name, ["Close"], Refuse), view: {}, message: _LMI_Subscription(Log, Name . " message"),
	navigation: _LMI_Subscription(Log, Name . " navigation"), in_flight: false, retired: true, closing: false, closed: false}





; ===================================
; ===================================
; ======= 2/ Opening a window =======
; ===================================
; ===================================

_LMI_Settings() => ["AreDevToolsEnabled", "AreDefaultContextMenusEnabled", "IsStatusBarEnabled",
	"AreBrowserAcceleratorKeysEnabled", "IsSwipeNavigationEnabled"]

; The steps of a whole opening, in order.
_LMI_Steps() {
	Steps := ["show", "create", "view", "settings"]
	Steps.Push(_LMI_Settings()*)
	Steps.Push("message", "navigation", "map", "seed", "navigate", "fill", "focus")
	return Steps
}

; Opens the layout manager over a recording browser. At the step CloseAt the
; user closes the window; at the step FailAt the browser throws. Inspect(Run)
; sees the opened window before it is closed.
_LMI_Open(CloseAt := "", FailAt := "", Inspect := 0) {
	global WebView2, _WebView_SharedEnv, _WebView_SharedEnvRetired, _ReadingPrefsViews, _WebView_DressedWindows
	SavedBinding := IsSet(WebView2) ? WebView2 : 0
	Saved := [_WebView_SharedEnv, _WebView_SharedEnvRetired, _ReadingPrefsViews, _WebView_DressedWindows]
	Show := Gui.Prototype.GetOwnPropDesc("Show")
	Run := {Log: [], Args: Map(), Result: "", Hwnd: 0}
	Step(Name, Args*) {
		Run.Log.Push(Name)
		Run.Args[Name] := Args
		if Name == CloseAt
			_LayMgrWeb_Close()
		if Name == FailAt
			throw Error("refused " . Name)
	}
	OnShow(Self, Options := "") {
		Run.Hwnd := Self.Hwnd
		Step("show", Options, Self.Title)
	}
	OnSubscribe(Kind, Self, Handler) {
		Step(Kind, Handler)
		return _LMI_Subscription(Run.Log, Kind)
	}
	Settings := {}
	for Name in _LMI_Settings()
		Settings.DefineProp(Name, {Set: ((Setting, Self, Value) => Step(Setting, Value)).Bind(Name)})
	View := _LMI_View()
	View.DefineProp("Settings", {Get: (Self) => (Step("settings"), Settings)})
	View.DefineProp("WebMessageReceived", {Call: OnSubscribe.Bind("message")})
	View.DefineProp("NavigationCompleted", {Call: OnSubscribe.Bind("navigation")})
	View.DefineProp("SetVirtualHostNameToFolderMapping", {Call: (Self, Args*) => Step("map", Args*)})
	View.DefineProp("AddScriptToExecuteOnDocumentCreated", {Call: (Self, Args*) => Step("seed", Args*)})
	View.DefineProp("Navigate", {Call: (Self, Args*) => Step("navigate", Args*)})
	Controller := {ParentWindow: 0}
	Controller.DefineProp("CoreWebView2", {Get: (Self) => (Step("view"), View)})
	Controller.DefineProp("Close", {Call: (Self) => Run.Log.Push("close")})
	Controller.DefineProp("Fill", {Call: (Self) => Step("fill")})
	Controller.DefineProp("MoveFocus", {Call: (Self, Args*) => Step("focus", Args*)})
	OnCreate(Self, Hwnd, Callback := 0, Environment := 0) {
		Controller.ParentWindow := Hwnd
		Step("create", Hwnd, Environment)
		return Controller
	}
	Binding := {}
	Binding.DefineProp("create", {Call: OnCreate})
	Run.View := View, Run.Controller := Controller, Run.Environment := {}
	try {
		WebView2 := Binding, _WebView_SharedEnv := Run.Environment, _WebView_SharedEnvRetired := false
		_ReadingPrefsViews := Map(), _WebView_DressedWindows := Map()
		Gui.Prototype.DefineProp("Show", {Call: OnShow})
		Run.Result := LayoutManager_Open()
		if HasMethod(Inspect, "Call")
			Inspect.Call(Run)
	} finally {
		Gui.Prototype.DefineProp("Show", Show)
		_LayMgrWeb_Close()
		if IsObject(SavedBinding)
			WebView2 := SavedBinding
		else
			WebView2 := unset
		_WebView_SharedEnv := Saved[1], _WebView_SharedEnvRetired := Saved[2]
		_ReadingPrefsViews := Saved[3], _WebView_DressedWindows := Saved[4]
	}
	return Run
}

_LMI_IsWindow(Hwnd) => DllCall("user32\IsWindow", "ptr", Hwnd, "int")

_LMI_Opens() {
	Checked := 0
	Inspect(Run) {
		global _LayMgrWeb_Gui, _LayMgrWeb_Controller, _LayMgrWeb_WebView, _LayMgrWeb_SessionEpoch, _LayMgrWeb_ResetDone
		global _SharedDir
		Checked += 1
		AssertEqual(1, Run.Result)
		AssertEqual(_LCC_Join(_LMI_Steps()), _LCC_Join(Run.Log), "the page is prepared before it is navigated")
		AssertEqual(41, _LayMgrWeb_SessionEpoch, "a window is one new session")
		AssertFalse(_LayMgrWeb_ResetDone, "a new window can be closed")
		AssertEqual(Run.Hwnd, _LayMgrWeb_Gui.Hwnd)
		AssertTrue(_LayMgrWeb_Controller == Run.Controller && _LayMgrWeb_WebView == Run.View)
		AssertEqual("w720 h560 Center", Run.Args["show"][1])
		AssertEqual(WindowTitle(t("layout_manager.window_title")), Run.Args["show"][2])
		AssertTrue(Run.Args["create"][2] == Run.Environment, "the browser process is shared")
		Placeholder := GuiCtrlFromHwnd(Run.Args["create"][1])
		AssertTrue(Placeholder.Gui == _LayMgrWeb_Gui)
		Placeholder.GetPos(&X, &Y, &Width, &Height)
		AssertEqual("0|0|720|560", X . "|" . Y . "|" . Width . "|" . Height, "the page covers the whole window")
		for Name in _LMI_Settings()
			AssertEqual(0, Run.Args[Name][1], Name . " belongs to a browser, not to a settings window")
		AssertEqual("ergopti.layoutmanager|" . _SharedDir . "|1", _LCC_Join(Run.Args["map"]))
		AssertEqual(1, RegExMatch(Run.Args["navigate"][1],
			"^https://ergopti\.layoutmanager/ui/layout_manager/index\.html\?cb=\d+$"), Run.Args["navigate"][1])
		AssertEqual(0, Run.Args["focus"][1])
		; A resize, a page message and the title bar's close reach this window's own handlers.
		Run.Log.Length := 0
		_LayMgrWeb_Gui.Move(, , 900, 700)
		TestTimerTurn()
		AssertTrue(Run.Log.Length > 0 && Run.Log[1] == "fill", "the page follows its window")
		Placeholder.GetPos(, , &Width)
		AssertTrue(Width > 800)
		Run.Args["message"][1].Call(Run.View, {TryGetWebMessageAsString: (Self) => '{"action":"add_source","id":"Bad Id"}'})
		TestTimerTurn()
		AssertEqual(41, _LayMgrWeb_PresentationDeps["session_epoch"], "the message was handled for this session")
		DllCall("user32\SendMessageW", "ptr", Run.Hwnd, "uint", 0x10, "ptr", 0, "ptr", 0)
		TestTimerTurn()
		AssertEqual(0, _LayMgrWeb_Gui, "the title bar closes it")
	}
	_LMI_WithHost(() => _LMI_Open(, , Inspect))
	AssertEqual(1, Checked)
}
Test("layout manager window: an opening prepares, maps, seeds, navigates and focuses one page", _LMI_Opens)

_LMI_CancelledOpenings() {
	Steps := _LMI_Steps()
	for Index, CloseAt in Steps {
		Expected := []
		loop Index
			Expected.Push(Steps[A_Index])
		; Whatever was made is released in order: the subscriptions, then the controller.
		if Index >= 10
			Expected.Push("release message")
		if Index >= 11
			Expected.Push("release navigation")
		if CloseAt != "show"
			Expected.Push("close")
		_LMI_WithHost(_LMI_CancelledOpening.Bind(CloseAt, _LCC_Join(Expected)))
	}
}
_LMI_CancelledOpening(CloseAt, Expected) {
	global _LayMgrWeb_Gui, _LayMgrWeb_Controller, _LayMgrWeb_WebView, _LayMgrWeb_SubscriptionOwner
	global _LayMgrWeb_RetiredHosts
	Run := _LMI_Open(CloseAt)
	AssertEqual(0, Run.Result, "closed at " . CloseAt . ", nothing is open")
	AssertEqual(Expected, _LCC_Join(Run.Log), "closed at " . CloseAt)
	AssertFalse(_LMI_IsWindow(Run.Hwnd), "closed at " . CloseAt . ", its window is gone")
	AssertTrue(_LayMgrWeb_Gui == 0 && _LayMgrWeb_SubscriptionOwner == 0)
	AssertFalse(IsSet(_LayMgrWeb_Controller) || IsSet(_LayMgrWeb_WebView))
	AssertEqual(0, _LayMgrWeb_RetiredHosts.Length)
}
Test("layout manager window: closed at any step of its opening, it stops there and releases what was made",
	_LMI_CancelledOpenings)

_LMI_RefusedOpenings() {
	_LMI_WithHost(_LMI_RefusedOpeningsCase)
}
_LMI_RefusedOpeningsCase() {
	global _LayMgrWeb_Gui, _LayMgrWeb_SessionEpoch, _LayMgrWeb_RetiredHosts, _LayMgrWeb_SubscriptionOwner
	; An optional browser setting may be missing: the window opens without it.
	Partial := _LMI_Open(, "IsStatusBarEnabled")
	AssertEqual(1, Partial.Result)
	AssertEqual("focus", Partial.Log[14], "two settings fewer, every later step")
	Text := _LMI_Logged(() => Partial := _LMI_Open(, "create"))
	AssertEqual("0|show|create", Partial.Result . "|" . _LCC_Join(Partial.Log))
	AssertContains(Text, "WebView2 create failed: refused create")
	AssertFalse(_LMI_IsWindow(Partial.Hwnd), "no empty window is left")
	; A subscription the browser refuses closes the window it was for.
	for Kind in ["message", "navigation"] {
		; A closure sees no loop variable, hence the copy.
		Refused := Kind
		Text := _LMI_Logged(() => Partial := _LMI_Open(, Refused))
		AssertEqual(0, Partial.Result)
		AssertEqual("close", Partial.Log[Partial.Log.Length])
		AssertFalse(_LMI_IsWindow(Partial.Hwnd))
		AssertTrue(_LayMgrWeb_SubscriptionOwner == 0)
		AssertContains(Text, "Browser subscription failed (error_type=Error)")
	}
	; An open window is presented, not opened twice; a pending release is tried first.
	Log := [], Epoch := _LayMgrWeb_SessionEpoch
	_LayMgrWeb_RetiredHosts.Push(_LMI_Host(Log, "old"))
	_LayMgrWeb_Gui := {Hwnd: 0}
	Again := {}
	Presented := _LMI_Logged(() => Again := _LMI_Open(, , (Run) => _LMI_ForgetWindow()))
	AssertEqual(1, Again.Result)
	AssertEqual(0, Again.Log.Length)
	AssertEqual(Epoch, _LayMgrWeb_SessionEpoch)
	AssertContains(Presented, "cannot be presented")
	AssertEqual("old window Destroy", Log[Log.Length])
}
_LMI_ForgetWindow() {
	global _LayMgrWeb_Gui, _LayMgrWeb_ResetDone
	_LayMgrWeb_Gui := 0, _LayMgrWeb_ResetDone := true
}
Test("layout manager window: a missing setting is tolerated, a refused browser or subscription is not", _LMI_RefusedOpenings)

_LMI_WithoutWebView() {
	_LMI_WithHost(_LMI_WithoutWebViewCase)
}
_LMI_WithoutWebViewCase() {
	global _LayMgrWeb_Gui, _LayMgrWeb_SessionEpoch, WebView2
	AssertFalse(IsSet(WebView2), "the suite has no browser binding")
	Before := TestMsgBoxCount()
	Text := _LMI_Logged(() => AssertEqual(0, LayoutManager_Open()))
	AssertEqual(Before + 1, TestMsgBoxCount(), "the user is told once")
	AssertContains(Text, "The layout manager cannot open: WebView2 is required")
	AssertEqual(0, _LayMgrWeb_Gui)
	AssertEqual(40, _LayMgrWeb_SessionEpoch)
}
Test("layout manager window: without WebView2 it says so and opens nothing", _LMI_WithoutWebView)

_LMI_Seed() {
	global _I18nLocale, _ReadingPrefsValues
	Saved := [_I18nLocale, _ReadingPrefsValues]
	try {
		_I18nLocale := 'e"n', _ReadingPrefsValues := 0
		AssertEqual('window._i18n_locale="e\"n";window.__ergopti_reading={};', _LayMgrWeb_SeedScript())
	} finally _I18nLocale := Saved[1], _ReadingPrefsValues := Saved[2]
}
Test("layout manager window: the page is seeded with the interface language and the reading choices", _LMI_Seed)
