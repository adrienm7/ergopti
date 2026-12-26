; tests/unit/diagnostics/ui/healthcheck/core/test_page_actions.ahk

; ==============================================================================
; MODULE: Diagnostics Page Actions
; DESCRIPTION:
; What the diagnostics page receives for each message it posts: its first
; configuration, the replies to its buttons and nothing for a message that is
; foreign, malformed or late.
; ==============================================================================

#Requires AutoHotkey v2.0

; Runs Body with a synthetic open page whose received scripts are recorded.
_HCPA_With(Body) {
	global _HC_Session, _HC_WindowEpoch, _HC_ResetDone, _HC_WebView, _HC_Collection
	Saved := [_HC_Session, _HC_WindowEpoch, _HC_ResetDone, _HC_Collection]
	HadView := IsSet(_HC_WebView), View := HadView ? _HC_WebView : 0
	Page := {Scripts: []}
	Page.DefineProp("ExecuteScriptAsync", {Call: _HCPA_Execute})
	try {
		_HC_Session := Map("epoch", 5, "page_url", "https://page.invalid/d", "snapshot",
			Map("schema_version", 2, "probes", Map(), "sections", Map("paths", Map())))
		_HC_WindowEpoch := 5, _HC_ResetDone := false, _HC_WebView := Page, _HC_Collection := 0
		Body.Call(Page)
	} finally {
		_HC_Session := Saved[1], _HC_WindowEpoch := Saved[2], _HC_ResetDone := Saved[3], _HC_Collection := Saved[4]
		_HC_WebView := HadView ? View : unset
	}
}

_HCPA_Execute(This, Script) {
	This.Scripts.Push(Script)
	return {onSettled: (*) => 0}
}

; The message one script hands the page.
_HCPA_Received(Script) {
	Marker := "window.receiveDiagnostics("
	Start := InStr(Script, Marker) + StrLen(Marker)
	return JsonParse(SubStr(Script, Start, StrLen(Script) - Start))
}

_HCPA_Post(Page, Message) {
	global _HC_WindowEpoch
	_HC_HandleMessage(_HC_WindowEpoch, Message)
	return Page.Scripts.Length ? _HCPA_Received(Page.Scripts[Page.Scripts.Length]) : 0
}

_HCPA_Init(Page) {
	global _HC_Session, _HC_Collection, _HC_Controller
	Saved := IsSet(_HC_Controller) ? _HC_Controller : 0
	try {
		Sent := JsonParse(_HC_InitJson(_HC_Session))
		AssertEqual("init", Sent["type"])
		AssertEqual("idle", Sent["collection"]["phase"])
		Config := HealthCheck_Config()
		AssertEqual(Config["schema"]["schema_version"], Sent["config"]["schema"]["schema_version"])
		Assert(Sent["config"]["redaction"] is Map, "the page gets the redaction rules")
		Context := HealthCheck_RedactionContext()
		AssertEqual(Context["home"], Sent["config"]["context"]["home"])
		AssertEqual(Context["user"], Sent["config"]["context"]["user"])
		AssertEqual(Context["config_dir"], Sent["config"]["context"]["config_dir"])
		AssertEqual(1, Sent["config"]["context"]["case_insensitive"])
		AssertEqual(2, Sent["snapshot"]["schema_version"])
		_HC_Collection := {Result: Map("phase", "guided")}
		AssertEqual("guided", JsonParse(_HC_InitJson(_HC_Session))["collection"]["phase"])
	} finally _HC_Controller := Saved
}
Test("diagnostics page: the first message carries the rules and the snapshot (healthcheck-page-init)",
	(*) => _HCPA_With(_HCPA_Init))

_HCPA_Refused(Page) {
	global _HC_WindowEpoch, _HC_ResetDone, _HC_Session
	for Message in ["not json", '{"action":"nope"}', "[1]"]
		_HC_HandleMessage(_HC_WindowEpoch, Message)
	AssertEqual(0, Page.Scripts.Length, "a foreign message is answered by nothing")
	_HC_HandleMessage(4, '{"action":"day_log","enabled":false}')
	_HC_ResetDone := true
	_HC_HandleMessage(_HC_WindowEpoch, '{"action":"day_log","enabled":false}')
	_HC_ResetDone := false
	Session := _HC_Session
	_HC_Session := 0
	_HC_HandleMessage(_HC_WindowEpoch, '{"action":"day_log","enabled":false}')
	_HC_Session := Session
	AssertEqual(0, Page.Scripts.Length, "a late message is answered by nothing")
}
Test("diagnostics page: a foreign or late message is ignored (healthcheck-page-refused)",
	(*) => _HCPA_With(_HCPA_Refused))

