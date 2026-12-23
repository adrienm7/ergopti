; tests/unit/diagnostics/adapters/crash_report/test_worker_transport.ahk

; ==============================================================================
; MODULE: Crash Report Worker Transport Tests
; DESCRIPTION:
; Exercises the production crash-report handoff with a payload larger than the
; cmd.exe command-line ceiling and verifies that the isolated worker preserves
; the canonical report schema. This prevents a child process from existing only
; on paper while the actual crash snapshot never reaches it.
; ==============================================================================

#Requires AutoHotkey v2.0
#Include ../../../../support/crash_worker_fixture.ahk
#Include ../../../../support/crash_worker_task_double.ahk





; ================================================
; ================================================
; ======= 1/ Transport Integration Helpers =======
; ================================================
; ================================================

; Ceiling of every wait for a spawned PowerShell crash worker. The waits
; return as soon as the worker reports, so the ceiling only costs time on a
; genuine failure; a loaded CI runner once took over 10 s to finish the
; large-snapshot worker whose run is otherwise well under a second.
global _CRWT_TIMEOUT_MS := TEST_NATIVE_SETTLE_TIMEOUT_MS
global _CRWT_FallbackSpawnState := 0
global _CRWT_PrimaryExitSpawnState := 0
global _CRWT_ShutdownSpawnState := 0
global _CRWT_ReentrantSpawnState := 0

_CRWT_WaitUntil(Predicate, TimeoutMs := TEST_NATIVE_SETTLE_TIMEOUT_MS) {
	StartedTick := A_TickCount
	while !Predicate.Call() {
		if TickExpired(StartedTick, TimeoutMs)
			return false
		Sleep(20)
	}
	return true
}

_CRWT_FirstJson(Path) {
	Loop Files Path . "\*.json", "F"
		return A_LoopFileFullPath
	return ""
}

_CRWT_RequiredKeys() {
	return [
		"version", "driver", "timestamp", "error_type", "error_msg",
		"error_extra", "error_what", "error_file", "error_line", "stack_trace",
		"os_version", "os_build", "os_arch", "hs_version", "ahk_bitness", "commit_source",
		"cpu_name", "cpu_cores", "ram_total_gb", "ram_free_gb",
		"screen_res", "dpi", "dpi_scale", "locale", "script_dir",
		"git_hash", "uptime_sec", "active_title",
		"active_app", "stuck_modifiers", "adapters_ok",
		"adapters_failed", "session_warnings", "session_errors",
		"keystats_initialized", "config_dir", "log_tail"
	]
}

; Both worker scripts write the shared document: its file name, its LF layout and
; the shared fields first, in the shared order (crash-report-shared-document).
_CRWT_AssertSharedDocument(Artifact, Raw) {
	SplitPath(Artifact, &Name)
	Assert(_CrashReport_ParseName(Name) is Map, "the worker's report name is the shared one: " . Name)
	AssertEqual(1, InStr(Raw, '{`n  "version": '), "the worker's report opens with the shared first field")
	AssertEqual(0, InStr(Raw, "`r"), "the worker's report is LF")
	Position := 0
	for _, Field in CRASH_REPORT_FIELDS {
		Next := InStr(Raw, '`n  "' . Field[1] . '": ')
		Assert(Next > Position, "the worker keeps the shared order at " . Field[1])
		Position := Next
	}
}

; Full detail stays on this machine. A crash report is the first thing read
; when a crash is triaged, and one whose error, stack, log and window context
; were replaced by markers could not be triaged at all. It never leaves the
; machine by itself: whatever is copied, saved for GitHub or sent is redacted
; at that boundary, by Redact_Apply in the error and diagnostics windows
; (crash-full-detail-local).
_CRWT_FullDetailStaysLocal() {
	Canary := "AuditCanary-full-detail"
	Detail := [
		"error_msg", "error_extra", "error_what", "error_file", "stack_trace",
		"script_dir", "active_title", "active_app",
		"config_dir", "log_tail"
	]
	Report := Map()
	for _, Key in _CRWT_RequiredKeys()
		Report[Key] := "safe"
	for _, Key in Detail
		Report[Key] := "prefix " . Canary . " " . Key

	Parsed := JsonParse(_CrashReport_ToJson(Report))
	for _, Key in Detail
		AssertEqual("prefix " . Canary . " " . Key, Parsed.Get(Key, ""),
			"the local crash report keeps " . Key . " whole")
	for _, Key in _CRWT_RequiredKeys()
		AssertTrue(Parsed.Has(Key), "the canonical field is kept: " . Key)
}

Test("crash report: the local report keeps the error, the stack and the log whole "
	. "(crash-full-detail-local)",
	_CRWT_FullDetailStaysLocal)

; A 32-bit FNV fold of the account name is reversed by hashing a list of common
; names, so it identified the user as surely as the name itself. Nothing about
; the account is collected: the shared redactor removes the name wherever it
; appears in text that leaves the machine (no-account-hash).
_CRWT_NoAccountNameHash() {
	Fields := _CrashReport_CanonicalFields()
	AssertTrue(Fields.Length > 20, "the canonical schema must be listed")
	for _, Key in Fields
		AssertFalse(InStr(Key, "user"), "the crash report must not carry " . Key)
	Snapshot := _CrashReport_CheapSnapshot(Error("no-account-hash"))
	AssertTrue(Snapshot.Count > 20, "the cheap snapshot must be built")
	for Key in Snapshot
		AssertFalse(InStr(Key, "user"), "the cheap crash snapshot must not carry " . Key)
}

Test("crash report: nothing is derived from the account name (no-account-hash)",
	_CRWT_NoAccountNameHash)

_CRWT_RecordDone(State, ExitCode, Stdout, Stderr) {
	State["called"] := true
	State["tick"] := A_TickCount
	State["exit_code"] := ExitCode
	State["stdout"] := Stdout
	State["stderr"] := Stderr
}

