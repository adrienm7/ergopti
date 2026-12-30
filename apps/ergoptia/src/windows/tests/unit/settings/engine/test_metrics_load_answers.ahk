; tests/unit/settings/engine/test_metrics_load_answers.ahk

; ==============================================================================
; MODULE: Metrics Load Answers
; DESCRIPTION:
; What the metrics filters become when config.toml is read: the stored choices,
; the manifest defaults for what it leaves out, and for a file that cannot be
; read, defaults that are never written back over it.
; ==============================================================================

#Requires AutoHotkey v2.0





; ==========================
; ==========================
; ======= 1/ Fixture =======
; ==========================
; ==========================

; Runs Body(Seams, Lines) with a private folder; the live metrics settings, the
; unreadable-file mark and every seam are restored.
_MLA_World(Body) {
	global _ConfigDir, _AhkSubDir, _ConfigBootReadFailed
	Saved := [_ConfigDir, _AhkSubDir, _ConfigBootReadFailed], Runtime := _CSTT_SaveRuntime()
	NeverClear := MetricsFilters.never_clear
	Seams := _TXM_Seams(), Lines := []
	Root := TestLongTemp() . "\metrics_load_" . A_ScriptHwnd . "_" . A_TickCount . "\"
	try {
		_ConfigDir := Root, _AhkSubDir := "", _ConfigBootReadFailed := false
		Seams.Logs(Lines)
		Body.Call(Seams, Lines)
	} finally {
		Seams.Restore()
		_CSTT_RestoreRuntime(Runtime)
		MetricsFilters.never_clear := NeverClear
		_ConfigDir := Saved[1], _AhkSubDir := Saved[2], _ConfigBootReadFailed := Saved[3]
		if DirExist(Root)
			DirDelete(Root, true)
	}
}

; The live filters by config.toml key.
_MLA_Filters() => Map("private_filter_enabled", MetricsFilters.private_browsing,
	"secure_filter_enabled", MetricsFilters.secure_field, "system_auth_filter_enabled", MetricsFilters.system_auth,
	"never_clear", MetricsFilters.never_clear)

; Turns every filter away from what the next load is expected to leave.
_MLA_SetFilters(Value) {
	for Name in ["private_browsing", "secure_field", "system_auth", "never_clear"]
		MetricsFilters.%Name% := Value
}





; =======================
; =======================
; ======= 2/ Load =======
; =======================
; =======================

_MLA_StoredFilters(Seams, Lines) {
	global _ConfigDir
	Root := _ConfigDir
	for Stored in ["false", "true"] {
		Text := "", _ConfigDir := Root . Stored . "\"
		for Key in _MLA_Filters()
			Text .= Key . " = " . Stored . "`n"
		_CSTT_WriteConfig(CS_GetTomlPath(), Text)
		_MLA_SetFilters(Stored == "false")
		Data := CS_Load()
		for Key, Value in _MLA_Filters()
			AssertEqual(Stored == "true" ? 1 : 0, Value, Key . " = " . Stored)
		AssertEqual(4, Data["metrics"].Count, "the widget reader gets the same settings")
	}
}
Test("metrics load: each stored filter is the one that runs", _MLA_World.Bind(_MLA_StoredFilters))

; Clearing the section brings the defaults back, never the last session's state.
_MLA_NoSection(Seams, Lines) {
	_CSTT_WriteConfig(CS_GetTomlPath(), "ergopti_base = true", "[layout]")
	for Previous in [true, false] {
		_MLA_SetFilters(Previous)
		Data := CS_Load()
		AssertTrue(Data is Map)
		AssertFalse(Data.Has("metrics"))
		AssertEqual(1, Data["layout"]["ergopti_base"], "the rest of the file is handed on")
		for Key, Value in _MLA_Filters()
			AssertEqual(ManifestDefaultFor("metrics." . Key) ? 1 : 0, Value, Key)
	}
}
Test("metrics load: a file without metrics runs the defaults", _MLA_World.Bind(_MLA_NoSection))

