; tests/unit/hotstrings/ui/test_editor_openings.ahk

; ==============================================================================
; MODULE: Hotstring Editor Openings Tests
; DESCRIPTION:
; Opening the settings window, the personal hotstrings editor and the personal
; information editor: the steps of a whole opening, one window at a time, and
; what is left when the user closes the window during any one of them, or when
; the browser refuses. The window and the browser are recorded doubles.
; ==============================================================================

#Requires AutoHotkey v2.0





; ==========================
; ==========================
; ======= 1/ Doubles =======
; ==========================
; ==========================

; What happens on the desktop during one opening, one word per step. At the step
; named StopAt, Then runs, as the user or another thread may at that moment.
class _EDO_Desk {
	__New(StopAt := "", Then := 0) {
		this.Steps := [], this.StopAt := StopAt, this.Then := Then
		this.Windows := [], this.Controllers := []
		this.Held := () => "", this.HeldAtRelease := ""
	}
	Step(Name, Args*) {
		this.Steps.Push(Args.Length ? Name . ":" . _HUI_Join(Args) : Name)
		if (this.StopAt == Name) {
			this.StopAt := ""
			this.Then.Call()
		}
	}
	; The steps from the one named, joined.
	Text(From := 1) {
		Text := ""
		for Step in this.Steps
			if (A_Index >= From)
				Text .= (Text == "" ? "" : "`n") . Step
		return Text
	}
	Fake(Name, Result := "") => (Args*) => (this.Step(Name, Args*), Result)
}

_EDO_Window(Desk) {
	Window := { Events: Map() }
	Window.DefineProp("Add", { Call: (This, Kind, Options, Text) => (Desk.Step("placeholder", Kind, Options, Text), { Hwnd: 51 }) })
	Window.DefineProp("OnEvent", { Call: (This, Name, Fn) => This.Events[Name] := Fn })
	Window.DefineProp("Show", { Call: (This, Options) => Desk.Step("show", Options) })
	Window.DefineProp("Hide", { Call: (This) => Desk.Step("hidden") })
	Window.DefineProp("Destroy", { Call: (This) => Desk.Step("destroyed") })
	Desk.Windows.Push(Window)
	return Window
}

; The address each editor is served from, as every driver declares it.
global _EDO_HOSTS := JsonParse(FileRead(_SharedDir . "\ui\apps.manifest.json", "UTF-8"))["apps"]

; An event subscription: letting it go is what unsubscribes.
class _EDO_Subscription {
	__New(Desk, Name) {
		this.Desk := Desk, this.Name := Name
	}
	__Delete() {
		this.Desk.HeldAtRelease .= this.Desk.Held.Call()
		this.Desk.Step("unsubscribed", this.Name)
	}
}

_EDO_Controller(Desk) {
	View := { Handlers: Map() }, Settings := {}, Controller := { ParentWindow: 51 }
	for Name in ["AreDevToolsEnabled", "AreDefaultContextMenusEnabled", "IsStatusBarEnabled", "AreBrowserAcceleratorKeysEnabled",
			"IsSwipeNavigationEnabled"]
		Settings.DefineProp(Name, { Set: _EDO_Setting.Bind(Desk, Name) })
	Subscribe(Name) => (This, Fn) => (This.Handlers[Name] := Fn, Desk.Step(Name), _EDO_Subscription(Desk, Name))
	View.DefineProp("Settings", { Get: (This) => (Desk.Step("settings"), Settings) })
	View.DefineProp("WebMessageReceived", { Call: Subscribe("message") })
	View.DefineProp("NavigationCompleted", { Call: Subscribe("navigation") })
	View.DefineProp("SetVirtualHostNameToFolderMapping", { Call: (This, Args*) => Desk.Step("mapping", Args*) })
	View.DefineProp("AddScriptToExecuteOnDocumentCreated", { Call: (This, Script) => Desk.Step("script", Script) })
	View.DefineProp("Navigate", { Call: (This, Url) => Desk.Step("navigate", RegExReplace(Url, "\d+$", "N")) })
	Controller.View := View
	Controller.DefineProp("CoreWebView2", { Get: (This) => (Desk.Step("core"), View) })
	Controller.DefineProp("Fill", { Call: (This) => Desk.Step("fill") })
	Controller.DefineProp("Close", { Call: (This) => Desk.Step("closed") })
	Desk.Controllers.Push(Controller)
	return Controller
}

