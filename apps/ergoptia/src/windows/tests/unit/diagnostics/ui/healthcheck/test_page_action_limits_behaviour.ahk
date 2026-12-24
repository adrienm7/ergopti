; tests/unit/diagnostics/ui/healthcheck/test_page_action_limits_behaviour.ahk

; ==============================================================================
; MODULE: Diagnostics Page Action Limits Tests
; DESCRIPTION:
; What the shared action corpus leaves out of HealthCheck_ValidateAction: both
; sides of every bound, the flags that are numbers but not booleans, the
; Windows-only collection actions and the identity of exported observations.
; The page is a web page, so each refusal must name its stable reason.
; ==============================================================================

#Requires AutoHotkey v2.0





; ==========================
; ==========================
; ======= 1/ Fixture =======
; ==========================
; ==========================

_HCAB_Corpus() {
	global _SharedDir
	static Data := 0
	if !(Data is Map)
		Data := JsonParse(FileRead(_SharedDir . "\tests\corpus\healthcheck\action_vectors.json", "UTF-8"))
	return Data
}

; Validates one message against the corpus schema, by default for Windows.
_HCAB_Validate(Message, Driver := "windows", Schema := 0) {
	Data := _HCAB_Corpus()
	return HealthCheck_ValidateAction(Message, Map("schema", Schema ? Schema : Data["schema"], "templates", Data["templates"], "driver", Driver))
}

_HCAB_Refused(Reason, Message, Label, Driver := "windows", Schema := 0) {
	Result := _HCAB_Validate(Message, Driver, Schema)
	AssertFalse(Result.Has("action"), Label . " must be refused")
	AssertEqual(Reason, Result["reason"], Label)
}

_HCAB_Accepted(Message, Label, Driver := "windows", Schema := 0) {
	Result := _HCAB_Validate(Message, Driver, Schema)
	AssertFalse(Result.Has("reason"), Label . ": " . Result.Get("reason", ""))
	return Result["action"]
}

_HCAB_Repeat(Text, Count) {
	Out := ""
	loop Count
		Out .= Text
	return Out
}





; ==========================
; ==========================
; ======= 2/ Actions =======
; ==========================
; ==========================

