; tests/unit/diagnostics/ui/healthcheck/test_collection_worker_signals.ahk

; ==============================================================================
; MODULE: Diagnostics Collection Worker Signals Tests
; DESCRIPTION:
; What one collection does with what its worker leaves behind: the exit veto and
; the poll it arms, a progress file another process still holds, the guided
; holds it watches and the receipts it cannot accept. The shell and the native
; timers are recorders: no worker is launched.
; ==============================================================================

#Requires AutoHotkey v2.0
#Include ../../../../fixtures/diagnostics_page_host.ahk
#Include ../../../../fixtures/diagnostics_collection_session.ahk





; ===================================
; ===================================
; ======= 1/ Start And Bounds =======
; ===================================
; ===================================

_HCWS_Armed(D) {
	Vetoes := [], Timers := []
	Spawn(*) => {start: (*) => true, requestTerminate: (*) => true}
	Run() {
		global _HC_Collection
		Saved := _HC_Collection
		_HC_Collection := 0
		DirDelete(D.Directory, true)
		try AssertTrue(D.Start())
		finally _HC_Collection := Saved
	}
	_HCPW_WithStubs([[ShellRunner_SpawnTreeOwned, Spawn], [OnExit, (Args*) => Vetoes.Push(Args)],
		[SetTimer, (Args*) => Timers.Push(Args)]], Run)
	AssertEqual(1, Vetoes.Length, "an exit must ask the collection first")
	AssertTrue(Vetoes[1][1] == D.ExitCallback)
	AssertEqual(-1, Vetoes[1][2], "before the driver's own teardown")
	AssertEqual(1, Timers.Length, "a running worker is polled")
	AssertTrue(Timers[1][1] == D.CollectionTimer)
	AssertEqual(TimingsGet("ui", "diagnostic_collection_poll_ms"), Timers[1][2])
}
Test("diagnostics collection: a started worker is watched and vetoes the exit (healthcheck-collection-signals)",
	_HCSB_Session.Bind(_HCWS_Armed))

_HCWS_ContractBound() {
	global _SharedDir
	Saved := _SharedDir
	Root := A_Temp . "\hc-contract-" . A_ScriptHwnd
	DirCreate(Root . "\diagnostics\data")
	try {
		Handle := FileOpen(Root . "\diagnostics\data\collection.json", "w", "UTF-8-RAW")
		Handle.RawWrite(Buffer(262145, 0x20))
		Handle.Close()
		_SharedDir := Root
		Message := ""
		try DiagnosticCollectionWindows()
		catch as Err
			Message := Err.Message
		AssertEqual("Diagnostic collection contract exceeded its bound.", Message)
	} finally {
		_SharedDir := Saved
		DirDelete(Root, true)
	}
}
Test("diagnostics collection: an oversized contract is refused unread (healthcheck-collection-signals)",
	_HCWS_ContractBound)





; ===========================
; ===========================
; ======= 2/ The Poll =======
; ===========================
; ===========================

; The worker writes exclusively: a sharing refusal (32, 33) is read again at the
; next poll, any other failure ends the collection.
_HCWS_Held(Number, D) {
	Refuse(*) {
		throw OSError(Number, -1, "fixture")
	}
	Cancels := 0
	D.DefineProp("Cancel", {Call: (*) => ++Cancels})
	FileAppend("{}", D.Directory . "\progress.json", "UTF-8-RAW")
	_HCSB_Published(D, () => _HCPW_WithStubs([[FSReadStrict, Refuse]], () => D.Tick()))
	Transient := Number == 32 || Number == 33
	AssertEqual(Transient ? 0 : 1, Cancels)
	AssertEqual(!Transient, D.ProgressFault ? true : false)
	AssertEqual(Transient ? "collecting" : "failed", D.Result["phase"])
}
for _HCWS_Number in [32, 33, 5]
	Test("diagnostics collection: a progress read refused with error " . _HCWS_Number . " (healthcheck-collection-signals)",
		_HCSB_Session.Bind(_HCWS_Held.Bind(_HCWS_Number)))

_HCWS_Observes(D) {
	Seen := 0
	D.DefineProp("ObserveModifiers", {Call: (*) => ++Seen})
	D.Tick()
	AssertEqual(1, Seen, "each poll watches the guided holds")
	D.Terminal := true
	D.Tick()
	AssertEqual(1, Seen, "a retired session watches nothing")
}
Test("diagnostics collection: each poll observes the guided modifiers (healthcheck-collection-signals)",
	_HCSB_Session.Bind(_HCWS_Observes))





; ===============================
; ===============================
; ======= 3/ The Receipts =======
; ===============================
; ===============================