_CRWT_StartAndWait(Snapshot, Fixture, Options := 0, SpawnFn := 0, WaitFn := _CRWT_WaitUntil, WorkerPath?) {
	global _VendorDir, _CRWT_TIMEOUT_MS
	if !(Fixture is _CRWF_Fixture)
		throw TypeError("Crash worker wait requires an explicit fixture owner")
	State := Map("called", false, "tick", 0, "exit_code", -1, "stdout", "", "stderr", "")
	Done := _CRWT_RecordDone.Bind(State)
	ResolvedOptions := Options is Map ? Options : Map()
	ResolvedSpawn := IsObject(SpawnFn) ? SpawnFn : _CrashReportWorkerSpawnOwned
	ResolvedWorker := IsSet(WorkerPath) ? WorkerPath : _VendorDir . "\ergopti_crash_worker.ps1"
	Owner := Fixture.Start(_CrashReport_ToWorkerJson(Snapshot), Done,
		ResolvedSpawn, ResolvedWorker, ResolvedOptions)
	Assert(IsObject(Owner), "the crash worker must publish an exact retained owner")
	Assert(WaitFn.Call(() => State["called"], _CRWT_TIMEOUT_MS),
		"the isolated crash worker must finish within the integration deadline")
	AssertEqual(0, State["exit_code"], "the isolated crash worker must exit successfully: " . State["stderr"])
	Assert(RegExMatch(State["stdout"], "m)^OK:(.+)$", &Match),
		"the isolated crash worker must return its exact artifact path")
	Artifact := Trim(Match[1])
	Assert(FileExist(Artifact), "the isolated crash worker artifact must exist")
	return Map("state", State, "owner", Owner, "artifact", Artifact,
		"report", JsonParse(FileRead(Artifact, "UTF-8")))
}

_CRWT_FallbackSpawn(Executable, Args, Done) {
	global _CRWT_FallbackSpawnState
	_CRWT_FallbackSpawnState["calls"] += 1
	if _CRWT_FallbackSpawnState["calls"] = 1 {
		return {
			start: (*) => false,
			terminate: (*) => true
		}
	}
	return _CrashReportWorkerSpawnOwned(Executable, Args, Done)
}

_CRWT_PrimaryExitSpawn(Executable, Args, Done) {
	global _CRWT_PrimaryExitSpawnState
	_CRWT_PrimaryExitSpawnState["calls"] += 1
	if _CRWT_PrimaryExitSpawnState["calls"] = 1 {
		_CRWT_PrimaryExitSpawnState["primary_done"] := Done
		return _CRWT_TaskDouble(Done, (*) => true)
	}
	return _CrashReportWorkerSpawnOwned(Executable, Args, Done)
}

_CRWT_ShutdownTerminate(State, *) {
	State["terminate_calls"] += 1
	return State["terminate_result"]
}

_CRWT_ReentrantShutdownSpawn(Executable, Args, Done) {
	global _CrashReportWorkerOwners, _CRWT_ReentrantSpawnState
	for _, Owner in _CrashReportWorkerOwners {
		_CRWT_ReentrantSpawnState["mapping"] := Owner["mapping"]
		break
	}
	_CRWT_ReentrantSpawnState["stop_result"] := CrashReportWorker_StopAll()
	return _CRWT_TaskDouble(Done, _CRWT_ShutdownTerminate.Bind(_CRWT_ReentrantSpawnState))
}

_CRWT_ShutdownSpawn(Executable, Args, Done) {
	global _CRWT_ShutdownSpawnState
	return _CRWT_TaskDouble(Done, _CRWT_ShutdownTerminate.Bind(_CRWT_ShutdownSpawnState))
}





; =====================================================
; =====================================================
; ======= 2/ Large Snapshot Reaches Real Worker =======
; =====================================================
; =====================================================

_CRWT_LargeSnapshotCrossesProcessBoundary(Options := 0) {
	global _ConfigDir, LOGGER_RING_BUFFER, LOGGER_RING_CURSOR

	OldConfigDir := _ConfigDir
	OldRing := LOGGER_RING_BUFFER
	OldCursor := LOGGER_RING_CURSOR
	Canary := "AuditCanary-AHK-008-worker-PII"
	Scope := _CRWF_Fixture(Canary)
	TestDir := Scope.Directory
	Failure := 0

	try {
		_ConfigDir := TestDir . "\"
		LOGGER_RING_BUFFER := []
		Loop 200
			LOGGER_RING_BUFFER.Push(Canary . "_log_" . A_Index)
		LOGGER_RING_CURSOR := LOGGER_RING_BUFFER.Length

		Snapshot := _CrashReport_CheapSnapshot(Error(Canary . " error"))
		SafeLargeField := "FIRST_SAFE_TRANSPORT_SENTINEL"
		Loop 200
			SafeLargeField .= "_adapter_" . Format("{:0120}", A_Index)
		SafeLargeField .= "_LAST_SAFE_TRANSPORT_SENTINEL"
		Snapshot["adapters_ok"] := SafeLargeField
		Payload := _CrashReport_ToWorkerJson(Snapshot)
		Assert(StrPut(Payload, "UTF-8") - 1 > 8191,
			"the worker regression must still cross the cmd.exe payload ceiling")

		Result := _CRWT_StartAndWait(Snapshot, Scope, Options)
		Raw := FileRead(Result["artifact"], "UTF-8")
		_CRWT_AssertSharedDocument(Result["artifact"], Raw)
		AssertContains(Raw, "FIRST_SAFE_TRANSPORT_SENTINEL")
		AssertContains(Raw, "LAST_SAFE_TRANSPORT_SENTINEL")
		; Full detail stays on this machine (crash-full-detail-local); only the
		; transport paths, which are not report fields, are dropped
		AssertContains(Raw, Canary . " error", "the isolated worker keeps the error whole")
		AssertContains(Raw, Canary . "_log_200", "the isolated worker keeps the log tail whole")

		Report := JsonParse(Raw)
		AssertFalse(Report.Has("_transport_script_dir") || Report.Has("_transport_config_dir"),
			"the isolated worker drops the transport paths")
		Required := _CRWT_RequiredKeys()
		; 36 since username_hash left the schema: nothing is derived from the
		; account name (no-account-hash)
		Assert(Required.Length >= 36, "the schema oracle must retain the established crash-report field floor")
		for _, Key in Required
			Assert(Report.Has(Key), "isolated crash report missing canonical field: " . Key)
		if Options is Map && Options.Get("faults", "") != "" {
			Errors := _CrashReport_JoinArr(Report["enrichment_errors"])
			for Fault in StrSplit(Options["faults"], ",")
				AssertContains(Errors, Fault . ":", "the injected enrichment failure must be reported")
		}
		if Options is Map && Options.Has("primary_budget_ms") {
			AssertEqual(2, Scope.Tasks.Count, "one retired primary and one minimal writer must own this report")
			AssertEqual("fallback", Result["owner"]["phase"])
			AssertTrue(Result["owner"]["mapping"]["closed"])
			AssertContains(_CrashReport_JoinArr(Report["enrichment_errors"]),
				"primary worker deadline exceeded", "the report must explain its missing enrichment")
		}
	} catch as Err {
		Failure := Err
		throw Err
	} finally {
		_ConfigDir := OldConfigDir
		LOGGER_RING_BUFFER := OldRing
		LOGGER_RING_CURSOR := OldCursor
		Scope.Finish(Failure)
	}
}

