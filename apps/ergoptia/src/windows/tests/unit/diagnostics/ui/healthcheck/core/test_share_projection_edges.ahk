; tests/unit/diagnostics/ui/healthcheck/core/test_share_projection_edges.ahk

; ==============================================================================
; MODULE: Share Projection Edge Tests
; DESCRIPTION:
; What the sharing policy lets through at each edge: values of another type, names
; that only resemble an accepted one, and the technical messages a log line must
; spell exactly to be recognized.
; ==============================================================================

#Requires AutoHotkey v2.0

_HSPE_Kept(Value, Rule) {
	Result := _HCShare_Project(Value, Rule, &Present)
	return Present ? "kept " . Result : "refused " . Type(Result) . Result
}





; =========================
; =========================
; ======= 1/ Values =======
; =========================
; =========================

_HSPE_Numbers() {
	Fits(Text) => _HCShare_SettingRow(Map("setting", "a", "type", "number", "value", Text)) is Map
	AssertTrue(Fits("1.5e3"))
	AssertFalse(Fits("0x1F"), "a hexadecimal text is no setting the page can show")
	AssertFalse(Fits("1.7e308"), "the largest number is not reached")
}
Test("report sharing: a number setting is a decimal number (share-setting-number)", _HSPE_Numbers)

_HSPE_Kinds() {
	for Kind in ["ject", "obj", "", "text"]
		AssertEqual("An unknown diagnostic sharing rule was refused.",
			_LXO_Message(_HSPE_Kept.Bind(1, Map("kind", Kind))), "<" . Kind . ">")
}
Test("report sharing: a rule of an unknown kind is refused (share-kind)", _HSPE_Kinds)

_HSPE_Types() {
	AssertEqual("refused Integer0", _HSPE_Kept(5, Map("kind", "enum", "values", ["5"])), "a number is no choice")
	AssertEqual("kept 5", _HSPE_Kept("5", Map("kind", "enum", "values", ["5"])))
	AssertEqual("refused Integer0", _HSPE_Kept(1234567, Map("kind", "hash")), "a number is no hash")
	Families := Map("kind", "platform_name", "families", ["Windows"])
	AssertEqual("kept Windows 11", _HSPE_Kept("Windows 11", Families))
	for Bad in ["Windows_1", "Windowsx 1"]
		AssertEqual("refused Integer0", _HSPE_Kept(Bad, Families), Bad)
	Object := Map("kind", "object", "fields", Map("a", Map("kind", "boolean", "default", true)))
	AssertEqual(0, _HCShare_Project(Map(), Object, &Present)["a"], "a missing value is never made up")
}
Test("report sharing: a value of another type is refused (share-types)", _HSPE_Types)

_HSPE_Policy() {
	Schema := HealthCheck_Config()["schema"]
	Snapshot := Map("driver", "windows")
	Unavailable := "The diagnostic sharing policy is unavailable."
	Share(Policy) => HealthCheck_ShareSnapshot(Snapshot, Policy)
	AssertEqual(Unavailable, _LXO_Message(Share.Bind(Map())))
	AssertEqual(Unavailable, _LXO_Message(Share.Bind(Map("share_policy", Map("projection", 0)))), "no version")
	AssertEqual(Unavailable, _LXO_Message(HealthCheck_ShareSnapshot.Bind(0, Schema)))
	for Bad in [Map(), Map("driver", "amiga")]
		AssertEqual("The diagnostic sharing identity is unavailable.",
			_LXO_Message(HealthCheck_ShareSnapshot.Bind(Bad, Schema)))
	AssertEqual("The day log was asked for but the snapshot holds no record of it.",
		_LXO_Message(HealthCheck_ShareSnapshot.Bind(Snapshot, Schema, true)))
}
Test("report sharing: nothing is shared without a policy and an identity (share-policy)", _HSPE_Policy)





; ======================================
; ======================================
; ======= 2/ Recognized Messages =======
; ======================================
; ======================================

; The codes recognized in one line by one synthetic rule.
_HSPE_Codes(Line, Rule) {
	Specs := Map("owner_prefix", "[Own] ", "failure_marker", "failed: ", "rules", [Rule])
	Facts := HealthCheck_RecentErrorFacts([Line], "ring", Map("recent_error_facts", Specs))
	Said := ""
	for Event in Facts["events"]
		Said .= Event["code"] . (Event.Has("n") ? "=" . Event["n"] : "")
	return Said
}

