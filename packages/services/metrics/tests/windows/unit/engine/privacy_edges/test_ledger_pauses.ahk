; tests/unit/metrics/engine/privacy_edges/test_ledger_pauses.ahk

; ==============================================================================
; MODULE: Ledger Pause Tests
; DESCRIPTION:
; A pause can land at any moment of a slice over data.sql: during a read, between two
; rows, before the check of the stage or inside it. Wherever it lands, the pass waits
; there: it reads, converts and checks nothing more until the resume.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include %A_ScriptDir%/support/metrics/ledger_home.ahk





; ================================
; ================================
; ======= 1/ While it runs =======
; ================================
; ================================

; Runs one slice in which reading the waiting text brings a pause.
_KLPA_SliceWithPause() {
	Text := KLMigration.buffer
	Read(*) {
		KLMigration.paused := true
		return Text
	}
	KLMigration.DefineProp("buffer", {Get: Read, Set: (This, Value) => Text := Value})
	try return KL_Mig_Slice()
	finally KLMigration.DefineProp("buffer", {Value: Text})
}

; A source that counts its reads.
_KLPA_CountedReader(Text, Paused) {
	Reader := {reads: 0, Pos: 0, Length: StrLen(Text), Close: (*) => 0}
	Reader.DefineProp("Read", {Call: Read})
	Read(This, *) {
		This.reads += 1, This.Pos := This.Length
		KLMigration.paused := Paused
		return This.reads = 1 ? Text : ""
	}
	return Reader
}

_KLPA_BeforeRead(Home) {
	LedgerHome_Write(Home, "one")
	AssertTrue(KL_Mig_Start(false))
	KLMigration.readFh.Close()
	KLMigration.readFh := Reader := _KLPA_CountedReader("SELECT 1;", false)
	AssertTrue(_KLPA_SliceWithPause(), "the pass is still in flight")
	AssertEqual(0, Reader.reads, "nothing is read once the pause is there")
	KLMigration.paused := false
	KL_Mig_Slice()
	AssertTrue(Reader.reads > 0, "the resume reads on")
}
Test("Ledger pauses: a pause before a read reads nothing (ledger-pauses)", LedgerHome_Run.Bind(_KLPA_BeforeRead))

; The row that was just read could not be converted: judged during the pause, it would
; end the pass.
_KLPA_DuringRead(Home) {
	LedgerHome_Write(Home, "one")
	AssertTrue(KL_Mig_Start(false))
	KLMigration.readFh.Close()
	KLMigration.readFh := _KLPA_CountedReader(KL_MIG_INSERT_PREFIX . "events_typing (id, text) VALUES (1, 'clear');", true)
	AssertTrue(KL_Mig_Slice())
	AssertTrue(KL_Mig_IsActive(), "no row is judged during the pause")
	AssertEqual(0, JournalHome_Logged(Home, "At-rest migration stopped"))
	KLMigration.paused := false
	KL_Mig_Slice()
	AssertFalse(KL_Mig_IsActive())
	AssertEqual(1, JournalHome_Logged(Home, "At-rest migration stopped after 0 row(s): a row could not be converted."))
}
Test("Ledger pauses: a pause during a read leaves the rows for the resume (ledger-pauses)",
	LedgerHome_Run.Bind(_KLPA_DuringRead))

_KLPA_BeforeCheck(Home) {
	LedgerHome_Write(Home, "one")
	AssertTrue(KL_Mig_Start(false))
	KLMigration.eof := true
	AssertTrue(_KLPA_SliceWithPause())
	AssertEqual(0, KLMigration.check, "the check waits for the resume")
	KLMigration.paused := false
	KL_Mig_Slice()
	AssertTrue(IsObject(KLMigration.check))
}
Test("Ledger pauses: a pause at the end of the ledger opens no check (ledger-pauses)",
	LedgerHome_Run.Bind(_KLPA_BeforeCheck))

_KLPA_DuringCheck(Home) {
	Steps := 0
	Step(*) {
		Steps += 1
		return "more"
	}
	KLMigration.check := {Step: Step, Close: (*) => 0}
	KLMigration.active := true, KLMigration.paused := true
	AssertTrue(KL_Mig_Slice() == true, "the pass is still in flight")
	AssertEqual(0, Steps, "nothing of the stage is read during the pause")
	KLMigration.paused := false
	AssertTrue(KL_Mig_Slice() == true)
	AssertEqual(1, Steps)
}
Test("Ledger pauses: a paused check reads nothing (ledger-pauses)", LedgerHome_Run.Bind(_KLPA_DuringCheck))

; The row holds a value of another machine, which is counted; the pause lands right there.
_KLPA_KeptOnce(Home) {
	VaultHome_Put(Home.Ledger, LedgerHome_Row(1, OpenVault_FormerSeal(1, "former")))
	KL_Enc_SetMachineIdOverride("another machine")
	AssertTrue(KL_Mig_Start(false))
	Kept := 0, Paused := false
	Count(This, Value) {
		Kept := Value
		if !Paused
			KLMigration.paused := Paused := true
	}
	KLMigration.DefineProp("kept", {Get: (*) => Kept, Set: Count})
	try {
		AssertTrue(KL_Mig_Slice())
		AssertTrue(Paused, "the pause must land inside the row")
		AssertEqual(0, KLMigration.scanned)
		KLMigration.paused := false
		LedgerHome_Drain()
	} finally KLMigration.DefineProp("kept", {Value: 0})
	AssertEqual(1, Kept, "the row that is read again is counted once")
	AssertEqual(1, JournalHome_Logged(Home,
		"[WARNING] [Keystats] 1 stored value(s) were sealed on another machine or are damaged; they were kept unchanged."))
}
Test("Ledger pauses: a value of another machine is counted once (ledger-pauses)", LedgerHome_Run.Bind(_KLPA_KeptOnce))





; ================================
; ================================
; ======= 2/ Without files =======
; ================================
; ================================

_KLPA_NoStage(Home) {
	Asked := 0
	Flush(*) {
		Asked += 1
		return true
	}
	KLMigration.flush_fn := Flush
	AssertTrue(_KL_Mig_FlushStage() == false, "without a stage, nothing is on the disk")
	AssertEqual(0, Asked)
}
Test("Ledger pauses: no stage, no promise that it is written (ledger-pauses)", LedgerHome_Run.Bind(_KLPA_NoStage))

; A computer that has typed nothing yet has no data.sql: that is no error.
_KLPA_NoLedger(Home) {
	AssertTrue(KL_Enc_IsEnabled())
	AssertTrue(KL_Mig_Start(false) == false)
	AssertEqual(0, JournalHome_Logged(Home, "[ERROR]"))
}
Test("Ledger pauses: a ledger that does not exist yet is no error (ledger-pauses)", LedgerHome_Run.Bind(_KLPA_NoLedger))
