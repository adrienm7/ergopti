; tests/unit/diagnostics/ui/healthcheck/core/test_window_opening_edges.ahk

; ==============================================================================
; MODULE: Diagnostics Window Opening Tests
; DESCRIPTION:
; One opening of the diagnostics window from its first call to its last: each stage
; measured, a browser that fails, and a close or a request that arrives meanwhile.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include %A_LineFile%\..\..\..\..\..\..\fixtures\diagnostics_page_host.ahk

; Records the start script a new page gets.
class _HCWO_View extends _HCPW_View {
	AddScriptToExecuteOnDocumentCreated(Script) {
		this.Calls.Push("script " . Script)
	}
}

; Opens the window with every collaborator recorded in Log; Extra replaces some.
_HCWO_Open(Page, Log, Extra := []) {
	Window := _HCNH_Window(), Controller := _HCPW_Controller(_HCWO_View())
	Controller.IsVisible := true
	Stubs := [[_HC_OpenTimingMark, (Phase, Timing) => Log.Push("mark " . Phase)],
		[WebView_DressWindow, (G) => Log.Push("dress " . (G == Window))],
		[ReadingPrefs_Track, (View) => Log.Push("track " . (View == _HC_WebView))],
		[HotPath_RecordLatency, (Args*) => Log.Push("latency " . _CWL_Join(Args))]]
	Stubs.Push(Extra*)
	_HCNH_Open(Window, (*) => Controller, (*) => 0, Log, Stubs)
	return { Window: Window, Controller: Controller }
}
_HCWO_Fresh(Body, Page) {
	global _HC_ReuseKey
	_HC_ReuseKey := ""
	Body.Call(Page)
}
_HCWO_Page(Body) {
	return _HCPW_Page.Bind(_HCWO_Fresh.Bind(Body))
}





; ===============================
; ===============================
; ======= 1/ A New Window =======
; ===============================
; ===============================

_HCWO_Stages(Page) {
	global _HC_ReuseKey, _I18nLocale, _HC_RequestSerial, HC_VHOST
	Log := [], Clock := 1000, HadLocale := IsSet(_I18nLocale), Locale := HadLocale ? _I18nLocale : ""
	Now(*) => Clock += 10
	try {
		_I18nLocale := unset
		Made := _HCWO_Open(Page, Log, [[_HealthCheck_NowMs, Now]])
		Key := _HC_ReuseKeyFor("en")
	} finally _I18nLocale := HadLocale ? Locale : unset
	Marks := "", Total := ""
	for Line in Log
		if (SubStr(Line, 1, 5) = "mark ")
			Marks .= SubStr(Line, 6) . " "
		else if InStr(Line, "latency")
			Total := Line
	AssertEqual("snapshot host environment controller_create document_cache controller bindings navigate ", Marks)
	AssertEqual("latency Diagnostics.total|30|5|", Total, "the whole opening, from its first moment")
	AssertContains(_CWL_Join(Log), "|dress 1|")
	AssertContains(_CWL_Join(Log), "|track 1|")
	AssertEqual(Key, _HC_ReuseKey, "the next opening may reuse this host")
	AssertEqual(11, _HC_RequestSerial)
	AssertEqual(false, Made.Controller.IsVisible, "the page is shown once it is ready")
	AssertTrue(IsObject(Made.Window.ContentCtl), "a reused window finds its page area")
	AssertEqual("script window.__i18n_base='https://" . HC_VHOST . "/core/i18n/data/locales/';window._i18n_locale='en';"
		. ReadingPrefs_SeedScript(), Made.Controller.CoreWebView2.Calls[1])
	AssertTrue(_HCPW_HasLine(Page.Lines, "START", "Opening the diagnostics window…"))
	AssertTrue(_HCPW_HasLine(Page.Lines, "SUCCESS", "Diagnostics window opened with the shared page."))
}
Test("diagnostics opening: each stage is measured once, in order (opening-stages)", _HCWO_Page(_HCWO_Stages))

_HCWO_Native(Page) {
	Asked := []
	_LXO_With(Gui_Create, (Self, Args*) => Asked.Push(_CWL_Join(Args)), _HC_NewWindow)
	AssertEqual("+Resize +MinSize640x480|" . t("menu.debug.healthcheck") . "|", Asked[1])
	Added := [], Window := _HCNH_Window()
	Window.DefineProp("Add", { Call: (Self, Args*) => (Added.Push(_CWL_Join(Args)), { Hwnd: A_ScriptHwnd, Move: (*) => 0 }) })
	Paths := []
	_HCWO_Open(Page, [], [[_HC_NewWindow, (*) => Window],
		[WebView_SharedEnvironment, (Path) => (Paths.Push(Path), {})]])
	AssertEqual("Text|x0 y0 w1060 h720||", Added[1], "the page's area holds no text of its own")
	AssertEqual(_VendorDir . "\64bit\WebView2Loader.dll", Paths[1])
}
Test("diagnostics opening: the window may be resized and loads the shipped browser (opening-window)",
	_HCWO_Page(_HCWO_Native))

_HCWO_NoBrowser(Page) {
	Log := []
	_HCWO_Open(Page, Log, [[WebView_UnavailableReason, (*) => "missing"],
		[HealthCheck_Run, (*) => Log.Push("collected")]])
	AssertEqual("missing|", _CWL_Join(Log), "nothing is collected, opened or measured without a browser")
}
Test("diagnostics opening: without a browser the report goes to a file at once (opening-no-browser)",
	_HCWO_Page(_HCWO_NoBrowser))

_HCWO_NoEnvironment(Page) {
	Delivered := []
	_HCWO_Open(Page, Delivered, [[WebView_SharedEnvironment, _CWRU_Throw.Bind("no environment")]])
	AssertEqual("no environment", Delivered[Delivered.Length - 1], "a browser never made has nothing to close")
}
Test("diagnostics opening: a browser that cannot start gives its reason (opening-no-environment)",
	_HCWO_Page(_HCWO_NoEnvironment))

