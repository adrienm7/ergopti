; tests/unit/metrics/engine/journal/test_prefetch_worker_failure.ahk

; ==============================================================================
; MODULE: Keystats Prefetch Worker Failure Diagnostics
; DESCRIPTION:
; A caught worker exception previously exited one with no transcript, so the
; resident process could report only "no output captured". The child must report
; a bounded structural diagnostic without exposing its error message or payload.
; ==============================================================================

#Requires AutoHotkey v2.0

_KLPFWF_ReportPreservesPrivacy() {
	Captured := ""
	_KLPFWF_Write(Line) {
		Captured := Line
	}
	PrivateMarker := "do-not-log-worker-private-marker"
	Failure := Error(PrivateMarker)
	KLPF_WorkerReportFailure("timing decode", Failure, _KLPFWF_Write)
	AssertContains(Captured, "keystats-prefetch-worker: timing decode failed (Error",
		"a caught worker exception must identify the safe failure phase and type")
	AssertContains(Captured, "`n", "the worker failure transcript must be line framed")
	Assert(InStr(Captured, PrivateMarker) = 0,
		"the worker transcript must not disclose an exception message that can carry typed data")
}
Test("keystats prefetch worker: caught errors emit safe diagnostics (klpf-worker-failure)",
	_KLPFWF_ReportPreservesPrivacy)

; A projection that returns false instead of throwing used to report only
; "(failure)": its closed reason now reaches the parent's transcript.
_KLPFWF_ClosedReasonIsReported() {
	Captured := ""
	_KLPFWF_WriteReason(Line) {
		Captured := Line
	}
	KLPF_WorkerReportFailure("projection", "the metrics database could not be built: purge_schema.sql is unreadable",
		_KLPFWF_WriteReason)
	AssertEqual("keystats-prefetch-worker: projection failed (the metrics database could not be built: "
		. "purge_schema.sql is unreadable).`n", Captured)
	Captured := ""
	KLPF_WorkerReportFailure("projection", 0, _KLPFWF_WriteReason)
	AssertEqual("keystats-prefetch-worker: projection failed (failure).`n", Captured,
		"no reason stays the generic failure, never an invented one")
}
Test("keystats prefetch worker: a refused projection names its closed reason (klpf-worker-refusal-reason)",
	_KLPFWF_ClosedReasonIsReported)

; The reader names which schema refused, for the worker line above.
_KLPFWF_SchemaRefusalIsNamed() {
	global _SharedDir
	Saved := _SharedDir
	Root := A_Temp . "\ergopti_schema_refusal_" . A_TickCount . "_" . Random(1000, 999999)
	Db := 0
	try {
		DirCreate(Root . "\metrics\data\db")
		for Name in ["schema.sql", "media_schema.sql"]
			FileCopy(Saved . "\metrics\data\db\" . Name, Root . "\metrics\data\db\" . Name)
		_SharedDir := Root
		Db := _KLRSQL_OpenMemory()
		AssertFalse(KLR_LoadSchema(Db), "a store without purge_schema.sql cannot load")
		AssertEqual("purge_schema.sql is unreadable", KLRCache.schema_refusal)
	} finally {
		_SharedDir := Saved
		if Db
			SQLite_Close(Db)
		DirDelete(Root, true)
	}
}
Test("keystats reader: a refused schema names the missing file (klpf-worker-refusal-reason)",
	_KLPFWF_SchemaRefusalIsNamed)

_KLPFWF_RefusalPreservesPrivacy(Field) {
	_KLRDC_Reset()
	Root := _KLRDC_Root()
	Script := Root . "refused_worker.ahk"
	Stage := Root . "unexpected-stage.json"
	PrivateMarker := "synthetic-private-worker-argument"
	Handle := 0
	Receipt := 0
	try {
		; Minimal owners allow the production argument-validation branch to run
		; without initializing any reader, logger, hook or resident configuration.
		Source := Chr(0xFEFF) . "#Requires AutoHotkey v2.0`n#Warn All, StdOut`n"
			. 'global KLRCache := {disposable: false}' . "`n"
			. 'global KLWConst := {}' . "`n"
			. 'PLC_LowerMemoryPriority() => true' . "`n"
			. '#Include ' . A_ScriptDir . '\..\metrics\engine\journal\prefetch.ahk' . "`n"
			. 'KLPF_WorkerMain()' . "`nExitApp(92)`n"
		AssertTrue(FSWriteCreateDurable(Script, Source) != 0)
		Done(Code, Out, Err) {
			Receipt := [Code, KLPF_WorkerDiagnostic(Out, Err), Out . Err]
		}
		Handle := ShellRunner_SpawnTreeOwned(A_AhkPath,
			["/ErrorStdOut", Script, "--keystats-prefetch-worker",
				Field = "dashboard" ? PrivateMarker : "typing", Root,
				Field = "mode" ? PrivateMarker : "full", Stage, Root,
				"500", "1000", "2000", "3000", "30", "100"], Done)
		AssertTrue(Handle.start())
		Started := A_TickCount
		while !IsObject(Receipt) && TickElapsed(Started) < TEST_NATIVE_SETTLE_TIMEOUT_MS {
			_SR_TreePoll()
			Sleep(10)
		}
		AssertTrue(IsObject(Receipt), "the real worker must deliver its refusal")
		AssertEqual(2, Receipt[1], "invalid arguments must reach the production refusal branch")
		AssertContains(Receipt[2], "unsupported dashboard/mode pair",
			"the parent must retain the structural reason for rejection")
		AssertFalse(InStr(Receipt[2], PrivateMarker),
			"the parent diagnostic must not copy arbitrary worker argument values")
		AssertFalse(InStr(Receipt[3], PrivateMarker),
			"bounded parent formatting must not merely hide a leak in the raw worker output")
		AssertFalse(FSExists(Stage), "argument refusal must precede projection publication")
	} finally {
		if IsObject(Handle)
			AssertTrue(Handle.terminate())
		_KLRDC_Cleanup()
	}
}
for Field in ["dashboard", "mode"]
	Test("keystats prefetch worker: private " . Field . " refusal (klpf-worker-refusal-privacy)",
		_KLRDC_CheckTeardown.Bind(_KLPFWF_RefusalPreservesPrivacy.Bind(Field)))

; (klpf-worker-crash-code) exit=3221226525 named a number and nothing else on
; 2026-12-14 21:12; a Windows crash code is now named, other codes stay plain.
_KLPFWF_CrashCodeIsNamed() {
	AssertEqual("3221226525 = 0xC000041D, a crash: unhandled exception inside a Windows callback, such as a failed allocation",
		KLPF_WorkerExitText(3221226525))
	AssertEqual("3221225477 = 0xC0000005, a crash: access violation", KLPF_WorkerExitText(0xC0000005))
	AssertEqual("3221225473 = 0xC0000001, a crash: unnamed NTSTATUS", KLPF_WorkerExitText(0xC0000001))
	AssertEqual("1", KLPF_WorkerExitText(1), "an ordinary refusal keeps its number")
	AssertEqual("2", KLPF_WorkerExitText(2))
}
Test("keystats prefetch worker: a Windows crash exit code is named (klpf-worker-crash-code)", _KLPFWF_CrashCodeIsNamed)
