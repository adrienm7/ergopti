; tests/unit/diagnostics/ui/healthcheck/test_diagnostics_page_messages_behaviour.ahk

; ==============================================================================
; MODULE: Diagnostics Page Messages Tests
; DESCRIPTION:
; What each message of the diagnostics page does, which exact answer the page
; receives, and how the answers of its probes are kept, sent and retired.
; ==============================================================================

#Requires AutoHotkey v2.0
#Include ../../../../fixtures/diagnostics_page_host.ahk





; ================================
; ================================
; ======= 1/ Page Messages =======
; ================================
; ================================

_HCPW_SendIsFenced(Page) {
	global _HC_ResetDone, _HC_Session, _HC_WebView
	_HC_Send(61, '{"type":"x"}')
	AssertEqual('if(location.href==="https://diagnostics.invalid/?epoch=61"&&window.receiveDiagnostics)'
		. 'window.receiveDiagnostics({"type":"x"})', Page.View.Scripts[1], "the script runs in the exact page only")
	_HC_Send(60, "{}")
	_HC_ResetDone := true
	_HC_Send(61, "{}")
	_HC_ResetDone := false
	_HC_Session := 0
	_HC_Send(61, "{}")
	_HC_Session := Page.Session
	_HC_WebView := unset
	_HC_Send(61, "{}")
	_HC_WebView := Page.View
	AssertEqual(1, Page.View.Scripts.Length, "a stale, closed or absent page receives nothing")
}
Test("diagnostics page: a message reaches only its open page (healthcheck-page-host)",
	_HCPW_Page.Bind(_HCPW_SendIsFenced))

_HCPW_SessionCurrent(Page) {
	global _HC_ResetDone, _HC_WindowEpoch
	AssertTrue(_HC_SessionCurrent(61, Page.Session))
	AssertFalse(_HC_SessionCurrent(62, Page.Session), "another epoch")
	AssertFalse(_HC_SessionCurrent(61, Page.Session.Clone()), "an equal copy is not the session")
	_HC_ResetDone := true
	AssertFalse(_HC_SessionCurrent(61, Page.Session), "a closed window")
	_HC_ResetDone := false
	_HC_WindowEpoch := 0
	AssertFalse(_HC_SessionCurrent(0, Page.Session), "epoch zero never owns a page")
}
Test("diagnostics page: ownership needs the exact epoch and session (healthcheck-page-host)",
	_HCPW_Page.Bind(_HCPW_SessionCurrent))

; The COM callback only reads; the handling happens on a later stack.
_HCPW_WebMessage(Page) {
	Url := Page.Session["page_url"]
	Message(Source, Raw) => {Source: Source, TryGetWebMessageAsString: (This) => Raw}
	DayLogOff := '{"action":"day_log","enabled":false}'
	_HC_OnWebMessage(60, 0, Message(Url, DayLogOff))
	_HC_OnWebMessage(61, 0, Message("https://elsewhere.invalid/", DayLogOff))
	_HC_OnWebMessage(61, 0, {Source: Url})
	AssertTrue(_HCPW_HasLine(Page.Lines, "WARNING", "could not be read"), "an unreadable message is reported, not thrown")
	_HC_OnWebMessage(61, 0, Message(Url, '{"action":"day_log","enabled":false}'))
	AssertEqual(0, Page.View.Scripts.Length, "nothing is handled inside the COM callback")
	Started := A_TickCount
	while Page.View.Scripts.Length == 0 && A_TickCount - Started < TEST_NATIVE_SETTLE_TIMEOUT_MS
		Sleep(5)
	; The one-shot timers run in the order they were armed: a refused message
	; would have answered before this one
	Sleep(20) ; host-bound: an extra reply can only be observed over a window
	AssertEqual(1, Page.View.Scripts.Length, "only the current page's own message is handled")
	Reply := JsonParse(_HCPW_Json(Page.View.Scripts[1]))
	AssertEqual("day_log", Reply["action"])
	AssertEqual(1, Reply["ok"])
	AssertEqual("off", Reply["state"])
}
Test("diagnostics page: a web message is read in the callback and handled after it (healthcheck-page-host)",
	_HCPW_Page.Bind(_HCPW_WebMessage))

