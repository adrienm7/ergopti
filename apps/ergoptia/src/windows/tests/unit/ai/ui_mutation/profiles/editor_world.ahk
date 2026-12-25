; tests/unit/ai/ui_mutation/editor_world.ahk

; ==============================================================================
; MODULE: Prompt Editor Mutation Fixture
; DESCRIPTION:
; Passive native window and browser boundaries for the prompt editor host. Each
; fake operation records its name; a test names one operation at which the
; opening is cancelled, repointed or refused. Every global and function stub is
; restored by _EdM_End.
; ==============================================================================

#Requires AutoHotkey v2.0

global _EdM := 0

; Replaces one function for the duration of a world.
_EdM_Stub(Target, Handler) {
	global _EdM
	if Target.HasOwnProp("Call")
		throw Error("Prompt editor fixture: a stub is already installed on " . Target.Name)
	Target.DefineProp("Call", {Call: (Self, Args*) => Handler(Args*)})
	_EdM.Stubs.Push(Target)
}

_EdM_Unstub(Target) {
	global _EdM
	Index := _EdM.Stubs.Length
	while Index {
		if _EdM.Stubs[Index] == Target {
			Target.DeleteProp("Call")
			_EdM.Stubs.RemoveAt(Index)
		}
		Index -= 1
	}
}

_EdM_Step(Name, Data := 0) {
	global _EdM
	_EdM.Steps.Push(Name)
	_EdM.Data[Name] := Data
	if _EdM.At.Has(Name)
		_EdM.At[Name].Call()
	if _EdM.ThrowAt.Has(Name)
		throw Error("fixture refusal at " . Name)
}

class _EdM_Window {
	__New() {
		global _EdM
		_EdM.NextHwnd += 1
		this.Hwnd := _EdM.NextHwnd, this.Hides := 0, this.Destroys := 0
		this.Events := Map(), this.Added := 0, this.Shows := []
		this._Title := ""
	}
	MarginX {
		set {
			this._MarginX := value
		}
		get => this._MarginX
	}
	MarginY {
		set {
			this._MarginY := value
		}
		get => this._MarginY
	}
	Title {
		set {
			this._Title := value
			_EdM_Step("title", value)
		}
		get => this._Title
	}
	Add(Kind, Options, Text) {
		this.Added := {Kind: Kind, Options: Options, Text: Text, Hwnd: 4242}
		_EdM_Step("add")
		return this.Added
	}
	OnEvent(Name, Callback) {
		this.Events[Name] := Callback
		_EdM_Step("on" . StrLower(Name))
	}
	Show(Options) {
		this.Shows.Push(Options)
		_EdM_Step("show")
	}
	Hide() {
		this.Hides += 1
		_EdM_Step("hide")
	}
	Destroy() {
		this.Destroys += 1
		_EdM_Step("destroy")
	}
}

class _EdM_Settings {
	__New() {
		this.Values := Map()
	}
	_Set(Step, Name, Value) {
		this.Values[Name] := Value
		_EdM_Step(Step)
	}
	AreDevToolsEnabled {
		set => this._Set("devtools", "AreDevToolsEnabled", value)
	}
	AreDefaultContextMenusEnabled {
		set => this._Set("contextmenu", "AreDefaultContextMenusEnabled", value)
	}
	IsStatusBarEnabled {
		set => this._Set("statusbar", "IsStatusBarEnabled", value)
	}
	AreBrowserAcceleratorKeysEnabled {
		set => this._Set("accelerators", "AreBrowserAcceleratorKeysEnabled", value)
	}
	IsSwipeNavigationEnabled {
		set => this._Set("swipe", "IsSwipeNavigationEnabled", value)
	}
}

; A subscription handle whose release is observable.
class _EdM_Subscription {
	__New(Name) {
		this.Name := Name
	}
	__Delete() {
		global _EdM
		if _EdM is Object
			_EdM.Steps.Push("release-" . this.Name)
	}
}

