; tests/unit/diagnostics/ui/healthcheck/core/test_share_projection.ahk

; ==============================================================================
; MODULE: Diagnostics Sharing Projection Rules
; DESCRIPTION:
; What may leave the machine: the closed grammar of configuration rows, the
; typed leaves of the sharing policy and their bounds, the recognised technical
; error messages and the installed-page check records.
; ==============================================================================

#Requires AutoHotkey v2.0

_HCSP_Row(Setting, Kind, Value) {
	Row := _HCShare_SettingRow(Map("setting", Setting, "type", Kind, "value", Value))
	return Row is Map ? Row["setting"] . "|" . Row["type"] . "|" . Row["value"] : "-"
}

_HCSP_Rep(Char, Count) {
	Out := ""
	Loop Count
		Out .= Char
	return Out
}

_HCSP_SettingRowGrammar() {
	AssertEqual("a.b-c_1|boolean|true", _HCSP_Row("a.b-c_1", "boolean", "true"))
	AssertEqual("a|boolean|false", _HCSP_Row("a", "boolean", "false"))
	AssertEqual("-", _HCSP_Row("a", "boolean", "yes"))
	AssertEqual("a|number|-3.5", _HCSP_Row("a", "number", "-3.5"))
	AssertEqual("a|number|1e+05", _HCSP_Row("a", "number", "1e+05"))
	AssertEqual("-", _HCSP_Row("a", "number", "x"))
	AssertEqual("-", _HCSP_Row("a", "number", "1e"), "a matching but non-numeric text is refused")
	AssertEqual("-", _HCSP_Row("a", "number", "1e999"), "an infinite number is refused")
	AssertEqual("a|number|" . _HCSP_Rep("1", 24), _HCSP_Row("a", "number", _HCSP_Rep("1", 24)))
	AssertEqual("-", _HCSP_Row("a", "number", _HCSP_Rep("1", 25)))
	AssertEqual("a|enum|x_y+z-1", _HCSP_Row("a", "enum", "x_y+z-1"))
	AssertEqual("a|enum|" . _HCSP_Rep("e", 40), _HCSP_Row("a", "enum", _HCSP_Rep("e", 40)))
	AssertEqual("-", _HCSP_Row("a", "enum", _HCSP_Rep("e", 41)))
	AssertEqual("-", _HCSP_Row("a", "enum", "two words"))
	AssertEqual("-", _HCSP_Row("a", "enum", ""))
	for Kind in ["text", "list"] {
		AssertEqual("a|" . Kind . "|123456", _HCSP_Row("a", Kind, "123456"))
		AssertEqual("-", _HCSP_Row("a", Kind, "1234567"), Kind)
		AssertEqual("-", _HCSP_Row("a", Kind, "12a"), Kind)
		AssertEqual("-", _HCSP_Row("a", Kind, ""), Kind)
	}
	AssertEqual("-", _HCSP_Row("a", "path", "1"), "an unknown type is dropped")
}
Test("diagnostics sharing: a configuration row keeps only the grammar of its type (healthcheck-share-row)",
	_HCSP_SettingRowGrammar)

_HCSP_SettingRowShape() {
	AssertEqual(_HCSP_Rep("s", 96) . "|boolean|true", _HCSP_Row(_HCSP_Rep("s", 96), "boolean", "true"))
	AssertEqual("-", _HCSP_Row(_HCSP_Rep("s", 97), "boolean", "true"))
	for Bad in ["", "a..b", ".a", "a.", "a b", "C:\x"]
		AssertEqual("-", _HCSP_Row(Bad, "boolean", "true"), Bad)
	AssertEqual(0, _HCShare_SettingRow("row"))
	AssertEqual(0, _HCShare_SettingRow(Map("type", "boolean", "value", "true")))
	AssertEqual(0, _HCShare_SettingRow(Map("setting", "a", "value", "true")))
	AssertEqual(0, _HCShare_SettingRow(Map("setting", "a", "type", "boolean")))
	AssertEqual(0, _HCShare_SettingRow(Map("setting", "a", "type", "boolean", "value", 1)))
	Extra := _HCShare_SettingRow(Map("setting", "a", "type", "text", "value", "3", "path", "C:\x"))
	AssertEqual(3, Extra.Count, "no other key survives")
}
Test("diagnostics sharing: a configuration row needs a dotted setting and three strings (healthcheck-share-row-shape)",
	_HCSP_SettingRowShape)

_HCSP_Leaf(Value, Rule) {
	Kept := _HCShare_Project(Value, Rule, &Present)
	return Present ? Kept : "<absent>"
}