_HCPW_BadMessages(Page) {
	_HC_HandleMessage(61, "{not json")
	AssertTrue(_HCPW_HasLine(Page.Lines, "WARNING", "is not JSON"))
	_HC_HandleMessage(61, '{"action":"run","command":"x"}')
	AssertTrue(_HCPW_HasLine(Page.Lines, "WARNING", "(unknown_action)"), "the refusal names its reason")
	_HC_HandleMessage(61, '{"action":"open_settings","id":"accessibility"}')
	AssertTrue(_HCPW_HasLine(Page.Lines, "WARNING", "(unknown_settings)"), "this host is validated as the Windows driver")
	AssertEqual(0, Page.View.Scripts.Length, "a refused message performs and answers nothing")
	AssertFalse(_HCPW_HasLine(Page.Lines, "INFO", "Diagnostics page action:"))
}
Test("diagnostics page: malformed and refused messages do nothing (healthcheck-page-host)",
	_HCPW_Page.Bind(_HCPW_BadMessages))

; Each outcome of a host action has its own closed answer.
_HCPW_ActionAnswers(Page) {
	Seen := [], Outcome := Map("ok", true, "path", 'C:\logs\a "b".md')
	Perform(Action, Paths, Config, Overrides, Snapshot) {
		Seen.Push([Action["action"], Paths, Overrides, Snapshot])
		if Outcome == 0
			throw Error("fixture refusal")
		return Outcome
	}
	Message := '{"action":"open_path","id":"logs_dir"}'
	Run() {
		_HC_HandleMessage(61, Message)
		Outcome := Map("ok", false, "missing", true)
		_HC_HandleMessage(61, Message)
		Outcome := Map("ok", false)
		_HC_HandleMessage(61, Message)
		Outcome := 0
		_HC_HandleMessage(61, Message)
	}
	_HCPW_WithStubs([[HealthCheck_PerformAction, Perform]], Run)
	AssertEqual(4, Seen.Length)
	AssertEqual("open_path", Seen[1][1])
	AssertTrue(Seen[1][2] == Page.Session["snapshot"]["sections"]["paths"], "the action reads the page's own collected paths")
	AssertEqual(0, Seen[1][3], "the page uses the production effects")
	AssertTrue(Seen[1][4] == Page.Session["snapshot"])
	Scripts := Page.View.Scripts
	AssertEqual(4, Scripts.Length)
	AssertEqual('{"type":"action","action":"open_path","ok":true,"path":"C:\\logs\\a \"b\".md"}', _HCPW_Json(Scripts[1]))
	AssertEqual('{"type":"action","action":"open_path","ok":false,"missing":true}', _HCPW_Json(Scripts[2]))
	AssertEqual('{"type":"action","action":"open_path","ok":false}', _HCPW_Json(Scripts[3]))
	AssertEqual('{"type":"action","action":"open_path","ok":false}', _HCPW_Json(Scripts[4]), "an exception is told to the page")
	AssertTrue(_HCPW_HasLine(Page.Lines, "ERROR", "fixture refusal"))
}
Test("diagnostics page: every action outcome has its exact answer (healthcheck-page-host)",
	_HCPW_Page.Bind(_HCPW_ActionAnswers))

