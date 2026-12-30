; tests/unit/diagnostics/ui/healthcheck/test_diagnostics_page_window_behaviour.ahk

; ==============================================================================
; MODULE: Diagnostics Window Behaviour Tests
; DESCRIPTION:
; How a retained window is reopened, closed or replaced by a file, and how the
; control endpoint that opens it validates, owns and releases its listener.
; ==============================================================================

#Requires AutoHotkey v2.0
#Include ../../../../fixtures/diagnostics_page_host.ahk





; =============================
; =============================
; ======= 1/ The Window =======
; =============================
; =============================

_HCPW_CanReuse(Page) {
	global _HC_ReuseKey, _HC_ResetDone, _HC_Controller, _HC_WebView, _HC_Gui
	_HC_ReuseKey := "key"
	AssertTrue(_HC_CanReuse("key"))
	AssertFalse(_HC_CanReuse("other"))
	Page.Window.Hwnd := 0
	AssertFalse(_HC_CanReuse("key"), "a destroyed window")
	Page.Window.Hwnd := A_ScriptHwnd, _HC_ResetDone := true
	AssertFalse(_HC_CanReuse("key"), "a closed controller")
	_HC_ResetDone := false, _HC_Controller := unset
	AssertFalse(_HC_CanReuse("key"))
	_HC_Controller := Page.Controller, _HC_WebView := unset
	AssertFalse(_HC_CanReuse("key"))
	_HC_WebView := Page.View, _HC_Gui := unset
	AssertFalse(_HC_CanReuse("key"))
}
Test("diagnostics window: only a complete live host of the same setup is reused (healthcheck-page-host)",
	_HCPW_Page.Bind(_HCPW_CanReuse))

_HCPW_Resize(Page) {
	global _HC_ResetDone
	Moves := []
	Content := {Move: (This, X, Y, W, H) => Moves.Push(X . "," . Y . "," . W . "," . H)}
	_HC_OnSize(Content, 0, -1, 0, 0)
	AssertEqual(0, Moves.Length, "a minimised window keeps its page's size")
	AssertEqual(0, Page.Controller.Fills)
	_HC_OnSize(Content, 0, 0, 800, 600)
	AssertEqual("0,0,800,600", Moves[1])
	AssertEqual(1, Page.Controller.Fills)
	_HC_OnSize(Content, 0, 1, 1920, 1080)
	AssertEqual("0,0,1920,1080", Moves[2], "a maximised window is resized too")
	AssertEqual(2, Page.Controller.Fills)
	_HC_ResetDone := true
	_HC_OnSize(Content, 0, 0, 640, 480)
	AssertEqual(2, Page.Controller.Fills, "a closed controller is never touched")
}
Test("diagnostics window: the page fills the resized window (healthcheck-page-host)",
	_HCPW_Page.Bind(_HCPW_Resize))

; The seams a retained window reopens through; Seen collects their calls.
_HCPW_OpenStubs(Seen, Environment := 0) {
	Focus(Controller) {
		Seen.Push("focus")
	}
	return [[WebView_UnavailableReason, (*) => ""], [HealthCheck_Run, (*) => Map("driver", "windows", "probes", Map(), "sections", Map())],
		[WebView_SharedEnvironment, Environment ? Environment : (*) => {}], [WebView_ClearDocumentCache, (*) => Seen.Push("cache")],
		[WebView_TakeFocus, Focus], [ReadingPrefs_Track, (*) => 0],
		[TimerArmOneShotMs, (Callback, Delay) => Seen.Push("timer " . Delay)]]
}

