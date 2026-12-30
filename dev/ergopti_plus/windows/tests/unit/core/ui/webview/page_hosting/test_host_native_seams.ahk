; tests/unit/core/ui/webview/page_hosting/test_host_native_seams.ahk

; ==============================================================================
; MODULE: WebView Host Native Seam Tests
; DESCRIPTION:
; The steps of a page window that its build tests replace: how the window is
; shown, whether the browser can be tried, how the controller is asked for, when
; a refused ready may run again, and what a script's caller is handed back.
; ==============================================================================

#Requires AutoHotkey v2.0
#Include %A_LineFile%\..\..\..\..\..\..\support\core\timers_due.ahk

_HNS_OwnSteps() {
	global WebView2, _WebView_SharedEnv, _WebView_SharedEnvRetired
	HadWebView2 := IsSet(WebView2), Saved := HadWebView2 ? WebView2 : 0
	SavedEnv := _WebView_SharedEnv, SavedRetired := _WebView_SharedEnvRetired
	Host := WebViewHost()
	Shown := []
	Host._ShowWindow({ Show: (This, Options) => Shown.Push(Options) }, "w10 h20 Center")
	AssertEqual("w10 h20 Center", ArrayJoin(Shown, ","))
	Asked := []
	try {
		WebView2 := unset
		AssertTrue(Host._RuntimeAvailable("loader") == false, "no browser, no page")
		WebView2 := { create: (This, Parent, Options?, Environment?) =>
			(Asked.Push(Parent, IsSet(Options), Environment), "controller") }
		AssertTrue(Host._RuntimeAvailable("loader") == (WebView_UnavailableReason() == ""))
		_WebView_SharedEnv := "shared environment", _WebView_SharedEnvRetired := false
		AssertEqual("controller", Host._CreateController(4242, "loader"))
		AssertEqual("4242,0,shared environment", ArrayJoin(Asked, ","), "in the window, on the shared browser")
	} finally {
		_WebView_SharedEnv := SavedEnv, _WebView_SharedEnvRetired := SavedRetired
		if HadWebView2
			WebView2 := Saved
		else
			WebView2 := unset
	}
}
Test("page host: its own steps reach the window and the shared browser (host-native-seams)", _HNS_OwnSteps)

_HNS_ReadyReceipts() {
	Ready := 0
	Host := WebViewHost()
	Host.Opts := Map("OnReady", (*) => Ready += 1)
	Receipt := () => { Epoch: Host.Epoch, Callback: (*) => Ready += 1, Scheduled: false }
	try {
		AssertTrue(Host._ArmReady(Receipt()) == false, "a receipt nobody keeps")
		Kept := Receipt()
		WebViewHost._PendingReady[Host] := Kept
		AssertTrue(Host._ArmReady(Receipt()) == false, "another receipt than the kept one")
		Kept.Epoch += 1
		AssertTrue(Host._ArmReady(Kept) == false, "one of another opening")
		Kept.Epoch -= 1
		for Field in ["ResetDone", "CloseRequested"] {
			Host.%Field% := true
			AssertTrue(Host._ArmReady(Kept) == false, "a window with " . Field)
			Host.%Field% := false
		}
		AssertTrue(Host._ArmReady(Kept) == true)
		AssertTrue(Kept.Scheduled)
		AssertTrue(Host._ArmReady(Kept) == false, "it is armed once")
		TestTimersDue(30)
		AssertEqual(1, Ready)
		AssertFalse(WebViewHost._PendingReady.Has(Host), "and used up")
		Foreign := Receipt()
		Foreign.Epoch += 5
		WebViewHost._PendingReady[Host] := Foreign
		Host._DispatchReady(Host.Epoch)
		AssertEqual(1, Ready, "a receipt of another opening runs nothing")
		Host.DefineProp("_ScheduleReady", { Call: (*) => Map()["no timer"] })
		Foreign.Epoch := Host.Epoch
		AssertThrows(() => Host._ArmReady(Foreign))
		AssertFalse(Foreign.Scheduled, "a timer that could not start leaves it for later")
	} finally {
		if WebViewHost._PendingReady.Has(Host)
			WebViewHost._PendingReady.Delete(Host)
	}
}
Test("page host: a refused ready runs again once, for its own opening (host-native-seams)", _HNS_ReadyReceipts)

_HNS_ScriptValues() {
	Settle := 0
	View := { ExecuteScriptAsync: (This, Script) => { onSettled: (Pending, Done, Failed) => Settle := [Done, Failed] } }
	Answers := []
	Record := (Succeeded, Result) => Answers.Push(Succeeded . ":" . Type(Result) . ":" . Result)
	Run := () => WebView_RunScriptAsync(View, "12345", "Probe", Record, true)
	Lines := []
	LoggerSetTestSink((Line) => Lines.Push(Line))
	try {
		AssertTrue(Run() == true)
		Settle[1].Call("null")
		Run(), Settle[1].Call(5)
		Run(), Settle[2].Call("a refusal")
		View.DefineProp("ExecuteScriptAsync", { Call: (*) => Map()["closed"] })
		AssertTrue(Run() == false)
	} finally LoggerClearTestSink()
	AssertEqual("1:String:null,1:String:,0:String:,0:String:", ArrayJoin(Answers, ","),
		"only a text that succeeded is an answer")
	Text := ArrayJoin(Lines, "`n")
	AssertContains(Text, "Probe: script operation failed (phase=native, script_length=5, error_type=String, code=0).")
}
Test("page script: its caller is handed a text or nothing (host-native-seams)", _HNS_ScriptValues)