class _EdM_View {
	__New() {
		this.SettingsObject := _EdM_Settings()
		this.Handlers := Map(), this.Mapping := 0, this.Script := "", this.Url := ""
		this.Source := "about:blank"
	}
	Settings {
		get {
			_EdM_Step("settings")
			return this.SettingsObject
		}
	}
	WebMessageReceived(Handler) {
		this.Handlers["message"] := Handler
		_EdM_Step("message")
		return _EdM_Subscription("message")
	}
	NavigationCompleted(Handler) {
		this.Handlers["navigation"] := Handler
		_EdM_Step("navigation")
		return _EdM_Subscription("navigation")
	}
	SetVirtualHostNameToFolderMapping(Host, Folder, Access) {
		this.Mapping := [Host, Folder, Access]
		_EdM_Step("mapping")
	}
	AddScriptToExecuteOnDocumentCreated(Script) {
		this.Script := Script
		_EdM_Step("script")
	}
	Navigate(Url) {
		this.Url := Url
		_EdM_Step("navigate")
	}
}

class _EdM_Controller {
	__New() {
		this.View := _EdM_View(), this.Closes := 0, this.Fills := 0
		this.Name := "controller"
	}
	CoreWebView2 {
		get {
			_EdM_Step("view")
			return this.View
		}
	}
	Fill() {
		this.Fills += 1
		_EdM_Step("fill")
	}
	Close() {
		this.Closes += 1
		_EdM_Step("close")
	}
}

class _EdM_Browser {
	create(Hwnd, DataDir := "", Environment := 0) {
		global _EdM
		_EdM.CreateArgs := [Hwnd, Environment]
		_EdM_Step("create")
		_EdM.Controller := _EdM_Controller()
		return _EdM.Controller
	}
}

_EdM_Translate(Key, Args*) => "T:" . Key

_EdM_GuiCreate(Options := "", Name := "") {
	global _EdM
	_EdM.GuiArgs := [Options, Name]
	_EdM.Window := _EdM_Window()
	_EdM_Step("gui")
	return _EdM.Window
}

_EdM_Log(Level, Module, Format, Args*) {
	global _EdM
	if Module != "PromptEditor"
		return
	_EdM.Logs.Push({Level: Level, Text: Format, Args: Args})
	_EdM_Step("log-" . Level)
}

_EdM_LogsOf(Level) {
	global _EdM
	Found := []
	for Entry in _EdM.Logs
		if Entry.Level == Level
			Found.Push(Entry)
	return Found
}

