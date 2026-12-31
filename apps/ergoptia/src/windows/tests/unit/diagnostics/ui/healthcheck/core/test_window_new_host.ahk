; tests/unit/diagnostics/ui/healthcheck/core/test_window_new_host.ahk

; ==============================================================================
; MODULE: Diagnostics New Window Host Tests
; DESCRIPTION:
; How the diagnostics window is opened when no retained host can be reused: the
; old host is closed for good, the new one is dressed and wired, and a browser
; that fails afterwards is closed. Also what the page is told about its own
; opening time and refused actions. The window and the browser are recorders.
; ==============================================================================

#Requires AutoHotkey v2.0
#Include ../../../../../fixtures/diagnostics_page_host.ahk





; ===========================
; ===========================
; ======= 1/ New Host =======
; ===========================
; ===========================

class _HCNH_Window {
	__New() {
		this.Hwnd := A_ScriptHwnd, this.Events := Map(), this.Calls := []
		this.MarginX := -1, this.MarginY := -1
	}
	Add(Type, Options, Text) {
		this.Calls.Push("add " . Type . " " . Options)
		return {Hwnd: A_ScriptHwnd, Move: (*) => 0}
	}
	OnEvent(Name, Callback) {
		this.Events[Name] := Callback
	}
	Show(Options := "") {
		this.Calls.Push("show " . Options)
	}
	Hide() {
		this.Calls.Push("hide")
	}
	Destroy() {
		this.Calls.Push("destroy")
	}
}

; The suite loads no WebView2 library: Body runs with a stand-in that creates
; the browser through Create, and the name is left unset again.
_HCNH_Open(Window, Create, Cache, Delivered, Extra := []) {
	global WebView2
	Stubs := _HCNH_Stubs(Window, Cache, Delivered)
	Stubs.Push(Extra*)
	AssertFalse(IsSet(WebView2), "no real library may be replaced")
	WebView2 := {create: (This, Args*) => Create.Call()}
	try _HCPW_WithStubs(Stubs, HealthCheck_ShowWindow)
	finally WebView2 := unset
}

; Seams of an opening that cannot reuse its host.
_HCNH_Stubs(Window, Cache, Delivered) {
	return [[WebView_UnavailableReason, (*) => ""],
		[HealthCheck_Run, (*) => Map("driver", "windows", "probes", Map(), "sections", Map())],
		[_HC_NewWindow, (*) => Window], [WebView_DressWindow, (*) => 0], [WebView_SharedEnvironment, (*) => {}],
		[WebView_ClearDocumentCache, Cache], [WebView_TakeFocus, (*) => 0],
		[ReadingPrefs_Track, (*) => 0], [TimerArmOneShotMs, (*) => 0],
		[_HC_DeliverWithoutWindow, (Reason) => Delivered.Push(Reason)]]
}

_HCNH_Opens(Page) {
	global _HC_ReuseKey, _HC_Gui, _HC_Controller, _HC_Session, HC_WIDTH, HC_HEIGHT
	_HC_ReuseKey := "a host of another setup"
	Window := _HCNH_Window(), Fresh := _HCPW_Controller(_HCPW_View()), Delivered := []
	_HCNH_Open(Window, (*) => Fresh, (*) => 0, Delivered)
	AssertEqual(1, Page.Controller.Closed, "the host that cannot be reused is closed for good")
	AssertEqual("destroy", Page.Window.Calls[Page.Window.Calls.Length])
	AssertEqual(0, Delivered.Length)
	AssertTrue(_HC_Gui == Window && _HC_Controller == Fresh)
	AssertEqual(0, Window.MarginX, "the page fills the window edge to edge")
	AssertEqual(0, Window.MarginY)
	Size := "w" . HC_WIDTH . " h" . HC_HEIGHT
	AssertEqual("add Text x0 y0 " . Size, Window.Calls[1])
	AssertEqual("show " . Size, Window.Calls[2])
	for Name in ["Close", "Escape", "Size"]
		AssertTrue(Window.Events.Has(Name), Name)
	AssertEqual(3, Fresh.CoreWebView2.Calls.Length, "a new host gets the boot script")
	AssertEqual("boot-script", Fresh.CoreWebView2.Calls[1])
	Fills := Fresh.Fills
	Window.Events["Size"].Call(Window, 0, 800, 600)
	AssertEqual(Fills, Fresh.Fills - 1, "a resize refills the page")
}
_HCNH_Resizable(Page) {
	Moves := []
	Window := _HCNH_Window()
	Window.DefineProp("Add", {Call: (*) => {Hwnd: A_ScriptHwnd,
		Move: (This, X, Y, W, H) => Moves.Push(W . "x" . H)}})
	Fresh := _HCPW_Controller(_HCPW_View())
	global _HC_ReuseKey
	_HC_ReuseKey := ""
	_HCNH_Open(Window, (*) => Fresh, (*) => 0, [])
	Window.Events["Size"].Call(Window, 0, 800, 600)
	AssertEqual("800x600", Moves[1], "a resize moves the page's host control")
	Window.Events["Escape"].Call(Window)
	AssertEqual("hide", Window.Calls[Window.Calls.Length], "Escape retires the page")
}
_HCNH_Closes(Page) {
	global _HC_ReuseKey := ""
	Window := _HCNH_Window()
	_HCNH_Open(Window, (*) => _HCPW_Controller(_HCPW_View()), (*) => 0, [])
	Window.Events["Close"].Call(Window)
	AssertEqual("hide", Window.Calls[Window.Calls.Length], "the close button retires the page")
}
Test("diagnostics window: a new window follows its close button (healthcheck-new-host)",
	_HCPW_Page.Bind(_HCNH_Closes))