_HCPW_Reopen(Page) {
	global _HC_ReuseKey, _HC_WindowEpoch, _HC_Session, _HC_Opening, _I18nLocale, _SharedDir, _HC_CloseDuringOpen
	_HC_ReuseKey := _HC_ReuseKeyFor(IsSet(_I18nLocale) ? _I18nLocale : "en")
	Page.Controller.IsVisible := true, _HC_CloseDuringOpen := true
	Seen := []
	_HCPW_WithStubs(_HCPW_OpenStubs(Seen), HealthCheck_ShowWindow)
	AssertFalse(_HC_Opening)
	AssertEqual(0, Page.Controller.Closed, "the retained controller is reused")
	AssertEqual(2, Page.Window.Calls.Length)
	AssertEqual("hide", Page.Window.Calls[1], "the previous session is retired first")
	AssertEqual("show", Page.Window.Calls[2])
	AssertEqual(63, _HC_WindowEpoch, "one epoch to retire, one to open")
	AssertEqual(63, _HC_Session["epoch"])
	AssertEqual(1, _HC_Session["snapshot"]["export_revision"])
	AssertFalse(_HC_Session["detailed"] || _HC_Session["extensive"], "a new session starts without opt-ins")
	AssertEqual(1, InStr(_HC_Session["page_url"], "https://ergopti.healthcheck/ui/healthcheck/index.html?cb="))
	AssertEqual("&epoch=63", SubStr(_HC_Session["page_url"], -9))
	AssertEqual(_HC_Session["page_url"], Page.View.Url)
	AssertEqual(2, Page.View.Calls.Length, "the boot script is not added twice to one host")
	AssertEqual("map ergopti.healthcheck " . _SharedDir . " 1", Page.View.Calls[1], "the host is mapped before navigating")
	AssertEqual("navigate", Page.View.Calls[2])
	AssertFalse(Page.Controller.IsVisible, "the page appears once it is ready")
	for Name in ["AreDevToolsEnabled", "AreDefaultContextMenusEnabled", "IsStatusBarEnabled", "AreBrowserAcceleratorKeysEnabled"]
		AssertEqual(false, Page.View.Settings.%Name%, Name)
	AssertEqual(1, Page.Controller.Fills)
	AssertEqual("cache,focus", _HC_Join(Seen, ","))
	; The subscription belongs to the new epoch
	Page.View.Subscribed.Call(0, {Source: _HC_Session["page_url"], TryGetWebMessageAsString: (*) => "{"})
	Started := A_TickCount
	while !_HCPW_HasLine(Page.Lines, "WARNING", "is not JSON") && A_TickCount - Started < TEST_NATIVE_SETTLE_TIMEOUT_MS
		Sleep(5)
	AssertTrue(_HCPW_HasLine(Page.Lines, "WARNING", "is not JSON"))
}
Test("diagnostics window: a retained host opens a new session on the shared page (healthcheck-page-host)",
	_HCPW_Page.Bind(_HCPW_Reopen))

_HCPW_CloseDuringOpen(Page) {
	global _HC_ReuseKey, _HC_Session, _HC_WindowEpoch, _I18nLocale, _HC_PendingOpen
	_HC_ReuseKey := _HC_ReuseKeyFor(IsSet(_I18nLocale) ? _I18nLocale : "en")
	Seen := []
	; The user closes the window while the browser environment is prepared
	Environment(*) {
		_HealthCheck_CloseGui(Page.Window)
		return {}
	}
	_HCPW_WithStubs(_HCPW_OpenStubs(Seen, Environment), HealthCheck_ShowWindow)
	AssertEqual(0, _HC_Session, "the page closed during its opening does not come back")
	AssertEqual("hide", Page.Window.Calls[Page.Window.Calls.Length])
	AssertEqual("cache", _HC_Join(Seen, ","), "a closed window never takes the focus")
	; A second request during the opening is served after it
	Seen := []
	Again(*) {
		HealthCheck_ShowWindow()
		return {}
	}
	_HCPW_WithStubs(_HCPW_OpenStubs(Seen, Again), HealthCheck_ShowWindow)
	AssertEqual("cache,focus,timer 1", _HC_Join(Seen, ","), "one deferred reopening is armed")
	AssertFalse(_HC_PendingOpen)
}
Test("diagnostics window: requests made while it opens are honoured after it (healthcheck-page-host)",
	_HCPW_Page.Bind(_HCPW_CloseDuringOpen))