_HCPW_CollectionActions(Page) {
	global _HC_Collection
	Calls := [], Config := HealthCheck_Config()
	Record(Name) => (*) => Calls.Push(Name)
	_HC_PerformPageAction(61, Map("action", "collection_cancel"), Config)
	AssertEqual(0, Calls.Length, "without a collection there is nothing to control")
	_HC_Collection := {Cancel: Record("cancel"), Guided: Record("guided"), SkipGuided: Record("skip"), OpenFolder: Record("open")}
	for Pair in [["collection_cancel", "cancel"], ["collection_guided", "guided"], ["collection_skip", "skip"], ["collection_open", "open"]] {
		_HC_PerformPageAction(61, Map("action", Pair[1]), Config)
		AssertEqual(A_Index, Calls.Length, Pair[1] . " makes one call")
		AssertEqual(Pair[2], Calls[A_Index])
	}
	Started := 0
	_HCPW_WithStubs([[HealthCheck_CollectWindows, (*) => Started += 1]],
		() => _HC_PerformPageAction(61, Map("action", "collect_windows"), Config))
	AssertEqual(1, Started, "collect_windows starts a collection")
	AssertEqual(4, Calls.Length)
	AssertEqual(0, Page.View.Scripts.Length, "the collection publishes its own state")
}
Test("diagnostics page: each collection button drives its own control (healthcheck-page-host)",
	_HCPW_Page.Bind(_HCPW_CollectionActions))

_HCPW_Export(Page) {
	Snapshot := Page.Session["snapshot"]
	Checks := Map("source", "installed_page_reported")
	Request := Map("action", "export_snapshot", "export_sequence", 9, "generated_at", Snapshot["generated_at"],
		"snapshot_revision", 3, "page_check_observations", Checks)
	_HC_PerformPageAction(61, Request, HealthCheck_Config())
	AssertEqual('{"action":"export_snapshot","export_sequence":9,"ok":0,"type":"action"}', _HCPW_Json(Page.View.Scripts[1]),
		"observations of an older snapshot refuse the export")
	AssertFalse(Snapshot.Has("page_check_observations"))
	_HC_PerformPageAction(61, Map("action", "export_snapshot", "export_sequence", 10), HealthCheck_Config())
	AssertEqual(2, Page.View.Scripts.Length)
	Reply := JsonParse(_HCPW_Json(Page.View.Scripts[2]))
	AssertEqual("action", Reply["type"])
	AssertEqual(1, Reply["ok"])
	AssertEqual(10, Reply["export_sequence"])
	AssertEqual(4, Reply["snapshot"]["export_revision"], "the exported snapshot is the page's own")
	AssertEqual(HealthCheck_ShareDocument(Snapshot, HealthCheck_Config()["schema"])["text"], Reply["share_text"])
}
Test("diagnostics page: an export answers its own sequence with the approved text (healthcheck-page-host)",
	_HCPW_Page.Bind(_HCPW_Export))

_HCPW_DayLogSwitch(Page) {
	global _HC_WindowEpoch
	Prepared := []
	Prepare(Snapshot, Config, Context) {
		Prepared.Push([Snapshot, Context.Has("home")])
		return Map("type", "action", "action", "day_log", "ok", true, "state", "ready")
	}
	Snapshot := Page.Session["snapshot"]
	_HCPW_WithStubs([[HealthCheck_DayLogPrepare, Prepare]],
		() => _HC_PerformPageAction(61, Map("action", "day_log", "enabled", true), HealthCheck_Config()))
	AssertEqual(1, Prepared.Length)
	AssertTrue(Prepared[1][1] == Snapshot && Prepared[1][2], "the page's snapshot is prepared with the redaction context")
	AssertEqual("ready", JsonParse(_HCPW_Json(Page.View.Scripts[1]))["state"])
	Snapshot["day_log_attachment"] := Map("included", true)
	_HC_PerformPageAction(61, Map("action", "day_log", "enabled", false), HealthCheck_Config())
	AssertFalse(Snapshot.Has("day_log_attachment"), "unticking drops the attachment")
	AssertEqual(1, Prepared.Length, "unticking collects nothing")
	AssertEqual('{"action":"day_log","ok":1,"state":"off","type":"action"}', _HCPW_Json(Page.View.Scripts[2]))
	Retire(*) {
		_HC_WindowEpoch := 62
		return Map("type", "action")
	}
	_HCPW_WithStubs([[HealthCheck_DayLogPrepare, Retire]],
		() => _HC_PerformPageAction(61, Map("action", "day_log", "enabled", true), HealthCheck_Config()))
	AssertEqual(2, Page.View.Scripts.Length, "a page closed during the collection gets no answer")
}
Test("diagnostics page: the day log is collected on ticking and dropped on unticking (healthcheck-page-host)",
	_HCPW_Page.Bind(_HCPW_DayLogSwitch))

