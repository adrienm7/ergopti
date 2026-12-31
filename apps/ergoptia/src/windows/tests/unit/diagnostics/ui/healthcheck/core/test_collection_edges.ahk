; tests/unit/diagnostics/ui/healthcheck/core/test_collection_edges.ahk

; ==============================================================================
; MODULE: Diagnostic Collection Edge Tests
; DESCRIPTION:
; A collection session at its edges: the identity it draws, a worker that ends or
; fails halfway, a stale tick, an incomplete receipt, and the guided window.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include %A_LineFile%\..\..\..\..\..\..\support\platform_child.ahk
#Include %A_LineFile%\..\..\..\..\..\..\fixtures\diagnostics_page_host.ahk
#Include %A_LineFile%\..\..\..\..\..\..\fixtures\diagnostics_collection_session.ahk

global _HCED_FIXTURE := "collection.ahk"

_HCED_Child() {
	global _HCED_FIXTURE
	PlatformChildExpect(_HCED_FIXTURE, "fresh", "0 0")
	PlatformChildExpect(_HCED_FIXTURE, "retire", "exit 0", "timer 0", "1", "0 0 0")
	PlatformChildExpect(_HCED_FIXTURE, "observe", "window A", "10", "window A", "11", "window A", "22")
}
Test("collection session: its callbacks are removed and its keys watched in its own window (collection-native)", _HCED_Child)

; Runs Body with an isolated logger and a session of its own.
_HCED_Session(Body) {
	_LEX_Isolated(_HCSB_Session.Bind(Body))
}
_HCED_Stub(Target, Double, Body) {
	return _HCPW_WithStubs([[Target, Double]], Body)
}





; ===========================
; ===========================
; ======= 1/ Identity =======
; ===========================
; ===========================

_HCED_Identity(D) {
	Fill(Id) {
		loop Id.Size
			NumPut("UChar", A_Index, Id, A_Index - 1)
		return 0
	}
	Made := _HCED_Stub(PLC_CreateGuid, Fill, DiagnosticCollectionWindows)
	AssertEqual("0102030405060708090a0b0c0d0e0f10", SubStr(Made.Id, -32), "the sixteen bytes Windows drew, in order")
	AssertEqual("Diagnostic session identity allocation failed.",
		_LXO_Message(_HCED_Stub.Bind(PLC_CreateGuid, (Id) => 1, DiagnosticCollectionWindows)))
	AssertEqual(1, D.Result["schema_version"])
	Foreign := _LXO_Message(_HCED_Stub.Bind(FSReadStrict, (Path) => '{"schema_version":2,"checks":[]}',
		DiagnosticCollectionWindows))
	AssertEqual("Unsupported diagnostic collection contract.", Foreign)
	Called := []
	D.DefineProp("Tick", { Call: (*) => Called.Push("tick") })
	D.DefineProp("Exit", { Call: (Self, Reason, Code) => Called.Push("exit " . Reason . Code) })
	D.CollectionTimer.Call()
	D.ExitCallback.Call("Close", 3)
	AssertEqual("tick|exit Close3|", _CWL_Join(Called))
	D.DeleteProp("Tick"), D.DeleteProp("Exit")
}
Test("collection session: its identity is the one Windows drew (collection-identity)", _HCED_Session.Bind(_HCED_Identity))





; =========================
; =========================
; ======= 2/ Launch =======
; =========================
; =========================

; Starts D with Task as its worker; answers what was spawned.
_HCED_Start(D, Task, Expected) {
	Spawned := []
	if DirExist(D.Directory)
		DirDelete(D.Directory, true)
	_HCED_Stub(ShellRunner_SpawnTreeOwned, (Args*) => (Spawned.Push(Args), Task),
		() => AssertEqual(Expected, D.Start()))
	return Spawned
}