_HCWS_Lines(Body) {
	global _LOGGER_TEST_SINK, _LOGGER_REPEAT_ENABLED
	Saved := IsSet(_LOGGER_TEST_SINK) ? _LOGGER_TEST_SINK : 0, Repeat := _LOGGER_REPEAT_ENABLED
	Lines := []
	try {
		_LOGGER_REPEAT_ENABLED := false
		LoggerSetTestSink((Line) => Lines.Push(Line))
		Body.Call()
	} finally _LOGGER_TEST_SINK := Saved, _LOGGER_REPEAT_ENABLED := Repeat
	return Lines
}

_HCWS_Silent(D) {
	Lines := _HCWS_Lines(() => D.Completed(1, "", ""))
	AssertFalse(_HCPW_HasLine(Lines, "WARNING", "acknowledgment was refused"),
		"a worker that wrote nothing gave no receipt to refuse")
}
Test("diagnostics collection: a silent worker is not an invalid receipt (healthcheck-collection-signals)",
	_HCSB_Session.Bind(_HCWS_Silent))

_HCWS_BadError(D) {
	FileAppend("{broken", D.Directory . "\archive-error.json", "UTF-8-RAW")
	Lines := _HCWS_Lines(() => D.Completed(1, "", ""))
	AssertTrue(_HCPW_HasLine(Lines, "WARNING", "archive error receipt was refused"))
	AssertFalse(D.Result.Has("partial_retained"))
}
Test("diagnostics collection: an unreadable archive error is reported (healthcheck-collection-signals)",
	_HCSB_Session.Bind(_HCWS_BadError))

; One byte is the smallest archive; a receipt of five members without a size is
; refused like any other wrong receipt, without an error.
_HCWS_Sizes(D) {
	FileAppend("x", D.Archive, "UTF-8-RAW")
	Ack := Map("schema_version", 1, "session_id", D.Id, "archive_committed", 1, "bytes", 1,
		"sha256", CryptoSha256Bytes(FileRead(D.Archive, "RAW")))
	D.Completed(0, _HC_ValueToJson(Ack), "")
	AssertEqual(1, D.Result["archive_created"])
	D.Terminal := false
	Ack.Delete("bytes"), Ack["other"] := 1
	Lines := _HCWS_Lines(() => D.Completed(0, _HC_ValueToJson(Ack), ""))
	AssertEqual(0, D.Result["archive_created"])
	AssertFalse(_HCPW_HasLine(Lines, "WARNING", "acknowledgment was refused"))
}
Test("diagnostics collection: the receipt states the archive's size (healthcheck-collection-signals)",
	_HCSB_Session.Bind(_HCWS_Sizes))

_HCWS_CancelRefused(D) {
	Refuse(*) {
		throw Error("fixture write refusal")
	}
	D.DefineProp("Write", {Call: Refuse})
	Lines := _HCWS_Lines(() => (D.Cancel(), D.Cancel()))
	Reports := 0
	for Line in Lines
		Reports += InStr(Line, "cancellation control could not be written") ? 1 : 0
	AssertEqual(1, Reports, "a repeated cancel does not repeat the error")
	AssertEqual("cleanup_pending", D.Result["phase"])
}
Test("diagnostics collection: a refused cancel file is reported once (healthcheck-collection-signals)",
	_HCSB_Session.Bind(_HCWS_CancelRefused))

; A window reopened while the message is serialized receives nothing of it.
_HCWS_Reopened(D) {
	global _HC_WindowEpoch
	global _HC_Collection
	Saved := _HC_WindowEpoch, Owner := _HC_Collection, Sent := 0
	Serialize(*) {
		_HC_WindowEpoch += 1
		return "{}"
	}
	try {
		_HC_Collection := D
		_HCPW_WithStubs([[_HC_ValueToJson, Serialize], [_HC_Send, (*) => ++Sent]], () => D.Publish())
	} finally _HC_WindowEpoch := Saved, _HC_Collection := Owner
	AssertEqual(0, Sent)
}
Test("diagnostics collection: a reopened window is not sent the old message (healthcheck-collection-signals)",
	_HCSB_Session.Bind(_HCWS_Reopened))

_HCWS_Acknowledged(D) {
	D.Task := {requestTerminate: (*) => true}
	D.Result["archive_created"] := true
	AssertEqual(0, D.Exit("Exit", 0))
	AssertEqual(1, _HCSB_Receipt(D, "host-exit.json")["archive_acknowledged"],
		"the exit receipt repeats an archive already acknowledged")
}
Test("diagnostics collection: an exit keeps the acknowledged archive (healthcheck-collection-signals)",
	_HCSB_Session.Bind(_HCWS_Acknowledged))
