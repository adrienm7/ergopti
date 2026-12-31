; tests/unit/diagnostics/ui/error_dialog/test_opening_steps.ahk

; ==============================================================================
; MODULE: Error Window Opening Step Tests
; DESCRIPTION:
; One opening of the error window, step by step, over a stand-in window and browser:
; what each step does, and that a window closed at any of them goes no further.
; ==============================================================================

#Requires AutoHotkey v2.0





; ============================
; ============================
; ======= 1/ Stand-Ins =======
; ============================
; ============================

; Records every property it is given and every method called on it.
class _EDST_Part {
	__New(Trace, Name, Answers := Map()) {
		for Key, Value in Map("Trace", Trace, "Part", Name, "Answers", Answers, "Given", Map())
			this.DefineProp(Key, { Value: Value })
	}
	__Set(Name, Params, Value) {
		this.Trace.Push(this.Part . "." . Name . "=" . (IsObject(Value) ? "object" : Value))
		this.Given[Name] := Value
	}
	__Get(Name, Params) {
		if this.Given.Has(Name)
			return this.Given[Name]
		this.Trace.Push(this.Part . "." . Name)
		return this.Answers[Name]
	}
	__Call(Name, Params) {
		Given := ""
		for Value in Params
			Given .= (A_Index > 1 ? "," : "") . (IsObject(Value) ? "object" : Value)
		this.Trace.Push(this.Part . "." . Name . "(" . Given . ")")
		Answer := this.Answers.Get(Name, 0)
		return HasMethod(Answer, "Call") ? Answer.Call(Params*) : Answer
	}
}

; What one opening did: Steps in order, « ? » for each look at whether the
; window is still the current one. Stop closes it at that look.
_EDST_Open(Stop := 0, Changes := Map()) {
	global WebView2, _ED_PendingRecord
	Steps := [], Looks := { Count: 0, Held: "" }
	Content := _EDST_Part(Steps, "content", Map("Hwnd", 7))
	Window := _EDST_Part(Steps, "window", Map("Add", (*) => Content))
	View := _EDST_Part(Steps, "view", Map("Settings", _EDST_Part(Steps, "settings"), "WebMessageReceived", Changes.Get("listen", (*) => {})))
	Controller := _EDST_Part(Steps, "controller", Map("CoreWebView2", View))
	Step(Name, Answer, Self, Args*) {
		Steps.Push(Name)
		return HasMethod(Answer, "Call") ? Answer.Call(Args*) : Answer
	}
	Look(Self, Args*) {
		Steps.Push("?"), Looks.Count += 1
		if A_IsCritical
			Looks.Held .= Looks.Count . " "
		if Looks.Count == Stop
			_ErrorDialog_CloseWindow()
		return Func.Prototype.Call.Call(Self, Args*)
	}
	Record := Map("kind", "error", "module", "m", "message", "broken", "time", "t")
	Stubs := [[_ErrorDialog_IsCurrent, Look],
		[_ErrorDialog_BuildReport, Step.Bind("report", Changes.Get("report", (*) => Map("log_path", "D:\errors.log")))],
		[WebView_UnavailableReason, Step.Bind("available", Changes.Get("available", ""))],
		[_ErrorDialog_NewWindow, Step.Bind("new window", (*) => Window)],
		[WebView_DressWindow, Step.Bind("dress", 0)],
		[WebView_SharedEnvironment, Changes.Get("environment",
			(Self, Loader) => (Steps.Push("environment " . Loader), {}))],
		[ReadingPrefs_Track, Step.Bind("track", 0)],
		[_ErrorDialog_AnnounceWithoutWindow, (Self, Given, Fields, Reason) => Steps.Push("announce " . Reason)]]
	AssertFalse(IsSet(WebView2), "no real library may be replaced")
	WebView2 := { create: (Self, Hwnd, Bounds := 0, Environment := 0) => (Steps.Push("create " . Hwnd),
		Changes.Has("create") ? Changes["create"].Call() : Controller) }
	_ED_PendingRecord := Record
	try {
		for Pair in Stubs
			Pair[1].DefineProp("Call", { Call: Pair[2] })
		Opened := _ErrorDialog_Open(Record)
	} finally {
		WebView2 := unset
		for Pair in Stubs
			Pair[1].DeleteProp("Call")
	}
	return { Opened: Opened, Steps: Steps, Looks: Looks.Count, Held: Looks.Held, Window: Window, Record: Record }
}

_EDST_IsRelease(Step) {
	return Step == "window.Hide()" || Step == "window.Destroy()" || Step == "controller.Close()" || Step == "window.WVC=0"
}