Test("error-net: large snapshot crosses the isolated worker with canonical schema (ahk-005-crash-worker-transport)",
	_CRWT_LargeSnapshotCrossesProcessBoundary)
Test("error-net: large snapshot survives independent CIM faults (crash-large-cim-faults)",
	_CRWT_LargeSnapshotCrossesProcessBoundary.Bind(Map("faults", "os,cpu")))
Test("error-net: large snapshot survives the native primary deadline (crash-large-primary-deadline)",
	_CRWT_LargeSnapshotCrossesProcessBoundary.Bind(Map("delay_ms", 2000, "primary_budget_ms", 50)))





; ==========================================================
; ==========================================================
; ======= 3/ Isolation, Degradation, and Teardown ==========
; ==========================================================
; ==========================================================

_CRWT_DelayedWorkerDoesNotBlockParent() {
	global _ConfigDir, _VendorDir, _CRWT_TIMEOUT_MS
	OldConfigDir := _ConfigDir
	Scope := _CRWF_Fixture("delay")
	TestDir := Scope.Directory
	Failure := 0
	try {
		_ConfigDir := TestDir . "\"
		Snapshot := _CrashReport_CheapSnapshot(Error("delayed worker"))
		State := Map("called", false, "tick", 0, "exit_code", -1, "stdout", "", "stderr", "")
		Done := _CRWT_RecordDone.Bind(State)
		Owner := Scope.Start(_CrashReport_ToWorkerJson(Snapshot), Done,
			_CrashReportWorkerSpawnOwned, _VendorDir . "\ergopti_crash_worker.ps1", Map("delay_ms", 500))
		Assert(IsObject(Owner), "the delayed crash worker must start")
		SecondCallbackTick := A_TickCount
		Assert(!State["called"], "a second parent callback must run before the delayed worker completes")
		Assert(_CRWT_WaitUntil(() => State["called"], _CRWT_TIMEOUT_MS), "the delayed worker must eventually complete")
		Assert(SecondCallbackTick <= State["tick"], "the parent callback must precede the worker terminal callback")
		AssertEqual(0, State["exit_code"], "the delayed worker must still exit successfully")
	} catch as Err {
		Failure := Err
		throw Err
	} finally {
		_ConfigDir := OldConfigDir
		Scope.Finish(Failure)
	}
}

_CRWT_CimObservation() {
	return Map("spawn_calls", 0, "completion_calls", 0,
		"exit_code", "unobserved", "stdout_utf8_bytes", "unobserved", "stderr_utf8_bytes", "unobserved")
}

_CRWT_CimCompletion(Observation, Done, ExitCode, Stdout, Stderr) {
	Observation["completion_calls"] += 1
	if Observation["completion_calls"] = 1 {
		if ExitCode is Integer
			Observation["exit_code"] := ExitCode
		if Stdout is String
			Observation["stdout_utf8_bytes"] := StrPut(Stdout, "UTF-8") - 1
		if Stderr is String
			Observation["stderr_utf8_bytes"] := StrPut(Stderr, "UTF-8") - 1
	}
	; Forward the exact receipt to its original owner after retaining closed facts.
	return Done.Call(ExitCode, Stdout, Stderr)
}

_CRWT_CimDiagnosticSpawn(Observation, Executable, Args, Done) {
	Observation["spawn_calls"] += 1
	Callback := Observation["spawn_calls"] = 1
		? _CRWT_CimCompletion.Bind(Observation, Done) : Done
	return _CrashReportWorkerSpawnOwned(Executable, Args, Callback)
}

_CRWT_CimInteger(Value) {
	return Value is Integer ? String(Value) : "unobserved"
}

_CRWT_CimDiagnostic(Observation, Result, Fault, TasksCreated) {
	if !(Fault is String) || (StrCompare(Fault, "os", true) != 0 && StrCompare(Fault, "cpu", true) != 0)
		throw ValueError("Crash CIM diagnostic fault must be an owned selector")
	Owner := Result["owner"]
	Errors := Result["report"].Get("enrichment_errors", [])
	DeadlineMarker := false
	if Errors is Array {
		for _, Entry in Errors {
			if Entry is String && StrCompare(Entry, "primary worker deadline exceeded", true) = 0
				DeadlineMarker := true
		}
	}
	return "fault=" . Fault
		. "; primary_completion_calls=" . _CRWT_CimInteger(Observation.Get("completion_calls", "unobserved"))
		. "; primary_exit=" . _CRWT_CimInteger(Observation.Get("exit_code", "unobserved"))
		. "; primary_stdout_utf8_bytes=" . _CRWT_CimInteger(Observation.Get("stdout_utf8_bytes", "unobserved"))
		. "; primary_stderr_utf8_bytes=" . _CRWT_CimInteger(Observation.Get("stderr_utf8_bytes", "unobserved"))
		. "; deadline_expired=" . _CRWT_CimInteger(Owner.Get("deadline_expired", "unobserved"))
		. "; deadline_marker=" . String(DeadlineMarker)
		. "; owner_attempt=" . _CRWT_CimInteger(Owner.Get("attempt", "unobserved"))
		. "; spawn_calls=" . _CRWT_CimInteger(Observation.Get("spawn_calls", "unobserved"))
		. "; tasks_created=" . _CRWT_CimInteger(TasksCreated)
}