_HCAB_Collection() {
	for Id in ["collect_windows", "collection_cancel", "collection_guided", "collection_skip", "collection_open"] {
		Action := _HCAB_Accepted(Map("action", Id), Id)
		AssertEqual(Id, Action["action"])
		AssertEqual(1, Action.Count)
		_HCAB_Refused("unknown_action", Map("action", Id), Id . " on macOS", "macos")
		_HCAB_Refused("unknown_action", Map("action", Id), Id . " on Linux", "linux")
		_HCAB_Refused("unknown_action", Map("action", Id, "path", "C:\"), Id . " with an argument")
	}
	_HCAB_Refused("unknown_action", Map("action", "CANCEL"), "an action name is case-sensitive")
	_HCAB_Refused("unknown_action", Map("action", 5), "an action name is a text")
	_HCAB_Refused("unknown_action", Map(), "an empty message")
	_HCAB_Refused("not_a_message", ["copy"], "an array")
}
Test("diagnostics actions: the collection is offered to the Windows page alone (healthcheck-action-limits)", _HCAB_Collection)

_HCAB_TextAndNames() {
	Rules := _HCAB_Corpus()["schema"]["report"], Limit := _HCAB_Corpus()["schema"]["max_export_bytes"]
	Prefix := Rules["name_prefix"], Suffix := Rules["name_suffix"]
	Room := Rules["name_max_length"] - StrLen(Prefix) - StrLen(Suffix)
	Save(Name, Text := "x") => Map("action", "save", "text", Text, "name", Name)
	Longest := Prefix . _HCAB_Repeat("a", Room) . Suffix
	AssertEqual(Longest, _HCAB_Accepted(Save(Longest), "the longest name")["name"])
	_HCAB_Refused("bad_name", Save(Prefix . _HCAB_Repeat("a", Room + 1) . Suffix), "one character too long")
	AssertEqual(Prefix . "a" . Suffix, _HCAB_Accepted(Save(Prefix . "a" . Suffix), "the shortest name")["name"])
	_HCAB_Accepted(Save(Prefix . "A-z_0.9" . Suffix), "every allowed kind of character")
	for Body in ["a b", "a%b", "é", "a`nb"]
		_HCAB_Refused("bad_name", Save(Prefix . Body . Suffix), "an unsafe body: " . Body)
	_HCAB_Refused("bad_name", Save(StrUpper(Prefix) . "a" . Suffix), "the prefix is case-sensitive")
	_HCAB_Refused("bad_name", Save(Prefix . "a" . StrUpper(Suffix)), "the suffix is case-sensitive")
	_HCAB_Refused("bad_name", Save(7), "a name that is a number")
	Full := _HCAB_Repeat("t", Limit)
	AssertEqual(Full, _HCAB_Accepted(Save(Prefix . "a" . Suffix, Full), "a text at its bound")["text"])
	_HCAB_Refused("bad_text", Save(Prefix . "a" . Suffix, Full . "t"), "a saved text over its bound")
	Report(Text, Fields) => Map("action", "report", "text", Text, "fields", Fields)
	_HCAB_Refused("bad_text", Report(Full . "t", Map()), "a reported text over its bound")
	AssertEqual(Full, _HCAB_Accepted(Report("x", Map("os", Full)), "a field at its bound")["fields"]["os"])
	_HCAB_Refused("bad_fields", Report("x", Map("os", Full . "t")), "a field over its bound")
	_HCAB_Refused("bad_fields", Report("x", Map("os", 11)), "a field that is a number")
	_HCAB_Refused("bad_fields", Map("action", "report", "text", "x"), "a report without fields")
}
Test("diagnostics actions: texts and file names are accepted up to their bound (healthcheck-action-limits)", _HCAB_TextAndNames)

; The JSON reader gives true and false as 1 and 0: any other number is refused.
_HCAB_Flags() {
	Save := Map("action", "save", "text", "x", "name", "ergopti-diagnostics-a.md")
	Report := Map("action", "report", "text", "x", "fields", Map())
	Export := Map("action", "export_snapshot", "export_sequence", 1)
	for Message in [Save, Report, Export] {
		Id := Message["action"]
		AssertFalse(_HCAB_Accepted(Message, Id).Has("day_log"), Id . ": no day log was asked for")
		Message["day_log"] := 0
		AssertFalse(_HCAB_Accepted(Message, Id).Has("day_log"), Id . ": false drops the flag")
		Message["day_log"] := 1
		AssertEqual(true, _HCAB_Accepted(Message, Id)["day_log"], Id)
		for Invalid in [2, -1, "", 1.0] {
			Message["day_log"] := Invalid
			_HCAB_Refused("bad_day_log", Message, Id . " day_log=" . Invalid)
		}
	}
	AssertEqual(2, _HCAB_Accepted(Map("action", "copy", "text", "x", "day_log", 0), "copy without the log").Count)
	_HCAB_Refused("bad_day_log", Map("action", "copy", "text", "x", "day_log", 2), "copy day_log=2")
	for Invalid in [2, -1]
		_HCAB_Refused("bad_enabled", Map("action", "day_log", "enabled", Invalid), "enabled=" . Invalid)
	AssertEqual(1, _HCAB_Accepted(Map("action", "day_log", "enabled", 1), "enable")["enabled"])
	AssertEqual(0, _HCAB_Accepted(Map("action", "day_log", "enabled", 0), "disable")["enabled"])
	for Invalid in [2, -1] {
		_HCAB_Refused("bad_detailed", Map("action", "refresh", "detailed", Invalid), "detailed=" . Invalid)
		_HCAB_Refused("bad_extensive", Map("action", "refresh", "extensive", Invalid), "extensive=" . Invalid)
	}
	Refresh := _HCAB_Accepted(Map("action", "refresh"), "a plain refresh")
	AssertEqual(0, Refresh["detailed"])
	AssertEqual(0, Refresh["extensive"])
	Refresh := _HCAB_Accepted(Map("action", "refresh", "detailed", 1, "extensive", 0), "details only")
	AssertEqual(1, Refresh["detailed"])
	AssertEqual(0, Refresh["extensive"])
}
Test("diagnostics actions: a flag is true, false or refused (healthcheck-action-limits)", _HCAB_Flags)

_HCAB_Paths() {
	Schema := Map("max_export_bytes", 64, "sections", [Map("id", "bare"), Map("id", "paths", "fields", [
		Map("id", "everywhere", "type", "path"),
		Map("id", "both", "type", "path", "platforms", ["macos", "windows"]),
		Map("id", "elsewhere", "type", "path", "platforms", ["macos", "linux"]),
		Map("id", "text", "type", "text")])])
	Open(Id) => Map("action", "open_path", "id", Id)
	for Id in ["everywhere", "both"] {
		Action := _HCAB_Accepted(Open(Id), Id, , Schema)
		AssertEqual(Id, Action["id"])
		AssertEqual(2, Action.Count, "the host opens its own path, never one from the page")
	}
	for Id in ["elsewhere", "text", "", 3]
		_HCAB_Refused("unknown_path", Open(Id), "path id " . Id, , Schema)
	_HCAB_Refused("unknown_path", Map("action", "open_path"), "no id", , Schema)
	_HCAB_Accepted(Open("elsewhere"), "on its own platform", "linux", Schema)
	_HCAB_Refused("unknown_settings", Map("action", "open_settings", "id", "x"), "a schema without permissions", , Schema)
	Schema["permissions"] := Map("windows", Map("good", Map("settings", "ms-settings:x"), "number", Map("settings", 4), "flat", "ms-settings:y"))
	Settings := _HCAB_Accepted(Map("action", "open_settings", "id", "good"), "a declared page", , Schema)
	AssertEqual("ms-settings:x", Settings["url"], "the address comes from the schema")
	AssertEqual("good", Settings["id"])
	for Id in ["number", "flat", "absent", 1]
		_HCAB_Refused("unknown_settings", Map("action", "open_settings", "id", Id), "settings id " . Id, , Schema)
	_HCAB_Refused("unknown_settings", Map("action", "open_settings", "id", "good"), "another driver", "linux", Schema)
}
Test("diagnostics actions: only declared paths and settings pages open (healthcheck-action-limits)", _HCAB_Paths)

_HCAB_ExportIdentity() {
	Highest := _HCAB_Corpus()["schema"]["report"]["export_sequence_max"]
	Export(Sequence) => Map("action", "export_snapshot", "export_sequence", Sequence)
	for Sequence in [1, Highest]
		AssertEqual(Sequence, _HCAB_Accepted(Export(Sequence), "sequence " . Sequence)["export_sequence"])
	for Sequence in [0, -1, Highest + 1, 1.0]
		_HCAB_Refused("bad_export_sequence", Export(Sequence), "sequence " . Sequence)
	_HCAB_Refused("bad_export_sequence", Map("action", "export_snapshot"), "no sequence")
	Checks := 0
	for Vector in _HCAB_Corpus()["vectors"]
		if Vector.Has("expected") && Vector["message"] is Map && Vector["message"].Has("page_checks")
			Checks := Vector["message"]["page_checks"]
	AssertTrue(Checks is Map, "the corpus carries one accepted set of page observations")
	; Sent with observations, an export must name the exact snapshot they observed
	WithChecks(GeneratedAt, Revision) {
		Message := Export(1)
		Message["page_checks"] := Checks, Message["generated_at"] := GeneratedAt, Message["snapshot_revision"] := Revision
		return Message
	}
	for Revision in [1, Highest]
		AssertEqual(Revision, _HCAB_Accepted(WithChecks(_HCAB_Repeat("d", 40), Revision), "revision " . Revision)["snapshot_revision"])
	for Revision in [0, -1, "1", Highest + 1]
		_HCAB_Refused("bad_snapshot_identity", WithChecks("d", Revision), "revision " . Revision)
	for GeneratedAt in ["", 5, _HCAB_Repeat("d", 41)]
		_HCAB_Refused("bad_snapshot_identity", WithChecks(GeneratedAt, 1), "date " . GeneratedAt)
	_HCAB_Refused("bad_page_checks", Map("action", "export_snapshot", "export_sequence", 1, "page_checks", "all ok"), "observations as a text")
	Plain := _HCAB_Accepted(Export(1), "a plain export")
	AssertEqual(2, Plain.Count, "a plain export claims no observation")
}
Test("diagnostics actions: an export is bound to its sequence and snapshot (healthcheck-action-limits)", _HCAB_ExportIdentity)