; ============================
; ============================
; ======= 2/ The Steps =======
; ============================
; ============================

_EDST_Order() {
	global ED_WIDTH, ED_HEIGHT, ED_VHOST, _SharedDir, _VendorDir, _I18nLocale, _ED_Session, _ED_Gui, _ED_WindowEpoch, _ED_OpeningHost
	Made := _EDST_Open()
	AssertEqual(true, !!Made.Opened)
	Size := "w" . ED_WIDTH . " h" . ED_HEIGHT
	Boot := "window.__i18n_base='https://" . ED_VHOST . "/core/i18n/data/locales/';window._i18n_locale='" . _I18nLocale . "';"
	Expected := ["?", "report", "?", "available", "?", "new window", "?", "dress", "?", "window.MarginX=0", "?",
		"window.MarginY=0", "?", "window.Add(Text,vErrorDialogContent x0 y0 " . Size . ",)", "?", "window.WVC=0",
		"window.OnEvent(Close,object)", "?", "window.OnEvent(Escape,object)", "?", "window.OnEvent(Size,object)", "?", "?",
		"window.Show(NoActivate " . Size . ")", "?", "environment " . _VendorDir . "\64bit\WebView2Loader.dll", "?",
		"content.Hwnd", "?", "create 7", "?", "controller.CoreWebView2", "?", "view.Settings", "?",
		"settings.AreDevToolsEnabled=0", "?", "settings.AreDefaultContextMenusEnabled=0", "?",
		"settings.IsStatusBarEnabled=0", "?", "settings.AreBrowserAcceleratorKeysEnabled=0", "?", "track",
		"view.AddScriptToExecuteOnDocumentCreated(" . Boot . ReadingPrefs_SeedScript() . ")", "?",
		"view.WebMessageReceived(object)", "?",
		"view.SetVirtualHostNameToFolderMapping(" . ED_VHOST . "," . _SharedDir . ",1)", "?", "?", "window.WVC=object",
		"view.Navigate", "?", "controller.Fill()", "?", "?", "?"]
	for Step in Expected
		AssertEqual(Step, InStr(Made.Steps[A_Index], "view.Navigate(") ? "view.Navigate" : Made.Steps[A_Index], "step " . A_Index)
	AssertEqual(Expected.Length, Made.Steps.Length)
	AssertEqual(_ED_WindowEpoch, _ED_Session["epoch"], "the errors that follow are sent to this window")
	AssertEqual(0, _ED_OpeningHost, "the opening is over")
	AssertTrue(_ED_Session["record"] == Made.Record && _ED_Gui == Made.Window, "the window is the current one")
	AssertEqual("12 26 30 ", Made.Held, "what publishes or lets go of the window is not interrupted")
	Logged := _EDX_Logged()
	AssertContains(Logged, "Opening the error window…")
	AssertContains(Logged, "Error window opened.")
}
Test("error window opening: each step, in order (error-opening-order)", _EDX_Isolated.Bind(_EDST_Order))

; The steps before the look of that number.
_EDST_Before(Steps, Look) {
	Kept := [], Seen := 0
	for Step in Steps {
		Seen += Step == "?" ? 1 : 0
		if Seen == Look
			break
		Kept.Push(Step)
	}
	return Kept
}

_EDST_Closed() {
	global _ED_RetiredHosts, _ED_OpeningHost, _ED_ResetDone, _ED_Session
	Whole := _EDST_Open()
	_ErrorDialog_CloseWindow()
	loop Whole.Looks - 1 {
		Look := A_Index
		Cut := _EDST_Open(Look), Kept := _EDST_Before(Whole.Steps, Look)
		AssertEqual(false, !!Cut.Opened, "closed at look " . Look)
		Rest := "", Released := Map()
		for Step in Cut.Steps
			if A_Index > Kept.Length && Step != "?" {
				if _EDST_IsRelease(Step)
					Released[Step] := true
				else
					Rest .= Step . " "
			}
		AssertEqual("", Rest, "nothing follows look " . Look)
		Done := _CWL_Join(Kept)
		AssertEqual(InStr(Done, "|new window|") > 0, Released.Has("window.Destroy()"), "the window goes at look " . Look)
		AssertEqual(InStr(Done, "|new window|") > 0, Released.Has("window.Hide()"), "it is hidden first at look " . Look)
		AssertEqual(InStr(Done, "|create 7|") > 0, Released.Has("controller.Close()"), "the browser goes at look " . Look)
		AssertEqual(0, _ED_RetiredHosts.Length + (IsObject(_ED_OpeningHost) ? 1 : 0), "nothing is retained at look " . Look)
		AssertTrue(_ED_ResetDone && _ED_Session == 0, "the next error may open")
	}
}
Test("error window opening: closed at any step it goes no further (error-opening-closed)", _EDX_Isolated.Bind(_EDST_Closed))





