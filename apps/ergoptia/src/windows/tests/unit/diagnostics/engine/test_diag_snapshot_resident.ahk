; tests/unit/diagnostics/engine/test_diag_snapshot_resident.ahk

; ==============================================================================
; MODULE: Resident Observation And Collected Value Tests (Windows)
; DESCRIPTION:
; What a diagnostic archive says about the managed AI server and the native
; queries: the listener is judged only when every part of its ownership holds,
; an outstanding cleanup is named instead of judged, and a failing native query
; marks its rows as failed. Then the values the boot line collects.
; ==============================================================================

#Requires AutoHotkey v2.0





; =====================================
; =====================================
; ======= 1/ Managed AI Server ========
; =====================================
; =====================================

; A bootstrap owner whose listener may be judged, with one part overridden.
_DSR_Flow(Changes := Map()) {
	global LLM_OLLAMA_BASE_URL
	Record := Map("target", Map(), "ready", true, "cancelled", false, "terminal", false, "process_receipt", 0)
	for Key, Value in Changes.Get("record", Map())
		Record[Key] := Value
	Owned := Changes.Get("owned", true)
	Runtime := {Record: Record, HasOwner: (*) => Owned}
	return {Port: Changes.Get("port", 0), Ready: Changes.Get("flow_ready", true), Cancelled: false,
		Runtime: Runtime, Endpoint: Changes.Get("endpoint", LLM_OLLAMA_BASE_URL)}
}

; Observes with Flow as the bootstrap owner and returns the receipt.
_DSR_Observe(Flow, Debt := 0) {
	global _LLM_ManagedBootstrap, _OllamaIdentityPendingHandles
	Saved := [_LLM_ManagedBootstrap, _OllamaIdentityPendingHandles]
	try {
		_LLM_ManagedBootstrap := Flow
		_OllamaIdentityPendingHandles := Map()
		loop Debt
			_OllamaIdentityPendingHandles[A_Index] := true
		return DiagSnapshot_ResidentObservations(_DSI_Contract())
	} finally {
		_LLM_ManagedBootstrap := Saved[1], _OllamaIdentityPendingHandles := Saved[2]
	}
}

_DSR_RefusedListener() {
	Row := _DSR_Observe(_DSR_Flow())["rows"][2]
	AssertEqual("FAIL", Row["status"], "a receipt that proves nothing refuses the listener")
	AssertEqual("native_readonly", Row["scope"])
	AssertEqual("native_managed_listener_identity_refused", Row["reason"])
	AssertEqual(0, Row["values"]["live_identity"])
	AssertEqual(1, Row["values"]["managed_owner_present"])
	AssertTrue(Row["duration_ms"] >= 0)
}
Test("diagnostic resident state: an owned ready listener is judged (diagnostics-resident)", _DSR_RefusedListener)

_DSR_Unjudged() {
	Cases := Map(
		"a bootstrap still being ported", Map("port", Map()),
		"a bootstrap that is not ready", Map("flow_ready", false),
		"no listener target", Map("record", Map("target", 0)),
		"a runtime not ready", Map("record", Map("ready", false)),
		"a cancelled runtime", Map("record", Map("cancelled", true)),
		"a terminal runtime", Map("record", Map("terminal", true)),
		"a runtime nobody owns", Map("owned", false),
		"another endpoint", Map("endpoint", "http://elsewhere.invalid"))
	for Label, Changes in Cases {
		Row := _DSR_Observe(_DSR_Flow(Changes))["rows"][2]
		AssertEqual("UNRUN", Row["status"], Label)
		AssertEqual("resident_owner_unavailable", Row["reason"], Label)
		AssertEqual(-1, Row["values"]["live_identity"], Label)
		AssertEqual(1, Row["values"]["managed_owner_present"], Label)
	}
}
Test("diagnostic resident state: a listener is judged only when every part of its ownership holds (diagnostics-resident)",
	_DSR_Unjudged)

_DSR_Debt() {
	Row := _DSR_Observe(_DSR_Flow(), 2)["rows"][2]
	AssertEqual("UNRUN", Row["status"])
	AssertEqual("native_identity_cleanup_pending", Row["reason"])
	AssertEqual(2, Row["values"]["identity_handle_debt"])
	AssertEqual(-1, Row["values"]["live_identity"])
}
Test("diagnostic resident state: an outstanding handle cleanup is named, not retired (diagnostics-resident)", _DSR_Debt)





; ===================================
; ===================================
; ======= 2/ Native Queries =========
; ===================================
; ===================================

