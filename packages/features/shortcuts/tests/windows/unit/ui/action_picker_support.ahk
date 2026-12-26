; tests/unit/shortcuts/ui/action_picker_support.ahk

; ==============================================================================
; MODULE: Action Picker Test Support
; DESCRIPTION:
; The browser the action picker tests stand in for WebView2: a controller and a
; view that record every call the host makes, and the save and restore of every
; global the picker owns. The native window stays real.
; ==============================================================================

#Requires AutoHotkey v2.0

class TAPW_Sub {
	__New(Browser, Name) {
		this.Browser := Browser, this.Name := Name
	}
	__Delete() {
		this.Browser.Log.Push("unsubscribe " . this.Name)
	}
}

class TAPW_Pending {
	onSettled(*) => 0
}

; The view's settings: each write is one step a test can act in.
class TAPW_Settings {
	__New(Browser) {
		this.DefineProp("Browser", {Value: Browser})
		this.DefineProp("Values", {Value: Map("AreDevToolsEnabled", true, "AreDefaultContextMenusEnabled", true,
			"IsStatusBarEnabled", true, "AreBrowserAcceleratorKeysEnabled", true, "IsSwipeNavigationEnabled", true)})
	}
	__Set(Name, Params, Value) {
		this.Browser.Step("set " . Name)
		this.Values[Name] := Value
	}
}

; One fake browser: the view the page lives in, its controller, and the order of
; every call the host made on them.
class TAPW_Browser {
	__New() {
		this.Log := [], this.Scripts := [], this.Fail := Map(), this.Hooks := Map()
		this.Preferences := TAPW_Settings(this)
		this.Mapping := 0, this.Seed := "", this.Url := "", this.MessageHandler := 0, this.NavigationHandler := 0
		this.ParentWindow := 0
	}
	Step(Name) {
		this.Log.Push(Name)
		if this.Hooks.Has(Name)
			this.Hooks[Name].Call()
		if this.Fail.Has(Name)
			throw this.Fail[Name]
	}
	CoreWebView2 {
		get {
			this.Step("core")
			return this
		}
	}
	Settings {
		get {
			this.Step("settings")
			return this.Preferences
		}
	}
	Source => "https://ergopti.actionpicker/"
	WebMessageReceived(Handler) {
		this.Step("subscribe message")
		this.MessageHandler := Handler
		return TAPW_Sub(this, "message")
	}
	NavigationCompleted(Handler) {
		this.Step("subscribe navigation")
		this.NavigationHandler := Handler
		return TAPW_Sub(this, "navigation")
	}
	SetVirtualHostNameToFolderMapping(Host, Folder, Access) {
		this.Step("map")
		this.Mapping := [Host, Folder, Access]
	}
	AddScriptToExecuteOnDocumentCreated(Script) {
		this.Step("seed")
		this.Seed := Script
	}
	Navigate(Url) {
		this.Step("navigate")
		this.Url := Url
	}
	ExecuteScriptAsync(Script) {
		this.Step("eval")
		this.Scripts.Push(Script)
		return TAPW_Pending()
	}
	Fill() => this.Step("fill")
	Close() => this.Step("close controller")
	MoveFocus(Reason) => this.Step("focus " . Reason)
	Count(Name) {
		Found := 0
		for Entry in this.Log
			if Entry == Name
				Found += 1
		return Found
	}
}

