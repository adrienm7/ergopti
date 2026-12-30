; tests/unit/settings/engine/test_metrics_section_values.ahk

; ==============================================================================
; MODULE: Metrics Section Value Admission
; DESCRIPTION:
; How a stored metrics value is read, which types are refused, and why a save
; is refused before the configuration is ready.
; ==============================================================================

#Requires AutoHotkey v2.0
#Include %A_LineFile%\..\..\..\..\support\long_temp.ahk





; =========================
; =========================
; ======= 1/ Values =======
; =========================
; =========================

_MSV_Coercion() {
	for Case_ in [["true", 1], [" FALSE # off", 0], ["", ""], ["# note", ""],
		["'a#b'", "a#b"], ["''", ""], ["'", "'"], ['"a\"b # c"', 'a"b # c'],
		['""', ""], ["42", 42], ["-7", -7], ["99999999999999999999", "99999999999999999999"],
		["bare", "bare"]] {
		Value := CS_CoerceValue(Case_[1])
		AssertEqual(Type(Case_[2]), Type(Value), "'" . Case_[1] . "'")
		AssertEqual(Case_[2], Value, "'" . Case_[1] . "'")
	}
	AssertEqual(0, CS_CoerceValue("[ ]").Length)
	List := CS_CoerceValue('["a,b", 2, true] # tail')
	AssertEqual(3, List.Length)
	AssertEqual("a,b", List[1])
	AssertEqual(2, List[2])
	AssertEqual(1, List[3])
	AssertEqual("x", CS_CoerceElement(' "x" '))
	AssertEqual(3, CS_CoerceElement(" 3 "))
	AssertEqual(1, CS_CoerceValue('{ on = true }')["on"])
}
Test("metrics values: each stored literal reads as its type (metrics-coercion)",
	_MSV_Coercion)

_MSV_Refusal(Fn) {
	try Fn.Call()
	catch TypeError as Err
		return Err.Message
	return ""
}

_MSV_Types() {
	AssertEqual(1, _CS_RequireBoolean(1, "k"))
	AssertEqual(0, _CS_RequireBoolean(0, "k"))
	for Bad in [2, "1", 1.0]
		AssertEqual("metrics.k must be a TOML boolean",
			_MSV_Refusal(_CS_RequireBoolean.Bind(Bad, "k")))
	AssertEqual("v", _CS_RequireString("v", "k"))
	AssertEqual("metrics.k must be a TOML string", _MSV_Refusal(_CS_RequireString.Bind(1, "k")))
	Section := Map("enabled", 1, "private_filter_enabled", 0,
		"system_auth_filter_enabled", 1, "disabled_apps", [" A.exe ", ""], "unknown", 5)
	Validated := _CS_ValidateMetricsSection(Section)
	AssertEqual(4, Validated.Count, "an unknown key is not passed on")
	AssertEqual(1, Validated["enabled"])
	AssertEqual(0, Validated["private_filter_enabled"])
	AssertEqual(1, Validated["system_auth_filter_enabled"])
	AssertEqual(1, Validated["disabled_apps"].Count)
	AssertTrue(Validated["disabled_apps"].Has("a.exe"))
	AssertEqual(0, _CS_ValidateMetricsSection(Map()).Count)
	AssertTrue(_MSV_Refusal(_CS_ValidateMetricsSection.Bind(Map("enabled", "yes"))) != "")
}
Test("metrics values: a wrong type is refused by name (metrics-types)", _MSV_Types)

_MSV_AdmittedCache() {
	Untouched := Map("other", Map("k", 1))
	AssertTrue(_CS_AdmitMetricsCache(Untouched, {Rows: []}, "p") == Untouched)
	Cache := Map("metrics", Map("enabled", 1))
	Rows := [{Section: "other", Key: "enabled", Value: "x", Raw: '"x"'},
		{Section: "metrics", Key: "enabled", Value: 1, Raw: "true"}]
	Admitted := _CS_AdmitMetricsCache(Cache, {Rows: Rows}, "p")
	AssertEqual(1, Admitted["metrics"]["enabled"])
	; An outdated literal keeps the manifest value without touching the source
	Outdated := Map("metrics", Map("enabled", "yes"))
	Snapshot := {Rows: [{Section: "metrics", Key: "enabled", Value: "yes", Raw: '"yes"'}],
		Source: "s"}
	Admitted := _CS_AdmitMetricsCache(Outdated, Snapshot, "p")
	AssertEqual(ManifestDefaultFor("metrics.enabled"), Admitted["metrics"]["enabled"])
	AssertEqual("yes", Outdated["metrics"]["enabled"], "the source cache stays as it was")
}
Test("metrics values: an outdated setting reads as the manifest value (metrics-outdated)",
	_MSV_AdmittedCache)