_HCPW_Cancel(Page) {
	Probes := Page.Session["snapshot"]["probes"]
	Probes["github_api"] := Map("state", "pending")
	Probes["ai_health"] := Map("state", "ok", "ms", 12)
	_HC_PerformPageAction(61, Map("action", "cancel"), HealthCheck_Config())
	Reply := _HCPW_Json(Page.View.Scripts[1])
	AssertEqual(1, InStr(Reply, '{"type":"action","action":"cancel","ok":true,"snapshot":{'))
	Shown := JsonParse(Reply)["snapshot"]["probes"]
	AssertEqual("cancelled", Shown["github_api"]["state"])
	AssertEqual("pending", Shown["github_api"]["cleanup"])
	AssertEqual("ok", Shown["ai_health"]["state"], "a finished probe keeps its answer")
	AssertEqual(12, Shown["ai_health"]["ms"])
	AssertFalse(Shown["ai_health"].Has("cleanup"))
}
Test("diagnostics page: cancel marks only the pending probes (healthcheck-page-host)",
	_HCPW_Page.Bind(_HCPW_Cancel))

_HCPW_Refresh(Page) {
	Old := Page.Session["snapshot"], Requested := [], Restarted := []
	Old["day_log_attachment"] := Map("included", true)
	Fresh := Map("driver", "windows", "probes", Map(), "sections", Map())
	Collect(Detailed, Extensive) {
		Requested.Push([Detailed, Extensive])
		return Fresh
	}
	_HCPW_WithStubs([[HealthCheck_Run, Collect], [_HC_RestartProbes, (Epoch) => Restarted.Push(Epoch)]],
		() => _HC_PerformPageAction(61, Map("action", "refresh", "detailed", false, "extensive", true), HealthCheck_Config()))
	AssertEqual(1, Requested.Length)
	AssertEqual(0, Requested[1][1], "details stay off")
	AssertEqual(1, Requested[1][2], "the extensive checks were asked for")
	AssertTrue(Page.Session["snapshot"] == Fresh)
	AssertEqual(5, Fresh["export_revision"], "a refresh is one revision newer")
	AssertEqual(0, Fresh["retired_probes"].Length)
	AssertTrue(Page.Session["extensive"])
	AssertFalse(Page.Session["detailed"])
	AssertFalse(Old.Has("day_log_attachment"))
	AssertEqual(1, InStr(_HCPW_Json(Page.View.Scripts[1]), '{"type":"snapshot","snapshot":{'))
	AssertEqual(1, Restarted.Length)
	AssertEqual(61, Restarted[1])
	; A snapshot that never carried a revision counts as the first
	Fresh.Delete("export_revision")
	Second := Map("driver", "windows", "probes", Map(), "sections", Map())
	_HCPW_WithStubs([[HealthCheck_Run, (*) => Second], [_HC_RestartProbes, (*) => 0]],
		() => _HC_PerformPageAction(61, Map("action", "refresh", "detailed", true, "extensive", false), HealthCheck_Config()))
	AssertEqual(2, Second["export_revision"])
	AssertTrue(Page.Session["detailed"])
	AssertFalse(Page.Session["extensive"])
}
Test("diagnostics page: a refresh replaces the snapshot with its selections (healthcheck-page-host)",
	_HCPW_Page.Bind(_HCPW_Refresh))

