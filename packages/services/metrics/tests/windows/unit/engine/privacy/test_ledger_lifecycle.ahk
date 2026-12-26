; tests/unit/metrics/engine/privacy/test_ledger_lifecycle.ahk

; ==============================================================================
; MODULE: Ledger Migration Lifecycle Tests
; DESCRIPTION:
; Which work a pause keeps, which timer a resume arms, and when the ledger is
; compared with the vault: no debt is forgotten, and no pass runs for nothing.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include %A_ScriptDir%/support/metrics/ledger_home.ahk





; ================================
; ================================
; ======= 1/ Pause, resume =======
; ================================
; ================================

global _KLLF_DISARMED := "KL_Mig_Tick 0, KL_Mig_RetryMarker 0, KL_Mig_SyncToPosture 0"

; Leaves one kind of work, and nothing else.
_KLLF_Leave(Kind) {
	KLMigration.paused := false
	KLMigration.active := Kind == "active", KLMigration.syncPending := Kind == "sync"
	KLMigration.pendingMarker := Kind == "marker" ? "vault:0123456789abcdef" : ""
	KLMigration.commitPending := Kind == "commit" ? Map() : 0
}

_KLLF_Pause(Home) {
	AssertFalse(KL_Mig_OnSuspend())
	AssertFalse(KLMigration.paused, "without work there is nothing to pause")
	AssertEqual("", LedgerHome_TakeTimers(Home))
	for Kind, Resumed in Map("active", "KL_Mig_Tick -25", "sync", "KL_Mig_SyncToPosture -1", "marker", "KL_Mig_RetryMarker -1000",
		"commit", "_KL_Mig_ContinueFinish -1") {
		_KLLF_Leave(Kind)
		AssertEqual(Kind == "active" || Kind == "commit", KL_Mig_IsActive() ? true : false, Kind)
		AssertFalse(KL_Mig_OnResume(), "what was not paused is not resumed: " . Kind)
		AssertFalse(_KL_Mig_PauseRequested(), Kind)
		AssertTrue(KL_Mig_OnSuspend(), Kind)
		AssertTrue(KLMigration.paused && _KL_Mig_PauseRequested(), Kind)
		AssertEqual(_KLLF_DISARMED, LedgerHome_TakeTimers(Home), Kind)
		Suspend(true)
		try AssertFalse(KL_Mig_OnResume(), "still suspended: " . Kind)
		finally Suspend(false)
		AssertTrue(KLMigration.paused, Kind)
		AssertTrue(KL_Mig_OnResume(), Kind)
		AssertEqual(Resumed, LedgerHome_TakeTimers(Home))
		AssertFalse(KLMigration.paused, Kind)
	}
}
Test("Ledger lifecycle: a pause keeps each kind of work and a resume arms it (ledger-lifecycle-pause)",
	LedgerHome_Run.Bind(_KLLF_Pause))

_KLLF_ResumeOrder(Home) {
	KLMigration.active := true, KLMigration.syncPending := true, KLMigration.pendingMarker := "vault:0123456789abcdef"
	KLMigration.commitPending := Map()
	for Expected in ["_KL_Mig_ContinueFinish -1", "KL_Mig_Tick -25", "KL_Mig_RetryMarker -1000", "KL_Mig_SyncToPosture -1", ""] {
		KLMigration.paused := true
		AssertEqual(Expected != "", KL_Mig_OnResume() ? true : false)
		AssertEqual(Expected, LedgerHome_TakeTimers(Home), "what is nearest to the disk comes first")
		AssertFalse(KLMigration.paused)
		if A_Index == 1
			KLMigration.commitPending := 0
		else if A_Index == 2
			KLMigration.active := false
		else if A_Index == 3
			KLMigration.pendingMarker := ""
		else
			KLMigration.syncPending := false
	}
	KLMigration.paused := true, KLMigration.syncPending := true
	KLMigration.timer_fn := (*) => false
	AssertFalse(KL_Mig_OnResume())
	AssertTrue(KLMigration.paused, "a timer that was refused leaves the work paused")
}
Test("Ledger lifecycle: a resume arms one owner, the most durable first (ledger-lifecycle-pause)",
	LedgerHome_Run.Bind(_KLLF_ResumeOrder))

