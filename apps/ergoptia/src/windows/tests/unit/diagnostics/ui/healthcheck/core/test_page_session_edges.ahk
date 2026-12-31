; tests/unit/diagnostics/ui/healthcheck/core/test_page_session_edges.ahk

; ==============================================================================
; MODULE: Diagnostics Page Session Tests
; DESCRIPTION:
; A page message or a refresh that finishes after its session was closed or
; replaced: nothing reaches the next page, and the refusals are named.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include %A_LineFile%\..\..\..\..\..\..\fixtures\diagnostics_page_host.ahk

; Replaces the current session by an equal one that is not the same.
_HCPS_Replace(Page, Answer := 0) {
	global _HC_Session
	_HC_Session := Page.Session.Clone()
	return Answer
}





; ===========================
; ===========================
; ======= 1/ Messages =======
; ===========================
; ===========================

_HCPS_Stale(Page) {
	global _HC_ResetDone, _HC_Session, _HC_WebView
	Started := []
	Handle(Epoch) => _HCPW_WithStubs([[_HC_RestartProbes, (*) => Started.Push(1)]], () => _HC_HandleMessage(Epoch, "ready"))
	Handle(60)
	_HC_ResetDone := true, Handle(61), _HC_Send(61, "{}")
	_HC_ResetDone := false, _HC_Session := 0
	Handle(61), _HC_Send(61, "{}")
	_HC_Session := Page.Session, _HC_Send(60, "{}")
	View := _HC_WebView, _HC_WebView := unset
	_HC_Send(61, "{}")
	_HC_WebView := View
	AssertEqual(0, Page.Lines.Length, "a message of a closed page is not even logged")
	AssertEqual(0, Page.View.Scripts.Length)
	AssertEqual(0, Started.Length)
}
Test("diagnostics page: a message of a closed page is dropped (page-stale)", _HCPW_Page.Bind(_HCPS_Stale))

_HCPS_Ready(Page) {
	global _HC_Session
	Run(Stubs) {
		global _HC_Session
		_HC_Session := Page.Session, Page.View.Scripts.Length := 0, Started := []
		Stubs.Push([_HC_RestartProbes, (*) => Started.Push(1)])
		_HCPW_WithStubs(Stubs, () => _HC_HandleMessage(61, "ready"))
		return Page.View.Scripts.Length . Page.Controller.IsVisible . Started.Length
	}
	AssertEqual("000", Run([[_HC_InitJson, (*) => _HCPS_Replace(Page, "{}")]]), "replaced while it is described")
	AssertEqual("000", Run([[_HC_InitJson, (*) => "{}"], [_HC_Send, (*) => _HCPS_Replace(Page)]]), "while it is sent")
	Page.Controller.DefineProp("IsVisible", { Get: (*) => "-", Set: (*) => _HCPS_Replace(Page) })
	AssertEqual("1-0", Run([[_HC_InitJson, (*) => "{}"]]), "while it is shown")
}
Test("diagnostics page: a session replaced while it starts goes no further (page-ready-replaced)",
	_HCPW_Page.Bind(_HCPS_Ready))

_HCPS_Received(Page) {
	Handled := [], Debugged := []
	Args := { Source: Page.Session["page_url"], TryGetWebMessageAsString: (*) => "raw" }
	Receive() {
		PreviousCritical := Critical("On")
		_HC_OnWebMessage(61, 0, Args)
		SetTimer(() => Handled.Push("later"), -1)
		Critical(PreviousCritical)
		AssertTrue(_CRWT_WaitUntil(() => Handled.Length > 1))
	}
	Stubs := [[_HC_HandleMessage, (Epoch, Raw) => Handled.Push(Raw)], [LoggerDebug, (Args*) => Debugged.Push(Args[2])]]
	_HCPW_WithStubs(Stubs, Receive)
	AssertEqual("raw|later|", _CWL_Join(Handled), "handled before anything asked later")
	AssertEqual(0, Debugged.Length)
	Handled.Length := 0
	Suspend(true)
	try _HCPW_WithStubs(Stubs, () => (_HC_OnWebMessage(61, 0, Args), _CRWT_WaitUntil(() => Handled.Length > 0)))
	finally Suspend(false)
	AssertEqual("raw|", _CWL_Join(Handled), "the message itself is still handled")
	AssertEqual("A diagnostics page message arrived while suspended; the page stays usable.|", _CWL_Join(Debugged))
}
Test("diagnostics page: a message is handled at once, suspended or not (page-received)", _HCPW_Page.Bind(_HCPS_Received))

_HCPS_Validated(Page) {
	Contexts := []
	_HCPW_WithStubs([[HealthCheck_ValidateAction, (Message, Context) => (Contexts.Push(Context), Map("reason", "x"))]],
		() => _HC_HandleMessage(61, "{}"))
	AssertTrue(Contexts[1]["templates"].Has("templates"), "the bug form's own fields are known to the check")
	AssertEqual("windows", Contexts[1]["driver"])
}
Test("diagnostics page: an action is checked against the bug form (page-validated)", _HCPW_Page.Bind(_HCPS_Validated))





