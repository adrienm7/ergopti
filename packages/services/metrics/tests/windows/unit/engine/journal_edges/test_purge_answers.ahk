; tests/unit/metrics/engine/journal_edges/test_purge_answers.ahk

; ==============================================================================
; MODULE: What a Purge Answers Tests
; DESCRIPTION:
; What a purge tells the page is kept: one that is recorded applies soon, and at the
; latest at the next start; one that is done while a saved copy is in use has that
; copy removed once it is free, by the next start if the driver stopped before.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include %A_ScriptDir%/support/metrics/dashboard_home.ahk

; Runs Body over a history whose dashboard was saved, with that copy named Home.Copy.
_PGAN_Run(Body) => JournalHome_Run(_PGFL_Run.Bind(_PGAN_In.Bind(Body)))

_PGAN_In(Body, Home) {
	Home.Copy := KLPF_PrefetchPath("typing", Home.Root)
	_PGFL_Type("2026-01-01 10:00:00.000", _PGFL_WORD)
	FileAppend("typed words", Home.Copy)
	try Body.Call(Home)
	finally FSDelete(Home.Copy)
}

; The driver stops: what it only held in memory is lost, and another one starts.
_PGAN_Restart() {
	global _KLPF_CLEANUP_DEBTS
	SetTimer(KL_LedgerPurge_Tick, 0)
	_KLPF_CLEANUP_DEBTS := Map(), KLLedgerPurge.cleaned := "", KLLedgerPurge.copies_of := ""
	_PGFL_Restart()
}

; Its row is stored, and the statistics cannot be read to check it.
_PGAN_Unread(Home) {
	global _SharedDir
	for Restarted in [false, true] {
		if Restarted
			_PGFL_Type("2026-01-01 10:00:00.000", _PGFL_WORD), FileAppend("typed words", Home.Copy)
		Shared := _SharedDir, _SharedDir := Home.Root . "\nowhere"
		KLR_ResetCache()
		Before := Critical("On")
		try {
			Result := KL_RunMetricsMaintenance("purge", Home.Root)
			if Restarted
				SetTimer(KL_LedgerPurge_Tick, 0)
		} finally _SharedDir := Shared, Critical(Before)
		AssertEqual("0 recorded", Result["ok"] . " " . Result["state"])
		if Restarted
			_PGAN_Restart()
		else
			Dashboard_LetTimersRun()
		AssertEqual("", _PGFL_Holding(Home) . Keystats.ledger_purge, "it is applied: " . (Restarted ? "at the next start" : "soon"))
		AssertEqual(0, FSExists(Home.Copy), "to the saved copies as well")
	}
}
Test("Purge answers: « recorded » applies soon, or at the next start (purge-answers)", _PGAN_Run.Bind(_PGAN_Unread))

_PGAN_Held(Home) {
	Guard := FSOpenExclusiveGuard(Home.Copy)
	try {
		Result := KL_RunMetricsMaintenance("purge", Home.Root)
		AssertEqual("1 held", Result["ok"] . " " . Result["state"])
		AssertEqual("", _PGFL_Holding(Home), "this computer's files are clean")
		KL_LedgerPurge_Tick()
		AssertTrue(InStr(FileRead(Keystats.state_json_path, "UTF-8"), '"ledger_purge":"2'), "a stop forgets nothing while it is in use")
	} finally FSCloseExclusiveGuard(Guard)
	_PGAN_Restart()
	AssertEqual("0", FSExists(Home.Copy) . Keystats.ledger_purge, "the next start removes it")
}
Test("Purge answers: a copy in use goes even after a stop (purge-answers)", _PGAN_Run.Bind(_PGAN_Held))

; Once the copy is free, nothing is read, written or shown again for it.
_PGAN_Freed(Home) {
	Guard := FSOpenExclusiveGuard(Home.Copy)
	try AssertEqual("held", KL_RunMetricsMaintenance("purge", Home.Root)["state"])
	finally FSCloseExclusiveGuard(Guard)
	AssertTrue(KLPF_RetryPrivateStageCleanup())
	FileAppend("read since", Home.Copy)
	Written := FileGetTime(Keystats.data_sql_path) . VaultHome_Identity(Keystats.data_sql_path), Generation := KL_MetricsPurgeGeneration()
	KL_LedgerPurge_Tick()
	AssertEqual("1", FSExists(Home.Copy) . Keystats.ledger_purge, "what was saved since stays")
	AssertEqual(Written . Generation, FileGetTime(Keystats.data_sql_path) . VaultHome_Identity(Keystats.data_sql_path) . KL_MetricsPurgeGeneration())
	AssertTrue(InStr(FileRead(Keystats.state_json_path, "UTF-8"), '"ledger_purge":""'))
}
Test("Purge answers: a copy that was freed ends the purge (purge-answers)", _PGAN_Run.Bind(_PGAN_Freed))