_HCPW_OpenFailure(Page) {
	global _HC_ReuseKey, _HC_Session, _HC_ResetDone, _HC_Gui, _HC_Opening, _I18nLocale
	_HC_ReuseKey := _HC_ReuseKeyFor(IsSet(_I18nLocale) ? _I18nLocale : "en")
	Reasons := [], Seen := []
	Refuse(*) {
		throw Error("fixture environment failure")
	}
	Stubs := _HCPW_OpenStubs(Seen, Refuse)
	Stubs.Push([_HC_DeliverWithoutWindow, (Reason) => Reasons.Push(Reason)])
	_HCPW_WithStubs(Stubs, HealthCheck_ShowWindow)
	AssertEqual(1, Reasons.Length, "the report is delivered without the window")
	AssertEqual("fixture environment failure", Reasons[1])
	AssertEqual(1, Page.Controller.Closed)
	AssertTrue(_HC_ResetDone)
	AssertFalse(IsSet(_HC_Gui))
	AssertEqual("destroy", Page.Window.Calls[Page.Window.Calls.Length], "no blank window stays on screen")
	AssertEqual(0, _HC_Session)
	AssertFalse(_HC_Opening)
}
Test("diagnostics window: a browser failure retires the host and delivers the report (healthcheck-page-host)",
	_HCPW_Page.Bind(_HCPW_OpenFailure))

_HCPW_Undelivered(Page) {
	global _HC_WindowlessEffects
	Effects := Map("fixture", true), _HC_WindowlessEffects := Effects
	Given := [], Refused := [], Delivered := true
	Deliver(Reason, Overrides) {
		Given.Push([Reason, Overrides])
		return Delivered
	}
	Run() {
		AssertEqual(true, _HC_DeliverWithoutWindow("too old"))
		AssertEqual(0, Refused.Length, "a delivered report needs no refusal")
		Delivered := false
		AssertEqual(false, _HC_DeliverWithoutWindow("too old"))
	}
	_HCPW_WithStubs([[HealthCheck_DeliverWithoutWindow, Deliver], [WebView_RefuseUnavailable, (Args*) => Refused.Push(Args)]], Run)
	AssertEqual("too old", Given[1][1])
	AssertTrue(Given[1][2] == Effects)
	AssertEqual(1, Refused.Length)
	AssertEqual("diagnostics window", Refused[1][1])
	AssertEqual("too old", Refused[1][2])
}
Test("diagnostics window: the refusal message is the last resort (healthcheck-page-host)",
	_HCPW_Page.Bind(_HCPW_Undelivered))

_HCPW_CloseGuards(Page) {
	global _HC_Retiring, _HC_WindowEpoch, _HC_RequestSerial, _HC_PendingOpen, _HC_Opening, _HC_ResetDone, _HC_Gui
	Armed := []
	_HCPW_WithStubs([[TimerArmOneShotMs, (Callback, Delay) => Armed.Push(Delay)]], Run)
	Run() {
		_HC_Retiring := true
		AssertEqual(1, _HealthCheck_CloseGui(Page.Window))
		AssertEqual(61, _HC_WindowEpoch, "a close inside a close changes nothing")
		_HC_Retiring := false, _HC_PendingOpen := true
		_HealthCheck_CloseGui(Page.Window, false)
		AssertEqual(10, _HC_RequestSerial, "the host's own close is not a user request")
		AssertFalse(_HC_PendingOpen, "the queued opening is handed to its timer")
		AssertEqual(1, Armed.Length)
		AssertEqual(1, Armed[1])
		_HC_PendingOpen := true
		_HealthCheck_CloseGui(Page.Window)
		AssertFalse(_HC_PendingOpen)
		AssertEqual(1, Armed.Length, "a user's close drops the queued opening")
		AssertFalse(_HC_Retiring)
		Refuse(*) {
			throw Error("fixture hide failure")
		}
		Page.Window.DefineProp("Hide", {Call: Refuse})
		AssertThrows(() => _HealthCheck_CloseGui(Page.Window), "a host that cannot be retained is reported")
	}
	AssertTrue(_HC_ResetDone && !IsSet(_HC_Gui), "a host that cannot hide is closed for good")
	AssertEqual(1, Page.Controller.Closed)
	AssertFalse(_HC_Retiring)
	AssertTrue(_HCPW_HasLine(Page.Lines, "ERROR", "fixture hide failure"))
}
Test("diagnostics window: a close keeps its host or closes it for good (healthcheck-page-host)",
	_HCPW_Page.Bind(_HCPW_CloseGuards))

