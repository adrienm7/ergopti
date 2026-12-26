; tests/unit/metrics/engine/privacy/test_ledger_pass.ahk

; ==============================================================================
; MODULE: Ledger Pass Tests
; DESCRIPTION:
; A rewrite of data.sql from its start to its publication: what refuses to start,
; how much one slice does, how far a stopped pass is recorded and when the record
; is not used, and that a refusal at any step leaves data.sql and no stage.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include %A_ScriptDir%/support/metrics/ledger_home.ahk





; ============================
; ============================
; ======= 1/ The start =======
; ============================
; ============================

_KLLP_StartRefused(Home) {
	Refused(Message) {
		AssertFalse(KL_Mig_Start(), Message)
		AssertFalse(KL_Mig_IsActive() || FileExist(Home.Stage), Message)
	}
	Refused("no ledger")
	LedgerHome_Write(Home, "typed")
	Keystats.device_id := ""
	Refused("no device")
	Keystats.device_id := "own", Keystats.data_sql_path := ""
	Refused("no path")
	Keystats.data_sql_path := Home.Ledger
	_KL_Vault_Lock("test")
	Refused("a locked vault")
	OpenVault_Attach()
	AssertFalse(KLMigration.syncPending || KLMigration.paused)
	Suspend(true)
	try Refused("a pause")
	finally Suspend(false)
	AssertTrue(KLMigration.syncPending && KLMigration.paused, "the pass waits for the end of the pause")
	KLMigration.paused := false
	Held := FileOpen(Home.Ledger, "r-rwd")
	try Refused("a ledger another program holds")
	finally Held.Close()
	AssertEqual(1, JournalHome_Logged(Home, "[ERROR] [Keystats] At-rest migration cannot open the ledger - data.sql is unchanged."))
	AssertEqual(0, JournalHome_Logged(Home, "At-rest migration over data.sql"))
}
Test("Ledger pass: nothing starts without a ledger, a device and an open vault (ledger-pass-start)",
	LedgerHome_Run.Bind(_KLLP_StartRefused))

_KLLP_Start(Home) {
	LedgerHome_Write(Home, "typed")
	for Name in ["scanned", "converted", "kept", "stageBytesWritten", "stageTailBytes", "sourceBytesDone", "checkpointBytes"]
		KLMigration.%Name% := 9
	KLMigration.buffer := "left", KLMigration.eof := true
	AssertTrue(KL_Mig_Start())
	AssertTrue(KL_Mig_IsActive())
	AssertEqual("vault:" . KL_VAULT_FolderId, KLMigration.posture)
	for Name in ["scanned", "converted", "kept", "stageBytesWritten", "stageTailBytes", "sourceBytesDone", "checkpointBytes"]
		AssertEqual(0, KLMigration.%Name%, Name)
	AssertEqual("", KLMigration.buffer)
	AssertFalse(KLMigration.eof)
	AssertTrue(InStr(LedgerHome_TakeTimers(Home), "KL_Mig_Tick -25") > 0, "the first slice is armed")
	AssertEqual(1, JournalHome_Logged(Home, "[START] [Keystats] At-rest migration over data.sql..."))
	AssertTrue(KL_Mig_Start(false))
	AssertFalse(InStr(LedgerHome_TakeTimers(Home), "KL_Mig_Tick -25"))
	; A timer that cannot be armed would leave the ingest waiting for ever
	KLMigration.timer_fn := (*) => false
	AssertFalse(KL_Mig_Start())
	AssertFalse(KL_Mig_IsActive() || FileExist(Home.Stage))
	AssertEqual(1, JournalHome_Logged(Home, "[ERROR] [Keystats] At-rest migration stopped after 0 row(s): "
		. "the slice timer could not be scheduled. data.sql is unchanged"))
}
Test("Ledger pass: it starts from nothing and arms its first slice (ledger-pass-start)", LedgerHome_Run.Bind(_KLLP_Start))





; =========================
; =========================
; ======= 2/ Slices =======
; =========================
; =========================

