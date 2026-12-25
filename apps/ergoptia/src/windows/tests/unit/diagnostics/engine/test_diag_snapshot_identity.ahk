; tests/unit/diagnostics/engine/test_diag_snapshot_identity.ahk

; ==============================================================================
; MODULE: Diagnostic Identity Tests (Windows)
; DESCRIPTION:
; The identity and resident state a diagnostic archive carries: a closed list of
; technical fields, and a failure that never carries its own text.
; ==============================================================================

#Requires AutoHotkey v2.0





; ===========================
; ===========================
; ======= 1/ Identity =======
; ===========================
; ===========================

_DSI_Identity() {
	Identity := DiagSnapshot_CollectionIdentity()
	Expected := ["architecture", "compiled", "evidence_origin", "input_owner", "receiver_title",
		"redaction_verified", "runtime", "source_sha", "version"]
	AssertEqual(Expected.Length, Identity.Count, "no field beyond the closed list")
	for Key in Expected
		AssertTrue(Identity.Has(Key), Key)
	AssertEqual(0, Identity["compiled"])
	AssertEqual("resident_driver", Identity["evidence_origin"])
	AssertEqual(true, Identity["redaction_verified"])
	AssertEqual(Updater_CurrentVersion(), Identity["version"])
	AssertEqual(A_PtrSize == 8 ? "x64" : "x86", Identity["architecture"])
	AssertEqual(A_AhkVersion, Identity["runtime"])
	AssertEqual(t("healthcheck.collection.start"), Identity["receiver_title"])
	Sha := DiagSnapshot_GitCommit(A_ScriptDir, true)
	AssertEqual(Sha == "" ? "unknown" : Sha, Identity["source_sha"], "the whole commit id, or unknown")
	Owner := Identity["input_owner"]
	Keys := ["created_filetime", "dispatcher_started", "mutex", "mutex_handle_retained", "native_quarantined",
		"native_started", "pid"]
	AssertEqual(Keys.Length, Owner.Count)
	for Key in Keys
		AssertTrue(Owner.Has(Key), Key)
	AssertEqual(DllCall("Kernel32\GetCurrentProcessId", "UInt"), Owner["pid"] + 0)
}
Test("diagnostic identity: the archive carries technical fields only (diagnostics-identity)", _DSI_Identity)