_HCPA_Source(Page) {
	global _HC_WindowEpoch, _HC_Session
	Read := []
	Foreign := {Source: "https://elsewhere.invalid/", TryGetWebMessageAsString: (*) => (Read.Push(1), "x")}
	_HC_OnWebMessage(_HC_WindowEpoch, 0, Foreign)
	AssertEqual(0, Read.Length, "another document is not listened to")
	Own := {Source: _HC_Session["page_url"],
		TryGetWebMessageAsString: (*) => (Read.Push(1), '{"action":"day_log","enabled":false}')}
	_HC_OnWebMessage(4, 0, Own)
	AssertEqual(0, Read.Length)
	_HC_OnWebMessage(_HC_WindowEpoch, 0, Own)
	AssertEqual(1, Read.Length)
	Deadline := A_TickCount + TEST_NATIVE_SETTLE_TIMEOUT_MS
	while !Page.Scripts.Length && A_TickCount < Deadline
		Sleep(10) ; host-bound: waiting for the posted timer thread to run
	AssertEqual("off", _HCPA_Received(Page.Scripts[1])["state"], "the page's own message is answered")
}
Test("diagnostics page: only the page's own messages are read (healthcheck-page-source)",
	(*) => _HCPA_With(_HCPA_Source))

_HCPA_Replies(Page) {
	global _HC_Session
	_HC_Session["snapshot"] := HealthCheck_Run()
	Off := _HCPA_Post(Page, '{"action":"day_log","enabled":false}')
	AssertEqual("action", Off["type"])
	AssertEqual("day_log", Off["action"])
	AssertEqual(1, Off["ok"])
	AssertEqual("off", Off["state"])
	_HC_PerformPageAction(5, Map("action", "export_snapshot", "export_sequence", 4, "generated_at", "other",
		"snapshot_revision", 9, "page_check_observations", Map()), HealthCheck_Config())
	Stale := _HCPA_Received(Page.Scripts[Page.Scripts.Length])
	AssertEqual("export_snapshot", Stale["action"])
	AssertEqual(0, Stale["ok"])
	AssertEqual(4, Stale["export_sequence"])
	Sent := _HCPA_Post(Page, '{"action":"export_snapshot","export_sequence":5}')
	AssertEqual(1, Sent["ok"])
	AssertEqual(5, Sent["export_sequence"])
	AssertEqual(_HC_Session["snapshot"]["generated_at"], Sent["snapshot"]["generated_at"])
	Expected := HealthCheck_ShareDocument(_HC_Session["snapshot"], HealthCheck_Config()["schema"])["text"]
	AssertEqual(Expected, Sent["share_text"])
}
Test("diagnostics page: each button gets its reply (healthcheck-page-replies)", (*) => _HCPA_With(_HCPA_Replies))

_HCPA_Failed(Page) {
	global _HC_Collection
	_HC_Collection := {Cancel: _HCPA_Throws}
	Reply := _HCPA_Post(Page, '{"action":"collection_cancel"}')
	AssertEqual("collection_cancel", Reply["action"])
	AssertEqual(0, Reply["ok"], "a button that failed says so")
}
_HCPA_Throws(*) {
	throw Error("synthetic action failure")
}
Test("diagnostics page: a failing action is reported to the page (healthcheck-page-failed)",
	(*) => _HCPA_With(_HCPA_Failed))

_HCPA_Collection(Page) {
	global _HC_Collection
	Calls := []
	_HC_Collection := {Cancel: (*) => Calls.Push("cancel"), Guided: (*) => Calls.Push("guided"),
		SkipGuided: (*) => Calls.Push("skip"), OpenFolder: (*) => Calls.Push("open")}
	for Name in ["cancel", "guided", "skip", "open"]
		_HCPA_Post(Page, '{"action":"collection_' . Name . '"}')
	Listed := ""
	for Name in Calls
		Listed .= Name . " "
	AssertEqual("cancel guided skip open ", Listed, "each collection button drives its own step")
}
Test("diagnostics page: the collection buttons drive the session (healthcheck-page-collection)",
	(*) => _HCPA_With(_HCPA_Collection))
