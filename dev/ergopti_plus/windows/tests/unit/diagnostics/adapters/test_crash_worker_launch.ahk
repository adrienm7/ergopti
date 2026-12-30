; tests/unit/diagnostics/adapters/test_crash_worker_launch.ahk

; ==============================================================================
; MODULE: Crash Worker Launch Tests (Windows)
; DESCRIPTION:
; What the report worker is handed, what its owner does with each outcome and
; which workers a shutdown can still not account for. No process is started.
; ==============================================================================

#Requires AutoHotkey v2.0





; ========================
; ========================
; ======= 1/ Fakes =======
; ========================
; ========================

class _CWL_Task {
	__New(Log, Done) {
		this.Log := Log, this.Done := Done, this.StopResult := true, this.StartResult := true
	}
	start() {
		return this.StartResult
	}
	terminate() {
		this.Log.Stops += 1
		return this.StopResult
	}
	requestTerminate() {
		return this.terminate()
	}
}

_CWL_Log() {
	return { Tasks: [], Args: [], Programs: [], Results: [], Stops: 0 }
}

_CWL_Spawn(Log, Executable, Args, Done) {
	Log.Programs.Push(Executable)
	Log.Args.Push(Args)
	Task := _CWL_Task(Log, Done)
	Log.Tasks.Push(Task)
	return Task
}

_CWL_Done(Log, ExitCode, Stdout, Stderr) {
	Log.Results.Push([ExitCode, Stdout, Stderr])
}

; Starts a worker and always releases what the case left retained.
_CWL_With(Body, Path := A_ScriptFullPath, Options := Map(), Payload := "{}") {
	Log := _CWL_Log()
	Owner := 0
	try {
		Owner := CrashReportWorker_Start(Payload, _CWL_Done.Bind(Log), _CWL_Spawn.Bind(Log), Path, Options)
		Body.Call(Log, Owner)
	} finally {
		for Task in Log.Tasks
			Task.StopResult := true
		if Owner is Map
			_CrashReportWorkerCancelOwner(Owner)
	}
}

_CWL_Join(Args) {
	Text := ""
	for Arg in Args
		Text .= Arg . "|"
	return Text
}





; ============================================
; ============================================
; ======= 2/ What The Worker Is Handed =======
; ============================================
; ============================================

_CWL_PayloadBody(Payload, Log, Owner) {
	AssertTrue(Owner is Map)
	Mapping := Owner["mapping"]
	Handle := DllCall("OpenFileMappingW", "UInt", 4, "Int", 0, "Str", Mapping["name"], "Ptr")
	AssertTrue(Handle != 0, "the worker can open the snapshot by name")
	View := DllCall("MapViewOfFile", "Ptr", Handle, "UInt", 4, "UInt", 0, "UInt", 0, "UPtr", 0, "Ptr")
	try {
		Length := NumGet(View, 0, "UInt")
		AssertEqual(StrPut(Payload, "UTF-8") - 1, Length, "the prefix is the byte count, without a terminator")
		AssertEqual(Payload, StrGet(View + 4, Length, "UTF-8"))
	} finally {
		DllCall("UnmapViewOfFile", "Ptr", View)
		DllCall("CloseHandle", "Ptr", Handle)
	}
	AssertEqual(A_WinDir . "\System32\WindowsPowerShell\v1.0\powershell.exe", Log.Programs[1])
	Text := _CWL_Join(Log.Args[1])
	AssertContains(Text, "-File|" . A_ScriptFullPath . "|-MappingName|" . Mapping["name"] . "|")
	AssertFalse(InStr(Text, "-DelayMs"))
	AssertFalse(InStr(Text, "-Faults"))
	AssertFalse(InStr(Text, Payload), "the report never travels on the command line")
}
_CWL_Payload() {
	Payload := '{"error_msg":"élan ' . Chr(0x4E2D) . '"}'
	_CWL_With(_CWL_PayloadBody.Bind(Payload), , , Payload)
	AssertEqual(0, _CrashReportWorkerOwners.Count, "no owner outlives the case")
}
Test("crash worker: the snapshot travels in memory with its byte length (crash-worker-payload)", _CWL_Payload)

