; tests/unit/metrics/engine/privacy/test_ledger_check.ahk

; ==============================================================================
; MODULE: Ledger Check Boundary Tests
; DESCRIPTION:
; What the check of a rewritten ledger accepts and refuses, one difference at a
; time: only a text of the converted columns may change, and only into the sealed
; form of that very text.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include %A_ScriptDir%/support/metrics/ledger_home.ahk





; ==========================
; ==========================
; ======= 1/ Reading =======
; ==========================
; ==========================

; That nothing holds a file any more: it opens for this process alone.
_KLLC_AssertFree(Path) {
	Failure := VaultHome_Thrown(() => FileOpen(Path, "r-rwd").Close())
	AssertEqual("", Failure == "" ? "" : Failure.Message, "the file is closed")
}

_KLLC_Reader(Home) {
	global KL_MIG_READ_CHUNK_CHARS
	for Chunk in [1, 4, 65536] {
		KL_MIG_READ_CHUNK_CHARS := Chunk
		VaultHome_Put(Home.Ledger, "a;'b;é';`ntail")
		Reader := KLMigrationReader(Home.Ledger)
		AssertEqual("a;", Reader.Next())
		AssertEqual("'b;é';", Reader.Next())
		loop 2
			AssertEqual("", Reader.Next(), "there is no other statement")
		AssertEqual("`ntail", Reader.buffer, "what is left is kept as it is")
		Reader.Close()
		_KLLC_AssertFree(Home.Ledger)
	}
	AssertTrue(VaultHome_Thrown(() => KLMigrationReader(Home.Root . "\missing")) is OSError)
}
Test("Ledger check: a ledger is read a statement at a time, whatever the block (ledger-check-read)",
	LedgerHome_Run.Bind(_KLLC_Reader))

_KLLC_ReadStops(Home) {
	VaultHome_Put(Home.Ledger, "a;")
	Reader := KLMigrationReader(Home.Ledger)
	Reader.Close()
	Reader.handle := {Pos: 4, Length: 5, Read: (*) => ""}
	AssertTrue(VaultHome_Thrown(() => Reader.Next()) is OSError, "an empty read before the end is a failing disk")
	Reader.handle := {Pos: 5, Length: 5, Read: (*) => ""}
	AssertEqual("", Reader.Next(), "and the end at the end")
}
Test("Ledger check: a read that stops early is not the end (ledger-check-read)", LedgerHome_Run.Bind(_KLLC_ReadStops))

_KLLC_Open(Home) {
	VaultHome_Put(Home.Ledger, "a;")
	AssertTrue(VaultHome_Thrown(() => KLMigrationCheck(Home.Ledger, Home.Stage)) is OSError)
	_KLLC_AssertFree(Home.Ledger)
	VaultHome_Put(Home.Stage, "a;")
	Check := KLMigrationCheck(Home.Ledger, Home.Stage)
	Check.Close()
	_KLLC_AssertFree(Home.Ledger), _KLLC_AssertFree(Home.Stage)
}
Test("Ledger check: it holds neither file once it ends (ledger-check-read)", LedgerHome_Run.Bind(_KLLC_Open))





; ============================
; ============================
; ======= 2/ Comparing =======
; ============================
; ============================

; What a check of two contents answers at each step of Count statements.
_KLLC_Steps(Home, Original, Staged, Count) {
	VaultHome_Put(Home.Ledger, Original), VaultHome_Put(Home.Stage, Staged)
	Check := KLMigrationCheck(Home.Ledger, Home.Stage), Answers := ""
	try {
		loop {
			Answer := Check.Step(Count), Answers .= (A_Index > 1 ? " " : "") . Answer
		} until Answer != "more" || A_Index > 9
	} finally Check.Close()
	return Answers
}

