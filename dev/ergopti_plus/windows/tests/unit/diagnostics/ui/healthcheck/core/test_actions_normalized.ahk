; tests/unit/diagnostics/ui/healthcheck/core/test_actions_normalized.ahk

; ==============================================================================
; MODULE: Page Action Normalization
; DESCRIPTION:
; What the host is told to do for each accepted page message, and why a message
; with a wrong flag, field, name or permission entry is refused.
; ==============================================================================

#Requires AutoHotkey v2.0

_HCAN_Validate(Message) {
	Config := HealthCheck_Config()
	return HealthCheck_ValidateAction(Message,
		Map("schema", Config["schema"], "templates", Config["templates"], "driver", "windows"))
}

_HCAN_Text(Value) {
	if !(Value is Map)
		return String(Value)
	Listed := ""
	for Key, Item in Value
		Listed .= Key . "=" . _HCAN_Text(Item) . ";"
	return "{" . Listed . "}"
}

_HCAN_Accepts(Expected, Message) {
	AssertEqual(_HCAN_Text(Map("action", Expected)), _HCAN_Text(_HCAN_Validate(Message)))
}

_HCAN_Refuses(Reason, Message) {
	AssertEqual(_HCAN_Text(Map("reason", Reason)), _HCAN_Text(_HCAN_Validate(Message)))
}

_HCAN_Name(Body := "a") {
	Report := HealthCheck_Config()["schema"]["report"]
	return Report["name_prefix"] . Body . Report["name_suffix"]
}

_HCAN_Actions() {
	_HCAN_Accepts(Map("action", "day_log", "enabled", 1), Map("action", "day_log", "enabled", 1))
	_HCAN_Accepts(Map("action", "day_log", "enabled", 0), Map("action", "day_log", "enabled", 0))
	_HCAN_Accepts(Map("action", "save", "text", "t", "name", _HCAN_Name()),
		Map("action", "save", "text", "t", "name", _HCAN_Name()))
	_HCAN_Accepts(Map("action", "save", "text", "t", "name", _HCAN_Name(), "day_log", 1),
		Map("action", "save", "text", "t", "name", _HCAN_Name(), "day_log", 1))
	_HCAN_Accepts(Map("action", "export_snapshot", "export_sequence", 2),
		Map("action", "export_snapshot", "export_sequence", 2))
	_HCAN_Accepts(Map("action", "export_snapshot", "export_sequence", 2, "day_log", 1),
		Map("action", "export_snapshot", "export_sequence", 2, "day_log", 1))
	Bug := HealthCheck_Config()["templates"]["templates"]["bug"]
	for Id in Bug["fields"]
		if Id != Bug["report_field"] {
			_HCAN_Accepts(Map("action", "report", "text", "t", "fields", Map(Id, "v")),
				Map("action", "report", "text", "t", "fields", Map(Id, "v")))
			_HCAN_Accepts(Map("action", "report", "text", "t", "fields", Map(Id, "v"), "day_log", 1),
				Map("action", "report", "text", "t", "fields", Map(Id, "v"), "day_log", 1))
			break
		}
	for Id in _HCActions_PathIds(HealthCheck_Config()["schema"], "windows") {
		_HCAN_Accepts(Map("action", "open_path", "id", Id), Map("action", "open_path", "id", Id))
		break
	}
}
Test("diagnostics actions: an accepted message is what the host runs (healthcheck-action-normalized)",
	_HCAN_Actions)

_HCAN_Refusals() {
	Bug := HealthCheck_Config()["templates"]["templates"]["bug"]
	_HCAN_Refuses("unknown_action", Map("action", Map()))
	_HCAN_Refuses("bad_day_log", Map("action", "copy", "text", "t", "day_log", 1))
	_HCAN_Refuses("bad_name", Map("action", "save", "text", "t", "name", "x"))
	_HCAN_Refuses("unknown_field", Map("action", "report", "text", "t",
		"fields", Map(Bug["report_field"], "forged")))
	_HCAN_Refuses("bad_day_log", Map("action", "report", "text", "t", "fields", Map(), "day_log", 2))
	_HCAN_Refuses("bad_day_log", Map("action", "save", "text", "t", "name", _HCAN_Name(), "day_log", "1"))
}
Test("diagnostics actions: a forged message is refused with its reason (healthcheck-action-refusals)",
	_HCAN_Refusals)

_HCAN_Permissions() {
	Config := HealthCheck_Config()
	Ask(Entry) {
		Schema := Config["schema"].Clone()
		Schema["permissions"] := Map("windows", Map("p", Entry))
		return _HCAN_Text(HealthCheck_ValidateAction(Map("action", "open_settings", "id", "p"),
			Map("schema", Schema, "templates", Config["templates"], "driver", "windows")))
	}
	AssertEqual(_HCAN_Text(Map("action", Map("action", "open_settings", "id", "p", "url", "ms-settings:x"))),
		Ask(Map("settings", "ms-settings:x")))
	for Bad in [0, "text", Map(), Map("settings", 5)]
		AssertEqual(_HCAN_Text(Map("reason", "unknown_settings")), Ask(Bad))
}
Test("diagnostics actions: only a declared settings page is opened (healthcheck-action-settings)",
	_HCAN_Permissions)

_HCAN_FileName() {
	Report := Map("name_prefix", "r-", "name_suffix", "(1).md", "name_max_length", 20)
	AssertTrue(_HCActions_ValidName("r-abc(1).md", Report), "only the middle is checked for safe characters")
	AssertFalse(_HCActions_ValidName("r-a(c(1).md", Report))
}
Test("diagnostics actions: a fixed suffix is not held to the body rule (healthcheck-action-suffix)", _HCAN_FileName)