_EDO_Setting(Desk, Name, This, Value) => Desk.Step(Name, Value)

; The doubles every editor opens on. Refusing is what the browser throws.
_EDO_Fakes(Desk, Refusing := "") {
	global WebView2, _VendorDir
	Create(This, Hwnd, Callback := 0, Environment := 0) {
		Desk.Step("browser", Hwnd, Environment)
		if Refusing != ""
			throw Error(Refusing)
		return _EDO_Controller(Desk)
	}
	WebView2 := {}
	WebView2.DefineProp("create", { Call: Create })
	_VendorDir := "vendor", Loader := "vendor\64bit\WebView2Loader.dll"
	return [[WebView_UnavailableReason, () => ""], [WebView_RequireAvailable, (Surface) => true],
		[Gui_Create, (Options, Title) => (Desk.Step("window", Options, Title), _EDO_Window(Desk))],
		[WebView_DressWindow, (Window) => Desk.Step("dressed")],
		[WebView_SharedEnvironment, (Path) => (Desk.Step("environment"), Path == Loader ? "shared" : "wrong loader")],
		[ReadingPrefs_SeedScript, () => "reading;"], [ReadingPrefs_Track, (View) => Desk.Step("tracked")],
		[WebView_TakeFocus, (Controller) => Desk.Step("focus")], [LoggerSuccess, (*) => Desk.Step("shown")],
		[LoggerError, (*) => Desk.Step("error")], [WMPresentWindow, (Window) => Desk.Step("presented", Window == Desk.Windows[1] ? "first" : "other")],
		[WebView_RefuseUnavailable, (Args*) => (Desk.Step("told", Args*), false)], [t, (Key) => "[" . Key . "]"]]
}

; Runs Body on closed editors, with every global they own put back afterwards.
_EDO_Closed(Body) {
	global WebView2, _VendorDir, _SharedDir, _I18nLocale, _HCWWeb_ResetDone, _HsEdWeb_ResetDone, _PiEdWeb_ResetDone, _PiEdWeb_RetiredHosts
	global _HCWWeb_Gui, _HsEdWeb_Gui, _PiEdWeb_Gui, _HsEdWeb_OpenMode, _HsEdWeb_PendingIntentJs, ScriptInformation
	AssertEqual("0 0 0 menu ", _HCWWeb_Gui . " " . _HsEdWeb_Gui . " " . _PiEdWeb_Gui . " " . _HsEdWeb_OpenMode . " " . _HsEdWeb_PendingIntentJs,
		"no editor is open before the case, and nothing waits for one")
	Saved := [_VendorDir, _SharedDir, _I18nLocale, _HCWWeb_ResetDone, _HsEdWeb_ResetDone, _PiEdWeb_ResetDone, ScriptInformation]
	HadBrowser := IsSet(WebView2)
	_SharedDir := "shared", _I18nLocale := "xx"
	try Body.Call()
	finally {
		_HCWWeb_Close(), _HsEdWeb_Close(), _PiEdWeb_Close()
		_PiEdWeb_RetiredHosts := []
		_VendorDir := Saved[1], _SharedDir := Saved[2], _I18nLocale := Saved[3]
		_HCWWeb_ResetDone := Saved[4], _HsEdWeb_ResetDone := Saved[5], _PiEdWeb_ResetDone := Saved[6], ScriptInformation := Saved[7]
		if !HadBrowser
			WebView2 := unset
	}
}





; ==========================
; ==========================
; ======= 2/ Editors =======
; ==========================
; ==========================