_CRWT_IndependentEnrichmentFaultsStillWrite() {
	global _ConfigDir
	OldConfigDir := _ConfigDir
	Scope := _CRWF_Fixture("faults")
	TestDir := Scope.Directory
	Failure := 0
	try {
		_ConfigDir := TestDir . "\"
		for _, Fault in ["os", "cpu"] {
			Snapshot := _CrashReport_CheapSnapshot(Error("fault " . Fault))
			for Key in ["cpu_name", "cpu_cores", "os_build", "ram_total_gb", "ram_free_gb"]
				Snapshot[Key] := "UNENRICHED"
			BeforeTasks := Scope.Tasks.Count
			Observation := _CRWT_CimObservation()
			Spawn := _CRWT_CimDiagnosticSpawn.Bind(Observation)
			Result := _CRWT_StartAndWait(Snapshot, Scope, Map("faults", Fault . ",git"),
				Spawn, _CRWT_WaitUntil, A_ScriptDir . "\support\crash_cim_boundary.ps1")
			Diagnostic := _CRWT_CimDiagnostic(Observation, Result, Fault, Scope.Tasks.Count - BeforeTasks)
			AssertEqual(A_Is64bitOS ? "64 bits" : "32 bits", Result["report"]["os_arch"],
				"OS architecture must ignore the worker process environment")
			AssertEqual(Snapshot["ahk_bitness"], Result["report"]["ahk_bitness"],
				"process bitness remains a separate snapshot field")
			AssertEqual("primary", Result["owner"]["phase"],
				"a fallback cannot prove that independent enrichment continued; " . Diagnostic)
			AssertEqual(BeforeTasks + 1, Scope.Tasks.Count, "each case must run one primary worker")
			AssertTrue(Result["owner"]["mapping"]["closed"], "the snapshot mapping must be released")
			for _, Key in _CRWT_RequiredKeys()
				Assert(Result["report"].Has(Key), "fault '" . Fault . "' must preserve canonical field: " . Key)
			Assert(Result["report"].Has("enrichment_errors"),
				"each degraded enrichment must identify its failure in the artifact")
			Errors := _CrashReport_JoinArr(Result["report"]["enrichment_errors"])
			Assert(InStr(Errors, Fault . ":") > 0,
				"the artifact must name the independently failed enrichment: " . Fault
				. "; observed enrichment errors: " . Errors)
			Healthy := Fault = "os"
				? Map("cpu_name", "CIM_SENTINEL_CPU", "cpu_cores", "20")
				: Map("os_build", "99001", "ram_total_gb", "32", "ram_free_gb", "12")
			for Key, Expected in Healthy
				AssertEqual(Expected, Result["report"][Key],
					"the healthy CIM sibling must enrich " . Key . " despite " . Fault . " failure")
			AssertEqual(2, Result["report"]["enrichment_errors"].Length,
				"only the requested CIM fault and the explicit Git isolation fault may be reported: " . Errors)
		}
	} catch as Err {
		Failure := Err
		throw Err
	} finally {
		_ConfigDir := OldConfigDir
		Scope.Finish(Failure)
	}
}

_CRWT_PrimaryStartRefusalUsesMinimalWorker() {
	global _ConfigDir, _CRWT_FallbackSpawnState
	OldConfigDir := _ConfigDir
	OldSpawnState := _CRWT_FallbackSpawnState
	Canary := "AuditCanary-AHK-008-fallback-PII"
	Scope := _CRWF_Fixture(Canary)
	TestDir := Scope.Directory
	Failure := 0
	try {
		_ConfigDir := TestDir . "\"
		_CRWT_FallbackSpawnState := Map("calls", 0)
		Result := _CRWT_StartAndWait(_CrashReport_CheapSnapshot(Error(Canary)),
			Scope, Map(), _CRWT_FallbackSpawn)
		AssertEqual(2, _CRWT_FallbackSpawnState["calls"],
			"a refused primary launch must make exactly one isolated fallback attempt")
		FallbackRaw := FileRead(Result["artifact"], "UTF-8")
		_CRWT_AssertSharedDocument(Result["artifact"], FallbackRaw)
		AssertContains(FallbackRaw, Canary, "the minimal fallback keeps the error whole (crash-full-detail-local)")
		AssertFalse(InStr(FallbackRaw, "_transport_") > 0, "the minimal fallback drops the transport paths")
		for _, Key in _CRWT_RequiredKeys()
			Assert(Result["report"].Has(Key), "the minimal fallback must preserve canonical field: " . Key)
	} catch as Err {
		Failure := Err
		throw Err
	} finally {
		_ConfigDir := OldConfigDir
		_CRWT_FallbackSpawnState := OldSpawnState
		Scope.Finish(Failure)
	}
}

_CRWT_PrimaryExitFailureUsesMinimalWorker() {
	global _ConfigDir, _VendorDir, _CRWT_PrimaryExitSpawnState, _CRWT_TIMEOUT_MS
	OldConfigDir := _ConfigDir
	OldSpawnState := _CRWT_PrimaryExitSpawnState
	Scope := _CRWF_Fixture("exit_fallback")
	TestDir := Scope.Directory
	Failure := 0
	try {
		_ConfigDir := TestDir . "\"
		_CRWT_PrimaryExitSpawnState := Map("calls", 0, "primary_done", 0)
		State := Map("called", false, "tick", 0, "exit_code", -1, "stdout", "", "stderr", "")
		Owner := Scope.Start(
			_CrashReport_ToWorkerJson(_CrashReport_CheapSnapshot(Error("exit fallback"))),
			_CRWT_RecordDone.Bind(State), _CRWT_PrimaryExitSpawn,
			_VendorDir . "\ergopti_crash_worker.ps1")
		Assert(IsObject(Owner), "the retained primary worker must start before its terminal failure")
		Assert(HasMethod(_CRWT_PrimaryExitSpawnState["primary_done"], "Call"),
			"the fake primary process must retain its real terminal callback")
		_CRWT_PrimaryExitSpawnState["primary_done"].Call(7, "", "injected primary failure")
		Assert(_CRWT_WaitUntil(() => State["called"], _CRWT_TIMEOUT_MS),
			"a failed primary process must reach the isolated fallback terminal callback")
		AssertEqual(2, _CRWT_PrimaryExitSpawnState["calls"],
			"a failed primary process must make exactly one isolated fallback attempt")
		AssertEqual(0, State["exit_code"],
			"a primary runtime failure must still preserve a minimal crash artifact: " . State["stderr"])
		Assert(RegExMatch(State["stdout"], "m)^OK:(.+)$", &Match),
			"the fallback after a primary runtime failure must return its exact artifact path")
		Report := JsonParse(FileRead(Trim(Match[1]), "UTF-8"))
		for _, Key in _CRWT_RequiredKeys()
			Assert(Report.Has(Key), "the runtime-failure fallback must preserve canonical field: " . Key)
	} catch as Err {
		Failure := Err
		throw Err
	} finally {
		_ConfigDir := OldConfigDir
		_CRWT_PrimaryExitSpawnState := OldSpawnState
		Scope.Finish(Failure)
	}
}

