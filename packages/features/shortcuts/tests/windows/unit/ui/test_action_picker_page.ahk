; tests/unit/shortcuts/ui/test_action_picker_page.ahk

; ==============================================================================
; MODULE: Action Picker Page Contract Tests
; DESCRIPTION:
; Defaults of the data handed to the page, its discovered programs, the tray
; submenus, what a script push reports and the ownership of a discovery.
; ==============================================================================

#Requires AutoHotkey v2.0

_TAPMP_Defaults(F) {
	global _ActPickWeb_InitJs
	Items := [{Type: "action", Id: "send_text", Label: "Text"}]
	AssertTrue(_ActPickWeb_TryOpen("Defaults", "none", Items, (Id) => 1))
	Data := TAPW_InitData(_ActPickWeb_InitJs)
	AssertFalse(Data["allowNative"], "the native row is offered only when asked for")
	AssertEqual("", Data["items"][1]["parameterValue"], "without a binding there is no current value")
}
Test("action picker page: an opening without options offers no extra (action-picker-ui-page)",
	(*) => TAPW_With(TAPW_Host(), _TAPMP_Defaults))

_TAPMP_Programs(F) {
	global _ActPickWeb_ProgramPacket
	_ActPickWeb_ProgramPacket := Map("choices", [Map("key", "1:1", "provider", "p", "label", "One")],
		"providers", [Map("id", "p", "available", true)], "truncated", false)
	Programs := TAPW_InitData(_ActPickWeb_BuildInitJs("t", "", [], false))["programProviders"]
	AssertFalse(Programs.Has("unavailable"), "a discovery answer is not reported missing")
	AssertEqual(1, Programs["choices"].Length)
	AssertEqual("One", Programs["choices"][1]["label"])
}
Test("action picker page: discovered programs reach the page (action-picker-ui-page)",
	(*) => TAPW_With(TAPW_Scope(), _TAPMP_Programs))

; A row directly in a submenu after that submenu's own nested rows.
_TAPMP_Tray(Fixture) {
	global _MenuReloadReplayRoot, _TimingsCache
	if (Type(_TimingsCache) != "Map")
		TimingsLoadShared()
	Root := Menu(), Debug := Menu(), Inner := Menu()
	_MenuReloadReplayRoot := Root
	RegisterMenuItem(Inner, "Open logs", NoAction, _MR_ReplayIdentity("debug_menu", "open_logs"))
	Debug.Add("Inner", Inner)
	RegisterMenuItem(Debug, "Window Spy", NoAction, _MR_ReplayIdentity("debug_menu", "window_spy"))
	Root.Add("Debug", Debug)
	Fixture.Menus.Push(Root, Inner, Debug)
	Out := _ActPickWeb_AppendSections([{Type: "action", Id: "menu_command", Label: "Menu"}])
	Seen := ""
	Loop Out.Length - 2 {
		Row := Out[A_Index + 2]
		Seen .= (Row.Type == "heading" ? "H" . Row.Level . " " . Row.Text : StrSplit(Row.Value, ":")[1]) . "|"
	}
	AssertContains(Seen, "H2 Debug|H3 Inner|debug_menu/open_logs")
	AssertContains(Seen, "debug_menu/window_spy|")
	StrReplace(Seen, "H2 Debug", , , &Headings)
	AssertEqual(1, Headings, "going back up opens no second heading")
}
Test("action picker page: a row after a nested submenu stays in its menu (action-picker-ui-page)",
	(*) => TAPW_With(TAPW_Scope(), (F) => _MRR_Run(_TAPMP_Tray)))

_TAPMP_NoBrowser(F) {
	global _ActPickWeb_InitJs
	_ActPickWeb_InitJs := "x"
	_ActPickWeb_PushInit()
	AssertEqual(0, F.Logged("ERROR", "ERROR"), "a push with no page is nothing to report")
}
Test("action picker page: nothing is pushed without a browser (action-picker-ui-page)",
	(*) => TAPW_With(TAPW_Scope(), _TAPMP_NoBrowser))

_TAPMP_Push(F) {
	global _ActPickWeb_WebView, _HOTPATH_SLOW_MS_BY_SEGMENT
	Browser := TAPW_Browser()
	_ActPickWeb_WebView := Browser
	Saved := _HOTPATH_SLOW_MS_BY_SEGMENT
	_HOTPATH_SLOW_MS_BY_SEGMENT := Saved.Clone()
	_HOTPATH_SLOW_MS_BY_SEGMENT["Webview.Eval"] := -1
	try {
		_ActPickWeb_Eval("12345")
		_LoggerFlushRepeats(true)
		Timed := 0, Sized := 0
		for Line in F.Logs {
			Timed += InStr(Line, "Webview.Eval") > 0
			Sized += InStr(Line, "5 char(s)") > 0
		}
	} finally _HOTPATH_SLOW_MS_BY_SEGMENT := Saved
	AssertTrue(Timed >= 1, "a slow push to the page is named in the log")
	AssertTrue(Sized >= 1, "with the size of what was pushed")
	Browser.Fail["eval"] := Error("page gone")
	_ActPickWeb_Eval("12345")
	AssertTrue(F.Logged("ERROR", "ActionPicker") >= 1, "a refused push names the picker")
}
Test("action picker page: a slow or refused push is logged (action-picker-ui-page)",
	(*) => TAPW_With(TAPW_Scope(), _TAPMP_Push))

_TAPMP_OneCapture(F) {
	global _ActPickWeb_ProgramOwner
	Nested := [], Stranger := {}
	Saved := ProgramProviderSession.Prototype.GetOwnPropDesc("Discover")
	Packet := Map("choices", [], "providers", [], "truncated", false)
	Reentrant(Self) {
		Nested.Push(_ActPickWeb_ProgramCapture())
		return Packet
	}
	Taken(Self) {
		global _ActPickWeb_ProgramOwner
		_ActPickWeb_ProgramOwner := Stranger
		return Packet
	}
	try {
		ProgramProviderSession.Prototype.DefineProp("Discover", {Call: Reentrant})
		AssertTrue(_ActPickWeb_ProgramCapture(), "the discovery under way completes")
		AssertFalse(Nested[1], "a second discovery cannot start inside it")
		ProgramProviderSession.Prototype.DefineProp("Discover", {Call: Taken})
		AssertFalse(_ActPickWeb_ProgramCapture())
		AssertEqual(Stranger, _ActPickWeb_ProgramOwner, "another owner is not retired by the loser")
	} finally ProgramProviderSession.Prototype.DefineProp("Discover", Saved)
}
Test("action picker page: one discovery at a time, each retiring its own (action-picker-ui-page)",
	(*) => TAPW_With(TAPW_Scope(), _TAPMP_OneCapture))
