; tests/unit/ai/ui_mutation/profile_kill/test_profkill_source.ahk

; ==============================================================================
; MODULE: AI Window Mutation Tests: profile source faults
; DESCRIPTION:
; The configuration receipt of the profile dialogs under read faults, deleted
; rows, a state that moves during a check, and the native writer arguments.
; ==============================================================================

#Requires AutoHotkey v2.0






; ====================================
; ====================================
; ======= 1/ Capture and claim =======
; ====================================
; ====================================

_PKS_UnsetGlobals() {
	global _LLM_Menu, Features, ConfigurationFile
	SavedPath := ConfigurationFile, SavedMenu := _LLM_Menu, SavedFeatures := Features
	try {
		ConfigurationFile := unset
		AssertEqual(0, _LLM_Menu_CaptureProfileSource(), "no configuration path yet")
		ConfigurationFile := SavedPath
		_LLM_Menu := unset
		AssertEqual(0, _LLM_Menu_CaptureProfileSource(), "no menu state yet")
		_LLM_Menu := SavedMenu
		Features := unset
		AssertEqual(0, _LLM_Menu_CaptureProfileSource(), "no features yet")
	} finally {
		ConfigurationFile := SavedPath, _LLM_Menu := SavedMenu, Features := SavedFeatures
	}
}
Test("profkill source: capture refuses state that does not exist yet", _PRF_World.Bind(_PKS_UnsetGlobals))

_PKS_NoEntries() {
	global _LLM_Menu
	Source := _PRF_Capture()
	Saved := _LLM_Menu.Has("api_entries") ? _LLM_Menu["api_entries"] : unset
	try {
		if _LLM_Menu.Has("api_entries")
			_LLM_Menu.Delete("api_entries")
		Claim := Source.Clone()
		AssertTrue(_LLM_Menu_ProfileClaimSnapshot(Claim))
		AssertTrue(Claim["menu_snapshot"]["api_entries"] is Array)
		AssertEqual(0, Claim["menu_snapshot"]["api_entries"].Length, "no entries snapshot as none")
		_LLM_Menu["api_entries"] := [Map("Id", "first"), Map("Id", "second")]
		AssertTrue(_LLM_Menu_ProfileClaimSnapshot(Claim))
		AssertEqual(2, Claim["menu_snapshot"]["api_entries"].Length, "the entries are frozen")
		AssertTrue(Claim["menu_snapshot"]["api_entries"] != _LLM_Menu["api_entries"])
	} finally {
		if IsSet(Saved)
			_LLM_Menu["api_entries"] := Saved
		else if _LLM_Menu.Has("api_entries")
			_LLM_Menu.Delete("api_entries")
	}
}
Test("profkill source: a menu without entries snapshots an empty list", _PRF_World.Bind(_PKS_NoEntries))

_PKS_CompareFault() {
	Source := _PRF_Capture()
	_PRF_Stub(ManifestValuesEqual, (*) => _PRF_Raise("comparison failed"))
	AssertFalse(_LLM_Menu_ProfileSourceBound(Source), "an unprovable state is not bound")
	AssertEqual(0, A_IsCritical)
}
Test("profkill source: a failing comparison unbinds the receipt", _PRF_World.Bind(_PKS_CompareFault))





; =============================
; =============================
; ======= 2/ Projection =======
; =============================
; =============================

_PKS_ProjectionMessages() {
	global _LLM_Menu, Features
	Missing := "", Refused := ""
	try _LLM_Menu_ProfileProjectionUpdates(Map(), _LLM_Menu)
	catch Error as Failure
		Missing := Failure.Message
	AssertEqual("The LLM profile source requires its persisted feature state.", Missing)
	_PRF_Stub(_LLM_Menu_SyncToFeatures, (*) => false)
	try _LLM_Menu_ProfileProjectionUpdates(Features, _LLM_Menu)
	catch Error as Failure
		Refused := Failure.Message
	AssertEqual("The LLM profile source cannot project an incomplete menu state.", Refused)
}
Test("profkill source: each projection refusal names its cause", _PRF_World.Bind(_PKS_ProjectionMessages))