_KLLF_PauseDuringPass(Home) {
	Content := LedgerHome_Write(Home, "one")
	KL_Mig_Start(false)
	Suspend(true)
	try {
		AssertTrue(KL_Mig_Slice(), "the pass is kept")
		AssertTrue(KLMigration.paused, "the pause is noticed by the slice itself")
		AssertEqual(0, KLMigration.scanned)
	} finally Suspend(false)
	KLMigration.paused := false
	; A pause that comes with the publication
	while !IsObject(KLMigration.check)
		KL_Mig_Slice()
	KLMigration.flush_fn := (*) => KLMigration.paused := true
	AssertFalse(KL_Mig_Slice())
	AssertTrue(KL_Mig_IsActive() && !KLMigration.active, "the ingest still waits")
	AssertEqual(Content, VaultHome_Text(Home.Ledger))
	AssertFalse(_KL_Mig_ContinueFinish(), "nothing moves during the pause")
	AssertEqual(Content, VaultHome_Text(Home.Ledger))
	LedgerHome_TakeTimers(Home)
	AssertTrue(KL_Mig_OnResume())
	_KL_Mig_ContinueFinish()
	AssertFalse(KL_Mig_IsActive())
	AssertEqual("one", LedgerHome_Text(VaultHome_Text(Home.Ledger), 1))
	AssertEqual("vault:" . KL_VAULT_FolderId, KL_Mig_ReadMarker())
	AssertEqual(1, JournalHome_Logged(Home, "At-rest migration finished: 1 row(s) converted, 1 statement(s) scanned."))
	AssertFalse(_KL_Mig_ContinueFinish(), "a finished pass is not finished twice")
}
Test("Ledger lifecycle: a pause before the move keeps data.sql until the resume (ledger-lifecycle-pause)",
	LedgerHome_Run.Bind(_KLLF_PauseDuringPass))

_KLLF_Cancel(Home) {
	AssertFalse(KL_Mig_Cancel(), "nothing was running")
	AssertEqual(0, JournalHome_Logged(Home, "cancelled"))
	for Published in [false, true] {
		VaultHome_Put(Home.Stage, "stage")
		KLMigration.commitPending := Map("published", Published, "stage", Home.Stage)
		KLMigration.syncPending := true, KLMigration.paused := true
		KLMigration.pendingMarker := "vault:0123456789abcdef", KLMigration.pendingMarkerScanned := 1
		KLMigration.pendingMarkerConverted := 1, KLMigration.pendingMarkerAnnounceSuccess := true
		LedgerHome_TakeTimers(Home)
		AssertFalse(KL_Mig_Cancel())
		AssertEqual(Published, FileExist(Home.Stage) != "", "an unpublished stage is dropped")
		AssertFalse(KL_Mig_IsActive() || KLMigration.syncPending || KLMigration.paused)
		AssertEqual("|0|0|0", KLMigration.pendingMarker . "|" . KLMigration.pendingMarkerScanned . "|"
			. KLMigration.pendingMarkerConverted . "|" . KLMigration.pendingMarkerAnnounceSuccess)
		AssertEqual("KL_Mig_RetryMarker 0, KL_Mig_SyncToPosture 0", LedgerHome_TakeTimers(Home))
	}
}
Test("Ledger lifecycle: a cancel forgets every debt and disarms it (ledger-lifecycle-cancel)",
	LedgerHome_Run.Bind(_KLLF_Cancel))

_KLLF_Timer(Home) {
	KLMigration.timer_fn := 0
	Calls := 0, Later := 0
	Callback := () => Calls += 1
	; A timer that would run again is due long before this later one.
	After := () => Later += 1
	try {
		AssertTrue(_KL_Mig_ArmTimer(Callback, 1))
		SetTimer(After, -100)
		Started := A_TickCount
		while Later == 0 && A_TickCount - Started < TEST_NATIVE_SETTLE_TIMEOUT_MS
			Sleep(5)
		AssertEqual(1, Later, "the later timer ran")
		AssertEqual(1, Calls, "a timer runs once, whatever the sign of its delay")
	} finally {
		SetTimer(Callback, 0)
		SetTimer(After, 0)
	}
	AssertFalse(_KL_Mig_ArmTimer("not a function", 1))
	AssertEqual(1, JournalHome_Logged(Home, "[ERROR] [Keystats] At-rest migration could not schedule lifecycle work: "))
}
Test("Ledger lifecycle: each timer runs once (ledger-lifecycle-timer)", LedgerHome_Run.Bind(_KLLF_Timer))