_HCED_Launch(D) {
	Spawned := _HCED_Start(D, { start: (*) => true, requestTerminate: (*) => true }, true)
	Line := _CWL_Join(Spawned[1][2])
	for Part in ["-NoLogo|", "-NoProfile|", "-NonInteractive|", "-File|" . D.Worker . "|"]
		AssertContains(Line, Part)
	AssertEqual(true, Spawned[1][7])
	AssertEqual(true, Spawned[1][8])
	Paths := Map()
	for Component in _HCSB_Receipt(D, "request.json")["components"]
		Paths[Component["id"]] := Component["path"]
	AssertTrue(RegExMatch(Paths["native_owner"], "\\\w+_nav_owner\.dll$") > 0, Paths["native_owner"])
	AssertTrue(RegExMatch(Paths["native_manifest"], "\\\w+_nav_owner\.manifest\.json$") > 0, Paths["native_manifest"])
	Ended := []
	D.DefineProp("Completed", { Call: (Self, Args*) => Ended.Push(Args) })
	Spawned[1][3].Call(4, "out", "err")
	D.DeleteProp("Completed")
	AssertEqual("4|out|err|", _CWL_Join(Ended[1]), "the worker's end reaches its session")
	AssertContains(_ENR_Logged(), "[DiagnosticsCollection] Starting bounded local diagnostic collection.")
}
Test("collection session: the worker is started quiet, whole and owned (collection-launch)",
	_HCED_Session.Bind(_HCED_Launch))

_HCED_Synchronous(D) {
	_HCED_Start(D, { start: (*) => (D.Completed(0, "", ""), true), requestTerminate: (*) => true }, true)
	AssertTrue(D.Terminal)
	AssertEqual("failed", D.Result["phase"], "it gave no archive")
	AssertEqual(1, D.Result["worker_tree_retired"], "and its end is the one reported")
	AssertFalse(InStr(_ENR_Logged(), "could not start"))
}
Test("collection session: a worker that ends while it starts needs no timer (collection-synchronous)",
	_HCED_Session.Bind(_HCED_Synchronous))

_HCED_RefusedLaunch(D) {
	Ticks := 0
	D.DefineProp("Tick", { Call: (*) => Ticks += 1 })
	try {
		_HCED_Start(D, { start: (*) => false, requestTerminate: (*) => true }, false)
		AssertTrue(_CRWT_WaitUntil(() => Ticks > 0), "the retained worker is still watched")
	} finally {
		SetTimer(D.CollectionTimer, 0)
		D.DeleteProp("Tick")
	}
	Logged := _ENR_Logged()
	AssertContains(Logged, "[ERROR] [DiagnosticsCollection] Diagnostic worker could not start.")
	AssertFalse(InStr(Logged, "launch failed before worker ownership"))
}
Test("collection session: a worker that refused to start is watched until it goes (collection-refused)",
	_HCED_Session.Bind(_HCED_RefusedLaunch))

_HCED_LostLaunch(D) {
	_HCED_Start(D, { start: (*) => (D.Completed(1, "", ""), false), requestTerminate: (*) => true }, false)
	AssertFalse(InStr(_ENR_Logged(), "launch failed before worker ownership"), "the session ended by its worker")
	AssertTrue(D.Result.Has("worker_tree_retired"))
}
Test("collection session: a worker that ended and refused is retired once (collection-lost)",
	_HCED_Session.Bind(_HCED_LostLaunch))

; Canceling a refused worker ends the session: no timer may be armed for it.
_HCED_CancelledLaunch(D) {
	D.DefineProp("Cancel", { Call: (*) => (D.Terminal := true, D.RetireCallbacks()) })
	_HCED_Start(D, { start: (*) => false }, false)
	AssertEqual(0, D.CollectionTimer)
}
Test("collection session: a worker gone with its cancellation needs no timer (collection-canceled-launch)",
	_HCED_Session.Bind(_HCED_CancelledLaunch))

_HCED_NoWorker(D) {
	AssertEqual(false, D.Start(), "its folder exists already")
	AssertContains(_ENR_Logged(), "Diagnostic collection launch failed before worker ownership.")
	AssertEqual("Diagnostic control payload exceeded its contract.", _LXO_Message(_HCED_Oversized.Bind(D)))
}
_HCED_Oversized(D) {
	D.Contract["max_output_bytes"] := 2
	D.Write("a.json", [1])
}
Test("collection session: a launch that failed first says so (collection-no-worker)", _HCED_Session.Bind(_HCED_NoWorker))





; ========================
; ========================
; ======= 3/ Ticks =======
; ========================
; ========================