_CRWT_ShutdownClosesExactMappingOnce() {
	global _CrashReportWorkerOwners, _CRWT_ShutdownSpawnState
	CrashReportWorker_StopAll()
	_CRWT_ShutdownSpawnState := Map("terminate_calls", 0,
		"terminate_result", false)
	Snapshot := _CrashReport_CheapSnapshot(Error("shutdown"))
	Owner := CrashReportWorker_Start(_CrashReport_ToWorkerJson(Snapshot), (*) => 0,
		_CRWT_ShutdownSpawn, "ignored.ps1")
	Assert(IsObject(Owner), "the fake retained worker must start")
	AssertEqual(1, _CrashReportWorkerOwners.Count, "the worker registry must retain the in-flight mapping")
	Mapping := Owner["mapping"]
	Assert(!Mapping["closed"], "the in-flight mapping must remain open before shutdown")
	AssertFalse(CrashReportWorker_StopAll(),
		"shutdown must refuse an unconfirmed process-tree termination")
	AssertEqual(1, _CrashReportWorkerOwners.Count,
		"failed termination must retain the exact worker and mapping")
	Assert(!Mapping["closed"],
		"failed termination must not close the worker's transport")
	_CRWT_ShutdownSpawnState["terminate_result"] := true
	Assert(CrashReportWorker_StopAll(), "confirmed shutdown cleanup must complete")
	AssertEqual(0, _CrashReportWorkerOwners.Count, "shutdown must retire every worker owner")
	Assert(Mapping["closed"], "shutdown must close the exact retained mapping")
	AssertEqual(2, _CRWT_ShutdownSpawnState["terminate_calls"],
		"shutdown must retry the same exact worker after an unconfirmed receipt")
	Assert(!_CrashReportWorkerCloseMapping(Mapping), "a second mapping cleanup must be an idempotent no-op")
	_CRWT_ShutdownSpawnState := 0
}

_CRWT_ShutdownDuringSpawnCannotOrphanWorker() {
	global _CrashReportWorkerOwners, _CRWT_ReentrantSpawnState
	CrashReportWorker_StopAll()
	_CRWT_ReentrantSpawnState := Map("terminate_calls", 0,
		"terminate_result", true, "stop_result", true, "mapping", 0)
	Snapshot := _CrashReport_CheapSnapshot(Error("spawn race"))
	Owner := CrashReportWorker_Start(_CrashReport_ToWorkerJson(Snapshot), (*) => 0,
		_CRWT_ReentrantShutdownSpawn, "ignored.ps1")
	AssertEqual(0, Owner,
		"a spawn cancelled before publication must not return a live owner")
	AssertFalse(_CRWT_ReentrantSpawnState["stop_result"],
		"shutdown must refuse while spawn still owns an unpublished task")
	AssertEqual(1, _CRWT_ReentrantSpawnState["terminate_calls"],
		"the resumed spawn must quiesce its exact task once cancellation is visible")
	AssertEqual(0, _CrashReportWorkerOwners.Count,
		"the cancelled spawn must retire its registry owner")
	Assert(_CRWT_ReentrantSpawnState["mapping"]["closed"],
		"the cancelled spawn must close its exact mapping after quiescence")
	_CRWT_ReentrantSpawnState := 0
}

Test("error-net: delayed worker leaves the parent callback responsive (ahk-005-crash-worker-isolation)",
	_CRWT_DelayedWorkerDoesNotBlockParent)
Test("error-net: independent CIM failures retain a minimal report (ahk-005-crash-worker-degradation)",
	_CRWT_IndependentEnrichmentFaultsStillWrite)
Test("error-net: primary start refusal uses the isolated minimal fallback (ahk-005-crash-worker-fallback)",
	_CRWT_PrimaryStartRefusalUsesMinimalWorker)
Test("error-net: primary runtime failure uses the isolated minimal fallback (ahk-005-crash-worker-exit-fallback)",
	_CRWT_PrimaryExitFailureUsesMinimalWorker)
Test("error-net: shutdown closes each retained mapping exactly once (ahk-005-crash-worker-shutdown)",
	_CRWT_ShutdownClosesExactMappingOnce)
Test("error-net: shutdown during spawn cannot orphan a worker (AHK-093)",
	_CRWT_ShutdownDuringSpawnCannotOrphanWorker)





class _CRWT_MappingNative {
	static Events := []
	static FailAt := ""

	static Reset(FailAt := "") {
		this.Events := []
		this.FailAt := FailAt
	}

	static UnmapView(View) {
		this.Events.Push("unmap:" . View)
		return this.FailAt != "unmap"
	}

	static CloseHandle(Handle) {
		this.Events.Push("close:" . Handle)
		return this.FailAt != "close"
	}
}

_CRWT_WithMappingDebtIsolated(TestFn) {
	global _CrashReportWorkerMappingCleanupDebt
	OriginalDebt := _CrashReportWorkerMappingCleanupDebt
	_CrashReportWorkerMappingCleanupDebt := []
	try TestFn.Call()
	finally _CrashReportWorkerMappingCleanupDebt := OriginalDebt
}