; =============================
; =============================
; ======= 2/ The marker =======
; =============================
; =============================

; Leaves a marker to commit, as a pass whose marker was refused does.
_KLLF_Owe(Posture, Announce) {
	KLMigration.pendingMarker := Posture, KLMigration.pendingMarkerScanned := 8, KLMigration.pendingMarkerConverted := 5
	KLMigration.pendingMarkerAnnounceSuccess := Announce
}

_KLLF_RetryMarker(Home) {
	Posture := _KL_Mig_WantedPosture()
	AssertFalse(KL_Mig_RetryMarker(), "nothing is owed")
	_KLLF_Owe(Posture, true)
	KLMigration.paused := true
	AssertFalse(KL_Mig_RetryMarker())
	AssertEqual(_KLLF_DISARMED, LedgerHome_TakeTimers(Home))
	KLMigration.paused := false
	KLMigration.marker_commit_fn := (*) => false
	AssertFalse(KL_Mig_RetryMarker())
	AssertEqual(Posture, KLMigration.pendingMarker, "the debt stays")
	AssertEqual(1, JournalHome_Logged(Home, "[ERROR] [Keystats] At-rest migration marker retry failed; durable completion"))
	KLMigration.marker_commit_fn := 0
	AssertTrue(KL_Mig_RetryMarker())
	AssertEqual(Posture, KL_Mig_ReadMarker())
	AssertEqual("", KLMigration.pendingMarker)
	AssertEqual(1, JournalHome_Logged(Home, "At-rest migration finished: 5 row(s) converted, 8 statement(s) scanned."))
	JournalHome_ForgetLines(Home)
	_KLLF_Owe(Posture, false)
	AssertTrue(KL_Mig_RetryMarker())
	AssertEqual(0, JournalHome_Logged(Home, "At-rest migration finished"), "a new ledger was not converted")
	LedgerHome_TakeTimers(Home)
	_KLLF_Owe("vault:0123456789abcdef", true)
	AssertFalse(KL_Mig_RetryMarker(), "the marker of another vault is not written")
	AssertTrue(KLMigration.syncPending)
	AssertEqual("KL_Mig_SyncToPosture -1", LedgerHome_TakeTimers(Home))
	AssertEqual(Posture, KL_Mig_ReadMarker())
}
Test("Ledger lifecycle: an owed marker is written once, for this vault (ledger-lifecycle-marker)",
	LedgerHome_Run.Bind(_KLLF_RetryMarker))

_KLLF_Remember(Home) {
	AssertTrue(_KL_Mig_RememberMarkerRetry("vault:0123456789abcdef", 5, 8, true))
	AssertEqual("vault:0123456789abcdef 8 5 1", KLMigration.pendingMarker . " " . KLMigration.pendingMarkerScanned . " "
		. KLMigration.pendingMarkerConverted . " " . KLMigration.pendingMarkerAnnounceSuccess)
	AssertEqual("KL_Mig_RetryMarker -1000", LedgerHome_TakeTimers(Home))
	Receipt := _KL_Mig_PendingMarkerReceipt()
	_KL_Mig_ClearPendingMarker()
	AssertFalse(_KL_Mig_RestorePendingMarkerReceipt(0))
	AssertEqual("", KLMigration.pendingMarker)
	AssertTrue(_KL_Mig_RestorePendingMarkerReceipt(Receipt))
	AssertEqual("vault:0123456789abcdef 8 5 1", KLMigration.pendingMarker . " " . KLMigration.pendingMarkerScanned . " "
		. KLMigration.pendingMarkerConverted . " " . KLMigration.pendingMarkerAnnounceSuccess)
	LedgerHome_TakeTimers(Home)
	Suspend(true)
	try AssertFalse(_KL_Mig_RememberMarkerRetry("vault:0123456789abcdef", 5, 8, true))
	finally Suspend(false)
	AssertTrue(KLMigration.paused)
	AssertEqual("", LedgerHome_TakeTimers(Home), "a pause arms nothing")
}
Test("Ledger lifecycle: an owed marker keeps its counts (ledger-lifecycle-marker)", LedgerHome_Run.Bind(_KLLF_Remember))

