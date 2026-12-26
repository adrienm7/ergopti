; tests/unit/diagnostics/ui/healthcheck/core/test_session_guards.ahk

; ==============================================================================
; MODULE: Diagnostics Window Session Guards
; DESCRIPTION:
; A late answer or message reaches only the window that asked: probe
; publication, cleanup history, restart selection and session identity.
; ==============================================================================

#Requires AutoHotkey v2.0

; Runs Body with a synthetic open window session and no WebView.
_HCSG_With(Body) {
	global _HC_Session, _HC_WindowEpoch, _HC_ResetDone
	Saved := [_HC_Session, _HC_WindowEpoch, _HC_ResetDone]
	try {
		_HC_Session := Map("epoch", 5, "snapshot", Map("probes", Map(), "sections", Map("network", Map())))
		_HC_WindowEpoch := 5, _HC_ResetDone := false
		Body.Call(_HC_Session)
	} finally {
		_HC_Session := Saved[1], _HC_WindowEpoch := Saved[2], _HC_ResetDone := Saved[3]
	}
}

_HCSG_Current(Session) {
	global _HC_WindowEpoch, _HC_ResetDone
	AssertTrue(_HC_SessionCurrent(5, Session))
	AssertFalse(_HC_SessionCurrent(4, Session))
	AssertFalse(_HC_SessionCurrent(5, Map()))
	AssertFalse(_HC_SessionCurrent(5, 0))
	_HC_WindowEpoch := 0
	AssertFalse(_HC_SessionCurrent(0, Session), "epoch zero is no window")
	_HC_WindowEpoch := 5, _HC_ResetDone := true
	AssertFalse(_HC_SessionCurrent(5, Session))
}
Test("diagnostics session: only the live window owns its session (healthcheck-session-current)",
	(*) => _HCSG_With(_HCSG_Current))

_HCSG_Publish(Session) {
	global _HC_Session
	_HC_PublishProbe(4, "p", Map("state", "ok"), Map("network", Map("k", "v")))
	AssertEqual(0, Session["snapshot"]["probes"].Count, "a stale window publishes nothing")
	Result := Map("state", "ok", "network_report", "not a report")
	_HC_PublishProbe(5, "p", Result, Map("network", Map("k", "v")))
	AssertFalse(Session["snapshot"]["probes"]["p"].Has("network_report"), "the report never reaches the page")
	AssertEqual("v", Session["snapshot"]["sections"]["network"]["k"])
	_HC_Session := 0
	_HC_PublishProbe(5, "q", Map("state", "ok"), Map())
	AssertFalse(Session["snapshot"]["probes"].Has("q"))
}
Test("diagnostics session: a probe answer joins the snapshot it belongs to (healthcheck-session-publish)",
	(*) => _HCSG_With(_HCSG_Publish))

_HCSG_Restart(Session) {
	Calls := []
	Starter := (Epoch, Schema, Publish) => (Calls.Push(Epoch), true)
	AssertFalse(_HC_RestartProbes(4, Starter))
	AssertFalse(_HC_RestartProbes(5, Starter), "nothing extensive without the opt-in")
	AssertEqual(0, Calls.Length)
	Session["extensive"] := 1
	AssertTrue(_HC_RestartProbes(5, Starter))
	AssertEqual(5, Calls[1])
	Session["extensive"] := 2
	AssertThrows(() => _HC_RestartProbes(5, Starter))
	Session["extensive"] := "1"
	AssertThrows(() => _HC_RestartProbes(5, Starter))
	Session["extensive"] := 1
	AssertThrows(() => _HC_RestartProbes(5, 3))
}
Test("diagnostics session: extensive probes need the session's opt-in (healthcheck-session-restart)",
	(*) => _HCSG_With(_HCSG_Restart))

_HCSG_History() {
	Probes := Map("configuration", Map("state", "pending"), "github_api", Map("state", "pending"),
		"ai_health", Map("state", "ok", "cleanup", "settled"), "cpu_load", Map("state", "ok"),
		"proxy_pac", Map("state", "timeout", "cleanup", "unknown"), "foreign", Map("state", "ok", "cleanup", "x"))
	Session := Map("snapshot", Map("probes", Probes))
	_HC_ArchiveCleanupMetadata(Session)
	Rows := Session["cleanup_history"][1]["probes"]
	AssertEqual(3, Rows.Count, "local, settled and unowned probes are not remembered")
	AssertEqual("cancelled", Rows["github_api"]["state"])
	AssertEqual("pending", Rows["github_api"]["cleanup"])
	AssertEqual("pending", Probes["github_api"]["state"], "the snapshot's own row is untouched")
	AssertEqual("unknown", Rows["proxy_pac"]["cleanup"])
	AssertEqual("x", Rows["foreign"]["cleanup"])
	_HC_ArchiveCleanupMetadata(Session)
	AssertEqual(2, Session["cleanup_history"].Length)
	Clean := Map("snapshot", Map("probes", Map()))
	_HC_ArchiveCleanupMetadata(Clean)
	AssertEqual(0, Clean["cleanup_history"].Length)
}
Test("diagnostics session: unfinished cleanup is remembered across refreshes (healthcheck-session-history)",
	_HCSG_History)

_HCSG_Perform(Session) {
	global _HC_Gui
	Snapshot := Session["snapshot"]
	Snapshot["day_log_attachment"] := 1
	Config := HealthCheck_Config()
	_HC_PerformPageAction(4, Map("action", "day_log", "enabled", false), Config)
	AssertTrue(Snapshot.Has("day_log_attachment"), "a stale window's action does nothing")
	_HC_PerformPageAction(5, Map("action", "day_log", "enabled", false), Config)
	AssertFalse(Snapshot.Has("day_log_attachment"))
	Snapshot["probes"] := Map("a", Map("state", "pending"), "b", Map("state", "ok"))
	_HC_PerformPageAction(5, Map("action", "cancel"), Config)
	AssertEqual("cancelled", Snapshot["probes"]["a"]["state"])
	AssertEqual("pending", Snapshot["probes"]["a"]["cleanup"])
	AssertEqual("ok", Snapshot["probes"]["b"]["state"])
}
Test("diagnostics session: the page's cancel and uncheck act on the live window only (healthcheck-session-actions)",
	(*) => _HCSG_With(_HCSG_Perform))

_HCSG_Reuse() {
	global _SharedDir
	Key := _HC_ReuseKeyFor("fr")
	AssertEqual(_SharedDir . "`nfr`n" . ReadingPrefs_SeedScript(), Key)
	AssertTrue(_HC_ReuseKeyFor("en") != Key)
}
Test("diagnostics session: the retained window depends on locale and reading choices (healthcheck-session-reuse)",
	_HCSG_Reuse)
