; tests/unit/metrics/engine/privacy/test_ledger_steps.ahk

; ==============================================================================
; MODULE: Ledger Step Tests
; DESCRIPTION:
; What a pass over data.sql answers when one of its steps is refused: a publication,
; a marker, a resume point, a pause that Windows itself brings.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include %A_ScriptDir%/support/metrics/ledger_home.ahk
#Include %A_ScriptDir%/support/metrics/child_cases.ahk

Test("Ledger steps: a sealed text that opens to another one is refused (ledger-steps)",
	ChildCases_Run.Bind("private/ledger_proof_body.ahk", 1))





; ==============================
; ==============================
; ======= 1/ Publication =======
; ==============================
; ==============================

; A publication that waits, its stage of 5 bytes on the disk.
_KLSP_Pending(Home) {
	VaultHome_Put(Home.Ledger, "old"), VaultHome_Put(Home.Stage, "sealt")
	KLMigration.commitPending := Map("posture", _KL_Mig_WantedPosture(), "source", Home.Ledger, "stage", Home.Stage, "scanned", 1,
		"converted", 1, "expected_bytes", 5, "published", false, "marker_committed", false)
}

_KLSP_Published(Home) {
	_KLSP_Pending(Home)
	KLMigration.commitPending["expected_bytes"] := 6
	AssertTrue(_KL_Mig_ContinueFinish() == false)
	AssertEqual(0, KLMigration.commitPending, "nothing is left to publish")
	AssertEqual("old", VaultHome_Text(Home.Ledger))
	AssertFalse(FileExist(Home.Stage))
	AssertEqual(1, JournalHome_Logged(Home,
		"[ERROR] [Keystats] At-rest migration could not validate and publish the converted ledger - data.sql is unchanged."))
	; A dashboard reads the history at that moment
	_KLSP_Pending(Home)
	Reader := FileOpen(Home.Ledger, "r-d")
	try AssertTrue(_KL_Mig_ContinueFinish() == false)
	finally Reader.Close()
	AssertEqual("old", VaultHome_Text(Home.Ledger), "a refused replacement keeps the history")
	AssertFalse(FileExist(Home.Stage))
	AssertEqual(1, JournalHome_Logged(Home, "publish the converted ledger (Win32 "), "and names the error of Windows")
	_KLSP_Pending(Home)
	KLMigration.marker_commit_fn := (*) => false
	AssertTrue(_KL_Mig_ContinueFinish() == false)
	AssertEqual(0, KLMigration.commitPending, "only the marker is owed")
	AssertEqual("sealt " . _KL_Mig_WantedPosture(), VaultHome_Text(Home.Ledger) . " " . KLMigration.pendingMarker)
	_KLSP_Pending(Home)
	KL_Mig_Cancel()
	AssertEqual(0, KLMigration.commitPending)
	AssertEqual("old", VaultHome_Text(Home.Ledger), "a canceled publication leaves the ledger")
}
Test("Ledger steps: a publication that is refused leaves nothing pending (ledger-steps)", LedgerHome_Run.Bind(_KLSP_Published))





; ========================
; ========================
; ======= 2/ Pause =======
; ========================
; ========================

_KLSP_Paused(Home) {
	LedgerHome_Write(Home, "one")
	AssertTrue(KL_Mig_Start(false) == true)
	LedgerHome_TakeTimers(Home)
	AssertTrue(KL_Mig_Tick() == true)
	AssertEqual("KL_Mig_Tick " . -KL_MIG_SLICE_INTERVAL_MS, LedgerHome_TakeTimers(Home))
	KL_Mig_Cancel()
	AssertTrue(KL_Mig_Start(false) == true)
	Suspend(true)
	try {
		AssertTrue(_KL_Mig_PauseRequested() == true, "a suspended driver converts nothing")
		AssertTrue(KLMigration.paused == true)
		AssertTrue(_KL_Mig_PauseRequested() == true)
		AssertTrue(KL_Mig_OnSuspend() == true)
	} finally Suspend(false)
	KL_Mig_Cancel()
}
Test("Ledger steps: the driver's own pause stops a pass at once (ledger-steps)", LedgerHome_Run.Bind(_KLSP_Paused))