_HSPE_Markers() {
	Literal := Map("code", "lit", "literal", "boom")
	AssertEqual("lit", _HSPE_Codes("[Own] job failed: boom", Literal))
	AssertEqual("", _HSPE_Codes("[Own] job FAILED: boom", Literal), "the marker is read as it is written")
	AssertEqual("", _HSPE_Codes("12345678boom", Literal), "without its owner a line says nothing")
	Mutated := Map("code", "lit", "literal", "mutated", "message_prefix", "code ", "number_marker", "#")
	AssertEqual("", _HSPE_Codes("code without a number", Mutated))
}
Test("recognized errors: a line needs its owner and its marker (recent-errors-marker)", _HSPE_Markers)

_HSPE_NumberMarker() {
	Rule := Map("code", "num", "message_prefix", "a=b=", "number_marker", "=", "prefix", "=", "suffix", "",
		"field", "n", "minimum", -10000000000000, "maximum", 10000000000000)
	AssertEqual("num=5", _HSPE_Codes("a=b=x=5", Rule), "the marker is looked for after the message")
	AssertEqual("num=7", _HSPE_Codes("a=b==7", Rule), "right after it included")
	AssertEqual("num=12345678901", _HSPE_Codes("a=b==12345678901", Rule))
	AssertEqual("", _HSPE_Codes("a=b==123456789012", Rule), "twelve digits are no code or duration")
	Cased := Rule.Clone()
	Cased["number_marker"] := "N=", Cased["prefix"] := "N=", Cased["suffix"] := "ms"
	AssertEqual("num=5", _HSPE_Codes("a=b= n=4ms N=5ms", Cased))
	AssertEqual("", _HSPE_Codes("a=b= n=4ms", Cased), "a marker in another case is another text")
	AssertEqual("", _HSPE_Codes("a=b= N=4MS", Cased), "so is a suffix")
}
Test("recognized errors: a number is read after its marker (recent-errors-number)", _HSPE_NumberMarker)

_HSPE_CodeList() {
	Rule := Map("message_prefix", "abc", "codes", ["ated", "mutated"])
	AssertEqual("ated", _HSPE_Codes("abcated", Rule))
	AssertEqual("", _HSPE_Codes("no message", Rule), "a line without the message has no code")
	AssertEqual("", _HSPE_Codes("abc-", Rule), "nor has a message that ends there")
}
Test("recognized errors: a code follows its message (recent-errors-code)", _HSPE_CodeList)





; ==============================
; ==============================
; ======= 3/ Page Checks =======
; ==============================
; ==============================

; The checks of the shipped schema, each with a row the page may send.
_HSPE_Rows(Schema) {
	Rows := Map()
	for Spec in Schema["diagnostic_checks"]["items"]
		Rows[Spec["id"]] := Spec.Has("reason") ? Map("state", "not_run", "scope", Spec["scope"], "reason", Spec["reason"])
			: Map("state", "ok", "scope", Spec["scope"], "ms", 3)
	return Rows
}

_HSPE_PageChecks() {
	Schema := HealthCheck_Config()["schema"]
	AssertTrue(HealthCheck_PageChecks(_HSPE_Rows(Schema), Schema) is Map)
	Fixed := "", Free := ""
	for Spec in Schema["diagnostic_checks"]["items"]
		if Spec.Has("reason")
			Fixed := Spec
		else
			Free := Spec
	AssertTrue(Fixed is Map && Free is Map, "the schema has both kinds of checks")
	Answer(Spec, Row) {
		Rows := _HSPE_Rows(Schema)
		Row["scope"] := Spec["scope"], Rows[Spec["id"]] := Row
		return HealthCheck_PageChecks(Rows, Schema)
	}
	AssertTrue(Answer(Free, Map("state", "not_run", "reason", "opt_in_required")) is Map)
	AssertTrue(Answer(Free, Map("state", "cancelled")) is Map)
	AssertTrue(Answer(Free, Map("state", "error", "ms", 1, "reason", "invalid_diagnostic_model")) is Map)
	for Row in [Map("reason", "opt_in_required"), Map("state", "bogus", "reason", "opt_in_required"),
			Map("state", "ok"), Map("state", "ok", "ms", 1, "reason", "opt_in_required"),
			Map("state", "ok", "ms", "1"), Map("state", "cancelled", "ms", 1),
			Map("state", "cancelled", "reason", "opt_in_required"), Map("state", "not_run"),
			Map("state", "not_run", "reason", "opt_in_required", "ms", 1)]
		AssertEqual(false, Answer(Free, Row), "row " . A_Index)
	for Row in [Map("state", "not_run"), Map("state", "not_run", "reason", "opt_in_required"),
			Map("state", "cancelled", "reason", Fixed["reason"]),
			Map("state", "not_run", "reason", Fixed["reason"], "ms", 1)]
		AssertEqual(false, Answer(Fixed, Row), "fixed row " . A_Index)
}
Test("page checks: a row the page could not have measured refuses them all (page-checks-rows)", _HSPE_PageChecks)