; Saves every editor global, installs the passive boundaries and returns the state.
_EdM_Begin() {
	global _EdM
	global _PromptEdWeb_Gui, _PromptEdWeb_Controller, _PromptEdWeb_WebView
	global _PromptEdWeb_MsgSub, _PromptEdWeb_NavSub, _PromptEdWeb_ResetDone
	global _PromptEdWeb_SubscriptionOwner, _PromptEdWeb_RetiredHosts
	global _PromptEdWeb_IsEdit, _PromptEdWeb_EditId, _PromptEdWeb_InitName
	global _PromptEdWeb_InitPrompt, _PromptEdWeb_InitBatch, _PromptEdWeb_ContextEpoch
	global _PromptEdWeb_EpochSerial, _PromptEdWeb_OpeningSource, _PromptEdWeb_DeferHook
	global _PromptEdWeb_EvalHook, _PromptEdWeb_PersistHook, _PromptEdWeb_CloseHook
	global _LLM_Menu, _I18nLocale, WebView2

	if _EdM is Object
		throw Error("Prompt editor fixture: a world is already open")
	Saved := Map(
		"gui", _PromptEdWeb_Gui, "reset", _PromptEdWeb_ResetDone,
		"owner", _PromptEdWeb_SubscriptionOwner, "retired", _PromptEdWeb_RetiredHosts,
		"isedit", _PromptEdWeb_IsEdit, "editid", _PromptEdWeb_EditId,
		"name", _PromptEdWeb_InitName, "prompt", _PromptEdWeb_InitPrompt,
		"batch", _PromptEdWeb_InitBatch, "epoch", _PromptEdWeb_ContextEpoch,
		"serial", _PromptEdWeb_EpochSerial, "source", _PromptEdWeb_OpeningSource,
		"defer", _PromptEdWeb_DeferHook, "eval", _PromptEdWeb_EvalHook,
		"persist", _PromptEdWeb_PersistHook, "close", _PromptEdWeb_CloseHook,
		"menu", _LLM_Menu)
	if IsSet(_PromptEdWeb_Controller)
		Saved["controller"] := _PromptEdWeb_Controller
	if IsSet(_PromptEdWeb_WebView)
		Saved["view"] := _PromptEdWeb_WebView
	if IsSet(_PromptEdWeb_MsgSub)
		Saved["msgsub"] := _PromptEdWeb_MsgSub
	if IsSet(_PromptEdWeb_NavSub)
		Saved["navsub"] := _PromptEdWeb_NavSub
	if IsSet(_I18nLocale)
		Saved["locale"] := _I18nLocale
	if IsSet(WebView2)
		Saved["browser"] := WebView2

	_EdM := {Saved: Saved, Stubs: [], Steps: [], Data: Map(), At: Map(), ThrowAt: Map(), Logs: [],
		NextHwnd: 7000, Window: 0, Controller: 0, GuiArgs: 0, CreateArgs: 0, Deferred: [], Scripts: [],
		Critical: A_IsCritical, Refusals: [], Failures: [], Captures: 0,
		Available: true, Bound: true, Source: Map("name", "captured")}
	Critical("Off")

	_PromptEdWeb_Gui := 0, _PromptEdWeb_ResetDone := false
	_PromptEdWeb_Controller := unset, _PromptEdWeb_WebView := unset
	_PromptEdWeb_MsgSub := unset, _PromptEdWeb_NavSub := unset
	_PromptEdWeb_SubscriptionOwner := 0, _PromptEdWeb_RetiredHosts := []
	_PromptEdWeb_IsEdit := false, _PromptEdWeb_EditId := ""
	_PromptEdWeb_InitName := "", _PromptEdWeb_InitPrompt := "", _PromptEdWeb_InitBatch := false
	_PromptEdWeb_ContextEpoch := 0, _PromptEdWeb_EpochSerial := 0, _PromptEdWeb_OpeningSource := 0
	_PromptEdWeb_DeferHook := (Callback) => _EdM.Deferred.Push(Callback)
	_PromptEdWeb_EvalHook := (Script) => (_EdM.Scripts.Push(Script), _EdM_Step("eval"))
	_PromptEdWeb_PersistHook := 0, _PromptEdWeb_CloseHook := 0

	_EdM_Stub(t, _EdM_Translate)
	_EdM_Stub(LoggerDebug, _EdM_Log.Bind("debug"))
	_EdM_Stub(LoggerWarn, _EdM_Log.Bind("warn"))
	_EdM_Stub(LoggerError, _EdM_Log.Bind("error"))
	_EdM_Stub(LoggerSuccess, _EdM_Log.Bind("success"))
	return _EdM
}

; Adds the boundaries only a whole opening reaches.
_EdM_BeginOpening() {
	global _EdM, WebView2
	State := _EdM_Begin()
	_EdM_Stub(WebView_RequireAvailable, (Surface, Args*) => (State.Surface := Surface, State.Available))
	_EdM_Stub(WebView_RefuseUnavailable, (Surface, Reason, Args*) => (State.Refusals.Push([Surface, Reason]), false))
	_EdM_Stub(_LLM_Menu_CaptureProfileSource, (*) => (State.Captures += 1, State.Source))
	_EdM_Stub(_LLM_Menu_ProfileSourceBound, (Source) => State.Bound)
	_EdM_Stub(ConfigReportPersistenceFailure, (Args*) => State.Failures.Push(Args))
	_EdM_Stub(WindowTitle, (Name := "") => "W:" . Name)
	_EdM_Stub(Gui_Create, _EdM_GuiCreate)
	_EdM_Stub(WebView_DressWindow, (Window, Args*) => _EdM_Step("dress", Window))
	_EdM_Stub(WebView_SharedEnvironment, (Loader, Args*) => (_EdM_Step("environment", Loader), "shared-environment"))
	_EdM_Stub(_PromptEdWeb_I18nSeed, () => (_EdM_Step("seed"), "SEED"))
	_EdM_Stub(ReadingPrefs_Track, (View) => _EdM_Step("track", View))
	_EdM_Stub(_PromptEdWeb_HtmlUrl, () => (_EdM_Step("url"), "URL"))
	_EdM_Stub(WebView_TakeFocus, (Controller) => _EdM_Step("focus", Controller))
	_EdM_Stub(WMPresentWindow, (Window, Args*) => _EdM_Step("present", Window))
	WebView2 := _EdM_Browser()
	return State
}