; Saves every global the picker owns and gives the test an idle picker. The
; returned object restores them, closing whatever the test left open.
class TAPW_Scope {
	__New() {
		global _ActPickWeb_Gui, _ActPickWeb_Controller, _ActPickWeb_WebView, _ActPickWeb_MsgSub, _ActPickWeb_NavSub
		global _ActPickWeb_ResetDone, _ActPickWeb_SubscriptionOwner, _ActPickWeb_RetiredHosts
		global _ActPickWeb_SessionEpoch, _ActPickWeb_ProgramOwner, _ActPickWeb_ProgramPacket
		global _ActPickWeb_ProgramDebt, _ActPickWeb_ProgramCapturing, _ActPickWeb_ProgramRetiring
		global _ActPickWeb_Confirming, _ActPickWeb_OnConfirm, _ActPickWeb_InitJs, _ActPickWeb_AfterClose
		global _VendorDir, _SharedDir, _LLM_Menu, _LOGGER_TEST_SINK, _WebView_SharedEnv, _ReadingPrefsViews
		global _GesturePickedParameter
		AssertEqual(0, _ActPickWeb_Gui, "no earlier test may leave the picker open")
		this.Saved := Map(
			"reset", _ActPickWeb_ResetDone, "owner_sub", _ActPickWeb_SubscriptionOwner,
			"retired", _ActPickWeb_RetiredHosts, "epoch", _ActPickWeb_SessionEpoch,
			"owner", _ActPickWeb_ProgramOwner, "packet", _ActPickWeb_ProgramPacket,
			"debt", _ActPickWeb_ProgramDebt, "capturing", _ActPickWeb_ProgramCapturing,
			"retiring", _ActPickWeb_ProgramRetiring, "confirming", _ActPickWeb_Confirming,
			"confirm", _ActPickWeb_OnConfirm, "init", _ActPickWeb_InitJs, "after", _ActPickWeb_AfterClose,
			"vendor", _VendorDir, "shared", _SharedDir, "llm", _LLM_Menu, "sink", _LOGGER_TEST_SINK,
			"env", _WebView_SharedEnv, "views", _ReadingPrefsViews, "picked", _GesturePickedParameter)
		this.Saved["critical"] := A_IsCritical
		_ActPickWeb_RetiredHosts := [], _ActPickWeb_ProgramDebt := [], _ActPickWeb_ProgramOwner := 0
		_ActPickWeb_ProgramPacket := Map("unavailable", true), _ActPickWeb_SubscriptionOwner := 0
		_ActPickWeb_ProgramCapturing := false, _ActPickWeb_ProgramRetiring := false
		_ActPickWeb_Confirming := false, _ActPickWeb_ResetDone := false
		_ActPickWeb_OnConfirm := 0, _ActPickWeb_AfterClose := 0, _ActPickWeb_InitJs := ""
		_LLM_Menu := _LLM_Menu.Clone()
		_LLM_Menu["user_profiles"] := [], _LLM_Menu["n_predictions"] := 3
		_ReadingPrefsViews := Map()
		this.Logs := []
		LoggerSetTestSink((Line) => this.Logs.Push(Line))
		Critical("Off")
	}

	; The log lines of one level naming a text.
	Logged(Level, Text) {
		_LoggerFlushRepeats(true)
		Found := 0
		for Line in this.Logs
			if InStr(Line, "[" . Level . "]") && InStr(Line, Text)
				Found += 1
		return Found
	}

	Restore() {
		global _ActPickWeb_Gui, _ActPickWeb_Controller, _ActPickWeb_WebView, _ActPickWeb_MsgSub, _ActPickWeb_NavSub
		global _ActPickWeb_ResetDone, _ActPickWeb_SubscriptionOwner, _ActPickWeb_RetiredHosts
		global _ActPickWeb_SessionEpoch, _ActPickWeb_ProgramOwner, _ActPickWeb_ProgramPacket
		global _ActPickWeb_ProgramDebt, _ActPickWeb_ProgramCapturing, _ActPickWeb_ProgramRetiring
		global _ActPickWeb_Confirming, _ActPickWeb_OnConfirm, _ActPickWeb_InitJs, _ActPickWeb_AfterClose
		global _VendorDir, _SharedDir, _LLM_Menu, _LOGGER_TEST_SINK, _WebView_SharedEnv, _ReadingPrefsViews
		global _GesturePickedParameter
		try {
			if _ActPickWeb_Gui != 0 {
				Window := _ActPickWeb_Gui
				_ActPickWeb_Gui := 0
				try Window.Destroy()
			}
		} finally {
			_ActPickWeb_Controller := unset, _ActPickWeb_WebView := unset
			_ActPickWeb_MsgSub := unset, _ActPickWeb_NavSub := unset
			_ActPickWeb_ResetDone := this.Saved["reset"], _ActPickWeb_SubscriptionOwner := this.Saved["owner_sub"]
			_ActPickWeb_RetiredHosts := this.Saved["retired"], _ActPickWeb_SessionEpoch := this.Saved["epoch"]
			_ActPickWeb_ProgramOwner := this.Saved["owner"], _ActPickWeb_ProgramPacket := this.Saved["packet"]
			_ActPickWeb_ProgramDebt := this.Saved["debt"], _ActPickWeb_ProgramCapturing := this.Saved["capturing"]
			_ActPickWeb_ProgramRetiring := this.Saved["retiring"], _ActPickWeb_Confirming := this.Saved["confirming"]
			_ActPickWeb_OnConfirm := this.Saved["confirm"], _ActPickWeb_InitJs := this.Saved["init"]
			_ActPickWeb_AfterClose := this.Saved["after"]
			_VendorDir := this.Saved["vendor"], _SharedDir := this.Saved["shared"], _LLM_Menu := this.Saved["llm"]
			_WebView_SharedEnv := this.Saved["env"], _ReadingPrefsViews := this.Saved["views"]
			_GesturePickedParameter := this.Saved["picked"]
			LoggerSetTestSink(this.Saved["sink"])
			Critical(this.Saved["critical"])
		}
	}
}