_CRWT_TestMapping(View := 0) {
	return Map("name", "Local\test", "handle", 1301, "view", View,
		"bytes", 8, "closed", false, "cleanup_queued", false)
}

_CRWT_JoinMappingEvents() {
	Output := ""
	for Event in _CRWT_MappingNative.Events
		Output .= (Output == "" ? "" : ",") . Event
	return Output
}

_CRWT_CloseRefusalRetainsTheExactHandle() {
	global _CrashReportWorkerMappingCleanupDebt
	_CRWT_MappingNative.Reset("close")
	Mapping := _CRWT_TestMapping()
	AssertFalse(_CrashReportWorkerCloseMapping(Mapping,
		_CRWT_MappingNative))
	AssertFalse(Mapping["closed"],
		"a refused CloseHandle must not publish a false closed state")
	AssertEqual(1301, Mapping["handle"],
		"the exact refused handle must remain owned")
	AssertEqual(1, _CrashReportWorkerMappingCleanupDebt.Length)
	AssertFalse(_CrashReportWorkerCloseMapping(Mapping,
		_CRWT_MappingNative))
	AssertEqual(1, _CrashReportWorkerMappingCleanupDebt.Length,
		"a repeated close must not enqueue the same receipt twice")
	_CRWT_MappingNative.FailAt := ""
	AssertTrue(_CrashReportWorkerDrainMappingDebt(_CRWT_MappingNative))
	AssertTrue(Mapping["closed"])
	AssertEqual(0, Mapping["handle"])
}
Test("crash mapping ownership: refused close retains one exact debt receipt (crash-mapping-cleanup-ownership)",
	_CRWT_WithMappingDebtIsolated.Bind(_CRWT_CloseRefusalRetainsTheExactHandle))

_CRWT_ViewMustUnmapBeforeTheHandleCloses() {
	_CRWT_MappingNative.Reset("unmap")
	Mapping := _CRWT_TestMapping(1302)
	AssertFalse(_CrashReportWorkerCloseMapping(Mapping,
		_CRWT_MappingNative))
	AssertEqual("unmap:1302", _CRWT_JoinMappingEvents(),
		"a live view must block its mapping handle cleanup")
	AssertEqual(1302, Mapping["view"])
	AssertEqual(1301, Mapping["handle"])
	_CRWT_MappingNative.FailAt := ""
	AssertTrue(_CrashReportWorkerDrainMappingDebt(_CRWT_MappingNative))
	AssertEqual("unmap:1302,unmap:1302,close:1301",
		_CRWT_JoinMappingEvents(),
		"retry must unmap the view before closing its dependent handle")
}
Test("crash mapping ownership: view cleanup precedes handle cleanup (crash-mapping-cleanup-ownership)",
	_CRWT_WithMappingDebtIsolated.Bind(_CRWT_ViewMustUnmapBeforeTheHandleCloses))

_CRWT_NewMappingsAndShutdownDrainOldDebt() {
	CreateBody := _DriverFuncBody("_CrashReportWorkerCreateMapping")
	StopBody := _DriverFuncBody("CrashReportWorker_StopAll")
	Assert(InStr(CreateBody, "_CrashReportWorkerDrainMappingDebt") > 0,
		"a new mapping must not allocate while old cleanup debt remains")
	Assert(InStr(StopBody, "_CrashReportWorkerDrainMappingDebt") > 0,
		"terminal teardown must retry retained mapping debt")
}
Test("crash mapping ownership: admission and shutdown drain cleanup debt (crash-mapping-cleanup-ownership)",
	_CRWT_NewMappingsAndShutdownDrainOldDebt)

_CRWT_CimObservationForwardsExactReceipt() {
	Observation := _CRWT_CimObservation()
	DoneState := Map()
	Done := _CRWT_RecordDone.Bind(DoneState)
	Stdout := "private-output-" . Chr(0x00E9)
	Stderr := "private-error-" . Chr(0x2605)
	_CRWT_CimCompletion(Observation, Done, 23, Stdout, Stderr)
	AssertEqual(1, Observation["completion_calls"], "the actual primary callback must be observed once")
	AssertEqual(23, Observation["exit_code"], "the integer primary status must remain exact")
	AssertEqual(StrPut(Stdout, "UTF-8") - 1, Observation["stdout_utf8_bytes"],
		"the closed stdout count describes received UTF-8 bytes, not characters")
	AssertEqual(StrPut(Stderr, "UTF-8") - 1, Observation["stderr_utf8_bytes"],
		"the closed stderr count describes received UTF-8 bytes, not characters")
	AssertTrue(DoneState["called"], "the observation must forward to the actual completion owner")
	AssertEqual(23, DoneState["exit_code"])
	AssertEqual(Stdout, DoneState["stdout"], "the original owner must receive unchanged stdout")
	AssertEqual(Stderr, DoneState["stderr"], "the original owner must receive unchanged stderr")
	Result := Map("owner", Map("deadline_expired", 1, "attempt", 2),
		"report", Map("enrichment_errors", ["primary worker deadline exceeded", Stderr]))
	Diagnostic := _CRWT_CimDiagnostic(Observation, Result, "cpu", 2)
	AssertContains(Diagnostic, "primary_exit=23")
	AssertContains(Diagnostic, "deadline_expired=1")
	AssertContains(Diagnostic, "deadline_marker=1")
	AssertContains(Diagnostic, "owner_attempt=2")
	AssertContains(Diagnostic, "tasks_created=2")
	AssertFalse(InStr(Diagnostic, Stdout), "public diagnostics must not contain stdout payload")
	AssertFalse(InStr(Diagnostic, Stderr), "public diagnostics must not contain stderr payload")
}