_KLLF_MarkerRefusedAtEnd(Home) {
	LedgerHome_Write(Home, "one")
	KLMigration.marker_commit_fn := (*) => false
	KL_Mig_Start(false)
	LedgerHome_Drain()
	AssertFalse(KL_Mig_IsActive(), "the published ledger no longer holds the ingest")
	AssertEqual("vault:" . KL_VAULT_FolderId . " 1 1 1", KLMigration.pendingMarker . " " . KLMigration.pendingMarkerScanned . " "
		. KLMigration.pendingMarkerConverted . " " . KLMigration.pendingMarkerAnnounceSuccess)
	AssertEqual(1, JournalHome_Logged(Home, "[ERROR] [Keystats] At-rest migration published data.sql but could not commit"))
	AssertEqual(0, JournalHome_Logged(Home, "At-rest migration finished"))
	AssertFalse(FileExist(Home.Point))
	AssertEqual("one", LedgerHome_Text(VaultHome_Text(Home.Ledger), 1))
}
Test("Ledger lifecycle: a published ledger whose marker was refused owes only that (ledger-lifecycle-marker)",
	LedgerHome_Run.Bind(_KLLF_MarkerRefusedAtEnd))





; =================================
; =================================
; ======= 3/ The comparison =======
; =================================
; =================================

_KLLF_Request(Home) {
	AssertTrue(KL_Mig_RequestPostureSync(3000))
	AssertTrue(KLMigration.syncPending)
	AssertTrue(KL_Mig_RequestPostureSync(-5))
	AssertTrue(KL_Mig_RequestPostureSync())
	AssertTrue(_KL_Mig_RetainPostureSync())
	AssertEqual("KL_Mig_SyncToPosture -3000, KL_Mig_SyncToPosture -5, KL_Mig_SyncToPosture -1, KL_Mig_SyncToPosture -30000",
		LedgerHome_TakeTimers(Home))
	for Ask in [KL_Mig_RequestPostureSync, _KL_Mig_RetainPostureSync, KL_Mig_SyncToPosture] {
		KLMigration.paused := false, KLMigration.syncPending := false
		Suspend(true)
		try AssertFalse(Ask.Call(), Ask.Name)
		finally Suspend(false)
		AssertTrue(KLMigration.paused && KLMigration.syncPending, Ask.Name)
		AssertEqual("", LedgerHome_TakeTimers(Home), Ask.Name)
	}
	KLMigration.syncPending := false
	AssertFalse(KL_Mig_SyncToPosture(), "a pause that is not over yet")
	AssertTrue(KLMigration.paused && KLMigration.syncPending)
}
Test("Ledger lifecycle: a comparison asked during a pause waits for its end (ledger-lifecycle-sync)",
	LedgerHome_Run.Bind(_KLLF_Request))

_KLLF_Sync(Home) {
	Posture := _KL_Mig_WantedPosture()
	Keystats.initialized := false
	AssertFalse(KL_Mig_SyncToPosture())
	AssertTrue(KLMigration.syncPending)
	AssertEqual("KL_Mig_SyncToPosture -30000", LedgerHome_TakeTimers(Home), "the statistics are not ready yet")
	Keystats.initialized := true
	LedgerHome_Write(Home, "one")
	KL_Mig_WriteMarker(Posture)
	AssertFalse(KL_Mig_SyncToPosture())
	AssertFalse(KLMigration.syncPending || KL_Mig_IsActive(), "a sealed ledger is left alone")
	KLMigration.syncPending := true
	_KL_Vault_Lock("test")
	AssertFalse(KL_Mig_SyncToPosture())
	AssertFalse(KLMigration.syncPending, "the opening of the vault asks again")
	OpenVault_Attach()
	KL_Mig_WriteMarker("vault:0123456789abcdef")
	KLMigration.syncPending := true
	AssertTrue(KL_Mig_SyncToPosture(), "a ledger sealed for another vault")
	AssertFalse(KLMigration.syncPending)
	AssertTrue(KL_Mig_IsActive())
	KL_Mig_Cancel(), LedgerHome_TakeTimers(Home)
	FileDelete(Home.Ledger)
	AssertFalse(KL_Mig_SyncToPosture())
	AssertTrue(KLMigration.syncPending)
	AssertTrue(InStr(LedgerHome_TakeTimers(Home), "KL_Mig_SyncToPosture -30000") > 0, "a refused pass is tried again")
}
Test("Ledger lifecycle: a pass runs only when the ledger is not sealed for this vault (ledger-lifecycle-sync)",
	LedgerHome_Run.Bind(_KLLF_Sync))