_HCPW_CloseAction(Page) {
	global _HC_Session, _HC_WindowEpoch, _HC_RequestSerial, _HC_MsgSub
	Snapshot := Page.Session["snapshot"], Snapshot["day_log_attachment"] := Map("included", true)
	Page.Controller.IsVisible := true
	_HC_PerformPageAction(61, Map("action", "close"), HealthCheck_Config())
	AssertFalse(Snapshot.Has("day_log_attachment"), "closing forgets the collected log")
	AssertEqual(0, _HC_Session)
	AssertEqual(62, _HC_WindowEpoch)
	AssertEqual(11, _HC_RequestSerial, "a user's close supersedes queued opens")
	AssertFalse(IsSet(_HC_MsgSub))
	AssertFalse(Page.Controller.IsVisible)
	AssertEqual(1, Page.Window.Calls.Length)
	AssertEqual("hide", Page.Window.Calls[1], "the host is retained, not destroyed")
}
Test("diagnostics page: close retires the session and keeps the host (healthcheck-page-host)",
	_HCPW_Page.Bind(_HCPW_CloseAction))

_HCPW_Init(Page) {
	global _HC_Collection
	Context := HealthCheck_RedactionContext()
	Raw := _HC_InitJson(Page.Session)
	Init := JsonParse(Raw)
	AssertEqual("init", Init["type"])
	AssertEqual("idle", Init["collection"]["phase"], "no collection has run")
	AssertEqual(2, Init["config"]["schema"]["schema_version"])
	AssertTrue(Init["config"]["schema"]["export_strings"].Count > 0, "the page gets the English export labels")
	AssertTrue(Init["config"]["redaction"].Count > 0)
	AssertEqual(Context["home"], Init["config"]["context"]["home"])
	AssertEqual(Context["user"], Init["config"]["context"]["user"])
	AssertEqual(Context["config_dir"], Init["config"]["context"]["config_dir"])
	AssertContains(Raw, '"case_insensitive":true}', "the page needs a JSON boolean, not a number")
	AssertContains(Raw, '"capabilities":{"diagnostic_collection":true}')
	AssertEqual(4, Init["snapshot"]["export_revision"])
	_HC_Collection := {Result: Map("phase", "guided")}
	AssertEqual("guided", JsonParse(_HC_InitJson(Page.Session))["collection"]["phase"], "a reopened page sees the running collection")
}
Test("diagnostics page: the first message carries the configuration and the collection (healthcheck-page-host)",
	_HCPW_Page.Bind(_HCPW_Init))

_HCPW_ReadyFailure(Page) {
	Restarted := 0
	Refuse(*) {
		throw Error("fixture init failure")
	}
	_HCPW_WithStubs([[_HC_InitJson, Refuse], [_HC_RestartProbes, (*) => Restarted += 1]], () => _HC_HandleMessage(61, "ready"))
	AssertTrue(_HCPW_HasLine(Page.Lines, "ERROR", "fixture init failure"))
	AssertFalse(Page.Controller.IsVisible, "a page without its data is not shown")
	AssertEqual(0, Restarted)
	AssertEqual(0, Page.View.Scripts.Length)
}
Test("diagnostics page: a failed initialisation is logged and shows nothing (healthcheck-page-host)",
	_HCPW_Page.Bind(_HCPW_ReadyFailure))





; =========================
; =========================
; ======= 2/ Probes =======
; =========================
; =========================

_HCPW_RestartProbes(Page) {
	Started := []
	Start(Args*) {
		Started.Push(Args)
		return "started"
	}
	AssertEqual(false, _HC_RestartProbes(60, Start), "a stale page starts nothing")
	Page.Session["extensive"] := "yes"
	AssertThrows(() => _HC_RestartProbes(61, Start), "a selection is a boolean")
	Page.Session["extensive"] := 2
	AssertThrows(() => _HC_RestartProbes(61, Start))
	Page.Session["extensive"] := true
	AssertThrows(() => _HC_RestartProbes(61, 5), "a starter must be callable")
	AssertEqual(0, Started.Length)
	AssertEqual("started", _HC_RestartProbes(61, Start))
	AssertEqual(1, Started.Length)
	_HCPW_WithStubs([[HealthCheck_StartProbes, Start]], Native)
	Native() {
		AssertEqual("started", _HC_RestartProbes(61))
		AssertFalse(Started[2][4], "the opt-in runs every probe")
		AssertTrue(Started[2][6].Call(), "the run is bound to this live page")
		Page.Session["extensive"] := false
		AssertEqual(false, _HC_RestartProbes(61))
		AssertEqual(3, Started.Length)
		AssertTrue(Started[3][4], "without the opt-in only local probes run")
		AssertEqual(61, Started[3][1])
	}
}
Test("diagnostics probes: the opt-in chooses which probes a page starts (healthcheck-page-host)",
	_HCPW_Page.Bind(_HCPW_RestartProbes))