_KLLP_Slices(Home) {
	global KL_MIG_STATEMENTS_PER_SLICE, KL_MIG_READ_CHUNK_CHARS
	KL_MIG_STATEMENTS_PER_SLICE := 2, KL_MIG_READ_CHUNK_CHARS := 7
	Content := LedgerHome_Write(Home, "one", "é2", "three") . LedgerHome_Row(4, "theirs", "other") . "`n-- end"
	VaultHome_Put(Home.Ledger, Content)
	AssertFalse(KL_Mig_Slice(), "no pass, no slice")
	KL_Mig_Start(false)
	AssertTrue(KL_Mig_Slice())
	AssertEqual("2 2", KLMigration.scanned . " " . KLMigration.converted)
	AssertEqual(StrPut(SubStr(Content, 1, InStr(Content, "é2', NULL);") + 10), "UTF-8") - 1, KLMigration.sourceBytesDone)
	AssertTrue(KL_Mig_Slice())
	AssertEqual("4 3", KLMigration.scanned . " " . KLMigration.converted, "another device's row is read, not converted")
	AssertTrue(KL_Mig_Slice(), "the end opens the check")
	AssertTrue(IsObject(KLMigration.check))
	AssertEqual("7 ", KLMigration.stageTailBytes . " " . KLMigration.buffer)
	AssertEqual(FileGetSize(Home.Stage), KLMigration.stageBytesWritten)
	AssertTrue(KL_Mig_Slice())
	AssertEqual(Content, VaultHome_Text(Home.Ledger), "data.sql is the old one until the last slice")
	AssertTrue(KL_Mig_Slice())
	AssertFalse(KL_Mig_Slice())
	Sealed := VaultHome_Text(Home.Ledger)
	AssertEqual("one é2 three", LedgerHome_Text(Sealed, 1) . " " . LedgerHome_Text(Sealed, 2) . " " . LedgerHome_Text(Sealed, 3))
	AssertContains(Sealed, LedgerHome_Row(4, "theirs", "other") . "`n-- end")
	AssertFalse(KL_Mig_IsActive() || FileExist(Home.Stage) || FileExist(Home.Point))
	AssertEqual("vault:" . KL_VAULT_FolderId, KL_Mig_ReadMarker())
	AssertEqual(1, JournalHome_Logged(Home, "[SUCCESS] [Keystats] At-rest migration finished: 3 row(s) converted, 4 statement(s) scanned."))
	AssertEqual(0, JournalHome_Logged(Home, "kept unchanged"))
}
Test("Ledger pass: each slice does its share, and the last one publishes (ledger-pass-slice)",
	LedgerHome_Run.Bind(_KLLP_Slices))

_KLLP_Tick(Home) {
	LedgerHome_Write(Home, "one")
	KL_Mig_Start(false), LedgerHome_TakeTimers(Home)
	AssertTrue(KL_Mig_Tick())
	AssertEqual("KL_Mig_Tick -25", LedgerHome_TakeTimers(Home), "one more slice")
	AssertTrue(KL_Mig_Tick())
	AssertFalse(KL_Mig_IsActive())
	AssertFalse(InStr(LedgerHome_TakeTimers(Home), "KL_Mig_Tick -25"), "an ended pass arms nothing")
	KL_Mig_Start(false), LedgerHome_TakeTimers(Home)
	KLMigration.paused := true
	AssertFalse(KL_Mig_Tick())
	AssertEqual("", LedgerHome_TakeTimers(Home))
	AssertTrue(KL_Mig_Slice(), "a paused pass is still there")
	AssertEqual(0, KLMigration.scanned)
}
Test("Ledger pass: a tick arms the next one while there is work (ledger-pass-slice)", LedgerHome_Run.Bind(_KLLP_Tick))

_KLLP_KeptIsTold(Home) {
	VaultHome_Put(Home.Ledger, LedgerHome_Row(1, OpenVault_FormerSeal(1, "former")))
	KL_Enc_SetMachineIdOverride("another machine")
	KL_Mig_Start(false)
	LedgerHome_Drain()
	AssertEqual(1, JournalHome_Logged(Home,
		"[WARNING] [Keystats] 1 stored value(s) were sealed on another machine or are damaged; they were kept unchanged."))
	KLMigration.success_fn := (Converted, Scanned) => Converted . "/" . Scanned
	AssertEqual("3/4", _KL_Mig_LogSuccess(3, 4))
}
Test("Ledger pass: what it could not open is told at its end (ledger-pass-slice)", LedgerHome_Run.Bind(_KLLP_KeptIsTold))





; ===========================
; ===========================
; ======= 3/ Refusals =======
; ===========================
; ===========================

; Starts a pass, spoils it, runs it to its end: data.sql is as it was, no stage is
; left, and the reason is logged.
_KLLP_AssertAborts(Home, Content, Spoil, Expected) {
	VaultHome_Put(Home.Ledger, Content)
	JournalHome_ForgetLines(Home)
	AssertTrue(KL_Mig_Start(false), Expected)
	Spoil.Call()
	LedgerHome_Drain()
	AssertFalse(KL_Mig_IsActive(), Expected)
	AssertFalse(FileExist(Home.Stage) || FileExist(Home.Point), Expected)
	AssertEqual(Content, VaultHome_Text(Home.Ledger), Expected)
	AssertEqual("", KL_Mig_ReadMarker(), Expected)
	AssertEqual(1, JournalHome_Logged(Home, Expected), Expected)
	AssertEqual(0, JournalHome_Logged(Home, "At-rest migration finished"), Expected)
}