_CRWT_CimObservationKeepsMissingAndMalformedFactsClosed() {
	Observation := _CRWT_CimObservation()
	Result := Map("owner", Map("deadline_expired", "private-invalid", "attempt", Map()),
		"report", Map("enrichment_errors", ["PRIMARY WORKER DEADLINE EXCEEDED", "private-invalid"]))
	Diagnostic := _CRWT_CimDiagnostic(Observation, Result, "os", 0)
	AssertContains(Diagnostic, "primary_completion_calls=0")
	AssertContains(Diagnostic, "primary_exit=unobserved")
	AssertContains(Diagnostic, "deadline_expired=unobserved")
	AssertContains(Diagnostic, "deadline_marker=0", "only the exact owned deadline marker may classify the report")
	AssertContains(Diagnostic, "owner_attempt=unobserved")
	AssertFalse(InStr(Diagnostic, "private-invalid"), "unknown native facts must stay closed")
	DoneState := Map()
	_CRWT_CimCompletion(Observation, _CRWT_RecordDone.Bind(DoneState), "0", Map(), ["private-invalid"])
	AssertEqual("unobserved", Observation["exit_code"], "a textual zero cannot become native success")
	AssertEqual("unobserved", Observation["stdout_utf8_bytes"])
	AssertEqual("unobserved", Observation["stderr_utf8_bytes"])
	AssertEqual("0", DoneState["exit_code"], "the observation must preserve even refused owner receipts")
	AssertTrue(DoneState["exit_code"] is String, "a malformed receipt must not be coerced while forwarding")
	AssertTrue(DoneState["stdout"] is Map)
	AssertTrue(DoneState["stderr"] is Array)
}

Test("crash CIM diagnostic: observes and forwards the exact primary completion without payload disclosure",
	_CRWT_CimObservationForwardsExactReceipt)
Test("crash CIM diagnostic: missing and malformed primary receipts cannot manufacture success",
	_CRWT_CimObservationKeepsMissingAndMalformedFactsClosed)


_CRWT_AssertCodeUnits(Expected, Actual, Context) {
	AssertEqual(StrLen(Expected), StrLen(Actual), Context . " must preserve the stored text length")
	Loop StrLen(Expected)
		AssertEqual(NumGet(StrPtr(Expected), (A_Index - 1) * 2, "UShort"),
			NumGet(StrPtr(Actual), (A_Index - 1) * 2, "UShort"),
			Context . " differs at UTF-16 unit " . A_Index)
}

_CRWT_EncodedControlText(Encoder, Payload) {
	Report := Map()
	for Key in _CRWT_RequiredKeys()
		Report[Key] := Payload
	Report["_transport_script_dir"] := "C:\source"
	Report["_transport_reports_dir"] := "C:\reports"
	Encoded := Encoder.Call(Report)
	AssertFalse(RegExMatch(Encoded, "\x00"), "encoded crash JSON must contain no raw NUL")
	Parsed := JsonParse(Encoded)
	for Key in _CRWT_RequiredKeys() {
		AssertTrue(Parsed.Has(Key), "the canonical field must survive: " . Key)
		_CRWT_AssertCodeUnits(Payload, Parsed[Key], "crash field " . Key)
	}
	if Encoder == _CrashReport_ToWorkerJson {
		AssertEqual("C:\source", Parsed["_transport_script_dir"])
		AssertEqual("C:\reports", Parsed["_transport_reports_dir"])
	} else {
		AssertFalse(Parsed.Has("_transport_script_dir"))
		AssertFalse(Parsed.Has("_transport_reports_dir"))
	}
}