_HCPW_Publish(Page) {
	Snapshot := Page.Session["snapshot"]
	Shown := []
	Result := Map("state", "ok", "ms", 3, "network_report", Map("cause", "private"))
	_HCPW_WithStubs([[_HC_ShowManagedFailure, (Args*) => Shown.Push(Args)]], Publish)
	Publish() {
		_HC_PublishProbe(60, "github_api", Result, Map())
		AssertFalse(Snapshot["probes"].Has("github_api"), "a late answer of a closed page is dropped")
		_HC_PublishProbe(61, "github_api", Result, Map("network", Map("github_api", "HTTP 200")))
	}
	AssertTrue(Snapshot["probes"]["github_api"] == Result)
	AssertFalse(Result.Has("network_report"), "the network report never reaches the page or the export")
	AssertEqual("HTTP 200", Snapshot["sections"]["network"]["github_api"])
	AssertEqual(1, Page.View.Scripts.Length)
	AssertEqual('{"type":"probe","id":"github_api","result":{"ms":3,"state":"ok"},"sections":{"network":{"github_api":"HTTP 200"}}}',
		_HCPW_Json(Page.View.Scripts[1]))
	AssertEqual(0, Shown.Length, "a report that is not canonical opens no failure window")
	Failed := Map("state", "error", "network_report", Map("cause", "canonical"))
	_HCPW_WithStubs([[_HC_ShowManagedFailure, (Args*) => Shown.Push(Args)],
		[ManagedNetworkFailureWindows_CanonicalReport, (Report) => Report is Map && Report["cause"] == "canonical"]],
		() => _HC_PublishProbe(61, "github_api", Failed, Map()))
	AssertEqual(1, Shown.Length, "a classified network failure is explained")
	AssertEqual(61, Shown[1][1])
	AssertEqual("github_api", Shown[1][2])
	AssertTrue(Shown[1][3] == Failed)
}
Test("diagnostics probes: an answer is kept, sent and explained once (healthcheck-page-host)",
	_HCPW_Page.Bind(_HCPW_Publish))

_HCPW_CleanupHistory(Page) {
	Probes := Page.Session["snapshot"]["probes"]
	Probes["configuration"] := Map("state", "pending")
	Probes["ai_health"] := Map("state", "ok", "cleanup", "settled")
	Probes["cpu_load"] := Map("state", "ok")
	_HC_ArchiveCleanupMetadata(Page.Session)
	AssertEqual(0, Page.Session["cleanup_history"].Length, "local, settled and clean probes leave nothing to remember")
	Pending := Map("state", "pending")
	Probes["github_api"] := Pending
	Probes["proxy_pac"] := Map("state", "timeout", "cleanup", "unknown")
	_HC_ArchiveCleanupMetadata(Page.Session)
	AssertEqual(1, Page.Session["cleanup_history"].Length)
	Rows := Page.Session["cleanup_history"][1]["probes"]
	AssertEqual(2, Rows.Count)
	AssertEqual("cancelled", Rows["github_api"]["state"])
	AssertEqual("pending", Rows["github_api"]["cleanup"])
	AssertEqual("timeout", Rows["proxy_pac"]["state"])
	AssertEqual("unknown", Rows["proxy_pac"]["cleanup"])
	AssertEqual("pending", Pending["state"], "the archive never rewrites the live answer")
	AssertFalse(Rows["proxy_pac"] == Probes["proxy_pac"], "the archive keeps its own copy")
}
Test("diagnostics probes: only unsettled remote work is remembered (healthcheck-page-host)",
	_HCPW_Page.Bind(_HCPW_CleanupHistory))