_KLLF_SyncOwed(Home) {
	Posture := _KL_Mig_WantedPosture()
	LedgerHome_Write(Home, "one")
	_KLLF_Owe(Posture, false)
	KLMigration.marker_commit_fn := (*) => false
	AssertFalse(KL_Mig_SyncToPosture())
	AssertTrue(KLMigration.syncPending)
	AssertEqual("KL_Mig_SyncToPosture -30000", LedgerHome_TakeTimers(Home))
	KLMigration.marker_commit_fn := 0
	AssertFalse(KL_Mig_SyncToPosture(), "the marker alone was missing")
	AssertFalse(KLMigration.syncPending || KL_Mig_IsActive())
	AssertEqual(Posture, KL_Mig_ReadMarker())
	; The marker on disk names this vault, the ledger that was published another one
	_KLLF_Owe("vault:0123456789abcdef", true)
	AssertTrue(KL_Mig_SyncToPosture())
	AssertTrue(KL_Mig_IsActive())
	AssertEqual("", KLMigration.pendingMarker)
	KL_Mig_Cancel()
	_KLLF_Owe("vault:0123456789abcdef", true)
	Keystats.device_id := ""
	AssertFalse(KL_Mig_SyncToPosture())
	AssertEqual("vault:0123456789abcdef 8 5 1", KLMigration.pendingMarker . " " . KLMigration.pendingMarkerScanned . " "
		. KLMigration.pendingMarkerConverted . " " . KLMigration.pendingMarkerAnnounceSuccess, "a refused pass forgets no debt")
}
Test("Ledger lifecycle: an owed marker says what the ledger is (ledger-lifecycle-sync)", LedgerHome_Run.Bind(_KLLF_SyncOwed))

; What was done before a pause is not done again after it.
_KLLF_ContinueWhereItWas(Home) {
	Commit := Map("posture", _KL_Mig_WantedPosture(), "source", Home.Ledger, "stage", Home.Stage, "scanned", 8, "converted", 5,
		"expected_bytes", 1, "published", true, "marker_committed", false)
	LedgerHome_Write(Home, "one")
	Whole := VaultHome_Text(Home.Ledger)
	KLMigration.commitPending := Commit.Clone()
	_KL_Mig_ContinueFinish()
	AssertEqual(Commit["posture"], KL_Mig_ReadMarker(), "a published ledger gets its marker")
	AssertEqual(Whole, VaultHome_Text(Home.Ledger))
	AssertEqual(1, JournalHome_Logged(Home, "At-rest migration finished: 5 row(s) converted, 8 statement(s) scanned."))
	FileDelete(Home.Marker)
	JournalHome_ForgetLines(Home)
	KLMigration.commitPending := Commit.Clone()
	KLMigration.commitPending["marker_committed"] := true
	_KL_Mig_ContinueFinish()
	AssertEqual("", KL_Mig_ReadMarker(), "a marker that was written is not written again")
	AssertEqual(1, JournalHome_Logged(Home, "At-rest migration finished: 5 row(s) converted, 8 statement(s) scanned."))
	; A pause that refuses the marker is no error
	JournalHome_ForgetLines(Home)
	KLMigration.commitPending := Commit.Clone()
	KLMigration.marker_commit_fn := (*) => (KLMigration.paused := true, false)
	_KL_Mig_ContinueFinish()
	AssertEqual(Commit["posture"], KLMigration.pendingMarker)
	AssertEqual(0, JournalHome_Logged(Home, "[ERROR]"))
	AssertFalse(KL_Mig_IsActive())
}
Test("Ledger lifecycle: a finish goes on from the step it reached (ledger-lifecycle-marker)",
	LedgerHome_Run.Bind(_KLLF_ContinueWhereItWas))