_DSI_Unredactable() {
	global BUNDLE_COMMIT, _SharedDir
	Saved := _SharedDir
	Root := _LEX_Folder("identity")
	try {
		DirCreate(Root . "diagnostics\data")
		Rules := JsonParse(FileRead(Saved . "\diagnostics\data\redaction.json", "UTF-8"))
		AssertTrue(Rules.Has("secret_keys"))
		Text := FileRead(Saved . "\diagnostics\data\redaction.json", "UTF-8")
		; A rule set that rewrites the architecture: the field can no longer be
		; shown as it is, so no identity may be issued at all.
		Prefix := A_PtrSize == 8 ? "x6" : "x8"
		Text := StrReplace(Text, '"token_prefixes": [',
			'"token_prefixes": [ { "prefix": "' . Prefix . '", "charset": "alnum", "min_length": 1 },')
		FileAppend(Text, Root . "diagnostics\data\redaction.json", "UTF-8-RAW")
		_SharedDir := RTrim(Root, "\")
		Message := ""
		try DiagSnapshot_CollectionIdentity()
		catch as Err
			Message := Err.Message
		AssertEqual("Diagnostic technical identity failed redaction admission.", Message)
	} finally {
		_SharedDir := Saved
		DirDelete(Root, true)
	}
}
Test("diagnostic identity: a field redaction would change refuses the whole identity (diagnostics-identity)",
	_DSI_Unredactable)





; ========================================
; ========================================
; ======= 2/ Resident Observations =======
; ========================================
; ========================================

_DSI_Contract() {
	Fields := Map()
	for Id in ["hotstrings", "ai", "capture_replay", "fifo"]
		Fields[Id] := [Id . "_probe"]
	Fields["hotstrings"] := ["registry_generation"]
	Fields["ai"] := ["managed_owner_present", "live_identity", "identity_handle_debt"]
	return Map("resident_observation_fields", Fields, "resident_observation_preconditions", ["only_one"],
		"resident_observation_schema_version", 41)
}

; Runs Body with the resident globals an observation reads set and restored.
_DSI_WithFlow(Flow, Body) {
	global _LLM_ManagedBootstrap, _OllamaIdentityPendingHandles, HSE_RegistryGeneration, HSE_RuntimeDecisionGeneration
	global HSE_RegistryTransitionDepth, HSE_Suppressed, _PrefixContentGeneration, _PrefixWatcherSuppressed
	Saved := [_LLM_ManagedBootstrap, _OllamaIdentityPendingHandles, HSE_RegistryGeneration,
		HSE_RuntimeDecisionGeneration, HSE_RegistryTransitionDepth, HSE_Suppressed, _PrefixContentGeneration,
		_PrefixWatcherSuppressed]
	try {
		_LLM_ManagedBootstrap := Flow, _OllamaIdentityPendingHandles := Map()
		HSE_RegistryGeneration := 11, HSE_RuntimeDecisionGeneration := 12, HSE_RegistryTransitionDepth := 13
		HSE_Suppressed := 14, _PrefixContentGeneration := 15, _PrefixWatcherSuppressed := 16
		Body.Call(DiagSnapshot_ResidentObservations(_DSI_Contract()))
	} finally {
		_LLM_ManagedBootstrap := Saved[1], _OllamaIdentityPendingHandles := Saved[2]
		HSE_RegistryGeneration := Saved[3], HSE_RuntimeDecisionGeneration := Saved[4]
		HSE_RegistryTransitionDepth := Saved[5], HSE_Suppressed := Saved[6]
		_PrefixContentGeneration := Saved[7], _PrefixWatcherSuppressed := Saved[8]
	}
}

_DSI_GenerationsBody(Receipt) {
	AssertEqual(41, Receipt["schema_version"])
	Rows := Receipt["rows"]
	for Index, Id in ["hotstrings", "ai", "capture_replay", "fifo"]
		AssertEqual(Id, Rows[Index]["id"])
	AssertEqual("PASS", Rows[1]["status"])
	AssertEqual("resident_generations_observed", Rows[1]["reason"])
	for Key, Value in Map("registry_generation", 11, "runtime_generation", 12, "transition_depth", 13,
			"suppression_depth", 14, "prefix_generation", 15, "prefix_suppression_depth", 16)
		AssertEqual(Value, Rows[1]["values"][Key], Key)
	AssertEqual(0, Rows[2]["values"]["managed_owner_present"])
	AssertEqual(0, Rows[2]["values"]["identity_handle_debt"])
	AssertEqual(-1, Rows[2]["values"]["live_identity"])
	AssertEqual("only_one", Rows[4]["preconditions"][1])
}
Test("diagnostic identity: the resident generations are read as they are (diagnostics-resident)", _DSI_WithFlow.Bind(0, _DSI_GenerationsBody))

_DSI_FailureBody(Receipt) {
	Row := Receipt["rows"][2]
	AssertEqual("FAIL", Row["status"])
	AssertEqual("resident_observation_error", Row["reason"])
	AssertEqual(1, Row["errors"].Length)
	AssertEqual(1, Row["errors"][1].Count, "a closed reason and nothing else")
	AssertEqual("resident_observation_error", Row["errors"][1]["reason"])
	AssertEqual(1, Row["values"]["managed_owner_present"])
	AssertEqual("PASS", Receipt["rows"][1]["status"])
}
Test("diagnostic identity: a failed observation carries no error text (diagnostics-resident)", _DSI_WithFlow.Bind({}, _DSI_FailureBody))