_HCSP_Scalars() {
	AssertEqual(1, _HCSP_Leaf(1, Map("kind", "boolean")))
	AssertEqual(0, _HCSP_Leaf(0, Map("kind", "boolean")))
	for Bad in [2, -1, "1", 1.0]
		AssertEqual("<absent>", _HCSP_Leaf(Bad, Map("kind", "boolean")), String(Bad))
	Bounded := Map("kind", "number", "minimum", 2, "maximum", 5)
	AssertEqual(2, _HCSP_Leaf(2, Bounded))
	AssertEqual(5, _HCSP_Leaf(5, Bounded))
	AssertEqual(2.5, _HCSP_Leaf(2.5, Bounded))
	AssertEqual("<absent>", _HCSP_Leaf(1, Bounded))
	AssertEqual("<absent>", _HCSP_Leaf(6, Bounded))
	AssertEqual("<absent>", _HCSP_Leaf("3", Bounded))
	AssertEqual(3, _HCSP_Leaf(3, Map("kind", "integer")))
	AssertEqual(3.0, _HCSP_Leaf(3.0, Map("kind", "integer")))
	AssertEqual("<absent>", _HCSP_Leaf(3.5, Map("kind", "integer")))
	Safe := 9007199254740991
	AssertEqual(Safe, _HCSP_Leaf(Safe, Map("kind", "number")))
	AssertEqual(-Safe, _HCSP_Leaf(-Safe, Map("kind", "number")))
	AssertEqual("<absent>", _HCSP_Leaf(Safe + 1, Map("kind", "number")))
	AssertEqual("<absent>", _HCSP_Leaf(-Safe - 1, Map("kind", "integer")))
}
Test("diagnostics sharing: booleans and numbers are kept inside their bounds (healthcheck-share-scalars)",
	_HCSP_Scalars)

_HCSP_Strings() {
	Hex := Map("kind", "hash")
	AssertEqual("abcdef0", _HCSP_Leaf("abcdef0", Hex))
	AssertEqual(_HCSP_Rep("A", 64), _HCSP_Leaf(_HCSP_Rep("A", 64), Hex))
	AssertEqual("<absent>", _HCSP_Leaf("abcdef", Hex))
	AssertEqual("<absent>", _HCSP_Leaf(_HCSP_Rep("a", 65), Hex))
	AssertEqual("<absent>", _HCSP_Leaf("abcdefg", Hex))
	Commit := Map("kind", "commit")
	AssertEqual("abc1234", _HCSP_Leaf("abc1234 (git)", Commit))
	AssertEqual("abc1234", _HCSP_Leaf("abc1234 (build)", Commit))
	AssertEqual("abc1234", _HCSP_Leaf("abc1234", Commit))
	AssertEqual("<absent>", _HCSP_Leaf("abc1234 (tag)", Commit))
	AssertEqual("<absent>", _HCSP_Leaf("unknown (git)", Commit))
	Version := Map("kind", "version")
	for Good in ["1.2", "1.2.3.4", "1.2.3-dev.4", "1.2.3-beta2"]
		AssertEqual(Good, _HCSP_Leaf(Good, Version))
	for Bad in ["1", "1.2.3.4.5", "1.2-rc1", "v1.2"]
		AssertEqual("<absent>", _HCSP_Leaf(Bad, Version), Bad)
	Utc := Map("kind", "utc")
	for Good in ["2026-01-02T03:04:05Z", "2026-01-02T03:04:05.123456789Z"]
		AssertEqual(Good, _HCSP_Leaf(Good, Utc))
	for Bad in ["2026-01-02T03:04:05", "2026-01-02T03:04:05.1234567890Z", "2026-01-02 03:04:05Z"]
		AssertEqual("<absent>", _HCSP_Leaf(Bad, Utc), Bad)
}
Test("diagnostics sharing: hashes, commits, versions and instants are admitted by shape (healthcheck-share-strings)",
	_HCSP_Strings)