; Each editor: how it opens and closes, what it holds, its own doubles.
_EDO_Settings(Desk, Refusing := "") {
	global _EDO_HOSTS
	Fakes := _EDO_Fakes(Desk, Refusing)
	Fakes.Push([_HCW_InitLocaleStrings, Desk.Fake("texts")], [_HCW_BuildCategoryList, Desk.Fake("categories")],
		[_HCW_BuildGroupList, Desk.Fake("groups")], [_HCWWeb_BuildStateJson, () => "{}"],
		[WebView_RunScriptAsync, (View, Script, Context) => Desk.Step("told page", Script, Context)])
	return { Fakes: Fakes, Open: _HCWWeb_TryOpen, Close: _HCWWeb_Close, Held: _EDO_SettingsHeld, Host: _EDO_HOSTS["hotstrings_config_window"]["vhost"],
		Page: "hotstrings_config_window", Start: "texts`ncategories`ngroups`nwindow:+Resize +MinSize560x320|[hs_config.window_title]",
		Size: "w740 h660" }
}

_EDO_SettingsHeld() {
	global _HCWWeb_Gui, _HCWWeb_Controller, _HCWWeb_WebView, _HCWWeb_MsgSub, _HCWWeb_NavSub
	return IsObject(_HCWWeb_Gui) . IsSet(_HCWWeb_Controller) . IsSet(_HCWWeb_WebView) . IsSet(_HCWWeb_MsgSub) . IsSet(_HCWWeb_NavSub)
}

_EDO_Personal(Desk, Refusing := "") {
	global _EDO_HOSTS
	Fakes := _EDO_Fakes(Desk, Refusing)
	Fakes.Push([RecordingFieldSet, (Owner, Held) => Desk.Step("keys", Owner, Held)])
	return { Fakes: Fakes, Open: _HsEdWeb_TryOpen, Close: _HsEdWeb_Close, Held: _EDO_PersonalHeld, Host: _EDO_HOSTS["hotstring_editor"]["vhost"],
		Page: "hotstring_editor", Start: "window:+Resize +MinSize720x520|[editor.hotstrings.window_title]", Size: "w960 h660" }
}

_EDO_PersonalHeld() {
	global _HsEdWeb_Gui, _HsEdWeb_Controller, _HsEdWeb_WebView, _HsEdWeb_MsgSub, _HsEdWeb_NavSub
	return IsObject(_HsEdWeb_Gui) . IsSet(_HsEdWeb_Controller) . IsSet(_HsEdWeb_WebView) . IsSet(_HsEdWeb_MsgSub) . IsSet(_HsEdWeb_NavSub)
}

_EDO_Information(Desk, Refusing := "") {
	global _EDO_HOSTS
	Fakes := _EDO_Fakes(Desk, Refusing)
	Fakes.Push([PersonalInfoTomlPath, () => "info.toml"], [_ConfigWriteLeaseKey, (Path) => "key " . Path],
		[ReadPersonalInfoToml, Desk.Fake("read")],
		[_PersonalInfoCaptureEditorSource, (Path, Absent, Key) => (Desk.Step("source", Path, Absent, Key), Map("active", 1, "configured_key", Key))])
	return { Fakes: Fakes, Open: _PiEdWeb_TryOpen, Close: _PiEdWeb_Close, Held: _EDO_InformationHeld, Host: _EDO_HOSTS["personal_info_editor"]["vhost"],
		Page: "personal_info_editor", Size: "w560 h680",
		Start: "read:info.toml`nsource:info.toml|1|key info.toml`nwindow:+Resize +MinSize480x400|[dialog.personal_info.title]" }
}

_EDO_InformationHeld() {
	global _PiEdWeb_Gui, _PiEdWeb_Controller, _PiEdWeb_WebView, _PiEdWeb_MsgSub, _PiEdWeb_NavSub
	return IsObject(_PiEdWeb_Gui) . IsSet(_PiEdWeb_Controller) . IsSet(_PiEdWeb_WebView) . IsSet(_PiEdWeb_MsgSub) . IsSet(_PiEdWeb_NavSub)
}