; ===========================
; ===========================
; ======= 3/ Refusals =======
; ===========================
; ===========================

_EDST_Refused(Changes) {
	Made := _EDST_Open(, Changes)
	AssertEqual(false, !!Made.Opened)
	Seen := ""
	for Step in Made.Steps
		if Step != "?" && !InStr(Step, "window.") && !InStr(Step, "content.") && !InStr(Step, "environment ")
			Seen .= Step . "|"
	return Seen
}
_EDST_Refusals() {
	global _ED_ResetDone, _ED_RetiredHosts
	AssertEqual("report|", _EDST_Refused(Map("report", _CWRU_Throw.Bind("no snapshot"))))
	AssertContains(_EDX_Logged(), "The error report could not be built: no snapshot")
	AssertEqual("report|available|announce missing|", _EDST_Refused(Map("available", "missing")))
	AssertEqual("report|available|new window|dress|create 7|announce refused|",
		_EDST_Refused(Map("create", _CWRU_Throw.Bind("refused"))))
	AssertContains(_EDX_Logged(), "WebView2 could not be created for the error window: refused")
	AssertTrue(_ED_ResetDone)
	AssertEqual(0, _ED_RetiredHosts.Length)
}
Test("error window opening: a refusal keeps the error on screen (error-opening-refusals)",
	_EDX_Isolated.Bind(_EDST_Refusals))

_EDST_Taking() {
	global _ED_PendingRecord, _DriverBootPhase, _DriverStartupSmokeDir, _ED_ResetDone, _ED_Busy
	Held := [], Record := Map("module", "m")
	Take(Answer) => _LXO_With(_ErrorDialog_TakePending, (Self, Given) => (Held.Push(!!A_IsCritical . (Given == Record)), Answer), () => (
		_ErrorDialog_Present(Record), _ErrorDialog_Open(Record)))
	_DriverBootPhase := "ready", _DriverStartupSmokeDir := "D:\smoke", _ED_PendingRecord := Record, _ED_Busy := true
	Take(false)
	AssertEqual("11|11|", _CWL_Join(Held), "the request is claimed without interruption")
	AssertTrue(_ED_Busy && _ED_ResetDone, "one that was replaced is left to its successor")
	AssertFalse(InStr(_EDX_Logged(), "m"), "and nothing is said of it")
	AssertFalse(_ErrorDialog_TakePending(Map()), "another error's request")
	AssertTrue(_ED_PendingRecord == Record)
	AssertTrue(_ErrorDialog_TakePending(Record))
	AssertFalse(_ErrorDialog_TakePending(Record), "claimed once")
}
Test("error window opening: one owner claims a decided error (error-opening-taking)", _EDX_Isolated.Bind(_EDST_Taking))

_EDST_Retiring() {
	global _ED_RetiredHosts, _ED_WindowEpoch, _ED_ResetDone
	Held := []
	Host := { Building: true, Window: 0, Controller: 0, WebView: 0, Subscription: 0, Session: 0 }
	Host.DefineProp("Closing", { get: (*) => (Held.Push("read " . !!A_IsCritical), false),
		set: (Self, Value) => Held.Push("closing " . Value . " " . !!A_IsCritical) })
	Host.Building := false
	_ED_RetiredHosts := [Host]
	_ED_RetiredHosts.DefineProp("RemoveAt", { Call: (Self, Index) => (Held.Push("forgotten " . !!A_IsCritical), 0) })
	AssertTrue(_ErrorDialog_RetireHosts())
	AssertEqual("read 1|closing 1 1|forgotten 1|closing 0 0|", _CWL_Join(Held), "each host is let go by one owner")
	Held := [], _ED_ResetDone := false, _ED_RetiredHosts := []
	_LXO_With(_ErrorDialog_IsCurrent, (*) => (Held.Push(!!A_IsCritical), false), () => AssertEqual(0, _ErrorDialog_ResetWindow(_ED_WindowEpoch)))
	AssertEqual("1|", _CWL_Join(Held))
}
Test("error window opening: a window is let go without interruption (error-opening-retiring)",
	_EDX_Isolated.Bind(_EDST_Retiring))