_HCPW_ManagedOwner(Page) {
	global _HC_ProbeRun, _HC_ResetDone, _HC_WindowEpoch, _HC_Session
	Result := Map("state", "error"), Run := {Cancelled: false, Requests: []}
	Page.Session["snapshot"]["probes"]["github_api"] := Result
	_HC_ProbeRun := Run
	Owner := {epoch: 61, session: Page.Session, run: Run, id: "github_api", result: Result}
	AssertTrue(_HC_ManagedTerminalCurrent(Owner))
	_HC_WindowEpoch := 62
	AssertFalse(_HC_ManagedTerminalCurrent(Owner), "another window")
	_HC_WindowEpoch := 61, _HC_ResetDone := true
	AssertFalse(_HC_ManagedTerminalCurrent(Owner), "a closed window")
	_HC_ResetDone := false, _HC_Session := Page.Session.Clone()
	AssertFalse(_HC_ManagedTerminalCurrent(Owner), "another session")
	_HC_Session := Page.Session, Run.Cancelled := true
	AssertFalse(_HC_ManagedTerminalCurrent(Owner), "a cancelled run")
	Run.Cancelled := false, _HC_ProbeRun := {Cancelled: false, Requests: []}
	AssertFalse(_HC_ManagedTerminalCurrent(Owner), "another run")
	Restarted := []
	Restart(Epoch) {
		Restarted.Push(Epoch)
		_HC_ProbeRun := Next
	}
	Next := {Cancelled: false, Requests: []}
	_HCPW_WithStubs([[_HC_RestartProbes, Restart]], Retry)
	Retry() {
		AssertEqual(false, _HC_RetryManaged(Owner), "a retired owner cannot restart the probes")
		AssertEqual(0, Restarted.Length)
		_HC_ProbeRun := Run
		AssertTrue(_HC_RetryManaged(Owner), "a retry succeeds once a new run is live")
		AssertEqual(61, Restarted[1])
		_HC_ProbeRun := Run, Next := Run
		AssertFalse(_HC_RetryManaged(Owner), "the same run is not a retry")
		_HC_ProbeRun := Run, Next := {Cancelled: true, Requests: []}
		AssertFalse(_HC_RetryManaged(Owner), "a run cancelled at once is not a retry")
	}
	_HC_ProbeRun := Run
	Page.Session["snapshot"]["probes"]["github_api"] := Map("state", "error")
	AssertFalse(_HC_ManagedTerminalCurrent(Owner), "a newer answer of the same probe")
	_HC_ProbeRun := 0
}
Test("diagnostics probes: a failure window acts only for its own answer (healthcheck-page-host)",
	_HCPW_Page.Bind(_HCPW_ManagedOwner))

; The failure window gets the report, and asks whether its probe is still shown.
_HCPW_ManagedShown(Page) {
	global _HC_ProbeRun, _HC_ResetDone
	Result := Map("state", "error"), Asked := []
	Page.Session["snapshot"]["probes"]["github_api"] := Result
	_HC_ProbeRun := {Cancelled: false, Requests: []}
	Present(Report, Owner, Current, Args*) {
		Asked.Push(Current.Call())
		_HC_ResetDone := true
		Asked.Push(Current.Call())
		_HC_ResetDone := false
		return true
	}
	_MTF_Scope((*) => _HC_ShowManagedFailure(61, "github_api", Result, _MTF_Report(), Present))
	AssertEqual("1,0", _HC_Join(Asked, ","), "a closed page withdraws its failure window")
}
Test("diagnostics probes: a failure window belongs to the page shown (healthcheck-page-host)",
	_HCPW_Page.Bind(_HCPW_ManagedShown))