; Opens an editor to its end and returns its steps.
_EDO_WholeOpening(Make) {
	Desk := _EDO_Desk()
	Editor := Make.Call(Desk)
	_HUI_With(Editor.Fakes, Body)
	Body() {
		AssertTrue(Editor.Open.Call() == true)
		AssertEqual("11111", Editor.Held.Call(), "the window and its page are kept")
		Seed := Editor.Page == "personal_info_editor" ? 'window._i18n_locale="xx";reading;'
			: "window.__i18n_base='https://" . Editor.Host . "/core/i18n/data/locales/';window._i18n_locale='xx';reading;"
		Expected := Editor.Start . "`ndressed`nplaceholder:Text|x0 y0 " . Editor.Size . "|`nshow:" . Editor.Size . " Center`nenvironment`n"
			. "browser:51|shared`ncore`nsettings`nAreDevToolsEnabled:0`nAreDefaultContextMenusEnabled:0`nIsStatusBarEnabled:0`n"
			. "AreBrowserAcceleratorKeysEnabled:0`nIsSwipeNavigationEnabled:0`nmessage`nnavigation`n"
			. "mapping:" . Editor.Host . "|shared|1`ntracked`nscript:" . Seed . "`n"
			. "navigate:https://" . Editor.Host . "/ui/" . Editor.Page . "/index.html?cb=N`nfill`nfocus`nshown"
		AssertEqual(Expected, Desk.Text())
		AssertEqual("0 0", Desk.Windows[1].MarginX . " " . Desk.Windows[1].MarginY, "the page fills the window")
		Steps := Desk.Steps.Clone()
		Desk.Steps := [], Desk.Held := Editor.Held
		Editor.Close.Call()
		AssertEqual("0000000000", Desk.HeldAtRelease, "the editor has forgotten the page before its browser is told")
		AssertEqual("00000", Editor.Held.Call(), "a closed editor keeps nothing")
		Editor.Close.Call()
		Desk.Steps := Desk.Steps.Length ? Desk.Steps : ["nothing"]
	}
	Order := [], Keys := ""
	for Step in Desk.Steps
		if (SubStr(Step, 1, 4) == "keys")
			Keys .= Step
		else if (Step != "hidden")
			Order.Push(Step)
	AssertEqual(Editor.Page == "hotstring_editor" ? "keys:" . Editor.Host . "|0" : "", Keys, "its trigger field gives the keys back")
	AssertEqual("unsubscribed:message`nunsubscribed:navigation`nclosed`ndestroyed", _HUI_Join(Order, "`n"),
		"the page is let go before its window, once")
	Names := []
	for Step in StrSplit(Editor.Start, "`n")
		Names.Push(StrSplit(Step, ":")[1])
	Names.Push("dressed", "placeholder", "show", "environment", "browser", "core", "settings", "AreDevToolsEnabled",
		"AreDefaultContextMenusEnabled", "IsStatusBarEnabled", "AreBrowserAcceleratorKeysEnabled", "IsSwipeNavigationEnabled",
		"message", "navigation", "mapping", "script", "navigate", "fill")
	; There, only the line of the log follows the focus.
	if (Editor.Page != "personal_info_editor")
		Names.Push("focus")
	return Names
}

; The user closes the window at the step Name: no later step runs, and nothing
; of the opening is left.
_EDO_ClosedAt(Make, Name) {
	; Before its window is shown, only the opening itself can be called off.
	Desk := _EDO_Desk(Name, () => Editor.Close.Call() || Editor.Page != "hotstring_editor" || _HsEdWeb_Reset())
	Editor := Make.Call(Desk)
	_HUI_With(Editor.Fakes, () => AssertTrue(Editor.Open.Call() == true, "the user's own closing is no failure"))
	After := 0, Closed := 0, Destroyed := 0
	for Step in Desk.Steps {
		Word := StrSplit(Step, ":")[1]
		if After
			; The window's own layout and the reading of the file end in one go.
			AssertTrue(RegExMatch(Word, "^(unsubscribed|closed|destroyed|hidden|keys)$") || Name . " " . Word == "dressed placeholder"
				|| Name . " " . Word == "read source" || Editor.Page . Name . Word == "personal_info_editorenvironmentbrowser", "closed at " . Name . ", yet " . Step)
		AssertFalse(Closed && Word == "unsubscribed", "closed at " . Name . ": the browser is told before it is closed, or the driver crashes")
		After := After || Word == Name
		Closed += Word == "closed", Destroyed += Word == "destroyed"
	}
	AssertTrue(After, Name . " was reached")
	AssertEqual("00000", Editor.Held.Call(), "closed at " . Name)
	AssertEqual(Desk.Controllers.Length, Closed, "a browser created is closed once, at " . Name)
	AssertTrue(Destroyed >= Desk.Windows.Length, "a window created is destroyed, at " . Name)
}