; ===============================
; ===============================
; ======= 2/ Paths, saves =======
; ===============================
; ===============================

_MSV_Reported() {
	global ConfigurationFile, _BootConfigSnapshot, _ConfigBootOutdatedEntries
	Saved := [IsSet(ConfigurationFile) ? ConfigurationFile : "",
		IsSet(_BootConfigSnapshot) ? _BootConfigSnapshot : 0,
		IsSet(_ConfigBootOutdatedEntries) ? _ConfigBootOutdatedEntries : 0]
	try {
		ConfigurationFile := TestLongTemp() . "\metrics_reported.toml"
		_BootConfigSnapshot := {Source: "s"}
		_ConfigBootOutdatedEntries := Map("metrics`nenabled", true)
		Same := {Source: "s"}
		AssertTrue(_CS_OutdatedAlreadyReported(Same, ConfigurationFile, "enabled"))
		AssertFalse(_CS_OutdatedAlreadyReported(Same, ConfigurationFile, "other"))
		AssertFalse(_CS_OutdatedAlreadyReported(Same, ConfigurationFile . "x", "enabled"))
		AssertFalse(_CS_OutdatedAlreadyReported({Source: "changed"}, ConfigurationFile,
			"enabled"), "a changed file owns its own report")
		_BootConfigSnapshot := {}
		AssertFalse(_CS_OutdatedAlreadyReported(Same, ConfigurationFile, "enabled"))
		ConfigurationFile := ""
		AssertFalse(_CS_OutdatedAlreadyReported(Same, "", "enabled"))
	} finally {
		ConfigurationFile := Saved[1]
		_BootConfigSnapshot := Saved[2]
		_ConfigBootOutdatedEntries := Saved[3]
	}
}
Test("metrics values: the boot's own report is not repeated (metrics-reported)", _MSV_Reported)

_MSV_TomlPath() {
	global _ConfigDir, _AhkSubDir
	Saved := [_ConfigDir, _AhkSubDir]
	Root := TestLongTemp() . "\metrics_path_" . A_ScriptHwnd . "_" . A_TickCount . "\"
	try {
		_ConfigDir := Root, _AhkSubDir := "sub\"
		AssertEqual(Root . "sub\config.toml", CS_GetTomlPath())
		AssertTrue(DirExist(Root . "sub") != "", "a fresh install gets its folder")
		_ConfigDir := "", _AhkSubDir := ""
		AssertEqual(A_ScriptDir . "\config.toml", CS_GetTomlPath())
	} finally {
		_ConfigDir := Saved[1], _AhkSubDir := Saved[2]
		if DirExist(Root)
			DirDelete(Root, true)
	}
}
Test("metrics values: the file lives in the configured folder (metrics-path)", _MSV_TomlPath)

_MSV_Notify(Notices, Args*) {
	Notices.Push(Args[1])
}

_MSV_SaveBeforeReady() {
	global _SaveFullConfigReady, ConfigurationFile
	SavedReady := IsSet(_SaveFullConfigReady) ? _SaveFullConfigReady : false
	SavedFile := IsSet(ConfigurationFile) ? ConfigurationFile : ""
	Notices := [], Calls := []
	Build := (*) => Calls.Push(1)
	try {
		for State in [[false, TestLongTemp() . "\x.toml"], [true, ""]] {
			_SaveFullConfigReady := State[1], ConfigurationFile := State[2]
			AssertFalse(CS_Save([], "ctx", 0, _MSV_Notify.Bind(Notices)))
			AssertFalse(CS_SaveBuilt("ctx", Build, 0, _MSV_Notify.Bind(Notices)))
		}
		AssertEqual(4, Notices.Length, "each refused save is shown to the user")
		AssertEqual(0, Calls.Length, "nothing is built")
	} finally {
		_SaveFullConfigReady := SavedReady
		ConfigurationFile := SavedFile
	}
}
Test("metrics values: a save before the writer is ready is refused aloud (metrics-not-ready)",
	_MSV_SaveBeforeReady)