Test("diagnostics window: an unusable host is replaced by a dressed new one (healthcheck-new-host)",
	_HCPW_Page.Bind(_HCNH_Opens))
Test("diagnostics window: a new window follows its size and Escape (healthcheck-new-host)",
	_HCPW_Page.Bind(_HCNH_Resizable))

_HCNH_Fails(Page) {
	global _HC_ReuseKey, _HC_Session
	_HC_ReuseKey := ""
	Window := _HCNH_Window(), Fresh := _HCPW_Controller(_HCPW_View()), Delivered := []
	Refuse(*) {
		throw Error("fixture cache failure")
	}
	_HCNH_Open(Window, (*) => Fresh, Refuse, Delivered)
	AssertEqual(1, Fresh.Closed, "a browser already created is closed")
	AssertEqual("fixture cache failure", Delivered[1])
	AssertEqual("destroy", Window.Calls[Window.Calls.Length])
	AssertEqual(0, _HC_Session)
}
Test("diagnostics window: a browser failing after its creation is closed (healthcheck-new-host)",
	_HCPW_Page.Bind(_HCNH_Fails))





; ==================================
; ==================================
; ======= 2/ Queued Requests =======
; ==================================
; ==================================

_HCNH_Resume(Page) {
	Shown := 0
	_HCPW_WithStubs([[HealthCheck_ShowWindow, (*) => ++Shown]], () => (_HC_ResumePending(9), _HC_ResumePending(10)))
	AssertEqual(1, Shown, "only the latest queued request reopens the window")
}
Test("diagnostics window: a superseded request is not resumed (healthcheck-new-host)",
	_HCPW_Page.Bind(_HCNH_Resume))





; ===========================
; ===========================
; ======= 3/ The Page =======
; ===========================
; ===========================

_HCNH_Timings(Page) {
	global _HC_OpenStarted, _HC_ReuseKey
	_HC_ReuseKey := ""
	Window := _HCNH_Window(), Fresh := _HCPW_Controller(_HCPW_View())
	Clock := 0
	_HCNH_Open(Window, (*) => Fresh, (*) => 0, [],
		[[_HealthCheck_NowMs, (*) => (++Clock == 1 ? 1000 : 1012.3456)]])
	AssertTrue(_HCPW_HasLine(Page.Lines, "INFO", "host shown in 12.35 ms (reused=0)"))
	AssertTrue(_HCPW_HasLine(Page.Lines, "INFO", "controller prepared in 12.35 ms (reused=0)"))
}
Test("diagnostics window: opening times are logged to a hundredth of a millisecond (healthcheck-new-host)",
	_HCPW_Page.Bind(_HCNH_Timings))

_HCNH_Ready(Page) {
	global _HC_OpenStarted
	_HC_OpenStarted := 1000
	_HCPW_WithStubs([[_HealthCheck_NowMs, (*) => 1012.3456], [_HC_InitJson, (*) => "{}"], [_HC_RestartProbes, (*) => 0]],
		() => _HC_HandleMessage(61, "ready"))
	AssertTrue(_HCPW_HasLine(Page.Lines, "INFO", "page ready in 12.35 ms"))
}
Test("diagnostics window: the page's readiness is logged with its delay (healthcheck-new-host)",
	_HCPW_Page.Bind(_HCNH_Ready))

