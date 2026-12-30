; tests/unit/diagnostics/ui/healthcheck/test_configuration_rules.ahk

; ==============================================================================
; MODULE: Configuration Rows And File States
; DESCRIPTION:
; The reduction of each typed setting, the default comparison, the state of
; each configuration file and the deadline of the collection.
; ==============================================================================

#Requires AutoHotkey v2.0

_HCCR_Bool(Value) {
	return TOML_ParseDocument("v = " . Value)["v"]
}

_HCCR_Primitives() {
	Face := Chr(0x1F600)
	AssertEqual(0, _HCConfig_CharacterCount(""))
	AssertEqual(3, _HCConfig_CharacterCount("a" . Face . "b"))
	AssertEqual(2, _HCConfig_CharacterCount(Chr(0xE000) . Chr(0xDBFF)), "units around the low surrogates count")
	AssertEqual("42", _HCConfig_NumberText(42))
	AssertEqual("-7", _HCConfig_NumberText(-7))
	AssertEqual("3", _HCConfig_NumberText(3.0))
	AssertEqual("-3", _HCConfig_NumberText(-3.0))
	AssertEqual("0.5", _HCConfig_NumberText(0.5))
	AssertEqual("1e-05", _HCConfig_NumberText(0.00001))
	AssertEqual("1e+15", _HCConfig_NumberText(1.0e15))
	AssertEqual("999999999999999", _HCConfig_NumberText(999999999999999.0))
	AssertEqual("1.5e+100", _HCConfig_NumberText(1.5e100))
	AssertEqual("", _HCConfig_NumberText(2.0 ** 1024 - 2.0 ** 1024), "NaN")
	AssertEqual("", _HCConfig_NumberText(2.0 ** 1024))
	AssertEqual("", _HCConfig_NumberText(-(2.0 ** 1024)))
	Document := Map("a", Map("b", 1), "c", 2)
	AssertEqual(1, _HCConfig_Lookup(Document, "a.b")["value"])
	AssertEqual(1, _HCConfig_Lookup(Document, "a.b")["found"])
	AssertEqual(0, _HCConfig_Lookup(Document, "a.x")["found"])
	AssertEqual(0, _HCConfig_Lookup(Document, "c.b")["found"])
}
Test("configuration rows: character counts, number texts and lookups (healthcheck-config-primitives)",
	_HCCR_Primitives)

_HCCR_Defaults() {
	Yes := _HCCR_Bool("true"), No := _HCCR_Bool("false")
	AssertTrue(_HCConfig_IsDefault(Yes, 1))
	AssertTrue(_HCConfig_IsDefault(No, 0))
	AssertFalse(_HCConfig_IsDefault(Yes, 0))
	AssertFalse(_HCConfig_IsDefault(No, 1))
	AssertFalse(_HCConfig_IsDefault(Yes, 2))
	AssertFalse(_HCConfig_IsDefault(Yes, "1"))
	AssertTrue(_HCConfig_IsDefault(3, 3))
	AssertTrue(_HCConfig_IsDefault(3, 3.0))
	AssertTrue(_HCConfig_IsDefault(3.5, 3.5))
	AssertFalse(_HCConfig_IsDefault(3, 4))
	AssertFalse(_HCConfig_IsDefault(3, "3"))
	AssertTrue(_HCConfig_IsDefault("Ab", "Ab"))
	AssertFalse(_HCConfig_IsDefault("Ab", "ab"))
	AssertFalse(_HCConfig_IsDefault("1", 1))
	AssertTrue(_HCConfig_IsDefault([1, "a"], [1, "a"]))
	AssertTrue(_HCConfig_IsDefault([], []))
	AssertFalse(_HCConfig_IsDefault([1, "a"], [1, "b"]))
	AssertFalse(_HCConfig_IsDefault([1], [1, 2]))
	AssertFalse(_HCConfig_IsDefault([1], 1))
	AssertFalse(_HCConfig_IsDefault(Map(), Map()))
	AssertFalse(_HCConfig_IsDefault([[1]], [[1]]), "a nested list is never a default")
	AssertFalse(_HCConfig_IsDefault([Map()], [Map()]))
}
Test("configuration rows: a value equals its default only in type and content (healthcheck-config-default)",
	_HCCR_Defaults)

_HCCR_Reduced(Value, Enum := 0) {
	Row := _HCConfig_Reduce("p", Value, Enum)
	return Row is Map ? Row["setting"] . "|" . Row["type"] . "|" . Row["value"] : "-"
}

