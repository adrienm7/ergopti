; tests/unit/metrics/engine/privacy/test_ledger_resume.ahk

; ==============================================================================
; MODULE: Ledger Resume Point Tests
; DESCRIPTION:
; A stopped rewrite goes on from its recorded point only over the very same
; ledger and stage; anything else starts over, and data.sql is never touched.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include %A_ScriptDir%/support/metrics/ledger_home.ahk





; =============================
; =============================
; ======= 1/ The record =======
; =============================
; =============================

; A pass over three rows, stopped after two statements, still in flight.
_KLLR_Begin(Home) {
	global KL_MIG_STATEMENTS_PER_SLICE := 2
	LedgerHome_Write(Home, "one", "two", "three")
	AssertTrue(KL_Mig_Start(false))
	AssertTrue(KL_Mig_Slice())
}

; The recorded point as text, "none" when it is not used.
_KLLR_Point(Posture := unset) {
	Point := _KL_Mig_ReadCheckpoint(IsSet(Posture) ? Posture : _KL_Mig_WantedPosture())
	return IsObject(Point) ? Point.source . " " . Point.stage . " " . Point.scanned . " " . Point.converted . " " . Point.kept : "none"
}

_KLLR_Record(Home) {
	global KL_MIG_CHECKPOINT_BYTES
	AssertFalse(_KL_Mig_Checkpoint(true), "nothing was written, so nothing is recorded")
	_KLLR_Begin(Home)
	AssertFalse(FileExist(Home.Point), "the slice was shorter than the interval")
	Done := KLMigration.sourceBytesDone
	KL_MIG_CHECKPOINT_BYTES := Done + 1
	AssertFalse(_KL_Mig_Checkpoint())
	KL_MIG_CHECKPOINT_BYTES := Done
	KLMigration.kept := 4, KLMigration.stageTailBytes := 1
	AssertTrue(_KL_Mig_Checkpoint())
	AssertEqual(Done, KLMigration.checkpointBytes)
	AssertEqual(Done . " " . (KLMigration.stageBytesWritten - 1) . " 2 2 4", _KLLR_Point())
	FileDelete(Home.Point)
	AssertFalse(_KL_Mig_Checkpoint(), "the interval starts again from there")
	AssertTrue(_KL_Mig_Checkpoint(true), "a stop records at once")
	FileDelete(Home.Point)
	KLMigration.flush_fn := (*) => false
	AssertFalse(_KL_Mig_Checkpoint(true), "a stage that is not on disk is not recorded")
	AssertFalse(FileExist(Home.Point))
}
Test("Ledger resume: the point is recorded at each interval and at a stop (ledger-resume-record)",
	LedgerHome_Run.Bind(_KLLR_Record))

_KLLR_RecordRefused(Home) {
	_KLLR_Begin(Home)
	VaultHome_Block(Home.Point)
	AssertFalse(_KL_Mig_Checkpoint(true))
	AssertEqual(1, JournalHome_Logged(Home, "[WARNING] [Keystats] At-rest migration could not record its progress ("))
	AssertTrue(KL_Mig_IsActive(), "the pass goes on without a record")
	DirDelete(Home.Point)
	KLMigration.sourcePath := Home.Root . "\missing"
	JournalHome_ForgetLines(Home)
	AssertFalse(_KL_Mig_Checkpoint(true))
	AssertEqual(1, JournalHome_Logged(Home, "[WARNING] [Keystats] At-rest migration could not record its progress ("))
}
Test("Ledger resume: a point that cannot be recorded stops nothing (ledger-resume-record)",
	LedgerHome_Run.Bind(_KLLR_RecordRefused))

_KLLR_Origin(Home) {
	VaultHome_Put(Home.Ledger, Format("{:0" . KL_MIG_ORIGIN_BYTES . "}", 1) . "x")
	Whole := _KL_Mig_Origin(Home.Ledger, KL_MIG_ORIGIN_BYTES + 1)
	AssertEqual(64, StrLen(Whole))
	AssertEqual(Whole, _KL_Mig_Origin(Home.Ledger, KL_MIG_ORIGIN_BYTES), "only the start of the ledger counts")
	AssertTrue(Whole != _KL_Mig_Origin(Home.Ledger, 5))
	AssertEqual(CryptoSha256("0"), _KL_Mig_Origin(Home.Ledger, 1))
	AssertEqual("", _KL_Mig_Origin(Home.Ledger, 0))
	AssertThrows(() => _KL_Mig_Origin(Home.Root . "\missing", 5))
}
Test("Ledger resume: a ledger is known by its first bytes (ledger-resume-record)", LedgerHome_Run.Bind(_KLLR_Origin))





; =============================
; =============================
; ======= 2/ Reading it =======
; =============================
; =============================

_KLLR_ReadPoint(Home) {
	KLMigration.sourcePath := Home.Ledger, KLMigration.stagePath := Home.Stage
	AssertEqual("none", _KLLR_Point())
	VaultHome_Put(Home.Ledger, "0123456789"), VaultHome_Put(Home.Stage, "01234")
	Origin := _KL_Mig_Origin(Home.Ledger, 10), Other := _KL_Mig_Origin(Home.Ledger, 9), Posture := _KL_Mig_WantedPosture()
	Good := Posture . "|10|5|3|2|1|" . Origin
	VaultHome_Put(Home.Point, Good)
	AssertEqual("10 5 3 2 1", _KLLR_Point(), "a ledger and a stage of exactly these sizes")
	AssertEqual("none", _KLLR_Point("vault:0000000000000000"), "another vault")
	for Text in ["", Posture . "|11|5|3|2|1|" . Origin, Posture . "|10|6|3|2|1|" . Origin, Posture . "|10|5|3|2|1|" . Other,
		Posture . "|0|0|0|0|0|" . Origin, Good . "0", SubStr(Good, 1, -1), Good . "`n", Posture . "|10|5|3|2|" . Origin, StrUpper(Good)] {
		VaultHome_Put(Home.Point, Text)
		AssertEqual("none", _KLLR_Point(), "record " . A_Index)
	}
	AssertEqual(0, JournalHome_Logged(Home, "starts over"))
	VaultHome_Put(Home.Point, Good)
	FileDelete(Home.Stage)
	AssertEqual("none", _KLLR_Point(), "the stage is gone")
}
Test("Ledger resume: a point of another ledger, stage or vault is not used (ledger-resume-read)",
	LedgerHome_Run.Bind(_KLLR_ReadPoint))