_KLLC_Step(Home) {
	AssertEqual("more more done", _KLLC_Steps(Home, "a;b;c;d;", "a;b;c;d;", 2))
	AssertEqual("more done", _KLLC_Steps(Home, "a;b;c;", "a;b;c;", 2))
	AssertEqual("done", _KLLC_Steps(Home, "", "", 2))
	AssertEqual("done", _KLLC_Steps(Home, "a;`n-- end", "a;`n-- end", 5))
	for Row in [["a;b;", "a;"], ["a;", "a;b;"], ["a;x", "a;y"], ["a;x", "a;"], ["a;", "a;x"], ["a;", "A;"], ["a;b;", "a;c;"], ["", "a;"]]
		AssertEqual("failed", _KLLC_Steps(Home, Row[1], Row[2], 5), "pair " . A_Index)
	Clear := LedgerHome_Row(1, "typed"), Sealed := StrReplace(Clear, "'typed'", KL_SqlStr(KL_Enc_Encrypt("typed")))
	AssertEqual("done", _KLLC_Steps(Home, "a;" . Clear . "`n", "a;" . Sealed . "`n", 5))
	AssertEqual("failed", _KLLC_Steps(Home, Sealed, Clear, 5), "a sealed text never comes back in clear")
}
Test("Ledger check: both files must hold the same statements to their end (ledger-check-step)",
	LedgerHome_Run.Bind(_KLLC_Step))

_KLLC_Holds(Home) {
	Clear := LedgerHome_Row(1, "typed"), Envelope := KL_Enc_Encrypt("typed")
	Sealed := StrReplace(Clear, "'typed'", "'" . Envelope . "'")
	AssertTrue(_KL_Mig_Holds(Clear, Sealed))
	AssertTrue(_KL_Mig_Holds(Clear, Clear))
	SealedApp := StrReplace(Sealed, "'Editor'", "'" . KL_Enc_Encrypt("Editor") . "'")
	for Staged in [StrReplace(Clear, "typed", "other"), StrReplace(Clear, "'typed'", "'" . KL_Enc_Encrypt("other") . "'"), SealedApp,
		StrReplace(Sealed, "Editor", "editor"), StrReplace(Sealed, "'own', 1", "'own', 2"), StrReplace(Sealed, "id, app", "app, id"),
		StrReplace(Sealed, ");", ") `;"), "-- x`n" . Sealed, StrReplace(Sealed, "events_typing", "events_roi"),
		StrReplace(Sealed, ", NULL)", ")"), "COMMIT;", KL_MIG_INSERT_PREFIX . "events_typing (a"]
		AssertFalse(_KL_Mig_Holds(Clear, Staged), "difference " . A_Index)
	AssertFalse(_KL_Mig_Holds("COMMIT;", Sealed))
	; The two rows of one length whose fields do not match in number are no pair either
	Two := KL_MIG_INSERT_PREFIX . "events_typing (id, text) VALUES (1, 'a');"
	One := KL_MIG_INSERT_PREFIX . "events_typing (id) VALUES (1);"
	AssertFalse(_KL_Mig_Holds(Two, One) || _KL_Mig_Holds(One, Two))
}
Test("Ledger check: only a converted text may differ, and only into its sealed form (ledger-check-row)",
	LedgerHome_Run.Bind(_KLLC_Holds))

_KLLC_OpensTo(Home) {
	Seal(Text) => " '" . KL_Enc_Encrypt(Text) . "' "
	AssertTrue(_KL_Mig_OpensTo(Seal("typed"), " 'typed' "))
	AssertTrue(_KL_Mig_OpensTo(Seal("typed"), "'" . OpenVault_FormerSeal(1, "typed") . "'"), "a former envelope is its text")
	Unread := "'" . KL_Vault_Wrap("00000000000000ff", "000102030405060708090a0b0c0d0e0f", "AAAA", Buffer(32, 1)) . "'"
	for Row in [["'typed'", "'typed'"], [Seal("typed"), "'Typed'"], [Seal("typed"), "''"], [Unread, "''"], [Unread, "'typed'"],
		[Seal("typed"), "typed"], [KL_Enc_Encrypt("typed"), "'typed'"], ["NULL", "NULL"],
		["'" . OpenVault_FormerSeal(1, "typed") . "'", "'typed'"]]
		AssertFalse(_KL_Mig_OpensTo(Row[1], Row[2]), "pair " . A_Index)
}
Test("Ledger check: a sealed text opens to the one it replaces (ledger-check-row)", LedgerHome_Run.Bind(_KLLC_OpensTo))