_HCCR_Reductions() {
	AssertEqual("p|boolean|true", _HCCR_Reduced(_HCCR_Bool("true")))
	AssertEqual("p|boolean|false", _HCCR_Reduced(_HCCR_Bool("false")))
	AssertEqual("p|number|3", _HCCR_Reduced(3))
	AssertEqual("p|number|2.5", _HCCR_Reduced(2.5))
	AssertEqual("-", _HCCR_Reduced(2.0 ** 1024))
	AssertEqual("p|enum|Fast", _HCCR_Reduced("Fast", ["slow", "Fast"]))
	AssertEqual("p|text|4", _HCCR_Reduced("fast", ["Fast"]), "enum members compare exactly")
	AssertEqual("p|text|1", _HCCR_Reduced("1", [1, 0]), "a boolean member is no string member")
	AssertEqual("p|text|3", _HCCR_Reduced("C:\"))
	AssertEqual("p|list|2", _HCCR_Reduced([1, 2]))
	AssertEqual("p|list|0", _HCCR_Reduced([]))
	AssertEqual("-", _HCCR_Reduced(Map()))
}
Test("configuration rows: only booleans, numbers and enum members are exact (healthcheck-config-reduce)",
	_HCCR_Reductions)

_HCCR_Rows() {
	Features := [
		Map("path", "g.b", "default", 0, "platforms", ["ahk"]),
		Map("path", "g.a", "default", 0, "platforms", ["ahk", "linux"]),
		Map("path", "g.m", "default", 0, "platforms", ["hs"]),
		Map("path", "t", "default", Map("x", 1, "y", 2), "platforms", ["ahk"]),
		Map("path", "g.missing", "default", 0, "platforms", ["ahk"]),
		Map("path", "g.same", "default", 7, "platforms", ["ahk"]),
		Map("path", "g.e", "default", "a", "enum_values", ["a", "b"], "platforms", ["ahk"])]
	Document := Map("g", Map("b", 1, "a", 2, "m", 3, "same", 7, "e", "b"), "t", Map("x", 1, "y", 5))
	Names(Driver, Limit) {
		Out := ""
		for Row in HealthCheck_ConfigurationRows(Features, Document, Driver, Limit)
			Out .= Row["setting"] . "=" . Row["type"] . ":" . Row["value"] . ";"
		return Out
	}
	AssertEqual("g.a=number:2;g.b=number:1;g.e=enum:b;t.y=number:5;", Names("windows", 10))
	AssertEqual("g.a=number:2;g.b=number:1;", Names("windows", 2))
	AssertEqual("", Names("windows", 0))
	AssertEqual("g.m=number:3;", Names("macos", 10))
	AssertEqual("g.a=number:2;", Names("linux", 10))
	AssertThrows(() => Names("beos", 10))
}
Test("configuration rows: changed settings of the driver, sorted and bounded (healthcheck-config-rows)", _HCCR_Rows)

; Writes the fixtures and returns a path lookup over them.
_HCCR_Folder(Dir) {
	DirCreate(Dir)
	DirCreate(Dir . "\folder")
	FileAppend("a = 1`n", Dir . "\config", "UTF-8-RAW")
	FileAppend("anything = [", Dir . "\layers", "UTF-8-RAW")
	Bytes := Buffer(2, 0xFF)
	FileOpen(Dir . "\bad", "w").RawWrite(Bytes, 2)
	return (Id) => Dir . "\" . Id
}

_HCCR_States(Read) {
	Out := ""
	for Item in Read["items"]
		Out .= Item["id"] . "=" . Item["state"] . ";"
	return Out
}

_HCCR_FileStates() {
	Dir := A_Temp . "\hc-config-" . A_TickCount . "-" . Random(1, 99999)
	try {
		PathOf := _HCCR_Folder(Dir)
		Read := HealthCheck_ConfigurationFiles(["defaults", "config", "layers", "none", "folder"], PathOf)
		AssertEqual("defaults=ok;config=ok;layers=ok;none=missing;folder=unreadable;", _HCCR_States(Read),
			"only config.toml is parsed")
		AssertEqual(1, Read["document"]["a"])
		Bad := HealthCheck_ConfigurationFiles(["config"], (Id) => Dir . "\layers")
		AssertEqual("config=invalid;", _HCCR_States(Bad))
		AssertEqual(0, Bad["document"])
		AssertEqual("config=unreadable;", _HCCR_States(HealthCheck_ConfigurationFiles(["config"],
			(Id) => Dir . "\bad")))
		AssertEqual(0, HealthCheck_ConfigurationFiles(["layers"], PathOf)["document"])
	} finally {
		try DirDelete(Dir, true)
	}
}
Test("configuration files: ok, missing, unreadable and invalid (healthcheck-config-states)", _HCCR_FileStates)

_HCCR_PathOf() {
	global _ConfigDir, _AhkSubDir
	Had := IsSet(_ConfigDir), Saved := Had ? _ConfigDir : ""
	HadSub := IsSet(_AhkSubDir), SavedSub := HadSub ? _AhkSubDir : ""
	try {
		_ConfigDir := "D:\c\", _AhkSubDir := "sub\"
		Names := HealthCheck_Config()["schema"]["configuration"]["file_names"]
		AssertEqual("D:\c\sub\" . Names["config"], _HCConfig_PathOf("config"))
		AssertEqual("D:\c\sub\" . Names["tap_hold"], _HCConfig_PathOf("tap_hold"))
		AssertEqual("D:\c\" . Names["layers"], _HCConfig_PathOf("layers"), "the layers file is shared")
		AssertThrows(() => _HCConfig_PathOf("defaults"))
	} finally {
		if Had
			_ConfigDir := Saved
		if HadSub
			_AhkSubDir := SavedSub
	}
}
Test("configuration files: each file's place (healthcheck-config-paths)", _HCCR_PathOf)

_HCCR_Probe(Elapsed, PathOf) {
	Ticks := [100, 100 + Elapsed]
	Schema := HealthCheck_Config()["schema"]
	return HealthCheck_ConfigurationProbe(Schema, Map("path_of", PathOf, "clock", () => Ticks.RemoveAt(1)))
}

_HCCR_Deadline() {
	Missing := (Id) => A_Temp . "\hc-none-" . Id . "-" . A_TickCount
	Budget := HealthCheck_Config()["schema"]["probes"]["configuration"]["timeout_ms"]
	Late := _HCCR_Probe(Budget + 1, Missing)
	AssertEqual("timeout", Late["result"]["state"])
	AssertEqual("deadline_expired", Late["result"]["detail"])
	AssertEqual("settled", Late["result"]["cleanup"])
	AssertEqual(Budget + 1, Late["result"]["ms"])
	AssertEqual(0, Late["sections"].Count)
	OnTime := _HCCR_Probe(Budget, Missing)
	AssertEqual("ok", OnTime["result"]["state"])
	AssertEqual("settled", OnTime["result"]["cleanup"])
	AssertFalse(OnTime["result"].Has("detail"))
	AssertEqual(Budget, OnTime["result"]["ms"])
	Files := OnTime["sections"]["configuration_files"]["items"]
	AssertEqual(4, Files.Length)
	AssertEqual("missing", Files[2]["state"])
	AssertEqual(0, OnTime["sections"]["configuration"]["items"].Length)
}
Test("configuration probe: an answer past its deadline is a timeout (healthcheck-config-deadline)", _HCCR_Deadline)

_HCCR_Complete() {
	Schema := HealthCheck_Config()["schema"]
	Snapshot := Map("probes", Map(), "sections", Map("configuration", 0))
	Missing := (Id) => A_Temp . "\hc-none-" . Id . "-" . A_TickCount
	AssertTrue(HealthCheck_CompleteConfiguration(Snapshot, Schema, Map("path_of", Missing)))
	AssertEqual("ok", Snapshot["probes"]["configuration"]["state"])
	AssertEqual(4, Snapshot["sections"]["configuration_files"]["items"].Length)
	Ticks := [0, 1000000]
	AssertFalse(HealthCheck_CompleteConfiguration(Snapshot, Schema,
		Map("path_of", Missing, "clock", () => Ticks.RemoveAt(1))))
	AssertEqual("timeout", Snapshot["probes"]["configuration"]["state"])
	Broken := Map("probes", Map(), "sections", Map())
	AssertFalse(HealthCheck_CompleteConfiguration(Broken, Schema, Map("path_of", (Id) => _HCCR_Raise())))
	AssertEqual("error", Broken["probes"]["configuration"]["state"])
	AssertEqual("settled", Broken["probes"]["configuration"]["cleanup"])
	AssertEqual(0, Broken["probes"]["configuration"]["ms"])
	AssertEqual(0, Broken["sections"].Count)
}
Test("configuration probe: a flow without a page completes or records the failure (healthcheck-config-complete)",
	_HCCR_Complete)

_HCCR_Raise() {
	throw Error("synthetic")
}
