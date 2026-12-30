; tests/unit/settings/engine/test_metrics_save_answers.ahk

; ==============================================================================
; MODULE: Metrics Literals and Save Answers
; DESCRIPTION:
; How an unfinished literal of the metrics section is read, what a save writes
; and answers, and the sentence a refused save leaves in the log.
; ==============================================================================

#Requires AutoHotkey v2.0





; ===========================
; ===========================
; ======= 1/ Literals =======
; ===========================
; ===========================

; A value whose quote or bracket is never closed is kept as it was typed.
_MSA_UnfinishedLiterals() {
	for Literal in ['"abc', 'abc"', "[abc", "abc]", "mutated"]
		AssertEqual(Literal, CS_CoerceValue(Literal))
	List := CS_CoerceValue('[mutated]')
	AssertEqual(1, List.Length, "a bare word is an element")
	AssertEqual("mutated", List[1])
}
Test("metrics literals: an unfinished literal keeps its text", _MSA_UnfinishedLiterals)

; An element arrives already cut: a hash in it is data, never a comment.
_MSA_Elements() {
	for Token in ['"a" # "b"', '  "a" # "b"  ']
		AssertEqual('a" # "b', CS_CoerceElement(Token))
	for Token in ['"a', 'a"']
		AssertEqual(Token, CS_CoerceElement(Token))
	AssertEqual("a\", CS_CoerceElement('"a\\"'), "an element is unescaped once")
}
Test("metrics literals: a quoted element is read whole", _MSA_Elements)





; =======================
; =======================
; ======= 2/ Boot =======
; =======================
; =======================

; Without a selected configuration no earlier report can cover the entry.
_MSA_NoSelectedFile() {
	global ConfigurationFile, _BootConfigSnapshot, _ConfigBootOutdatedEntries
	SavedFile := IsSet(ConfigurationFile) ? ConfigurationFile : unset
	SavedSnapshot := IsSet(_BootConfigSnapshot) ? _BootConfigSnapshot : unset
	SavedEntries := _ConfigBootOutdatedEntries
	Path := TestLongTemp() . "\metrics_save_answers.toml"
	try {
		_BootConfigSnapshot := { Source: "x" }
		_ConfigBootOutdatedEntries := Map(ConfigKey.METRICS . "`nenabled", true)
		ConfigurationFile := Path
		AssertEqual(1, _CS_OutdatedAlreadyReported({ Source: "x" }, Path, "enabled"),
			"the boot reported this very entry")
		ConfigurationFile := ""
		AssertEqual(0, _CS_OutdatedAlreadyReported({ Source: "x" }, "", "enabled"))
		ConfigurationFile := unset
		AssertEqual(0, _CS_OutdatedAlreadyReported({ Source: "x" }, Path, "enabled"))
	} finally {
		ConfigurationFile := IsSet(SavedFile) ? SavedFile : unset
		_BootConfigSnapshot := IsSet(SavedSnapshot) ? SavedSnapshot : unset
		_ConfigBootOutdatedEntries := SavedEntries
	}
}
Test("metrics reports: no selected file means nothing was reported yet", _MSA_NoSelectedFile)





; ========================
; ========================
; ======= 3/ Saves =======
; ========================
; ========================

; Runs Body with the writer ready on a private configuration.
_MSA_Ready(Body) {
	global _SaveFullConfigReady
	Saved := IsSet(_SaveFullConfigReady) ? _SaveFullConfigReady : unset
	_SaveFullConfigReady := true
	try _FLW_WithConfig(Body)
	finally _SaveFullConfigReady := IsSet(Saved) ? Saved : unset
}

_MSA_Row(Value) => [_ConfigSparseOperation(ConfigKey.METRICS, ConfigLeaf.ENABLED, Value)]

_MSA_SaveWrites() {
	global ConfigurationFile
	Departure := !ManifestDefaultFor(ConfigKey.METRICS_ENABLED)
	AssertEqual(true, CS_Save(_MSA_Row(Departure)), "a save needs no callback")
	AssertEqual(Departure, TOML_Read(ConfigurationFile, "metrics", "enabled", "missing"))
	AssertEqual(true, CS_SaveBuilt("the case", () => { updates: _MSA_Row(!Departure) }))
	AssertEqual("missing", TOML_Read(ConfigurationFile, "metrics", "enabled", "missing"),
		"the default value needs no stored override")
}
Test("metrics save: the change reaches the file", _MSA_Ready.Bind(_MSA_SaveWrites))

_MSA_RefusedSaveIsNamed() {
	Log := _TIOC_Logged(() => AssertFalse(CS_Save(_MSA_Row(true), , (*) => 0, (*) => 0)))
	AssertContains(Log, "Could not persist the metrics settings: ")
}
Test("metrics save: a refused save names the metrics settings",
	_MSA_Ready.Bind(_MSA_RefusedSaveIsNamed))

_MSA_NotReadyIsNamed() {
	global _SaveFullConfigReady
	_SaveFullConfigReady := false
	Log := _TIOC_Logged(() => AssertFalse(CS_Save([], "first", , (*) => 0)))
	AssertContains(Log, "Could not persist first: the full-config writer is not initialized.")
	Log := _TIOC_Logged(() => AssertFalse(CS_SaveBuilt("second", () => 0, , (*) => 0)))
	AssertContains(Log, "Could not persist second: the full-config writer is not initialized.")
}
Test("metrics save: a save before the boot ended says why", _MSA_Ready.Bind(_MSA_NotReadyIsNamed))

; Without rows, the whole configuration is saved; a save the driver only
; postponed is accepted, a failed one is not.
_MSA_FullSave() {
	global CONFIG_SAVE_OK, CONFIG_SAVE_DEFERRED, CONFIG_SAVE_FAILED
	Calls := 0
	for Outcome in [[CONFIG_SAVE_OK, 1], [CONFIG_SAVE_DEFERRED, 1], [CONFIG_SAVE_FAILED, 0]] {
		Status := Outcome[1]
		try {
			SaveFullConfig.DefineProp("Call", { Call: (Self) => (Calls += 1, Status) })
			Answer := CS_Save()
		} finally SaveFullConfig.DeleteProp("Call")
		AssertEqual(Outcome[2], Answer, "status " . Status)
	}
	AssertEqual(3, Calls)
}
Test("metrics save: a save without rows answers for the whole configuration",
	_MSA_Ready.Bind(_MSA_FullSave))