_HCWO_Timing(Page) {
	Mark(Cpu, Before) {
		Said := ""
		_HCPW_WithStubs([[BootClockCpuMs, (*) => Cpu], [HotPath_RecordLatency, (*) => 0],
			[LoggerInfo, (Tag, Text) => Said := Text]], () => _HC_OpenTimingMark("s",
			{ Wall: BootClockWallMs(), Cpu: Before, MenuWait: 0 }))
		return RegExMatch(Said, "process_cpu=(\S+) ms", &Part) ? Part[1] : Said
	}
	AssertEqual("0.500", Mark(0.5, 0), "a process that used no time yet is measured")
	AssertEqual("0.000", Mark(0, 0))
	AssertEqual("unknown", Mark(-1, 0))
	AssertEqual("unknown", Mark(5, -1))
}
Test("diagnostics opening: an unread processor time is unknown (opening-timing)", _HCPW_Page.Bind(_HCWO_Timing))





; ==================================
; ==================================
; ======= 2/ A Reused Window =======
; ==================================
; ==================================

_HCWO_Reused(Failure, Page) {
	global _HC_ReuseKey, _I18nLocale, _HC_Controller, _HC_ResetDone
	_HC_ReuseKey := _HC_ReuseKeyFor(IsSet(_I18nLocale) ? _I18nLocale : "en")
	Stubs := [[_HC_CanReuse, (*) => true]]
	if Failure
		Stubs.Push([WebView_ClearDocumentCache, _CWRU_Throw.Bind("cache")])
	_HCWO_Open(Page, [], Stubs)
	if Failure {
		AssertEqual(1, Page.Controller.Closed, "the browser is closed once")
		AssertTrue(_HC_ResetDone)
		return
	}
	AssertTrue(_HCPW_HasLine(Page.Lines, "INFO", "host shown in"))
	Reused := 0
	for Line in Page.Lines
		Reused += InStr(Line, "(reused=1)") ? 1 : 0
	AssertEqual(2, Reused)
}
Test("diagnostics opening: a reused window says so (opening-reused)", _HCPW_Page.Bind(_HCWO_Reused.Bind(false)))
Test("diagnostics opening: a reused browser that fails is closed once (opening-reused-failed)",
	_HCPW_Page.Bind(_HCWO_Reused.Bind(true)))





; ============================
; ============================
; ======= 3/ Meanwhile =======
; ============================
; ============================

_HCWO_CloseThenOpen(Page) {
	global _HC_Gui, _HC_PendingOpen, _HC_RequestSerial, _HC_PendingSerial
	Armed := [], Debugged := []
	Meanwhile(*) {
		_HealthCheck_CloseGui(_HC_Gui)
		HealthCheck_ShowWindow()
	}
	_HCWO_Open(Page, [], [[ReadingPrefs_Track, Meanwhile], [TimerArmOneShotMs, (Args*) => Armed.Push(Args)],
		[LoggerDebug, (Args*) => Debugged.Push(Args[2])]])
	AssertEqual(1, Armed.Length, "the request made after the close is honored")
	AssertEqual(false, _HC_PendingOpen)
	AssertEqual(_HC_RequestSerial, _HC_PendingSerial)
	Said := _CWL_Join(Debugged)
	AssertContains(Said, "Diagnostics opening already in progress; latest request retained.|")
	AssertContains(Said, "Diagnostics session retired; native host retained.|")
}
Test("diagnostics opening: closed then asked again, it opens again (opening-close-then-open)",
	_HCWO_Page(_HCWO_CloseThenOpen))

_HCWO_Closing(Page) {
	global _HC_Gui, _HC_Controller, _HC_Retiring
	States := []
	_HCPW_WithStubs([[HealthCheck_CancelProbes, (*) => States.Push(_HC_Retiring)]], () => _HealthCheck_CloseGui(_HC_Gui))
	AssertEqual(1, States[1], "a request made while it closes waits for the end")
	AssertEqual(false, _HC_Retiring)
	_HC_Controller := unset
	AssertEqual(1, _HealthCheck_CloseGui(_HC_Gui), "a window whose page never came closes too")
	AssertFalse(_HCPW_HasLine(Page.Lines, "ERROR", "host retention failed"))
}
Test("diagnostics closing: a window without its page still closes (closing-without-page)", _HCPW_Page.Bind(_HCWO_Closing))

_HCWO_Reset(Page) {
	global _HC_WindowEpoch, _HC_MsgSub, _HC_Controller, _HC_WebView, _HC_ReuseKey
	Calls := []
	Original := ManagedNetworkTerminalFailure.GetOwnPropDesc("Retire")
	ManagedNetworkTerminalFailure.DefineProp("Retire", { Call: (Self, Owner) => Calls.Push("retire " . Owner) })
	try _HCPW_WithStubs([[HealthCheck_CancelProbes, (*) => Calls.Push("cancel")]], () => (_HC_Reset(), _HC_Reset()))
	finally ManagedNetworkTerminalFailure.DefineProp("Retire", Original)
	AssertEqual("retire diagnostics|cancel|retire diagnostics|", _CWL_Join(Calls))
	AssertEqual(62, _HC_WindowEpoch, "one retirement, one epoch")
	AssertFalse(IsSet(_HC_MsgSub) || IsSet(_HC_Controller) || IsSet(_HC_WebView), "nothing of the page is kept")
	AssertEqual(1, Page.Controller.Closed)
}
Test("diagnostics closing: a reset releases the page once (closing-reset)", _HCPW_Page.Bind(_HCWO_Reset))