_HCNH_RefusedExport(Page) {
	_HCPW_WithStubs([[HealthCheck_CapturePageChecks, (*) => false]], () => _HC_PerformPageAction(61,
		Map("action", "export_snapshot", "export_sequence", 7), Map()))
	AssertEqual('{"type":"action","action":"export_snapshot","ok":false,"export_sequence":7}',
		_HCNH_Sorted(_HCPW_Json(Page.View.Scripts[1])))
}
; The serializer chooses the member order; compare by member.
_HCNH_Sorted(Json) {
	Value := JsonParse(Json)
	AssertEqual(4, Value.Count)
	return '{"type":"' . Value["type"] . '","action":"' . Value["action"] . '","ok":' . (Value["ok"] ? "true" : "false")
		. ',"export_sequence":' . Value["export_sequence"] . "}"
}
Test("diagnostics page: refused page checks answer the export they refuse (healthcheck-new-host)",
	_HCPW_Page.Bind(_HCNH_RefusedExport))

; A day log collected for a page that was replaced meanwhile is not sent to the
; page that replaced it.
_HCNH_LateDayLog(Page) {
	global _HC_Session
	Successor := Page.Session.Clone()
	Prepare(*) {
		_HC_Session := Successor
		return Map("type", "action", "action", "day_log", "ok", true, "state", "ready")
	}
	_HCPW_WithStubs([[HealthCheck_DayLogPrepare, Prepare], [HealthCheck_RedactionContext, (*) => Map()]],
		() => _HC_PerformPageAction(61, Map("action", "day_log", "enabled", true), Map()))
	AssertEqual(0, Page.View.Scripts.Length)
}
Test("diagnostics page: a late day log never reaches a successor session (healthcheck-new-host)",
	_HCPW_Page.Bind(_HCNH_LateDayLog))

; A page closed while its probes were being stopped keeps its snapshot as it was.
_HCNH_LateCancel(Page) {
	global _HC_Session
	Page.Session["snapshot"]["probes"]["github_api"] := Map("state", "pending")
	Close(*) {
		_HC_Session := 0
		return true
	}
	_HCPW_WithStubs([[HealthCheck_CancelProbes, Close]], () => _HC_PerformPageAction(61, Map("action", "cancel"), Map()))
	AssertEqual("pending", Page.Session["snapshot"]["probes"]["github_api"]["state"])
	AssertEqual(0, Page.View.Scripts.Length)
}
Test("diagnostics page: a cancel overtaken by a close changes nothing (healthcheck-new-host)",
	_HCPW_Page.Bind(_HCNH_LateCancel))

_HCNH_LateSend(Page) {
	global _HC_Session
	Close(Value) {
		_HC_Session := 0
		return '"url"'
	}
	_HCPW_WithStubs([[JsonStringLiteral, Close]], () => _HC_Send(61, "{}"))
	AssertEqual(0, Page.View.Scripts.Length)
}
Test("diagnostics page: a page closed while its message is built receives nothing (healthcheck-new-host)",
	_HCPW_Page.Bind(_HCNH_LateSend))

_HCNH_RestartClosed(Page) {
	global _HC_Session
	_HC_Session := 0
	AssertEqual(false, _HC_RestartProbes(61, (*) => true), "a closed page restarts nothing")
}
Test("diagnostics page: probes are not restarted without a page (healthcheck-new-host)",
	_HCPW_Page.Bind(_HCNH_RestartClosed))





; ===================================
; ===================================
; ======= 4/ Control Endpoint =======
; ===================================
; ===================================

_HCNH_Message(Body) {
	try Body.Call()
	catch as Err
		return Err.Message
	return ""
}

_HCNH_Refusals() {
	global _HealthCheckWindowControl
	AssertEqual("Diagnostics control requires callable collaborators.",
		_HCNH_Message(() => HealthCheckWindowControl(0, 0, 0, 0, 0, 1, 1, 1)))
	State := {}
	Message() {
		State.Control.Stop()
		return 0xC001
	}
	State.Control := HealthCheckWindowControl(Message, (*) => 0, (*) => 0, (*) => 0, (*) => true, 1, 1, 1)
	AssertEqual("Diagnostics control was withdrawn during message resolution.",
		_HCNH_Message(() => State.Control.Start()))
	Saved := _HealthCheckWindowControl
	_HealthCheckWindowControl := {Stop: (*) => 0}
	try AssertEqual("The diagnostics window control already has an owner.", _HCNH_Message(HealthCheck_StartWindowControl))
	finally _HealthCheckWindowControl := Saved
}
Test("diagnostics control: each refusal names its cause (healthcheck-new-host)", _HCNH_Refusals)