_EDO_Openings(Make) {
	_EDO_Closed(Body)
	Body() {
		for Name in _EDO_WholeOpening(Make)
			_EDO_ClosedAt(Make, Name)
	}
}
Test("editor openings: the settings window opens whole or leaves nothing (editor-openings)", _EDO_Openings.Bind(_EDO_Settings))
Test("editor openings: the personal hotstrings editor opens whole or leaves nothing (editor-openings)", _EDO_Openings.Bind(_EDO_Personal))
Test("editor openings: the personal information editor opens whole or leaves nothing (editor-openings)",
	_EDO_Openings.Bind(_EDO_Information))





; ===========================
; ===========================
; ======= 3/ Refusals =======
; ===========================
; ===========================

; The browser refuses: the window goes, and the opening says it failed.
_EDO_Refusal(Make) {
	_EDO_Closed(Body)
	Body() {
		Desk := _EDO_Desk()
		Editor := Make.Call(Desk, "no browser")
		Reason := ""
		Settings := Editor.Page == "hotstrings_config_window"
		_HUI_With(Editor.Fakes, () => AssertTrue((Settings ? Editor.Open.Call() : Editor.Page == "hotstring_editor"
			? _HsEdWeb_TryOpen("", &Reason) : _PiEdWeb_TryOpen(&Reason)) == false))
		AssertEqual("00000", Editor.Held.Call())
		AssertTrue(InStr(Desk.Text(), "destroyed") > 0, "no empty window stays")
		if Settings
			AssertEqual("told:hotstring settings|no browser", Desk.Steps[Desk.Steps.Length], "the user is told once the window is gone")
		else {
			AssertEqual("WebView2 create failed: no browser", Reason)
			AssertTrue(InStr(Desk.Text(), "error") > 0, "the failure is logged")
		}
		; The user closed it, or opened it again, meanwhile: nothing to tell.
		for StopAt in ["browser", "destroyed"] {
			Desk := _EDO_Desk(StopAt)
			Failing := Make.Call(Desk, "no browser")
			Next := _EDO_Desk()
			Again := () => _HUI_With(Make.Call(Next).Fakes, () => AssertTrue(Editor.Open.Call() == true))
			Desk.Then := StopAt == "browser" ? () => Editor.Close.Call() : Again
			_HUI_With(Failing.Fakes, () => AssertTrue(Failing.Open.Call() == true, "stopped at " . Desk.Text()))
			AssertFalse(InStr(Desk.Text(), "told"))
			if (StopAt == "browser" && Editor.Page == "hotstring_editor")
				AssertFalse(InStr(Desk.Text(), "error"), "the user's own closing is no error")
			AssertEqual(StopAt == "browser" ? "00000" : "11111", Editor.Held.Call(), "the newer window stays")
			Editor.Close.Call()
		}
	}
}
Test("editor openings: a settings window the browser refuses is told once (editor-openings)", _EDO_Refusal.Bind(_EDO_Settings))
Test("editor openings: a personal hotstrings editor the browser refuses says why (editor-openings)", _EDO_Refusal.Bind(_EDO_Personal))
Test("editor openings: a personal information editor the browser refuses says why (editor-openings)", _EDO_Refusal.Bind(_EDO_Information))