_EdM_End() {
	global _EdM
	global _PromptEdWeb_Gui, _PromptEdWeb_Controller, _PromptEdWeb_WebView
	global _PromptEdWeb_MsgSub, _PromptEdWeb_NavSub, _PromptEdWeb_ResetDone
	global _PromptEdWeb_SubscriptionOwner, _PromptEdWeb_RetiredHosts
	global _PromptEdWeb_IsEdit, _PromptEdWeb_EditId, _PromptEdWeb_InitName
	global _PromptEdWeb_InitPrompt, _PromptEdWeb_InitBatch, _PromptEdWeb_ContextEpoch
	global _PromptEdWeb_EpochSerial, _PromptEdWeb_OpeningSource, _PromptEdWeb_DeferHook
	global _PromptEdWeb_EvalHook, _PromptEdWeb_PersistHook, _PromptEdWeb_CloseHook
	global _LLM_Menu, _I18nLocale, WebView2

	State := _EdM
	Saved := State.Saved
	for Target in State.Stubs
		Target.DeleteProp("Call")
	; Silence fake releases that happen while the world is dismantled.
	_EdM := 0
	_PromptEdWeb_Gui := Saved["gui"], _PromptEdWeb_ResetDone := Saved["reset"]
	_PromptEdWeb_SubscriptionOwner := Saved["owner"], _PromptEdWeb_RetiredHosts := Saved["retired"]
	_PromptEdWeb_IsEdit := Saved["isedit"], _PromptEdWeb_EditId := Saved["editid"]
	_PromptEdWeb_InitName := Saved["name"], _PromptEdWeb_InitPrompt := Saved["prompt"]
	_PromptEdWeb_InitBatch := Saved["batch"], _PromptEdWeb_ContextEpoch := Saved["epoch"]
	_PromptEdWeb_EpochSerial := Saved["serial"], _PromptEdWeb_OpeningSource := Saved["source"]
	_PromptEdWeb_DeferHook := Saved["defer"], _PromptEdWeb_EvalHook := Saved["eval"]
	_PromptEdWeb_PersistHook := Saved["persist"], _PromptEdWeb_CloseHook := Saved["close"]
	_LLM_Menu := Saved["menu"]
	if Saved.Has("controller")
		_PromptEdWeb_Controller := Saved["controller"]
	else
		_PromptEdWeb_Controller := unset
	if Saved.Has("view")
		_PromptEdWeb_WebView := Saved["view"]
	else
		_PromptEdWeb_WebView := unset
	if Saved.Has("msgsub")
		_PromptEdWeb_MsgSub := Saved["msgsub"]
	else
		_PromptEdWeb_MsgSub := unset
	if Saved.Has("navsub")
		_PromptEdWeb_NavSub := Saved["navsub"]
	else
		_PromptEdWeb_NavSub := unset
	if Saved.Has("locale")
		_I18nLocale := Saved["locale"]
	else
		_I18nLocale := unset
	if Saved.Has("browser")
		WebView2 := Saved["browser"]
	else
		WebView2 := unset
	Critical(State.Critical)
}

_EdM_Run(BeginFn, Body) {
	State := BeginFn.Call()
	try Body.Call(State)
	finally _EdM_End()
}

_EdM_Case(Body) => _EdM_Run(_EdM_Begin, Body)
_EdM_OpeningCase(Body) => _EdM_Run(_EdM_BeginOpening, Body)

_EdM_Join(Items) {
	Text := ""
	for Item in Items
		Text .= (A_Index > 1 ? " " : "") . Item
	return Text
}