_HCED_Ticks(D) {
	global _HC_Collection
	Terminated := 0
	D.Task := { requestTerminate: (*) => (Terminated += 1, true) }
	D.Terminal := true, D.Started := A_TickCount - D.Contract["deadline_ms"] - 1
	D.Tick()
	AssertFalse(D.Cancelled, "a retired session is not canceled")
	D.Terminal := false, D.CancelTick := A_TickCount - D.Contract["retirement_grace_ms"] - 1
	D.DefineProp("Cancel", { Call: (*) => D.Terminal := true })
	D.Tick()
	AssertEqual(0, Terminated, "a session its cancellation ended has no worker left")
	D.DeleteProp("Cancel")
	D.Terminal := false, D.Started := A_TickCount
	D.Task := { requestTerminate: (*) => D.Terminal := true }
	D.Write("progress.json", _HCSB_Progress(D))
	AssertEqual(0, _HCSB_Published(D, () => D.Tick()).Length, "nor progress to show")
	D.Terminal := true
}
Test("collection session: a tick stops where the session ended (collection-ticks)", _HCED_Session.Bind(_HCED_Ticks))

_HCED_Fault(D) {
	D.Write("progress.json", _HCSB_Progress(D))
	Busy(*) {
		throw OSError(32)
	}
	D.DefineProp("AcceptProgress", { Call: Busy })
	D.Tick()
	D.DeleteProp("AcceptProgress")
	AssertTrue(D.ProgressFault, "only a file being written may be read again later")
	AssertTrue(RegExMatch(_ENR_Logged(), "Diagnostic progress was refused; \w+ the retained worker\.") > 0)
	AssertTrue(D.CancelTick > 0, "the grace of its worker starts now")
}
Test("collection session: a refused progress cancels the worker (collection-fault)", _HCED_Session.Bind(_HCED_Fault))

_HCED_Messages(D) {
	Said(Changes) => _LXO_Message(() => D.AcceptProgress(_HCSB_Progress(D, Changes)))
	AssertEqual("Foreign diagnostic progress refused.", Said(Map("session_id", "x")))
	AssertEqual("Invalid diagnostic progress phase.", Said(Map("phase", "x")))
	AssertEqual("Invalid diagnostic progress census.", Said(Map("results", 0)))
	AssertEqual("Invalid diagnostic progress result.", Said(Map("results", [1], "completed", 1)))
}
Test("collection session: a refused progress names its part (collection-messages)", _HCED_Session.Bind(_HCED_Messages))

_HCED_CancelOnce(D) {
	D.DefineProp("Write", { Call: (*) => _CWRU_Throw("full") })
	D.Cancel()
	Said := "Diagnostic cancellation control could not be written"
	AssertEqual(1, _ENR_Count(_ENR_Logged(), Said), "said at the first refusal")
	D.CancelTick := 1
	LoggerError("CollectionTest", "Separator.")
	D.Cancel()
	D.DeleteProp("Write")
	AssertEqual(1, D.CancelTick, "the grace is not extended")
	AssertEqual(1, _ENR_Count(_ENR_Logged(), Said), "and not again")
}
Test("collection session: a cancellation that cannot be written is said once (collection-cancel-once)",
	_HCED_Session.Bind(_HCED_CancelOnce))





; =============================
; =============================
; ======= 4/ Completion =======
; =============================
; =============================

_HCED_Receipt(D, Bytes, Changes, Dropped := "") {
	if FileExist(D.Archive)
		FileDelete(D.Archive)
	FileAppend(Bytes, D.Archive, "UTF-8-RAW")
	Ack := Map("schema_version", 1, "session_id", D.Id, "archive_committed", 1, "bytes", StrLen(Bytes),
		"sha256", CryptoSha256Bytes(FSReadBytesStrict(D.Archive)))
	for Key, Value in Changes
		Ack[Key] := Value
	if Dropped != ""
		Ack.Delete(Dropped)
	D.Terminal := false
	D.Completed(0, _HC_ValueToJson(Ack), "")
	return D.Result["archive_created"]
}
_HCED_Receipts(D) {
	AssertEqual(1, _HCED_Receipt(D, "x", Map()), "one byte is an archive")
	AssertEqual(0, _HCED_Receipt(D, "", Map()), "an empty file is none")
	for Key in ["schema_version", "session_id", "archive_committed", "bytes", "sha256"]
		AssertEqual(0, _HCED_Receipt(D, "x", Map("other", 1), Key), "without " . Key)
	AssertFalse(InStr(_ENR_Logged(), "was refused"), "a receipt without a field is no unreadable one")
	AssertEqual(0, _HCED_Receipt(D, "x", Map("sha256", "none")), "no digest")
}
Test("collection session: a receipt with a field replaced is refused (collection-receipts)",
	_HCED_Session.Bind(_HCED_Receipts))