_HCPW_TimingMark(Page) {
	Recorded := [], Cpu := 13.25
	Timing := {Wall: 100.0, Cpu: 10.0, MenuWait: 5.0}
	Mark(Phase) => _HCPW_WithStubs([[BootClockWallMs, (*) => 112.5], [BootClockCpuMs, (*) => Cpu], [BootProfile_MenuWaitMs, (*) => 7.25],
		[HotPath_RecordLatency, (Label, Elapsed, Slow) => Recorded.Push(Label . "|" . Elapsed . "|" . Slow)]],
		() => _HC_OpenTimingMark(Phase, Timing))
	Mark("host")
	AssertEqual("Diagnostics.host|12.5|5", Recorded[1])
	AssertTrue(_HCPW_HasLine(Page.Lines, "INFO", "'host': wall=12.500 ms, process_cpu=3.250 ms, native_menu_wait=2.250 ms"))
	AssertEqual(112.5, Timing.Wall, "the next stage starts where this one ended")
	AssertEqual(13.25, Timing.Cpu)
	AssertEqual(7.25, Timing.MenuWait)
	Timing.MenuWait := 9.0, Cpu := -1
	Mark("late")
	AssertTrue(_HCPW_HasLine(Page.Lines, "INFO", "'late': wall=0.000 ms, process_cpu=unknown ms, native_menu_wait=0.000 ms"),
		"an unreadable clock is unknown and a wait is never negative")
	Cpu := 20.0
	Mark("after")
	AssertTrue(_HCPW_HasLine(Page.Lines, "INFO", "'after': wall=0.000 ms, process_cpu=unknown ms"), "a duration needs both readings")
	Cpu := 20.0
	Mark("again")
	AssertTrue(_HCPW_HasLine(Page.Lines, "INFO", "'again': wall=0.000 ms, process_cpu=0.000 ms"))
}
Test("diagnostics window: each opening stage is measured from the previous one (healthcheck-page-host)",
	_HCPW_Page.Bind(_HCPW_TimingMark))





; =================================
; =================================
; ======= 2/ Window Control =======
; =================================
; =================================

_HCPW_ControlArguments(Page) {
	Valid := [(*) => 0xC000, (*) => 0, (*) => 0, (*) => 0, (*) => true, 101, 202, 303]
	Build(Index, Value) {
		Arguments := Valid.Clone()
		Arguments[Index] := Value
		return HealthCheckWindowControl(Arguments*)
	}
	Build(1, Valid[1])
	loop 5
		AssertThrows(Build.Bind(A_Index, 7), "collaborator " . A_Index . " must be callable")
	for Index in [6, 7, 8] {
		AssertEqual(1, Build(Index, 1).Closed ? 0 : 1)
		for Invalid in [0, -1, "101"]
			AssertThrows(Build.Bind(Index, Invalid), "identity " . Index . " refuses " . Invalid)
	}
	; The registered-message range is inclusive at both ends
	for Message in [0xC000, 0xFFFF] {
		Listened := []
		Control := HealthCheckWindowControl(((Value) => Value).Bind(Message), (Id, Callback, Threads) => Listened.Push(Id . ":" . Threads),
			Valid[3], Valid[4], Valid[5], 101, 202, 303)
		Control.Start()
		AssertTrue(Control.Active)
		Control.Stop()
		AssertFalse(Control.Active || Control.Listening)
		AssertEqual(Message . ":1," . Message . ":0", _HC_Join(Listened, ","))
	}
}
Test("diagnostics control: its collaborators, identities and message are checked (healthcheck-page-host)",
	_HCPW_Page.Bind(_HCPW_ControlArguments))

_HCPW_ControlFailures(Page) {
	Listen(Id, Callback, Threads) {
		throw Error(Threads ? "register refused" : "unregister refused")
	}
	Timer(Callback, Period) {
		if Period == 0
			throw Error("cancel refused")
	}
	Caught(Callback) {
		try Callback.Call()
		catch as Err
			return Err
		throw Error("a refusal was expected")
	}
	Control := HealthCheckWindowControl((*) => 0xC001, Listen, Timer, (*) => 0, (*) => true, 101, 202, 303)
	Err := Caught(() => Control.Start())
	AssertEqual("register refused", Err.Message, "the first failure is the one reported")
	AssertEqual("unregister refused", Err.ControlRetirementError.Message)
	Control := HealthCheckWindowControl((*) => 0xC001, Listen, Timer, (*) => 0, (*) => true, 101, 202, 303)
	Control.Pending := true, Control.Listening := true
	Err := Caught(() => Control.Stop())
	AssertEqual("cancel refused", Err.Message)
	AssertEqual("unregister refused", Err.ListenerRetirementError.Message, "both native boundaries were attempted")
	AssertTrue(Control.Closed && Control.Pending && Control.Listening)
}
Test("diagnostics control: every refused boundary is reported (healthcheck-page-host)",
	_HCPW_Page.Bind(_HCPW_ControlFailures))

