; tests/unit/diagnostics/engine/test_error_net_reporting.ahk

; ==============================================================================
; MODULE: Error Net Reporting Tests (Windows)
; DESCRIPTION:
; An error of a running driver: what is logged, how often a report is started,
; what happens when it cannot be, and what its snapshot holds.
; ==============================================================================

#Requires AutoHotkey v2.0





; ==========================
; ==========================
; ======= 1/ Helpers =======
; ==========================
; ==========================

_ENR_Logged() {
	Text := ""
	for _, Line in LoggerRingBufferSnapshot()
		Text .= Line . "`n"
	return Text
}

_ENR_Count(Text, Needle) {
	return (StrLen(Text) - StrLen(StrReplace(Text, Needle, , true))) // StrLen(Needle)
}

; Runs Body as a ready driver whose report worker refuses every snapshot, so no
; process starts: each admitted report then logs its failure.
_ENR_Ready(Body) {
	_LEX_Isolated(_ENR_ReadyScope.Bind(Body))
}
_ENR_ReadyScope(Body) {
	global _DriverBootPhase, _DriverStartupSmokeDir, CRASH_REPORT_WORKER_MAX_PAYLOAD_BYTES
	global ERROR_NET_DEDUP_TTL_MS, ERROR_NET_DEDUP_CACHE_CAP, LOGGER_MIN_LEVEL, _ConfigDir
	HadPhase := IsSet(_DriverBootPhase), SavedPhase := HadPhase ? _DriverBootPhase : ""
	HadSmoke := IsSet(_DriverStartupSmokeDir), SavedSmoke := HadSmoke ? _DriverStartupSmokeDir : ""
	Saved := [CRASH_REPORT_WORKER_MAX_PAYLOAD_BYTES, ERROR_NET_DEDUP_TTL_MS, ERROR_NET_DEDUP_CACHE_CAP,
		LOGGER_MIN_LEVEL]
	try {
		_DriverBootPhase := "ready", _DriverStartupSmokeDir := ""
		CRASH_REPORT_WORKER_MAX_PAYLOAD_BYTES := 1
		LOGGER_MIN_LEVEL := "DEBUG"
		_LoggerRefreshFastFlags()
		Body.Call()
	} finally {
		CRASH_REPORT_WORKER_MAX_PAYLOAD_BYTES := Saved[1], ERROR_NET_DEDUP_TTL_MS := Saved[2]
		ERROR_NET_DEDUP_CACHE_CAP := Saved[3], LOGGER_MIN_LEVEL := Saved[4]
		_DriverBootPhase := HadPhase ? SavedPhase : unset
		_DriverStartupSmokeDir := HadSmoke ? SavedSmoke : unset
	}
}

; Reports Err Times times before any deferred report can run, waits for the
; report to fail, and answers how many of the calls were throttled. The ring
; buffer and the logger's duplicate folding are emptied first.
_ENR_Raise(Err, Times) {
	global LOGGER_RING_BUFFER, LOGGER_RING_CURSOR, _LOGGER_DEDUP_KEY
	LOGGER_RING_BUFFER := [], LOGGER_RING_CURSOR := 0, _LOGGER_DEDUP_KEY := ""
	PreviousCritical := Critical("On")
	try {
		loop Times
			AssertEqual(true, ErgoptiGlobalErrorHandler(Err, "Return"), "the thread goes on")
	} finally Critical(PreviousCritical)
	AssertTrue(_CRWT_WaitUntil(() => InStr(_ENR_Logged(), "Deferred crash-report build/prompt failed") > 0),
		"an admitted report is started")
	Sleep(-1)
	return _ENR_Count(_ENR_Logged(), "Uncaught error signature throttled")
}





; ===================================
; ===================================
; ======= 2/ A Running Driver =======
; ===================================
; ===================================

_ENR_ThrottleBody() {
	global ERROR_NET_DEDUP_TTL_MS
	Err := ValueError("enr-throttle-marker", "Site")
	SplitPath(Err.File, &Name)
	AssertEqual(1, _ENR_Raise(Err, 2), "the second occurrence starts no second report")
	Logged := _ENR_Logged()
	AssertContains(Logged, "Uncaught ValueError in Site (" . Name . ":" . Err.Line . "): enr-throttle-marker | ")
	AssertContains(Logged, "Uncaught error signature throttled (seen within " . ERROR_NET_DEDUP_TTL_MS
		. " ms): ValueError|enr-throttle-marker@Site:" . Err.Line . ".")
	AssertEqual(0, _ENR_Raise(Err, 1), "a report that failed releases its fault")
	ERROR_NET_DEDUP_TTL_MS := -1
	AssertEqual(0, _ENR_Raise(Err, 2), "an expired fault is reported again")
}
Test("error net: one report per fault, again once it failed or expired (error-net-throttle)", _ENR_Ready.Bind(_ENR_ThrottleBody))

_ENR_CapBody() {
	global ERROR_NET_DEDUP_CACHE_CAP
	Err := ValueError("enr-cap-marker", "Site")
	ERROR_NET_DEDUP_CACHE_CAP := 1
	AssertEqual(0, _ENR_Raise(Err, 2), "a cache at its cap is emptied")
	ERROR_NET_DEDUP_CACHE_CAP := 2
	AssertEqual(1, _ENR_Raise(Err, 2), "one entry under the cap is kept")
}
Test("error net: a full signature cache is emptied before the next fault (error-net-cap)", _ENR_Ready.Bind(_ENR_CapBody))

