; tests/unit/diagnostics/ui/healthcheck/test_collection_session_behaviour.ahk

; ==============================================================================
; MODULE: Diagnostics Collection Session Tests
; DESCRIPTION:
; How a collection session starts, times out and refuses bad progress. The
; worker is a recorder; every file stays in a private temporary folder.
; ==============================================================================

#Requires AutoHotkey v2.0
#Include ../../../../fixtures/diagnostics_page_host.ahk
#Include ../../../../fixtures/diagnostics_collection_session.ahk





; =========================
; =========================
; ======= 1/ Launch =======
; =========================
; =========================

_HCSB_Identity(D) {
	Other := DiagnosticCollectionWindows()
	AssertEqual(1, RegExMatch(D.Id, "^ergopti-diagnostic-[0-9a-f]{32}$"), D.Id)
	AssertTrue(D.Id != Other.Id, "two sessions never share an identity")
	AssertEqual(AppFoldersRoot() . "diagnostics\" . Other.Id, Other.Directory)
	AssertEqual(Other.Directory . ".zip", Other.Archive)
	AssertFalse(DirExist(Other.Directory), "nothing is written before the start")
	AssertEqual("collecting", D.Result["phase"])
	AssertEqual(0, D.Result["completed"])
	AssertEqual(D.Contract["checks"].Length, D.Result["total"])
	AssertEqual(D.Id, D.Result["session_id"])
	AssertTrue(D.Result["owner_pending"])
	AssertFalse(D.Terminal || D.Cancelled || D.ProgressFault || D.ExitArmed)
}
Test("diagnostics session: each one has its own identity and folder (healthcheck-collection-session)",
	_HCSB_Session.Bind(_HCSB_Identity))

_HCSB_Contract(D) {
	global _SharedDir
	Saved := _SharedDir, Root := D.Directory . "\shared"
	Path := Root . "\diagnostics\data\collection.json"
	DirCreate(Root . "\diagnostics\data")
	Write(Text) {
		if FileExist(Path)
			FileDelete(Path)
		FileAppend(Text, Path, "UTF-8-RAW")
	}
	try {
		_SharedDir := Root
		Text := '{"schema_version":1,"checks":["a","b"]}'
		Write(Text)
		AssertEqual(2, DiagnosticCollectionWindows().Result["total"])
		Write('{"schema_version":2,"checks":["a","b"]}')
		AssertThrows(() => DiagnosticCollectionWindows(), "another contract version is refused")
		Write('{"checks":["a","b"]}')
		AssertThrows(() => DiagnosticCollectionWindows(), "a contract without a version is refused")
		Write(Format("{:-262144}", Text))
		AssertEqual(262144, FileGetSize(Path))
		AssertEqual(2, DiagnosticCollectionWindows().Result["total"], "a contract at its bound is read")
		Write(Format("{:-262145}", Text))
		AssertThrows(() => DiagnosticCollectionWindows(), "a contract over its bound is refused")
	} finally _SharedDir := Saved
}
Test("diagnostics session: the shared contract is bounded and versioned (healthcheck-collection-session)",
	_HCSB_Session.Bind(_HCSB_Contract))

_HCSB_Start(D) {
	global _VendorDir
	DirDelete(D.Directory)
	Spawned := [], Started := 0, Refuse := false
	Launch(This) {
		Started += 1
		return !Refuse
	}
	Spawn(Args*) {
		Spawned.Push(Args)
		return {start: Launch, requestTerminate: (*) => true}
	}
	Sent := _HCSB_Published(D, Run)
	Run() {
		_HCPW_WithStubs([[ShellRunner_SpawnTreeOwned, Spawn]], () => AssertEqual(true, D.Start()))
	}
	AssertEqual(1, Started)
	AssertEqual(1, Spawned.Length)
	AssertEqual(A_WinDir . "\System32\WindowsPowerShell\v1.0\powershell.exe", Spawned[1][1])
	Line := _HC_Join(Spawned[1][2], "|")
	AssertContains(Line, _VendorDir . "\ergopti_diagnostics.ps1")
	AssertContains(Line, "-SessionDirectory|" . D.Directory)
	AssertEqual(D.Contract["max_output_bytes"], Spawned[1][6], "the worker's output is bounded by the contract")
	AssertTrue(D.ExitArmed)
	AssertFalse(D.Terminal)
	AssertEqual(1, Sent.Length)
	AssertEqual("collecting", Sent[1]["phase"])
	Request := _HCSB_Receipt(D, "request.json")
	AssertEqual(1, Request["schema_version"])
	AssertEqual(D.ContractPath, Request["contract_path"])
	AssertTrue(Request["resident_observations"]["rows"].Length > 0)
	Ids := []
	for Component in Request["components"] {
		Ids.Push(Component["id"])
		if Component["id"] == "runtime"
			AssertEqual(A_AhkPath, Component["path"])
	}
	AssertEqual(_HC_Join(D.Contract["component_ids"], ","), _HC_Join(Ids, ","), "the request names the contract's components in order")
}
Test("diagnostics session: the start writes its request and owns the worker (healthcheck-collection-session)",
	_HCSB_Session.Bind(_HCSB_Start))

_HCSB_RefusedLaunch(D) {
	DirDelete(D.Directory)
	Sent := _HCSB_Published(D, Run)
	Run() {
		_HCPW_WithStubs([[ShellRunner_SpawnTreeOwned, (*) => {start: (*) => false, requestTerminate: (*) => true}]],
			() => AssertEqual(false, D.Start()))
	}
	AssertFalse(D.Terminal, "a task that exists stays owned until it completes")
	AssertTrue(D.Cancelled)
	AssertTrue(FileExist(D.Directory . "\cancel") != "", "a worker that did start is told to stop")
	AssertEqual("failed", Sent[Sent.Length]["phase"])
	AssertEqual(0, Sent[Sent.Length]["archive_created"])
	AssertEqual(1, Sent[Sent.Length]["owner_pending"])
}
Test("diagnostics session: a refused worker keeps its cleanup owner (healthcheck-collection-session)",
	_HCSB_Session.Bind(_HCSB_RefusedLaunch))

_HCSB_NoWorker(D) {
	; The session folder already exists: it belongs to someone else
	Sent := _HCSB_Published(D, () => AssertEqual(false, D.Start()))
	AssertTrue(D.Terminal)
	AssertFalse(D.ExitArmed, "a session that never ran does not hold the application's exit")
	AssertEqual(0, D.CollectionTimer)
	AssertEqual("failed", Sent[1]["phase"])
	AssertEqual(0, Sent[1]["owner_pending"])
	AssertFalse(FileExist(D.Directory . "\request.json"))
}
Test("diagnostics session: a failure before the worker ends the session (healthcheck-collection-session)",
	_HCSB_Session.Bind(_HCSB_NoWorker))

_HCSB_CollectWindows(D) {
	global _HC_Collection, _HC_CollectionCreating
	Saved := _HC_Collection, SavedCreating := _HC_CollectionCreating
	Built := [], Retired := 0, Retirement := true
	Build(*) {
		AssertTrue(_HC_CollectionCreating, "the slot is reserved while a session is built")
		Built.Push({Start: (*) => "started", Terminal: false})
		return Built[Built.Length]
	}
	Retire(*) {
		Retired += 1
		if Retirement == "throw"
			throw Error("fixture retirement failure")
		return Retirement
	}
	Run() {
		_HC_Collection := 0, _HC_CollectionCreating := true
		AssertEqual(false, HealthCheck_CollectWindows(), "a session being built excludes another")
		AssertTrue(_HC_CollectionCreating, "the refusal leaves the builder's reservation")
		_HC_CollectionCreating := false
		AssertEqual("started", HealthCheck_CollectWindows())
		AssertTrue(_HC_Collection == Built[1])
		AssertFalse(_HC_CollectionCreating)
		AssertEqual(false, HealthCheck_CollectWindows(), "a live session excludes another")
		AssertEqual(1, Built.Length)
		Previous := {Terminal: true, RetireCallbacks: Retire}
		_HC_Collection := Previous
		for Outcome in [false, "throw"] {
			Retirement := Outcome
			AssertEqual(false, HealthCheck_CollectWindows(), "a predecessor still registered excludes another")
			AssertTrue(_HC_Collection == Previous)
			AssertFalse(_HC_CollectionCreating, "a refusal releases the slot")
		}
		Retirement := true
		AssertEqual("started", HealthCheck_CollectWindows())
		AssertEqual(3, Retired)
		AssertTrue(_HC_Collection == Built[2])
	}
	try _HCPW_WithStubs([[DiagnosticCollectionWindows, Build]], Run)
	finally _HC_Collection := Saved, _HC_CollectionCreating := SavedCreating
}
Test("diagnostics session: one runs at a time, after its predecessor retired (healthcheck-collection-session)",
	_HCSB_Session.Bind(_HCSB_CollectWindows))





; ===========================
; ===========================
; ======= 2/ Progress =======
; ===========================
; ===========================

_HCSB_ProgressRules(D) {
	Row(Changes := 0) {
		Value := Map("id", "redaction", "status", "PASS", "evidence_class", "automatic")
		if Changes is Map
			for Key, Change in Changes
				Value[Key] := Change
		return Value
	}
	Total := D.Contract["checks"].Length
	One(Rows*) => _HCSB_Progress(D, Map("results", Rows, "completed", Rows.Length))
	for Pair in [
		["a text", "progress"], ["no session", _HCSB_Progress(D, Map("session_id", ""))],
		["another case of the session", _HCSB_Progress(D, Map("session_id", StrUpper(D.Id)))],
		["a version 2", _HCSB_Progress(D, Map("schema_version", 2))], ["a text version", _HCSB_Progress(D, Map("schema_version", "1"))],
		["an unknown phase", _HCSB_Progress(D, Map("phase", "retiring"))], ["no results", _HCSB_Progress(D, Map("results", Map()))],
		["a text count", _HCSB_Progress(D, Map("completed", "0"))], ["a smaller total", _HCSB_Progress(D, Map("total", Total - 1))],
		["a text total", _HCSB_Progress(D, Map("total", String(Total)))], ["a miscount", _HCSB_Progress(D, Map("completed", 1))],
		["a row that is a text", One("PASS")], ["an unknown check", One(Row(Map("id", "invented")))],
		["the same check twice", One(Row(), Row())], ["an unknown status", One(Row(Map("status", "pass")))],
		["an unknown evidence", One(Row(Map("evidence_class", "guess")))], ["a pass never executed", One(Row(Map("evidence_class", "unexecuted")))]]
		AssertThrows(((Value) => D.AcceptProgress(Value)).Bind(Pair[2]), Pair[1] . " must be refused")
	AssertEqual("collecting", D.Result["phase"], "a refused progress changes nothing")
	AssertFalse(D.Result.Has("results"))
	AssertTrue(D.AcceptProgress(One(Row(), Row(Map("id", "ai", "status", "FAIL", "evidence_class", "unexecuted")))))
	AssertEqual(2, D.Result["completed"])
	for Phase in ["guided", "failed"] {
		AssertTrue(D.AcceptProgress(_HCSB_Progress(D, Map("phase", Phase, "folder_available", true, "archive_created", true, "owner_pending", false))))
		AssertEqual(Phase, D.Result["phase"])
		AssertFalse(D.Result["folder_available"], "the worker cannot claim what only its completion proves")
		AssertFalse(D.Result["archive_created"])
		AssertTrue(D.Result["owner_pending"])
	}
	D.ProgressFault := true
	AssertTrue(D.AcceptProgress(_HCSB_Progress(D)))
	AssertEqual("failed", D.Result["phase"], "after a fault no progress hides the failure")
}
Test("diagnostics session: only exact worker progress is shown (healthcheck-collection-session)",
	_HCSB_Session.Bind(_HCSB_ProgressRules))

_HCSB_Deadlines(D) {
	Terminations := 0, Accept := false
	Terminate(*) {
		Terminations += 1
		return Accept
	}
	D.Task := {requestTerminate: Terminate}
	; A margin keeps the clock's own progress on the early side
	D.Started := A_TickCount - D.Contract["deadline_ms"] + 20000
	D.Tick()
	AssertFalse(D.Cancelled, "the worker still has time")
	D.Started := A_TickCount - D.Contract["deadline_ms"]
	D.Tick()
	AssertTrue(D.Cancelled, "the deadline cancels")
	AssertEqual(0, Terminations, "a cancelled worker first gets its grace")
	D.CancelTick := A_TickCount - D.Contract["retirement_grace_ms"] + 4000
	D.Tick()
	AssertEqual(0, Terminations)
	D.CancelTick := A_TickCount - D.Contract["retirement_grace_ms"]
	Sent := _HCSB_Published(D, () => D.Tick())
	AssertEqual(1, Terminations, "the grace is over")
	AssertEqual("cleanup_pending", D.Result["phase"], "a refused termination is shown")
	AssertEqual("cleanup_pending", Sent[1]["phase"])
	Accept := true, D.Result["phase"] := "guided"
	D.Tick()
	AssertEqual(2, Terminations)
	AssertEqual("guided", D.Result["phase"], "an accepted termination waits for the completion")
	D.Terminal := true
	D.Tick()
	AssertEqual(2, Terminations, "a finished session does nothing more")
}
Test("diagnostics session: the deadline cancels, then its grace terminates (healthcheck-collection-session)",
	_HCSB_Session.Bind(_HCSB_Deadlines))

_HCSB_SuspendCancels(D) {
	WasSuspended := A_IsSuspended
	Suspend(true)
	try D.Tick()
	finally Suspend(WasSuspended)
	AssertTrue(D.Cancelled, "a paused driver collects nothing")
}
Test("diagnostics session: pausing the driver cancels it (healthcheck-collection-session)",
	_HCSB_Session.Bind(_HCSB_SuspendCancels))

_HCSB_ProgressFiles(Kind, D) {
	Value := _HCSB_Progress(D, Map("phase", "guided"))
	if Kind == "foreign"
		Value["session_id"] := "ergopti-diagnostic-other"
	else if Kind == "version"
		Value["schema_version"] := 2
	D.Write("progress.json", Value)
	Size := FileGetSize(D.Directory . "\progress.json")
	if Kind == "oversize"
		D.Contract["max_output_bytes"] := Size - 1
	else if Kind == "bound"
		D.Contract["max_output_bytes"] := Size
	Sent := _HCSB_Published(D, () => D.Tick())
	if Kind == "bound" {
		AssertFalse(D.ProgressFault || D.Cancelled)
		AssertEqual(1, Sent.Length)
		AssertEqual("guided", Sent[1]["phase"])
		return
	}
	AssertTrue(D.ProgressFault && D.Cancelled, "invalid progress cancels the worker")
	AssertEqual("failed", Sent[1]["phase"])
	AssertEqual("invalid_progress", Sent[1]["reason"])
	AssertEqual(1, Sent.Length)
	Sent := _HCSB_Published(D, () => D.Tick())
	AssertEqual(0, Sent.Length, "a fault is reported once")
}
for _HCSB_Kind in ["bound", "oversize", "foreign", "version"]
	Test("diagnostics session: a progress file is admitted by size and identity, " . _HCSB_Kind . " (healthcheck-collection-session)",
		_HCSB_Session.Bind(_HCSB_ProgressFiles.Bind(_HCSB_Kind)))

_HCSB_WriteBound(D) {
	Value := Map("k", "é")
	; {"k":"é"} is ten bytes: the accent takes two
	D.Contract["max_output_bytes"] := 10
	D.Write("control.json", Value)
	AssertEqual('{"k":"é"}`n', FileRead(D.Directory . "\control.json", "UTF-8"))
	D.Contract["max_output_bytes"] := 9
	AssertThrows(() => D.Write("second.json", Value), "a control file over its bound is refused")
	AssertFalse(FileExist(D.Directory . "\second.json"))
}
Test("diagnostics session: control files are bounded in bytes (healthcheck-collection-session)",
	_HCSB_Session.Bind(_HCSB_WriteBound))

_HCSB_CancelFile(D) {
	AssertTrue(D.Cancel())
	Receipt := _HCSB_Receipt(D, "cancel")
	AssertEqual(D.Id, Receipt["session_id"])
	AssertEqual(1, Receipt["cancellation_requested"])
	AssertFalse(D.Result.Has("cancel_control_failed"))
	FileDelete(D.Directory . "\cancel")
	D.Terminal := true
	D.Cancel()
	AssertFalse(FileExist(D.Directory . "\cancel"), "a finished worker is told nothing")
}
Test("diagnostics session: a cancellation is written for the live worker (healthcheck-collection-session)",
	_HCSB_Session.Bind(_HCSB_CancelFile))