_DSR_NativeFailure() {
	global _VendorDir, _LLM_NavEventOwnerStarted, _LLM_NavEventOwnerModule, _LLM_NavEventOwnerPort
	global _LLM_NavEventOwnerStarting, _LLM_NavEventOwnerStopping, _LLM_NavEventOwnerQuarantined
	global _LLM_NavEventOwnerStopPending, _LLM_NavEventOwnerStartRollbackPending, _LLM_NavEventOwnerStartCancelled
	global _LLM_NavEventOwnerLifecycleQuiesced, _LLM_NavEventOwnerShutdownFenced, _LLM_NavEventOwnerDrainActive
	Saved := [_VendorDir, _LLM_NavEventOwnerStarted, _LLM_NavEventOwnerModule, _LLM_NavEventOwnerPort,
		_LLM_NavEventOwnerStarting, _LLM_NavEventOwnerStopping, _LLM_NavEventOwnerQuarantined,
		_LLM_NavEventOwnerStopPending, _LLM_NavEventOwnerStartRollbackPending, _LLM_NavEventOwnerStartCancelled,
		_LLM_NavEventOwnerLifecycleQuiesced, _LLM_NavEventOwnerShutdownFenced, _LLM_NavEventOwnerDrainActive]
	try {
		; A started owner whose vendor folder cannot be named: the query raises.
		_VendorDir := Map(), _LLM_NavEventOwnerStarted := true, _LLM_NavEventOwnerPort := 0
		_LLM_NavEventOwnerModule := DllCall("Kernel32\GetModuleHandleW", "Str", "kernel32.dll", "Ptr")
		_LLM_NavEventOwnerStarting := false, _LLM_NavEventOwnerStopping := false, _LLM_NavEventOwnerQuarantined := false
		_LLM_NavEventOwnerStopPending := false, _LLM_NavEventOwnerStartRollbackPending := false
		_LLM_NavEventOwnerStartCancelled := false, _LLM_NavEventOwnerLifecycleQuiesced := false
		_LLM_NavEventOwnerShutdownFenced := false, _LLM_NavEventOwnerDrainActive := false
		Rows := _DSR_Observe(0)["rows"]
	} finally {
		_VendorDir := Saved[1], _LLM_NavEventOwnerStarted := Saved[2], _LLM_NavEventOwnerModule := Saved[3]
		_LLM_NavEventOwnerPort := Saved[4], _LLM_NavEventOwnerStarting := Saved[5]
		_LLM_NavEventOwnerStopping := Saved[6], _LLM_NavEventOwnerQuarantined := Saved[7]
		_LLM_NavEventOwnerStopPending := Saved[8], _LLM_NavEventOwnerStartRollbackPending := Saved[9]
		_LLM_NavEventOwnerStartCancelled := Saved[10], _LLM_NavEventOwnerLifecycleQuiesced := Saved[11]
		_LLM_NavEventOwnerShutdownFenced := Saved[12], _LLM_NavEventOwnerDrainActive := Saved[13]
	}
	AssertEqual("PASS", Rows[1]["status"], "the other observations stand")
	for Index in [3, 4] {
		AssertEqual("FAIL", Rows[Index]["status"], Index)
		AssertEqual("native_observation_error", Rows[Index]["reason"], Index)
		AssertEqual("native_observation_error", Rows[Index]["errors"][1]["reason"], Index)
	}
	Logged := ""
	for Entry in LoggerRingBufferSnapshot()
		Logged .= Entry . "`n"
	AssertContains(Logged, "Resident native state queries failed", "the failure is in the log")
}
Test("diagnostic resident state: a failing native query marks its rows as failed (diagnostics-resident)",
	_DSR_NativeFailure)





; ===================================
; ===================================
; ======= 3/ Collected Values =======
; ===================================
; ===================================

_DSR_CollectedValues() {
	global LOGGER_MIN_LEVEL, _DriverMutexHandle
	Values := DiagSnapshot_Collect(1)
	AssertEqual(Updater_CurrentVersion(), Values["version"])
	Hkl := KS_ResolveKeyboardLayout()
	AssertEqual(Hkl ? Format("0x{:08X}", Hkl & 0xFFFFFFFF) : "", Values["keyboard_layout"])
	AssertEqual(LOGGER_MIN_LEVEL, Values[ConfigLeaf.LOG_LEVEL])
	AssertEqual(MonitorGetCount(), Values["monitors"])
	AssertEqual(A_ScreenDPI, Values["dpi"])

	Had := IsSet(_DriverMutexHandle)
	Saved := Had ? _DriverMutexHandle : 0
	try {
		for Handle, Retained in Map(0, 0, 4, 1) {
			_DriverMutexHandle := Handle
			AssertEqual(Retained, DiagSnapshot_CollectionIdentity()["input_owner"]["mutex_handle_retained"], Handle)
		}
	} finally {
		if Had
			_DriverMutexHandle := Saved
		else
			_DriverMutexHandle := unset
	}
}
Test("diagnostic snapshot: the collected values are the running driver's own", _DSR_CollectedValues)

_DSR_NoRepository() {
	Root := _LEX_Folder("norepo")
	try AssertEqual("", DiagSnapshot_GitCommit(RTrim(Root, "\")), "a folder outside any repository has no commit")
	finally DirDelete(Root, true)
}
Test("diagnostic snapshot: a folder outside a repository has no commit", _DSR_NoRepository)