; A control that neither registers nor lets go tells both failures.
_HCPW_ControlHeld(Page) {
	global _HealthCheckWindowControl
	AssertFalse(IsObject(_HealthCheckWindowControl), "no foreign control may be active")
	Raised := 0
	Start() {
		try HealthCheck_StartWindowControl()
		catch as Err
			Raised := Err
	}
	try _HCPW_WithStubs([[HealthCheck_ControlMessage, (*) => 0],
		[HealthCheck_StopWindowControl, _CWRU_Throw.Bind("still held")]], Start)
	finally _HealthCheckWindowControl := 0
	AssertTrue(IsObject(Raised) && Raised.Message != "still held", "the first failure is the one raised")
	AssertEqual("still held", Raised.ControlRetirementError.Message)
}
Test("diagnostics control: a failed registration that cannot be undone says so (healthcheck-page-host)",
	_HCPW_Page.Bind(_HCPW_ControlHeld))

_HCPW_ControlOwner(Page) {
	global _HealthCheckWindowControl
	AssertFalse(IsObject(_HealthCheckWindowControl), "no foreign control may be active")
	try {
		HealthCheck_StopWindowControl()
		Stopped := 0, Refuses := true
		Stop(*) {
			Stopped += 1
			if Refuses
				throw Error("fixture stop failure")
		}
		Fake := {Stop: Stop}
		_HealthCheckWindowControl := Fake
		AssertThrows(HealthCheck_StartWindowControl, "a second endpoint is refused")
		AssertTrue(_HealthCheckWindowControl == Fake)
		AssertThrows(HealthCheck_StopWindowControl)
		AssertTrue(_HealthCheckWindowControl == Fake, "a control that did not stop stays owned")
		Refuses := false
		HealthCheck_StopWindowControl()
		AssertEqual(2, Stopped)
		AssertEqual(0, _HealthCheckWindowControl)
		_HCPW_WithStubs([[HealthCheck_ControlMessage, (*) => 0]], () => AssertThrows(HealthCheck_StartWindowControl))
		AssertEqual(0, _HealthCheckWindowControl, "a failed registration leaves no owner")
		AssertTrue(_HCPW_HasLine(Page.Lines, "ERROR", "Window control registration failed"))
	} finally _HealthCheckWindowControl := 0
}
Test("diagnostics control: one owner, released only once stopped (healthcheck-page-host)",
	_HCPW_Page.Bind(_HCPW_ControlOwner))

_HCPW_ControlReady(Page) {
	global _DriverReady, _DriverBootPhase, _DriverIsDetachedWorker
	Saved := Map()
	for Name in ["_DriverReady", "_DriverBootPhase", "_DriverIsDetachedWorker"]
		Saved[Name] := IsSet(%Name%) ? {Value: %Name%} : 0
	try {
		_DriverReady := true, _DriverBootPhase := "ready", _DriverIsDetachedWorker := false
		AssertTrue(_HealthCheck_WindowControlReady())
		_DriverReady := false
		AssertFalse(_HealthCheck_WindowControlReady())
		_DriverReady := true, _DriverBootPhase := "starting"
		AssertFalse(_HealthCheck_WindowControlReady())
		_DriverBootPhase := "ready", _DriverIsDetachedWorker := true
		AssertFalse(_HealthCheck_WindowControlReady(), "a worker process owns no diagnostics window")
		_DriverIsDetachedWorker := unset
		AssertFalse(_HealthCheck_WindowControlReady())
	} finally {
		for Name, Entry in Saved
			%Name% := IsObject(Entry) ? Entry.Value : unset
	}
}
Test("diagnostics control: requests wait for the booted driver itself (healthcheck-page-host)",
	_HCPW_Page.Bind(_HCPW_ControlReady))