; Without WebView2 nothing is built.
_EDO_Unavailable() {
	_EDO_Closed(Body)
	Body() {
		for Make in [_EDO_Settings, _EDO_Personal, _EDO_Information] {
			Desk := _EDO_Desk(), Reason := "", Editor := Make.Call(Desk)
			Editor.Fakes.Push([WebView_UnavailableReason, () => "too old"], [WebView_RequireAvailable, (Surface) => (Desk.Step("asked", Surface), false)])
			Index := A_Index
			_HUI_With(Editor.Fakes, () => AssertTrue((Index == 1 ? _HCWWeb_TryOpen() : Index == 2 ? _HsEdWeb_TryOpen("", &Reason)
				: _PiEdWeb_TryOpen(&Reason)) == false))
			AssertEqual(Index == 1 ? "asked:hotstring settings" : "", Desk.Text())
			AssertEqual(Index == 1 ? "" : "too old", Reason)
		}
	}
}
Test("editor openings: without WebView2 no window is built (editor-openings)", _EDO_Unavailable)

; An editor already open comes forward; the settings window reads its lists again.
_EDO_AlreadyOpen() {
	_EDO_Closed(Body)
	Body() {
		for Make in [_EDO_Settings, _EDO_Personal, _EDO_Information] {
			Desk := _EDO_Desk(), Editor := Make.Call(Desk)
			if (A_Index == 1)
				Editor.Open := OpenHotstringsConfigWindow
			_HUI_With(Editor.Fakes, () => (Editor.Open.Call(), Desk.Steps := [], AssertTrue(Editor.Open.Call() == true)))
			AssertEqual((A_Index == 1 ? "texts`ncategories`ngroups`ntold page:if(window.setData)window.setData({})|HotstringsConfig`n" : "")
				. "presented:first", Desk.Text())
			AssertEqual("11111", Editor.Held.Call())
			Editor.Close.Call()
		}
		for StopAt in ["texts", "categories", "groups", "told page"] {
			Desk := _EDO_Desk(), Editor := _EDO_Settings(Desk)
			_HUI_With(Editor.Fakes, () => (Editor.Open.Call(), Desk.Steps := []))
			Desk.StopAt := StopAt, Desk.Then := () => Editor.Close.Call()
			_HUI_With(Editor.Fakes, () => AssertTrue(Editor.Open.Call() == true))
			AssertTrue(RegExMatch(Desk.Text(), StopAt . "[^`n]*`nunsubscribed:message`nunsubscribed:navigation`nclosed`ndestroyed$"),
				"closed at " . StopAt . ": " . Desk.Text())
		}
	}
}
Test("editor openings: a second opening brings the first window forward (editor-openings)", _EDO_AlreadyOpen)

; A window called off while its browser starts, and a browser that will not close.
_EDO_StuckBrowser(Make) {
	_EDO_Closed(Body)
	Body() {
		Desk := _EDO_Desk("message", () => Editor.Close.Call() || Editor.Page != "hotstring_editor" || _HsEdWeb_Reset())
		Desk.DefineProp("Step", { Call: Step })
		Step(This, Name, Args*) {
			_EDO_Desk.Prototype.Step.Call(This, Name, Args*)
			if (Name == "closed")
				throw Error("stuck")
		}
		Editor := Make.Call(Desk), Said := []
		Editor.Fakes.Push([LoggerError, (Tag, Text, Values*) => Said.Push(Format(Text, Values*))])
		_HUI_With(Editor.Fakes, () => AssertTrue(Editor.Open.Call() == true))
		AssertEqual("Retired browser cleanup failed: stuck.", _HUI_Join(Said, "`n"))
		AssertTrue(InStr(Desk.Text(), "destroyed") > 0, "its window goes all the same")
		AssertEqual("00000", Editor.Held.Call())
	}
}
Test("editor openings: a settings browser that will not close is said (editor-openings)", _EDO_StuckBrowser.Bind(_EDO_Settings))
Test("editor openings: a personal hotstrings browser that will not close is said (editor-openings)",
	_EDO_StuckBrowser.Bind(_EDO_Personal))
