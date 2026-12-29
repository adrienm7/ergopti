; tests/unit/diagnostics/ui/healthcheck/core/test_page_message_edges.ahk

; ==============================================================================
; MODULE: Page Message Edge Tests
; DESCRIPTION:
; A message of the diagnostics page with an entry missing is refused with its
; reason, and an accepted one is handed on whole.
; ==============================================================================

#Requires AutoHotkey v2.0

_HPME_Answer(Entries*) {
	Context := Map("schema", HealthCheck_Config()["schema"], "templates", HealthCheck_Config()["templates"],
		"driver", "windows")
	return HealthCheck_ValidateAction(Map(Entries*), Context)
}
_HPME_Reason(Reason, Entries*) {
	Answer := _HPME_Answer(Entries*)
	AssertTrue(Answer is Map, Reason)
	AssertEqual(Reason, Answer.Get("reason", "accepted"))
}

_HPME_Missing() {
	Name := HealthCheck_Config()["schema"]["report"]["name_prefix"] . "a" . HealthCheck_Config()["schema"]["report"]["name_suffix"]
	for Action in ["copy", "save", "report"]
		_HPME_Reason("bad_text", "action", Action, "name", Name, "fields", Map())
	_HPME_Reason("bad_name", "action", "save", "text", "t")
	_HPME_Reason("bad_fields", "action", "report", "text", "t")
	_HPME_Reason("unknown_path", "action", "open_path")
	_HPME_Reason("unknown_settings", "action", "open_settings")
	Checks := _HSPE_Rows(HealthCheck_Config()["schema"])
	_HPME_Reason("bad_snapshot_identity", "action", "export_snapshot", "export_sequence", 1, "page_checks", Checks,
		"generated_at", "now")
	_HPME_Reason("bad_snapshot_identity", "action", "export_snapshot", "export_sequence", 1, "page_checks", Checks,
		"snapshot_revision", 1)
}
Test("page messages: a missing entry is refused with its reason (page-message-missing)", _HPME_Missing)

_HPME_Accepted() {
	Copied := _HPME_Answer("action", "copy", "text", "t")["action"]
	AssertEqual("copy", Copied["action"])
	AssertEqual("t", Copied["text"])
	for Action in ["cancel", "close"] {
		Answer := _HPME_Answer("action", Action)["action"]
		AssertEqual(Action, Answer["action"])
		AssertEqual(1, Answer.Count)
	}
	for Row in [[1, 0], [0, 1]] {
		Refresh := _HPME_Answer("action", "refresh", "detailed", Row[1], "extensive", Row[2])["action"]
		AssertEqual(Row[1], Refresh["detailed"])
		AssertEqual(Row[2], Refresh["extensive"])
	}
	Exported := _HPME_Answer("action", "export_snapshot", "export_sequence", 1, "generated_at", "now",
		"snapshot_revision", 3, "page_checks", _HSPE_Rows(HealthCheck_Config()["schema"]))["action"]
	AssertEqual("now", Exported["generated_at"])
	AssertEqual(3, Exported["snapshot_revision"])
	AssertEqual("installed_page_reported", Exported["page_check_observations"]["source"])
}
Test("page messages: an accepted message is handed on whole (page-message-accepted)", _HPME_Accepted)

_HPME_Names() {
	Report := Map("name_max_length", 20, "name_prefix", "ab-", "name_suffix", "-md")
	AssertEqual(true, _HCActions_ValidName("ab-c-md", Report))
	for Name in ["ab-md", "ab--md"]
		AssertEqual(false, _HCActions_ValidName(Name, Report), Name . " has no name of its own")
}
Test("page messages: a prefix that runs into the suffix is no name (page-message-name)", _HPME_Names)