; ===========================
; ===========================
; ======= 3/ Going on =======
; ===========================
; ===========================

_KLLR_Resumes(Home) {
	_KLLR_Begin(Home)
	Source := KLMigration.sourceBytesDone, Stage := KLMigration.stageBytesWritten
	KLMigration.kept := 4
	AssertTrue(KL_Mig_Cancel())
	AssertEqual(1, JournalHome_Logged(Home, "[INFO] [Keystats] At-rest migration canceled after 2 converted row(s)."))
	AssertTrue(FileExist(Home.Stage) && FileExist(Home.Point), "the stop keeps what was done")
	; A killed process wrote a little more than it recorded
	FileAppend("half a st", Home.Stage, "UTF-8-RAW")
	AssertTrue(KL_Mig_Start(false))
	AssertEqual(Source . " " . Source . " " . Stage . " 2 2 4", KLMigration.sourceBytesDone . " " . KLMigration.checkpointBytes . " "
		. KLMigration.stageBytesWritten . " " . KLMigration.scanned . " " . KLMigration.converted . " " . KLMigration.kept)
	AssertEqual(1, JournalHome_Logged(Home, "[INFO] [Keystats] At-rest migration resumes after byte " . Source . " of data.sql."))
	LedgerHome_Drain()
	Sealed := VaultHome_Text(Home.Ledger)
	AssertEqual("one two three", LedgerHome_Text(Sealed, 1) . " " . LedgerHome_Text(Sealed, 2) . " " . LedgerHome_Text(Sealed, 3))
	AssertFalse(FileExist(Home.Point))
}
Test("Ledger resume: a stopped pass goes on from its point (ledger-resume)", LedgerHome_Run.Bind(_KLLR_Resumes))

_KLLR_StageHeld(Home) {
	_KLLR_Begin(Home)
	KL_Mig_Cancel()
	KLMigration.posture := _KL_Mig_WantedPosture(), KLMigration.sourceBytesDone := 0
	KLMigration.readFh := FSOpenRead(Home.Ledger)
	Held := FileOpen(Home.Stage, "r-w")
	try AssertFalse(_KL_Mig_Resume())
	finally Held.Close()
	AssertEqual(1, JournalHome_Logged(Home, "[WARNING] [Keystats] At-rest migration starts over: "))
	AssertEqual(0, KLMigration.readFh.Pos, "the ledger is read from its start again")
	AssertEqual("", KLMigration.writeFh)
	AssertTrue(_KL_Mig_Resume(), "once the stage is free it goes on")
	AssertTrue(KLMigration.readFh.Pos > 0)
	AssertEqual(KLMigration.stageBytesWritten, KLMigration.writeFh.Pos)
}
Test("Ledger resume: a stage that cannot be opened starts the pass over (ledger-resume)",
	LedgerHome_Run.Bind(_KLLR_StageHeld))

_KLLR_NotRecorded(Home) {
	_KLLR_Begin(Home)
	KLMigration.flush_fn := (*) => false
	AssertTrue(KL_Mig_Cancel())
	AssertFalse(FileExist(Home.Stage) || FileExist(Home.Point), "a stage without its point is dropped")
	KLMigration.flush_fn := 0
	VaultHome_Put(Home.Stage, "left by a crash"), VaultHome_Put(Home.Point, "damaged")
	AssertTrue(KL_Mig_Start(false))
	AssertFalse(FileExist(Home.Point))
	AssertEqual(0, FileGetSize(Home.Stage))
	LedgerHome_Drain()
	AssertEqual("three", LedgerHome_Text(VaultHome_Text(Home.Ledger), 3))
}
Test("Ledger resume: a stage without a good point is written again whole (ledger-resume)",
	LedgerHome_Run.Bind(_KLLR_NotRecorded))

; A byte order mark is no part of a statement: the point counts it all the same.
_KLLR_ByteOrderMark(Home) {
	global KL_MIG_STATEMENTS_PER_SLICE := 1
	FileAppend(LedgerHome_Row(1, "one") . LedgerHome_Row(2, "two"), Home.Ledger, "UTF-8")
	KL_Mig_Start(false)
	AssertEqual("3 3", KLMigration.sourceBytesDone . " " . KLMigration.checkpointBytes)
	KL_Mig_Slice()
	KL_Mig_Cancel()
	AssertTrue(KL_Mig_Start(false))
	AssertEqual(1, KLMigration.scanned)
	LedgerHome_Drain()
	Sealed := VaultHome_Text(Home.Ledger)
	AssertEqual("one two", LedgerHome_Text(Sealed, 1) . " " . LedgerHome_Text(Sealed, 2))
}
Test("Ledger resume: a byte order mark shifts no row (ledger-resume)", LedgerHome_Run.Bind(_KLLR_ByteOrderMark))