; A timer that lands inside a slice must not run a second one over the same files.
_KLSP_Nested(Home) {
	LedgerHome_Write(Home, "one", "two")
	KL_Mig_Start(false)
	Inner := "none", Buffered := ""
	Read(*) {
		if KLMigration.inSlice && Inner == "none" {
			Inner := "asking", Before := KLMigration.scanned
			Inner := KL_Mig_Slice() . " " . (KLMigration.scanned - Before)
		}
		return false
	}
	KLMigration.DefineProp("paused", {Get: Read, Set: (*) => 0})
	try KL_Mig_Slice()
	finally KLMigration.DefineProp("paused", {Value: false})
	AssertEqual("1 0", Inner, "the slice in flight goes on alone")
	LedgerHome_Drain()
	AssertEqual("one two", LedgerHome_Text(VaultHome_Text(Home.Ledger), 1) . " " . LedgerHome_Text(VaultHome_Text(Home.Ledger), 2))
}
Test("Ledger steps: one slice runs at a time (ledger-steps)", LedgerHome_Run.Bind(_KLSP_Nested))





; =========================
; =========================
; ======= 3/ Resume =======
; =========================
; =========================

_KLSP_Unreadable(Home) {
	LedgerHome_Write(Home, "one")
	VaultHome_Put(Home.Stage, "x")
	VaultHome_Put(Home.Point, _KL_Mig_WantedPosture() . "|1|1|1|1|1|" . Format("{:064}", 0))
	KLMigration.sourcePath := Home.Ledger, KLMigration.stagePath := Home.Stage
	Held := FileOpen(Home.Ledger, "r-rwd")
	try AssertTrue(_KL_Mig_ReadCheckpoint(_KL_Mig_WantedPosture()) == 0)
	finally Held.Close()
	AssertEqual(1, JournalHome_Logged(Home, "[WARNING] [Keystats] At-rest migration starts over: its resume point is unreadable ("))
}
Test("Ledger steps: a resume point that cannot be compared starts over (ledger-steps)",
	LedgerHome_Run.Bind(_KLSP_Unreadable))

; The ledger's reader when Windows does not place it where the point says.
class _KLSP_Reader {
	asked := ""
	Pos {
		get => 0
		set => this.asked .= Value . " "
	}
	Close() => 0
}

_KLSP_NotPlaced(Home) {
	LedgerHome_Write(Home, "one", "two")
	global KL_MIG_STATEMENTS_PER_SLICE := 1
	KL_Mig_Start(false)
	KL_Mig_Slice()
	KL_Mig_Cancel()
	Point := _KL_Mig_ReadCheckpoint(_KL_Mig_WantedPosture())
	AssertTrue(IsObject(Point))
	KLMigration.readFh := Reader := _KLSP_Reader(), KLMigration.sourceBytesDone := 3
	AssertTrue(_KL_Mig_Resume() == false)
	AssertEqual(Point.source . " 3 ", Reader.asked, "the reader goes back to where the pass starts")
	AssertEqual(1, JournalHome_Logged(Home, "[Keystats] At-rest migration starts over: the files could not be positioned."))
	Alone := FileOpen(Home.Stage, "rw-rwd")
	Alone.Close()
	KLMigration.readFh := ""
}
Test("Ledger steps: files that cannot be placed at the point start over (ledger-steps)",
	LedgerHome_Run.Bind(_KLSP_NotPlaced))

_KLSP_NotStarted(Home) {
	VaultHome_Block(Home.Ledger)
	KLMigration.sourceBytesDone := 7, KLMigration.checkpointBytes := 5
	AssertTrue(KL_Mig_Start(false) == false)
	AssertEqual("0 0", KLMigration.sourceBytesDone . " " . KLMigration.checkpointBytes, "no progress of the pass before")
	AssertTrue(_KL_Mig_RestorePendingMarkerReceipt(Map()) == true)
	AssertEqual(" 0 0 0", KLMigration.pendingMarker . " " . KLMigration.pendingMarkerScanned . " " . KLMigration.pendingMarkerConverted . " "
		. KLMigration.pendingMarkerAnnounceSuccess)
}
Test("Ledger steps: a pass that does not start says it did nothing (ledger-steps)", LedgerHome_Run.Bind(_KLSP_NotStarted))