_KLLP_Aborts(Home) {
	Row := LedgerHome_Row(1, "typed") . "`n", Nothing := () => 0
	Stopped := "[ERROR] [Keystats] At-rest migration stopped after "
	_KLLP_AssertAborts(Home, Row . "INSERT", Nothing, Stopped . "1 row(s): the source ledger ended inside an incomplete SQL statement")
	_KLLP_AssertAborts(Home, StrReplace(Row, "'typed'", "upper('typed')"), Nothing, Stopped . "0 row(s): a row could not be converted")
	Fail(*) {
		throw Error("read refused")
	}
	Source := (Read) => (KLMigration.readFh.Close(), KLMigration.readFh := {Read: Read, Pos: 0, Length: 9, Close: (*) => 0})
	_KLLP_AssertAborts(Home, Row, Source.Bind(Fail), Stopped . "0 row(s): the source ledger read failed")
	_KLLP_AssertAborts(Home, Row, Source.Bind((*) => ""), Stopped . "0 row(s): the source ledger read stopped before EOF")
	KLMigration.flush_fn := (*) => false
	_KLLP_AssertAborts(Home, Row, Nothing, Stopped . "1 row(s): the staging ledger could not be durably flushed")
	KLMigration.flush_fn := Fail
	_KLLP_AssertAborts(Home, Row, Nothing, Stopped . "1 row(s): the staging ledger could not be durably flushed")
	KLMigration.flush_fn := 0
	KLMigration.size_fn := (*) => 1
	_KLLP_AssertAborts(Home, Row, Nothing, "could not validate and publish the converted ledger - data.sql is unchanged.")
	KLMigration.size_fn := Fail
	_KLLP_AssertAborts(Home, Row, Nothing, "could not validate and publish the converted ledger - data.sql is unchanged.")
}
Test("Ledger pass: a refusal at any step leaves data.sql and no stage (ledger-pass-refused)",
	LedgerHome_Run.Bind(_KLLP_Aborts))

_KLLP_CheckRefuses(Home) {
	; Runs a pass until its check is open.
	Reach() {
		while !IsObject(KLMigration.check)
			AssertTrue(KL_Mig_Slice())
	}
	Row := LedgerHome_Row(1, "typed") . "`n"
	Different := "1 row(s): the staging ledger does not hold what data.sql does"
	Replace(Step) {
		Reach()
		KLMigration.check.Close()
		KLMigration.check := {Step: Step, Close: (*) => 0}
	}
	_KLLP_AssertAborts(Home, Row, Replace.Bind((*) => "failed"), Different)
	Fail(*) {
		throw Error("read refused")
	}
	_KLLP_AssertAborts(Home, Row, Replace.Bind(Fail), Different)
	; A cancel that lands during the reads has released the pass already
	KL_Mig_Start(false)
	Replace((*) => (KL_Mig_Cancel(), "failed"))
	JournalHome_ForgetLines(Home)
	AssertFalse(KL_Mig_Slice())
	AssertEqual(0, JournalHome_Logged(Home, "[ERROR]"))
	AssertEqual(Row, VaultHome_Text(Home.Ledger))
}
Test("Ledger pass: a stage that is not whole is never published (ledger-pass-refused)",
	LedgerHome_Run.Bind(_KLLP_CheckRefuses))

_KLLP_Stage(Home) {
	AssertFalse(_KL_Mig_WriteStage("text"), "no stage is open")
	AssertFalse(_KL_Mig_FlushStage())
	KLMigration.writeFh := FSOpenWrite(Home.Stage)
	AssertFalse(_KL_Mig_WriteStage(12))
	AssertTrue(_KL_Mig_WriteStage("é"))
	AssertEqual(2, KLMigration.stageBytesWritten)
	Fail(*) {
		throw Error("write refused")
	}
	AssertFalse(_KL_Mig_WriteStage("text", Fail))
	AssertEqual(2, KLMigration.stageBytesWritten)
	AssertTrue(_KL_Mig_FlushStage())
	AssertEqual(2, _KL_Mig_StageSize(Home.Stage))
	KLMigration.size_fn := Fail
	AssertEqual(-1, _KL_Mig_StageSize(Home.Stage))
	AssertEqual("é", VaultHome_Text(Home.Stage))
}
Test("Ledger pass: only bytes the system took are counted (ledger-pass-refused)", LedgerHome_Run.Bind(_KLLP_Stage))

; A pause that lands while a row is converted: the row is read again after it. The
; count of kept values is the one step of a conversion this test can stand in.
_KLLP_PausedRow(Home) {
	VaultHome_Put(Home.Ledger, LedgerHome_Row(1, OpenVault_FormerSeal(1, "former")) . LedgerHome_Row(2, "two"))
	KL_Enc_SetMachineIdOverride("another machine")
	KL_Mig_Start(false)
	Whole := VaultHome_Text(Home.Ledger)
	KLMigration.DefineProp("kept", {Get: (*) => 0, Set: (*) => KLMigration.paused := true})
	try AssertTrue(KL_Mig_Slice())
	finally KLMigration.DefineProp("kept", {Value: 0})
	AssertEqual("0 0", KLMigration.scanned . " " . KLMigration.stageBytesWritten)
	AssertEqual(Whole, KLMigration.buffer, "the row waits whole, before the next one")
	KLMigration.paused := false
	LedgerHome_Drain()
	Sealed := VaultHome_Text(Home.Ledger)
	StrReplace(Sealed, KL_MIG_INSERT_PREFIX, "", true, &Rows)
	AssertEqual(2, Rows, "no row is lost or written twice")
	AssertEqual("two", LedgerHome_Text(Sealed, 2))
}
Test("Ledger pass: a pause during a row loses and repeats nothing (ledger-pass-slice)", LedgerHome_Run.Bind(_KLLP_PausedRow))