; A scope whose WebView2 is present and builds `Browser` instead of a real one.
; The program discovery is replaced by one that answers no provider.
class TAPW_Host extends TAPW_Scope {
	__New() {
		super.__New()
		global _VendorDir, _WebView_SharedEnv, WebView2
		this.Browser := TAPW_Browser(), this.Environment := {Passive: true}, this.Creations := []
		this.CreateHook := 0
		_VendorDir := A_Temp . "\ergopti_picker_ui_" . A_ScriptHwnd . "_" . A_TickCount . "_" . Random(1000, 999999)
		DirCreate(_VendorDir . "\64bit")
		FileAppend("availability marker", _VendorDir . "\64bit\WebView2Loader.dll")
		this.Vendor := _VendorDir
		_WebView_SharedEnv := this.Environment
		this.Binding := IsSet(WebView2) ? WebView2 : 0
		Fixture := this
		Factory(Self, Parent, Callback := unset, Environment := unset) {
			Fixture.Creations.Push({Parent: Parent, Environment: IsSet(Environment) ? Environment : 0})
			if Fixture.CreateHook
				Fixture.CreateHook.Call()
			return Fixture.Browser
		}
		; The harness loads no WebView2 binding: the name is a plain global here.
		Binding := {}
		Binding.DefineProp("create", {Call: Factory})
		WebView2 := Binding
		this.Discover := ProgramProviderSession.Prototype.GetOwnPropDesc("Discover")
		ProgramProviderSession.Prototype.DefineProp("Discover",
			{Call: (Self) => Map("choices", [], "providers", [], "truncated", false)})
	}

	Restore() {
		global WebView2
		try {
			_ActPickWeb_Close()
			_ActPickWeb_RetryRetiredHosts()
		} finally {
			WebView2 := this.Binding ? this.Binding : unset
			ProgramProviderSession.Prototype.DefineProp("Discover", this.Discover)
			super.Restore()
			try DirDelete(this.Vendor, true)
		}
	}

	Open(Options := Map()) {
		return _ActPickWeb_TryOpen(Options.Get("title", "Private picker under test"), Options.Get("current", "none"),
			Options.Get("items", [{Type: "heading", Level: 1, Text: "Section"}]), Options.Get("confirm", (Id) => 1),
			Options.Get("native", false), Options.Get("binding", ""), Options.Get("after", 0))
	}
}

; Runs a body with a fresh fixture of the given class, always restored.
TAPW_With(Fixture, Body) {
	try Body(Fixture)
	finally Fixture.Restore()
}

; Lets the one-shot timers the page messages arm run.
TAPW_Drain() {
	Sleep(60) ; host-bound: the armed one-shot timer needs a message turn to run
}

; The object init() receives, parsed back from the script the host evaluates.
TAPW_InitData(Js) {
	Head := "if(window.init)window.init("
	AssertEqual(Head, SubStr(Js, 1, StrLen(Head)), "the script calls the page's init only when it exists")
	AssertEqual(")", SubStr(Js, -1))
	return JsonParse(SubStr(Js, StrLen(Head) + 1, -1))
}