; ==========================
; ==========================
; ======= 2/ Actions =======
; ==========================
; ==========================

_HCPS_Export(Page) {
	Asked := []
	Share := (Snapshot, Schema, WithLog := false) => (Asked.Push(WithLog), Map("text", "shared"))
	Export(Extra*) => _HCPW_WithStubs([[HealthCheck_ShareDocument, Share]], () => _HC_PerformPageAction(61,
		Map("action", "export_snapshot", "export_sequence", 7, Extra*), HealthCheck_Config()))
	Export("day_log", true), Export()
	AssertEqual("1|0|", _CWL_Join(Asked), "the day log goes with the report only when asked")
	Reply := JsonParse(_HCPW_Json(Page.View.Scripts[1]))
	AssertEqual("action", Reply["type"])
	AssertEqual("export_snapshot", Reply["action"])
	AssertEqual("shared", Reply["share_text"])
}
Test("diagnostics page: an export answers with its text (page-export)", _HCPW_Page.Bind(_HCPS_Export))

_HCPS_Refresh(Page) {
	global _HC_Session
	Fresh() => Map("driver", "windows", "probes", Map(), "sections", Map())
	Run(Stubs*) {
		global _HC_Session
		_HC_Session := Page.Session, Page.View.Scripts.Length := 0
		Log := []
		All := [[HealthCheck_CancelProbes, (*) => true], [HealthCheck_DayLogDiscard, (*) => Log.Push("discard")],
			[HealthCheck_Run, (*) => (Log.Push("run"), Fresh())], [_HC_RestartProbes, (*) => Log.Push("probes")]]
		All.Push(Stubs*)
		_HCPW_WithStubs(All, () => _HC_PerformPageAction(61, Map("action", "refresh", "detailed", true, "extensive", false), Map()))
		return _CWL_Join(Log)
	}
	AssertEqual("", Run([HealthCheck_CancelProbes, (*) => _HCPS_Replace(Page, true)]), "replaced while its probes stop")
	AssertFalse(Page.Session.Has("cleanup_history"), "nothing more is kept for the replaced one")
	AssertEqual("", Run([_HC_ArchiveCleanupMetadata, (*) => _HCPS_Replace(Page)]), "while its history is kept")
	Before := Page.Session["snapshot"]
	Run([HealthCheck_Run, (*) => _HCPS_Replace(Page, Fresh())])
	AssertTrue(Page.Session["snapshot"] == Before, "while the machine is read")
	AssertEqual(0, Page.View.Scripts.Length)
	AssertEqual("discard|run|probes|", Run())
	Sent := JsonParse(_HCPW_Json(Page.View.Scripts[1]))
	AssertEqual("snapshot", Sent["type"])
	AssertEqual(5, Sent["snapshot"]["export_revision"])
}
Test("diagnostics page: a refresh of a replaced session changes nothing (page-refresh-replaced)",
	_HCPW_Page.Bind(_HCPS_Refresh))

_HCPS_Named(Page) {
	Names := []
	_HCPW_WithStubs([[WebView_RunScriptAsync, (View, Script, Name) => Names.Push(Name)]], () => _HC_Send(61, "{}"))
	AssertEqual("HealthCheck", Names[1], "a script that fails is logged under the window's name")
}
Test("diagnostics page: its scripts carry the window's name (page-script-name)", _HCPW_Page.Bind(_HCPS_Named))





; =========================
; =========================
; ======= 3/ Probes =======
; =========================
; =========================

_HCPS_Restart(Page) {
	Page.Session["extensive"] := 5
	AssertEqual("The diagnostics session has an invalid extensive selection.", _LXO_Message(_HC_RestartProbes.Bind(61)))
	Page.Session["extensive"] := true
	AssertEqual("The diagnostics starter must be callable.", _LXO_Message(_HC_RestartProbes.Bind(61, 5)))
	Started := []
	Result := _HCPW_WithStubs([[HealthCheck_Config, (*) => _HCPS_Replace(Page, Map("schema", 0))],
		[HealthCheck_StartProbes, (*) => Started.Push(1)]], _HC_RestartProbes.Bind(61))
	AssertEqual(false, Result)
	AssertEqual(0, Started.Length, "a session replaced meanwhile starts no probe")
}
Test("diagnostics page: probes start for the page that asked (page-restart)", _HCPW_Page.Bind(_HCPS_Restart))

_HCPS_Failure(Page) {
	Given := []
	Original := ManagedNetworkTerminalFailure.GetOwnPropDesc("Publish")
	ManagedNetworkTerminalFailure.DefineProp("Publish", { Call: (Self, Args*) => Given := Args })
	try _HC_ShowManagedFailure(61, "p", Map(), "report")
	finally ManagedNetworkTerminalFailure.DefineProp("Publish", Original)
	AssertEqual("diagnostics", Given[1])
	AssertEqual("report", Given[2])
	AssertEqual("healthcheck.section.network", Given[4])
}
Test("diagnostics page: a network failure is announced under its section (page-failure)", _HCPW_Page.Bind(_HCPS_Failure))