_CWL_OptionsBody(Log, Owner) {
	Text := _CWL_Join(Log.Args[1])
	AssertContains(Text, "-DelayMs|25|")
	AssertContains(Text, "-Faults|cim|")
}
Test("crash worker: the test options reach the primary command (crash-worker-options)", _CWL_With.Bind(_CWL_OptionsBody, , Map("delay_ms", 25, "faults", "cim")))

_CWL_FallbackArgs() {
	global _VendorDir, CRASH_REPORT_WORKER_MAX_PAYLOAD_BYTES
	Owner := Map("mapping", Map("name", "Local\probe"))
	Plain := _CWL_Join(_CrashReportWorkerFallbackArgs(Owner))
	AssertContains(Plain, "-File|" . _VendorDir . "\")
	AssertContains(Plain, "_crash_fallback_worker.ps1|-MappingName|Local\probe|"
		. "-MaxPayloadBytes|" . CRASH_REPORT_WORKER_MAX_PAYLOAD_BYTES . "|")
	AssertFalse(InStr(Plain, "-DeadlineExpired"))
	Owner["deadline_expired"] := true
	AssertContains(_CWL_Join(_CrashReportWorkerFallbackArgs(Owner)), "|-DeadlineExpired|")
}
Test("crash worker: the minimal writer is told of an expired deadline (crash-worker-fallback-args)",
	_CWL_FallbackArgs)

_CWL_MissingBody(Log, Owner) {
	AssertTrue(Owner is Map)
	AssertEqual(1, Log.Args.Length, "a missing primary script is never launched")
	AssertContains(_CWL_Join(Log.Args[1]), "_crash_fallback_worker.ps1")
	AssertEqual("fallback", Owner["phase"])
	AssertEqual(0, Owner["deadline_callback"], "only the primary has a deadline")
}
Test("crash worker: without its script the minimal writer runs at once (crash-worker-missing)", _LEX_Isolated.Bind(_CWL_With.Bind(_CWL_MissingBody, A_Temp . "\diag_absent_worker.ps1")))

_CWL_Types() {
	Before := _CrashReportWorkerOwners.Count
	Log := _CWL_Log()
	AssertThrows(() => CrashReportWorker_Start("{}", 0))
	AssertThrows(() => CrashReportWorker_Start("{}", _CWL_Done.Bind(Log), 0))
	AssertThrows(() => CrashReportWorker_Start("{}", _CWL_Done.Bind(Log), _CWL_Spawn.Bind(Log), 5))
	AssertThrows(() => CrashReportWorker_Start("", _CWL_Done.Bind(Log), _CWL_Spawn.Bind(Log), A_ScriptFullPath))
	AssertThrows(() => CrashReportWorker_Start(5, _CWL_Done.Bind(Log), _CWL_Spawn.Bind(Log), A_ScriptFullPath))
	AssertEqual(0, Log.Tasks.Length)
	AssertEqual(Before, _CrashReportWorkerOwners.Count)
}
Test("crash worker: a malformed request starts nothing (crash-worker-types)", _CWL_Types)

_CWL_CeilingBody(Log, Owner) {
	AssertTrue(Owner is Map)
	AssertEqual(CRASH_REPORT_WORKER_PRIMARY_BUDGET_MS, Owner["primary_budget_ms"])
}
Test("crash worker: the default budget is the ceiling (crash-worker-budget)", _CWL_With.Bind(_CWL_CeilingBody))
Test("crash worker: a budget equal to the ceiling is accepted (crash-worker-budget)",
	_CWL_With.Bind(_CWL_CeilingBody, , Map("primary_budget_ms", CRASH_REPORT_WORKER_PRIMARY_BUDGET_MS)))





; ===========================
; ===========================
; ======= 3/ Outcomes =======
; ===========================
; ===========================

_CWL_SuccessBody(Log, Owner) {
	Log.Tasks[1].Done.Call(0, "OK:path", "noise")
	AssertEqual(1, Log.Tasks.Length, "a successful primary has no fallback")
	AssertEqual(1, Log.Results.Length)
	AssertEqual(0, Log.Results[1][1])
	AssertEqual("OK:path", Log.Results[1][2])
	AssertEqual("noise", Log.Results[1][3])
	AssertTrue(Owner["mapping"]["closed"])
	AssertFalse(_CrashReportWorkerFinish(Owner, 0, "", ""), "a finished worker finishes once")
	Log.Tasks[1].Done.Call(0, "again", "")
	AssertEqual(1, Log.Results.Length)
}
Test("crash worker: a successful primary is delivered once (crash-worker-success)", _CWL_With.Bind(_CWL_SuccessBody))

_CWL_FallbackBody(Log, Owner) {
	Log.Tasks[1].Done.Call(3, "a", "b")
	AssertEqual(2, Log.Tasks.Length, "a failed primary is followed by the minimal writer")
	AssertContains(_CWL_Join(Log.Args[2]), "_crash_fallback_worker.ps1")
	AssertEqual(0, Log.Results.Length)
	AssertContains(_ENR_Logged(), "Primary crash-report worker failed after launch (exit=3)")
	Log.Tasks[2].Done.Call(4, "c", "d")
	AssertEqual(2, Log.Tasks.Length, "a failed minimal writer is not replaced")
	AssertEqual(1, Log.Results.Length)
	AssertEqual(4, Log.Results[1][1])
}
Test("crash worker: a failed primary hands over to one minimal writer (crash-worker-exit)", _LEX_Isolated.Bind(_CWL_With.Bind(_CWL_FallbackBody)))

_CWL_ThrowingCallbackBody() {
	Log := _CWL_Log()
	Owner := CrashReportWorker_Start("{}", _CWL_Throws, _CWL_Spawn.Bind(Log), A_ScriptFullPath)
	try {
		Log.Tasks[1].Done.Call(0, "", "")
		AssertTrue(Owner["mapping"]["closed"], "the snapshot is released whatever the callback does")
		AssertContains(_ENR_Logged(), "Crash-report completion callback threw: receiver broke.")
	} finally _CrashReportWorkerCancelOwner(Owner)
}
_CWL_Throws(*) {
	throw Error("receiver broke")
}
Test("crash worker: a throwing completion callback is logged (crash-worker-callback)", _LEX_Isolated.Bind(_CWL_ThrowingCallbackBody))

_CWL_RefusedStopBody(Log, Owner) {
	global _CrashReportWorkerOwners
	Log.Tasks[1].StopResult := false
	AssertFalse(_CrashReportWorkerCancelOwner(Owner))
	AssertFalse(Owner["mapping"]["closed"])
	AssertFalse(CrashReportWorker_StopAll(), "a shutdown cannot claim a worker it could not stop")
	Log.Tasks[1].StopResult := true
	AssertTrue(CrashReportWorker_StopAll())
	AssertTrue(Owner["mapping"]["closed"])
	AssertEqual(0, _CrashReportWorkerOwners.Count)
	AssertEqual(0, Log.Results.Length, "a stopped worker reports nothing")
	AssertTrue(_CrashReportWorkerCancelOwner(Owner), "a worker already gone needs no stop")
}
Test("crash worker: a shutdown answers false until every worker stopped (crash-worker-stop)", _CWL_With.Bind(_CWL_RefusedStopBody))

_CWL_ForeignBody(Log, Owner) {
	Foreign := Owner.Clone()
	AssertEqual(0, _CrashReportWorkerClaim(Owner["id"], Foreign), "only the exact owner is claimed")
	AssertTrue(_CrashReportWorkerCancelOwner(Foreign), "a replaced owner is already retired")
	AssertEqual(0, Log.Stops)
	AssertFalse(Owner["mapping"]["closed"])
	_CrashReportWorkerDone(Owner["id"], 99, 0, "stale", "")
	AssertEqual(0, Log.Results.Length, "a stale attempt delivers nothing")
	Task := Owner["task"]
	Owner["task"] := 0
	AssertFalse(_CrashReportWorkerCancelOwner(Owner), "an owner without its task is not proven stopped")
	; Restored so the fixture can retire it: no owner may outlive the case.
	Owner["task"] := Task
}
Test("crash worker: another owner or a stale attempt changes nothing (crash-worker-foreign)", _CWL_With.Bind(_CWL_ForeignBody))

_CWL_Release() {
	AssertTrue(_CrashReportWorkerMappingRelease(0))
	AssertFalse(_CrashReportWorkerCloseMapping(0))
	AssertFalse(_CrashReportWorkerCloseMapping(Map("closed", true)))
	AssertFalse(_CrashReportWorkerCloseMapping(Map()), "an unknown state is treated as closed")
}
Test("crash worker: an absent or closed snapshot is never closed again (crash-worker-release)", _CWL_Release)