_HCSP_RuntimeAndPlatform() {
	Runtime := Map("kind", "runtime", "prefixes", ["AutoHotkey ", ""], "suffixes", [" 64-bit", ""])
	AssertEqual("2.0.18", _HCSP_Leaf("AutoHotkey 2.0.18 64-bit", Runtime))
	AssertEqual("2.0.18", _HCSP_Leaf("AutoHotkey 2.0.18", Runtime))
	AssertEqual("2.0", _HCSP_Leaf("2.0", Runtime))
	AssertEqual("<absent>", _HCSP_Leaf("Python 3.1", Runtime))
	AssertEqual("<absent>", _HCSP_Leaf("AutoHotkey two 64-bit", Runtime))
	Platform := Map("kind", "platform_name", "families", ["Windows"])
	for Good in ["Windows", "Windows 11 Pro 26100.9457", "windows 11 (x64), +1!", "Windows-10"]
		AssertEqual(Good, _HCSP_Leaf(Good, Platform), Good)
	for Bad in ["Windowsphone", "Linux 6", "Windows 11 at C:\x", "Windows 11 `n", "Win"]
		AssertEqual("<absent>", _HCSP_Leaf(Bad, Platform), Bad)
	Long := "Windows " . _HCSP_Rep("1", 56)
	AssertEqual(Long, _HCSP_Leaf(Long, Platform), "64 characters are admitted")
	AssertEqual("<absent>", _HCSP_Leaf(Long . "1", Platform))
}
Test("diagnostics sharing: a runtime keeps its version and a platform its listed family (healthcheck-share-runtime)",
	_HCSP_RuntimeAndPlatform)

_HCSP_Containers() {
	AssertThrows(() => _HCSP_Leaf(1, Map("kind", "path")), "an unknown rule is refused")
	Enum := Map("kind", "enum", "values", ["a", "b"])
	AssertEqual("b", _HCSP_Leaf("b", Enum))
	AssertEqual("<absent>", _HCSP_Leaf("c", Enum))
	AssertEqual("<absent>", _HCSP_Leaf(1, Enum))
	Fallback := Map("kind", "enum", "values", ["a"], "default", "unknown")
	AssertEqual("unknown", _HCSP_Leaf("zzz", Fallback))
	Object := Map("kind", "object", "fields", Map("n", Map("kind", "number"), "d", Fallback))
	Kept := _HCShare_Project(Map("n", 3, "other", "x"), Object, &Present)
	AssertEqual(2, Kept.Count, "a declared default is filled, an undeclared key is dropped")
	AssertEqual(3, Kept["n"])
	AssertEqual("unknown", Kept["d"])
	AssertEqual(1, _HCShare_Project(Map("n", "x"), Object, &Present).Count, "a refused leaf is left out")
	AssertEqual(0, _HCShare_Project("x", Object, &Present).Count)
	Items := Map("kind", "array", "max_items", 2, "item", Map("kind", "number"))
	List := _HCShare_Project([1, "x", 2, 3], Items, &Present)
	AssertEqual(2, List.Length, "the bound counts kept items only")
	AssertEqual(2, List[2])
	AssertEqual(3, _HCShare_Project([1, 2, 3], Map("kind", "array", "item", Map("kind", "number")), &Present).Length)
	AssertEqual(0, _HCShare_Project("x", Items, &Present).Length)
	Rows := Map("kind", "array", "item", Map("kind", "setting_row"))
	AssertEqual(0, _HCShare_Project([Map("setting", "a")], Rows, &Present).Length)
}
Test("diagnostics sharing: objects, arrays and enums keep only what the rule declares (healthcheck-share-containers)",
	_HCSP_Containers)

_HCSP_Snapshot() {
	return Map("schema_version", 2, "driver", "windows", "sections", Map())
}

_HCSP_ShareRefusals() {
	Schema := HealthCheck_Config()["schema"]
	NoPolicy := Map()
	for Key, Value in Schema
		NoPolicy[Key] := Value
	NoPolicy.Delete("share_policy")
	AssertThrows(() => HealthCheck_ShareSnapshot(_HCSP_Snapshot(), NoPolicy))
	OldPolicy := Schema.Clone()
	OldPolicy["share_policy"] := Schema["share_policy"].Clone()
	OldPolicy["share_policy"]["version"] := 2
	AssertThrows(() => HealthCheck_ShareSnapshot(_HCSP_Snapshot(), OldPolicy))
	AssertThrows(() => HealthCheck_ShareSnapshot("x", Schema))
	for Driver in ["", "beos"]
		AssertThrows(HealthCheck_ShareSnapshot.Bind(Map("driver", Driver), Schema), Driver)
	AssertThrows(() => HealthCheck_ShareSnapshot(_HCSP_Snapshot(), Schema, true),
		"a day log asked for but not recorded is refused")
	Snapshot := _HCSP_Snapshot()
	Snapshot["day_log_attachment"] := Map("included", 1, "bytes", 12, "lines", 2)
	AssertFalse(HealthCheck_ShareSnapshot(Snapshot, Schema).Has("day_log_attachment"))
	AssertEqual(12, HealthCheck_ShareSnapshot(Snapshot, Schema, true)["day_log_attachment"]["bytes"])
}
Test("diagnostics sharing: a missing policy, identity or day log record refuses (healthcheck-share-refusals)",
	_HCSP_ShareRefusals)