for Encoder in [_CrashReport_ToJson, _CrashReport_ToWorkerJson] {
	for Spec in [
		["plain", "error é 😀 " . '"' . "\`r`n`t"],
		["nul-head", Chr(0) . '"suffix\' . "`n"],
		["nul-middle", "prefix" . Chr(0) . '"suffix\' . "`n"],
		["nul-tail", "prefix" . Chr(0)],
		["nul-repeated", Chr(0) . Chr(0) . "é" . Chr(0) . "😀" . Chr(0)]
	]
		Test("crash report JSON: " . Encoder.Name . " " . Spec[1] . " (crash-json-control-roundtrip)",
			_CRWT_EncodedControlText.Bind(Encoder, Spec[2]))
	Loop 32
		Test("crash report JSON: " . Encoder.Name . " C0=" . (A_Index - 1) . " (crash-json-control-roundtrip)",
			_CRWT_EncodedControlText.Bind(Encoder, "prefix" . Chr(A_Index - 1) . '"\suffix'))
}


_CRWT_ControlPayload() {
	Payload := "error é " . Chr(0) . '"\after' . "`r`n" . Chr(0) . "😀"
	Loop 32
		Payload .= Chr(A_Index - 1)
	return Payload . " final detail"
}

_CRWT_ControlTextSavedToDisk() {
	global _LogsDir
	SavedLogsDir := _LogsDir
	Root := A_Temp . "\ergopti_crash_json_control_" . A_TickCount . "\"
	try {
		_LogsDir := Root
		Payload := _CRWT_ControlPayload()
		Report := Map("timestamp", "2026-10-25T16:00:00Z",
			"error_msg", Payload, "log_tail", Payload)
		Path := CrashReport_Save(Report)
		AssertTrue(Path != "" && FileExist(Path), "the durable report must be published")
		SavedJson := FileRead(Path, "UTF-8")
		AssertFalse(RegExMatch(SavedJson, "\x00"), "the persisted report must contain no raw NUL")
		Parsed := JsonParse(SavedJson)
		for Key in ["error_msg", "log_tail"]
			_CRWT_AssertCodeUnits(Payload, Parsed[Key], "persisted " . Key)
	} finally {
		_LogsDir := SavedLogsDir
		if DirExist(Root)
			DirDelete(Root, true)
	}
}
Test("crash report JSON: durable disk report preserves control text (crash-json-control-disk)",
	_CRWT_ControlTextSavedToDisk)

_CRWT_ControlTextThroughNativeWorker() {
	global _ConfigDir
	SavedConfigDir := _ConfigDir
	Scope := _CRWF_Fixture("json-control-text")
	Failure := 0
	try {
		_ConfigDir := Scope.Directory . "\"
		Snapshot := _CrashReport_CheapSnapshot(Error("control-text transport"))
		Snapshot["_transport_reports_dir"] := Scope.Directory . "\reports\"
		Payload := _CRWT_ControlPayload()
		for Key in ["error_msg", "error_extra", "stack_trace", "active_title", "log_tail"]
			Snapshot[Key] := Payload
		Result := _CRWT_StartAndWait(Snapshot, Scope, Map("faults", "os,cpu,git"))
		AssertEqual(1, InStr(Result["artifact"], Scope.Directory . "\reports\"),
			"the worker must publish inside its exact fixture directory")
		AssertEqual("primary", Result["owner"]["phase"], "only the real primary writer qualifies this path")
		AssertEqual(1, Scope.Tasks.Count, "the worker must not silently fall back")
		AssertTrue(Result["owner"]["mapping"]["closed"], "completion must release the real IPC mapping")
		for Key in ["error_msg", "error_extra", "stack_trace", "active_title", "log_tail"]
			_CRWT_AssertCodeUnits(Payload, Result["report"][Key], "native worker " . Key)
	} catch Error as Caught {
		Failure := Caught
		throw Caught
	} finally {
		_ConfigDir := SavedConfigDir
		Scope.Finish(Failure)
	}
}
Test("crash report JSON: native worker preserves control text (crash-json-control-native)",
	_CRWT_ControlTextThroughNativeWorker)

_CRWT_ProcessorSockets() {
	Cpu := _CrashReport_ProcessorInfo([
		{Name: " first socket ", NumberOfLogicalProcessors: 8},
		{Name: "second socket", NumberOfLogicalProcessors: 12}
	])
	AssertEqual("first socket", Cpu["name"], "the first model name remains the diagnostic label")
	AssertEqual(20, Cpu["cores"], "heterogeneous socket counts are summed rather than taking or multiplying the first")
	Single := _CrashReport_ProcessorInfo([{Name: "single", NumberOfLogicalProcessors: 6}])
	AssertEqual(6, Single["cores"])
	for Processors in [[], [{Name: "invalid", NumberOfLogicalProcessors: 0}],
		[{Name: "valid", NumberOfLogicalProcessors: 8}, {Name: "invalid", NumberOfLogicalProcessors: -1}]] {
		Rejected := false
		try _CrashReport_ProcessorInfo(Processors)
		catch ValueError
			Rejected := true
		AssertTrue(Rejected, "an incomplete CPU observation must not become a partial machine count")
	}
}
Test("crash report: logical processors include every physical socket", _CRWT_ProcessorSockets)


; Observe the actual completion decoder's thread setting; the child does not
; get a replacement encoder or a simulated native receipt.
_CRWT_ReceiptDone(State, ExitCode, Stdout, Stderr) {
	State["read_encoding"] := A_FileEncoding
	_CRWT_RecordDone(State, ExitCode, Stdout, Stderr)
}

_CRWT_UnicodeArtifactReceipt(UnicodePath, Fallback) {
	global _ConfigDir, _CRWT_FallbackSpawnState, _CRWT_TIMEOUT_MS
	SavedConfigDir := _ConfigDir
	SavedSpawnState := _CRWT_FallbackSpawnState
	Scope := _CRWF_Fixture("receipt-codepage")
	Failure := 0
	try {
		_ConfigDir := Scope.Directory . "\"
		Reports := Scope.Directory . "\" . (UnicodePath ? "reports-é-報告" : "reports-ascii") . "\"
		; Loop Files reports a long path, while A_Temp may use an 8.3 account
		; alias. Normalize the input directory before the worker ever receives it;
		; the actual receipt below must still survive unchanged, code unit for unit.
		DirCreate(Reports)
		OriginalReports := Reports
		Reports := FSResolveDirectoryPath(Reports) . "\"
		Snapshot := _CrashReport_CheapSnapshot(Error("receipt encoding control"))
		Snapshot["_transport_reports_dir"] := Reports
		State := Map("called", false, "exit_code", -1, "stdout", "", "stderr", "", "read_encoding", "")
		_CRWT_FallbackSpawnState := Map("calls", 0)
		Spawn := Fallback ? _CRWT_FallbackSpawn : _CrashReportWorkerSpawnOwned
		Owner := Scope.Start(_CrashReport_ToWorkerJson(Snapshot), _CRWT_ReceiptDone.Bind(State),
			Spawn, , Map("faults", "os,cpu,git"))
		AssertTrue(Owner is Map)
		AssertTrue(_CRWT_WaitUntil(() => State["called"], _CRWT_TIMEOUT_MS))
		AssertEqual(0, State["exit_code"], "the real selected writer must finish successfully")
		AssertEqual(Fallback ? "fallback" : "primary", Owner["phase"])
		Actual := _CRWT_FirstJson(Reports)
		AssertTrue(Actual != "", "an independently enumerated native report must exist before checking its receipt")
		Report := JsonParse(FileRead(Actual, "UTF-8"))
		AssertEqual("receipt encoding control", Report["error_msg"])
		AssertTrue(RegExMatch(State["stdout"], "m)^OK:(.+)$", &Match))
		Received := Trim(Match[1])
		_TestPrint("# CRASH_NATIVE_RECEIPT " . KL_JsonEncode(Map("unicode_path", UnicodePath,
			"fallback", Fallback, "read_encoding", State["read_encoding"], "exact_path", Received == Actual,
			"reports_path_canonicalized", OriginalReports != Reports,
			"reports_length_delta", StrLen(Reports) - StrLen(OriginalReports),
			"physical_artifact", Actual != "", "received_exists", FileExist(Received) != "")))
		_CRWT_AssertCodeUnits(Actual, Received, "the real worker's acknowledged artifact path")
		AssertTrue(FileExist(Received), "the acknowledged report path must select the physical report")
	} catch Error as Caught {
		Failure := Caught
		throw Caught
	} finally {
		_ConfigDir := SavedConfigDir
		_CRWT_FallbackSpawnState := SavedSpawnState
		Scope.Finish(Failure)
	}
}
Test("crash worker: ASCII artifact receipt control (crash-native-path-receipt)",
	_CRWT_UnicodeArtifactReceipt.Bind(false, false))
Test("crash worker: primary Unicode artifact receipt is exact (crash-native-path-receipt)",
	_CRWT_UnicodeArtifactReceipt.Bind(true, false))
Test("crash worker: fallback Unicode artifact receipt is exact (crash-native-path-receipt)",
	_CRWT_UnicodeArtifactReceipt.Bind(true, true))