_ENR_DeferredFailureBody() {
	Released := []
	Release := () => Released.Push(1)
	Err := ValueError("enr-deferred")
	Err.Extra := Map()
	_ErgoptiDeferredCrashReport(Err, Release)
	AssertEqual(1, Released.Length, "a report that could not be built releases its throttle")
	AssertContains(_ENR_Logged(), "Deferred crash-report build/prompt failed: ")
	_ErgoptiDeferredCrashReport(Err)
	AssertEqual(1, Released.Length)
}
Test("error net: a snapshot that fails is logged and releases its report (error-net-deferred)", _ENR_Ready.Bind(_ENR_DeferredFailureBody))

; A NUL in the worker folder makes both launches refuse before any process.
_ENR_NoWorkerBody() {
	global _VendorDir, CRASH_REPORT_WORKER_MAX_PAYLOAD_BYTES
	SavedVendor := _VendorDir
	CRASH_REPORT_WORKER_MAX_PAYLOAD_BYTES := 1048576
	Released := []
	try {
		_VendorDir := A_Temp . "\diag_no_worker" . Chr(0) . "x"
		_ErgoptiDeferredCrashReport(ValueError("enr-no-worker"), () => Released.Push(1))
	} finally _VendorDir := SavedVendor
	AssertEqual(1, Released.Length, "no worker, no report: the next fault may try again")
	AssertContains(_ENR_Logged(), "Crash-report worker could not start.")
}
Test("error net: a worker that cannot start is logged and releases its report (error-net-no-worker)", _ENR_Ready.Bind(_ENR_NoWorkerBody))

_ENR_WorkerFailureLogBody() {
	_CrashReport_WorkerDone(0, 3, "out-text", "err-text")
	Logged := _ENR_Logged()
	AssertContains(Logged, "Crash-report worker failed (exit=3): out-text")
	AssertContains(Logged, "err-text")
}
Test("error net: a failed worker is logged with its exit code and output (error-net-worker-log)",
	_LEX_Isolated.Bind(_ENR_WorkerFailureLogBody))





; ===============================
; ===============================
; ======= 3/ The Snapshot =======
; ===============================
; ===============================

_ENR_Thrown() {
	Snapshot := _CrashReport_CheapSnapshot("thrown text")
	AssertEqual("String", Snapshot["error_type"])
	for Key in ["error_msg", "error_extra", "error_what", "error_file", "error_line", "stack_trace",
			"os_build", "cpu_name", "cpu_cores", "ram_total_gb", "ram_free_gb"]
		AssertEqual("", Snapshot[Key], Key)
}
Test("error net: a thrown value that is no error leaves its fields empty (error-net-thrown)", _ENR_Thrown)

_ENR_Commit() {
	global BUNDLE_COMMIT
	Had := IsSet(BUNDLE_COMMIT), Saved := Had ? BUNDLE_COMMIT : ""
	try {
		BUNDLE_COMMIT := "0123456789ABCDEF0123456789abcdef01234567"
		Snapshot := _CrashReport_CheapSnapshot(ValueError("x"))
		AssertEqual("012345678", Snapshot["git_hash"])
		AssertEqual("build", Snapshot["commit_source"])
		BUNDLE_COMMIT := ""
		Snapshot := _CrashReport_CheapSnapshot(ValueError("x"))
		AssertEqual("", Snapshot["git_hash"], "a source run leaves the commit to the worker")
		AssertEqual("unknown", Snapshot["commit_source"])
	} finally BUNDLE_COMMIT := Had ? Saved : unset
}
Test("error net: the snapshot names the commit of a stamped build only (error-net-commit)", _ENR_Commit)

_ENR_Adapters() {
	State := _CrashReport_CheapAdapterState()
	AssertEqual("", State["failed"], "every adapter is loaded here")
	Validated := StrSplit(State["validated"], ", ")
	AssertEqual(_HealthCheck_AdapterSpecs().Count, Validated.Length)
	Listed := Map()
	for Id in Validated
		Listed[Id] := true
	for Id in _HealthCheck_AdapterSpecs()
		AssertTrue(Listed.Has(Id), Id)
}
Test("error net: the snapshot lists every adapter it could verify (error-net-adapters)", _ENR_Adapters)

_ENR_HeldAltGr() {
	Output := A_Temp . "\error-net-snapshot-" . A_TickCount . "-" . Random(1000, 9999) . ".txt"
	Script := A_LineFile . "\..\..\..\..\fixtures\error_net_snapshot_child.ahk"
	Pid := 0
	try {
		Run(Chr(34) . A_AhkPath . Chr(34) . " /ErrorStdOut " . Chr(34) . Script . Chr(34) . " "
			. Chr(34) . Output . Chr(34), A_Temp, "Hide", &Pid)
		AssertEqual(0, ProcessWaitClose(Pid, TEST_NATIVE_SETTLE_TIMEOUT_MS // 1000), "the child ends")
		AssertEqual("RWin, SC138|complete|partial (contract incomplete)", FileRead(Output, "UTF-8"),
			"the held keys and the adapter lacking a function are reported")
	} finally {
		if ProcessExist(Pid)
			ProcessClose(Pid)
		if FileExist(Output)
			FileDelete(Output)
	}
}
Test("error net: the cheap snapshot reports held keys and incomplete adapters (error-net-held-altgr)", _ENR_HeldAltGr)