_HCED_Silent(D) {
	Closed := []
	D.Gui := { Destroy: (*) => Closed.Push(1) }
	D.Completed(3, "", "")
	AssertEqual(1, Closed.Length, "the guided window goes with its worker")
	AssertEqual(0, D.Gui)
	Logged := _ENR_Logged()
	AssertContains(Logged, "Local diagnostic collection retired (exit=3, archive=0).")
	AssertFalse(InStr(Logged, "refused"), "a worker that said nothing sent no wrong receipt")
	D.Terminal := false
	D.Completed(0, "{}", "")
	AssertFalse(RegExMatch(_ENR_Logged(), "Diagnostic archive \w+ was refused"), "nor did one that sent an empty one")
	D.Terminal := false
	D.Completed(0, "not json", "")
	AssertTrue(RegExMatch(_ENR_Logged(), "\[WARNING\] \[DiagnosticsCollection\] Diagnostic archive \w+ was refused\.") > 0)
	AssertEqual(1, _HCED_Receipt(D, "x", Map()))
	AssertContains(_ENR_Logged(), "retired (exit=0, archive=1).")
}
Test("collection session: the end of a worker is logged with its archive (collection-silent)",
	_HCED_Session.Bind(_HCED_Silent))

_HCED_Partial(D) {
	D.Write("archive-error.json", Map("session_id", D.Id, "reason", "archive_creation_failed"))
	D.Completed(1, "", "")
	AssertEqual(false, D.Result["partial_retained"], "a partial archive nobody told of is not promised")
}
Test("collection session: a failure receipt without its partial flag promises nothing (collection-partial)",
	_HCED_Session.Bind(_HCED_Partial))

_HCED_Exit(D) {
	D.Task := { requestTerminate: (*) => false }
	AssertEqual(1, D.Exit("Close", 0))
	AssertContains(_ENR_Logged(), "Diagnostic worker retirement refused application exit.")
	D.Task := { requestTerminate: _CWRU_Throw.Bind("stop broke") }
	AssertEqual(1, D.Exit("Close", 0))
	AssertContains(_ENR_Logged(), "Diagnostic exit cancellation could not be acknowledged.")
}
Test("collection session: an exit it holds back is logged (collection-exit)", _HCED_Session.Bind(_HCED_Exit))

_HCED_Open(D) {
	D.Result["folder_available"] := true
	AssertEqual(false, D.OpenFolder(), "nothing opens while the worker runs")
	FileAppend("other", D.Archive, "UTF-8-RAW")
	D.Terminal := true, D.Result["archive_created"] := true, D.ArchiveDigest := "0"
	AssertEqual(false, D.OpenFolder())
	AssertContains(_ENR_Logged(), "Diagnostic archive changed after committed collection.")
}
Test("collection session: an archive that changed is not shown (collection-open)", _HCED_Session.Bind(_HCED_Open))





; ====================================
; ====================================
; ======= 5/ The Guided Window =======
; ====================================
; ====================================

_HCED_Window(D) {
	Made := []
	Control := (Name) => { DefineProp: Object.Prototype.DefineProp, Name: Name, OnEvent: (*) => 0, Focus: (*) => 0 }
	Add(Kind, Self, Options, Text := "") {
		Made.Push(Kind . " " . Options . " " . StrReplace(Text, "`n", "~"))
		return Control(Kind)
	}
	Window := { Show: (*) => 0, OnEvent: (*) => 0, Destroy: (*) => 0 }
	for Kind in ["Text", "Edit", "Checkbox", "Button"]
		Window.DefineProp("Add" . Kind, { Call: Add.Bind(Kind) })
	D.Result["phase"] := "guided"
	_HCED_Stub(Gui_Create, (Options, Title) => (Made.Push("title " . Title), Window), () => AssertEqual(true, D.Guided()))
	AssertEqual("title " . t("healthcheck.collection.start"), Made[1])
	AssertEqual("Text w560 " . StrReplace(t("healthcheck.collection.guide"), "`n", "~") . "~~" . D.Contract["fixture"], Made[2])
	AssertEqual("Edit w560 r3 ", Made[3])
	AssertEqual("Checkbox w560 " . t("healthcheck.collection.visual"), Made[4])
	AssertEqual("Button w180 " . t("common.ok"), Made[5])
	AssertEqual("Button x+12 w180 " . t("common.cancel"), Made[6])
	D.CloseGuided()
}
Test("collection session: the guided window has its texts and widths (collection-window)",
	_HCED_Session.Bind(_HCED_Window))