_PKS_ProjectionPipeline() {
	global _LLM_Menu, Features
	Seen := []
	_PRF_Stub(_ConfigSparseUpdates, (Rows) => (Seen.Push(["sparse", Rows.Length]), "sparsed"))
	_PRF_Stub(_ConfigLastRowWins, (Rows) => (Seen.Push(["last", Rows]), "deduplicated"))
	_PRF_Stub(_ConfigKeepOutdatedEntries, (Rows) => (Seen.Push(["outdated", Rows]), "kept"))
	AssertEqual("kept", _LLM_Menu_ProfileProjectionUpdates(Features, _LLM_Menu))
	AssertEqual(3, Seen.Length)
	AssertTrue(Seen[1][2] > 10, "every collected row enters the sparse filter")
	AssertEqual("sparsed", Seen[2][2])
	AssertEqual("deduplicated", Seen[3][2])
}
Test("profkill source: the projection is filtered as the full save filters it", _PRF_World.Bind(_PKS_ProjectionPipeline))

; A sparse projection deletes every leaf left at its default.
_PKS_DeletedRow() {
	global _LLM_Menu, Features
	Source := _PRF_Capture()
	Checked := 0
	for Update in _ConfigPrepareTypedUpdates(_LLM_Menu_ProfileProjectionUpdates(Features, _LLM_Menu)) {
		if !(Update.HasOwnProp("Delete") && Update.Delete == 1)
			continue
		if Update.Section != "llm.display" || Update.Key != "show_info_bar"
			continue
		Default := ManifestDefaultFor("llm.display.show_info_bar") ? 1 : 0
		AssertTrue(_LLM_Menu_ProfileSourceProjectionMatches(
			_PRF_Edited(Source, "llm.display", "show_info_bar", TOML_Bool(Default))), "a written default still matches")
		AssertFalse(_LLM_Menu_ProfileSourceProjectionMatches(
			_PRF_Edited(Source, "llm.display", "show_info_bar", TOML_Bool(!Default))),
			"the file holds a value the live state would delete")
		Checked += 1
	}
	AssertEqual(1, Checked, "the fixture leaves show_info_bar at its default")
}
Test("profkill source: a leaf at its default matches only the default", _PRF_World.Bind(_PKS_DeletedRow))

_PKS_MovedWhileMatching() {
	global _LLM_Menu
	Source := _PRF_Capture()
	Saved := _LLM_Menu["profile_id"]
	_PRF_Stub(_LLM_Menu_ProfileProjectionValueMatches, (*) => (_LLM_Menu["profile_id"] := "u2", true))
	try AssertFalse(_LLM_Menu_ProfileSourceProjectionMatches(Source), "the state moved during the comparison")
	finally _LLM_Menu["profile_id"] := Saved
}
Test("profkill source: the receipt is rechecked after the comparison", _PRF_World.Bind(_PKS_MovedWhileMatching))





; =========================
; =========================
; ======= 3/ Writer =======
; =========================
; =========================

_PKS_WriterRows() {
	global ConfigurationFile
	Source := _PRF_Capture()
	Seen := [], Answer := [0]
	_PRF_Stub(TOML_ConfigBatchWrite, (Args*) => (Seen.Push(Args), Answer[1]))
	for Bad in [{Section: "", Key: "llm", Value: 1}, {Section: "LLM.profiles", Key: "active", Value: "u2"}]
		AssertFalse(_LLM_Menu_WriteProfileSource(Source, ConfigurationFile, [Bad]), "[" . Bad.Section . "]")
	AssertEqual(0, Seen.Length, "a foreign row reaches no writer")
	Rows := [{Section: "llm.profiles", Key: "active", Value: "u2"}]
	for Refused in [0, "1", 2] {
		Answer[1] := Refused
		AssertEqual(Refused, _LLM_Menu_WriteProfileSource(Source, ConfigurationFile, Rows))
		AssertFalse(Source.Has("native_ack"), "only an exact 1 acknowledges")
	}
	AssertEqual(ConfigurationFile, Seen[1][1])
	AssertTrue(Seen[1][2] == Rows)
	AssertEqual(0, Seen[1][3].Length)
	AssertTrue(Seen[1][4].Call() ? true : false, "the writer rechecks this receipt")
	AssertEqual(Source["content"], Seen[1][5])
	AssertEqual(Source["present"], Seen[1][6])
	Answer[1] := 1
	_LLM_Menu_WriteProfileSource(Source, ConfigurationFile, Rows)
	AssertEqual(1, Source["native_ack"])
	Writes := Seen.Length
	AssertEqual(1, _LLM_Menu_WriteProfileSource(Source, ConfigurationFile,
		[{Section: "llm", Key: "enabled", Value: true}]), "a key directly under llm is the profile's own")
	AssertEqual(Writes + 1, Seen.Length)
}
Test("profkill source: the writer replaces only the captured image and records its ack", _PRF_World.Bind(_PKS_WriterRows))
