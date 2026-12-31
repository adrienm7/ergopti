; tests/unit/metrics/engine/privacy_edges/test_ledger_check_edges.ahk

; ==============================================================================
; MODULE: Ledger Check Edge Tests
; DESCRIPTION:
; What a refused ledger says and releases, and the damaged or odd rows that must
; never pass for a row of ours, whatever a comment beside them holds.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include %A_ScriptDir%/support/metrics/ledger_home.ahk





; ===========================
; ===========================
; ======= 1/ Refusals =======
; ===========================
; ===========================

; The words reach the log, which is all there is to read after a pass that stopped.
_KLCE_AssertFailure(Failure, Message) {
	AssertTrue(Failure is OSError)
	AssertEqual(Message, Failure.Message)
	AssertTrue(InStr(Failure.What, "KLMigrationReader") > 0, "it names the reader, not <" . Failure.What . ">")
}

_KLCE_Words(Home) {
	_KLCE_AssertFailure(VaultHome_Thrown(() => KLMigrationReader(Home.Root . "\missing")),
		"The ledger cannot be opened for its check.")
	VaultHome_Put(Home.Ledger, "a;")
	Reader := KLMigrationReader(Home.Ledger)
	Reader.Close()
	Reader.handle := {Pos: 4, Length: 5, Read: (*) => ""}
	_KLCE_AssertFailure(VaultHome_Thrown(() => Reader.Next()), "The ledger read stopped before its end.")
}
Test("Ledger check edges: a refusal says what could not be read (ledger-check-edges)", LedgerHome_Run.Bind(_KLCE_Words))

; Whoever still holds the refused check must not keep the statistics locked with it.
_KLCE_Released(Home) {
	VaultHome_Put(Home.Ledger, "a;")
	Check := {base: KLMigrationCheck.Prototype}
	AssertTrue(VaultHome_Thrown(() => Check.__New(Home.Ledger, Home.Stage)) is OSError)
	AssertTrue(IsObject(Check.source), "the ledger was opened first")
	Failure := VaultHome_Thrown(() => FileOpen(Home.Ledger, "r-rwd").Close())
	AssertEqual("", Failure == "" ? "" : Failure.Message, "the ledger is closed")
}
Test("Ledger check edges: without its stage, the ledger is released at once (ledger-check-edges)",
	LedgerHome_Run.Bind(_KLCE_Released))





; ============================
; ============================
; ======= 2/ Comparing =======
; ============================
; ============================

; A lone semicolon is the shortest statement there is, not the end of the file.
_KLCE_ShortStatement(Home) {
	Clear := LedgerHome_Row(1, "typed")
	VaultHome_Put(Home.Ledger, ";" . Clear)
	VaultHome_Put(Home.Stage, ";" . StrReplace(Clear, "'typed'", KL_SqlStr(KL_Enc_Encrypt("typed"))))
	Check := KLMigrationCheck(Home.Ledger, Home.Stage)
	try AssertEqual("done", Check.Step(5))
	finally Check.Close()
}
Test("Ledger check edges: a lone semicolon does not end the comparison (ledger-check-edges)",
	LedgerHome_Run.Bind(_KLCE_ShortStatement))

; A text that is sealed already is kept as it is: another envelope is not what the pass wrote.
_KLCE_Resealed(Home) {
	First := KL_Enc_Encrypt("typed"), Second := KL_Enc_Encrypt("typed")
	AssertFalse(First == Second)
	AssertFalse(_KL_Mig_OpensTo("'" . Second . "'", "'" . First . "'"))
}
Test("Ledger check edges: a sealed text is not sealed again (ledger-check-edges)", LedgerHome_Run.Bind(_KLCE_Resealed))





; ============================
; ============================
; ======= 3/ Torn rows =======
; ============================
; ============================

; The parentheses of a row are its own: those of a comment, or the ones of its columns,
; never stand for the ones it lost.
_KLCE_TornRow() {
	Head := KL_MIG_INSERT_PREFIX . "events_typing "
	AssertEqual(-1, _KL_Mig_ParseRow("/* ) VALUES (a) */" . Head . "x;"), "the comment holds the only parentheses")
	AssertEqual(-1, _KL_Mig_ParseRow(Head . "(id, text) VALUES 1, 'typed');"), "the values lost their first one")
}
Test("Ledger check edges: a row without its parentheses is refused (ledger-check-edges)", _KLCE_TornRow)