_MLA_Unreadable(Seams, Lines) {
	global _ConfigBootReadFailed
	Raise(*) {
		throw Error("the file is locked")
	}
	Seams.Stub(ConfigTomlReadBootServedSnapshot, Raise)
	Snapshot := "stale", Path := "stale"
	Data := CS_Read(&Snapshot, &Path)
	AssertTrue(Data is Map)
	AssertEqual(0, Data.Count)
	AssertEqual(0, Snapshot, "no earlier image stands in for the file")
	AssertEqual(CS_GetTomlPath(), Path)
	AssertEqual(true, _ConfigBootReadFailed, "nothing is written over the unread settings")
	AssertEqual(1, Lines.Length)
	AssertEqual("ERROR|ConfigShortcuts|Cannot admit '" . Path . "': the file is locked. Metrics settings stay at "
		. "their in-memory defaults, and persistence is blocked so those defaults cannot be written over the real file.",
		Lines[1])
	_MLA_SetFilters(false)
	AssertEqual(0, CS_Load().Count)
	for Key, Value in _MLA_Filters()
		AssertEqual(ManifestDefaultFor("metrics." . Key) ? 1 : 0, Value, Key)
}
Test("metrics load: an unreadable file runs the defaults and is never written",
	_MLA_World.Bind(_MLA_Unreadable))





; ====================================
; ====================================
; ======= 3/ Outdated settings =======
; ====================================
; ====================================

_MLA_Row := { Section: "metrics", Key: "enabled", Value: "yes", Raw: '"yes"' }

_MLA_OutdatedIsReported(Seams, Lines) {
	global _MLA_Row
	Cache := Map("metrics", Map("enabled", "yes")), Snapshot := { Rows: [_MLA_Row], Source: "s" }
	_CS_AdmitMetricsCache(Cache, Snapshot, "C:\config.toml")
	AssertEqual(1, Lines.Length)
	AssertEqual("WARNING|ConfigShortcuts|Ignoring outdated [metrics].enabled in 'C:\config.toml'; keeping the "
		. "manifest value for this boolean setting. Source bytes are unchanged.", Lines[1])
	Seams.Stub(_CS_OutdatedAlreadyReported, (*) => true)
	_CS_AdmitMetricsCache(Cache, Snapshot, "C:\config.toml")
	AssertEqual(1, Lines.Length, "what the boot reported is not repeated")
}
Test("metrics load: an outdated setting is named once", _MLA_World.Bind(_MLA_OutdatedIsReported))

; Without a manifest default nothing can replace the value: the load says so
; instead of guessing whether the user agreed to be measured.
_MLA_NoDefault(Seams, Lines) {
	global _MLA_Row
	Seams.Stub(TomlConfigValueMatchesManifest, (*) => false)
	Answer := 0
	Seams.Replaced.Push({ target: TomlConfigExpectedType, previous: 0 })
	TomlConfigExpectedType.DefineProp("Call",
		{ Call: (Self, Section, Key, &Entry) => (Entry := Answer, "boolean") })
	for Known in [false, Map("default", 1), Map("path", "metrics.enabled")] {
		Answer := Known
		AssertEqual("Error: An outdated metrics setting has no manifest default",
			_SCR_Message(_CS_AdmitMetricsCache.Bind(Map("metrics", Map("enabled", "yes")),
				{ Rows: [_MLA_Row], Source: "s" }, "p")), "entry " . A_Index)
	}
}
Test("metrics load: an outdated setting without a default is refused", _MLA_World.Bind(_MLA_NoDefault))

_MLA_NoBootReport() {
	global ConfigurationFile, _BootConfigSnapshot, _ConfigBootOutdatedEntries
	SavedFile := ConfigurationFile, SavedEntries := _ConfigBootOutdatedEntries
	SavedSnapshot := IsSet(_BootConfigSnapshot) ? _BootConfigSnapshot : unset
	try {
		ConfigurationFile := "C:\config.toml", _BootConfigSnapshot := { Source: "s" }
		_ConfigBootOutdatedEntries := 0
		AssertEqual(0, _CS_OutdatedAlreadyReported({ Source: "s" }, "C:\config.toml", "enabled"))
		_ConfigBootOutdatedEntries := unset
		AssertEqual(0, _CS_OutdatedAlreadyReported({ Source: "s" }, "C:\config.toml", "enabled"))
	} finally {
		ConfigurationFile := SavedFile, _ConfigBootOutdatedEntries := SavedEntries
		_BootConfigSnapshot := IsSet(SavedSnapshot) ? SavedSnapshot : unset
	}
}
Test("metrics load: without a boot report nothing was reported yet", _MLA_NoBootReport)
