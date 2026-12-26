; tests/unit/metrics/engine/privacy/test_ledger_answers.ahk

; ==============================================================================
; MODULE: Ledger Answer Tests
; DESCRIPTION:
; A pause or a refusal at any step of the pass that seals the stored statistics:
; what each step answers, what it leaves, and that no row is lost or written twice.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include %A_ScriptDir%/support/metrics/ledger_home.ahk





; ========================
; ========================
; ======= 1/ Pause =======
; ========================
; ========================

; Runs Body with a pause that comes when the pass asks for the Nth time whether there
; is one. Answers how many times it asked.
_KLLQ_PausedAt(N, Body) {
	Paused := false, Asked := 0
	Read(*) {
		if ++Asked == N
			Paused := true
		return Paused
	}
	KLMigration.DefineProp("paused", {Get: Read, Set: (This, Value) => Paused := Value})
	try Body.Call()
	finally KLMigration.DefineProp("paused", {Value: Paused})
	return Asked
}

; One pass over three rows, stopped by a pause at its Nth question, then resumed.
_KLLQ_PausedPass(Home, N) {
	global KL_MIG_STATEMENTS_PER_SLICE := 2
	for Path in [Home.Marker, Home.Stage, Home.Point]
		if FileExist(Path)
			FileDelete(Path)
	LedgerHome_Write(Home, "one", "two", "three")
	JournalHome_ForgetLines(Home)
	AssertTrue(KL_Mig_Start(false) == true)
	Asked := _KLLQ_PausedAt(N, () => _KLLQ_Slices())
	if KLMigration.paused {
		AssertTrue(KL_Mig_IsActive() || KLMigration.pendingMarker != "", "the pause keeps the work: question " . N)
		AssertTrue(KL_Mig_OnResume() == true, "question " . N)
	}
	if KLMigration.commitPending is Map
		AssertTrue(_KL_Mig_ContinueFinish() == false)
	LedgerHome_Drain()
	if KLMigration.pendingMarker != ""
		AssertTrue(KL_Mig_RetryMarker() == true)
	Sealed := VaultHome_Text(Home.Ledger)
	AssertEqual("one two three", LedgerHome_Text(Sealed, 1) . " " . LedgerHome_Text(Sealed, 2) . " " . LedgerHome_Text(Sealed, 3))
	StrReplace(Sealed, KL_MIG_INSERT_PREFIX, "", true, &Rows)
	AssertEqual(3, Rows, "question " . N)
	AssertFalse(KL_Mig_IsActive() || FileExist(Home.Stage) || FileExist(Home.Point), "question " . N)
	AssertEqual("vault:" . KL_VAULT_FolderId, KL_Mig_ReadMarker())
	AssertEqual(1, JournalHome_Logged(Home, "At-rest migration finished: 3 row(s) converted, 3 statement(s) scanned."), "question " . N)
	AssertEqual(0, JournalHome_Logged(Home, "[ERROR]"), "a pause is no error: question " . N)
	return Asked >= N
}

; Slices until the pass ends or is paused; each one answers a plain yes or no.
_KLLQ_Slices() {
	loop 50 {
		Answer := KL_Mig_Slice()
		AssertFalse(KLMigration.inSlice, "a slice that ended lets the next one in")
		AssertTrue(Answer is Integer)
		if KLMigration.active
			AssertEqual(1, Answer, "a pass that is not over has more to do")
		else
			AssertEqual(0, Answer)
		if !Answer || (KLMigration.GetOwnPropDesc("paused").Get)(KLMigration)
			return
	}
	throw Error("The pass does not end.")
}

_KLLQ_EveryPause(Home) {
	N := 1
	while _KLLQ_PausedPass(Home, N)
		N += 1
	AssertTrue(N > 12, "a pass asks at each of its steps: " . N)
}
Test("Ledger answers: a pause at any step of a pass loses no row and no marker (ledger-answers-pause)",
	LedgerHome_Run.Bind(_KLLQ_EveryPause))

; What was already done when the pause came is remembered as done.
_KLLQ_PausedCommit(Home) {
	Commit := () => Map("posture", _KL_Mig_WantedPosture(), "source", Home.Ledger, "stage", Home.Stage, "scanned", 1, "converted", 1,
		"expected_bytes", 5, "published", false, "marker_committed", false)
	Text := ""
	loop {
		VaultHome_Put(Home.Ledger, "old"), VaultHome_Put(Home.Stage, "sealed")
		VaultHome_Put(Home.Stage, "sealt")
		KLMigration.commitPending := Commit.Call()
		Asked := _KLLQ_PausedAt(A_Index, () => AssertTrue(_KL_Mig_ContinueFinish() == false))
		if !KLMigration.paused
			break
		Pending := KLMigration.commitPending
		Text .= (Pending is Map ? Pending["published"] . Pending["marker_committed"] : KLMigration.pendingMarker == "" ? "none" : "owed") . " "
		KLMigration.paused := false, KLMigration.commitPending := 0
		_KL_Mig_ClearPendingMarker()
		FileExist(Home.Marker) ? FileDelete(Home.Marker) : 0
	}
	AssertEqual("00 10 owed owed owed 11 ", Text)
	AssertEqual(0, KLMigration.commitPending)
	AssertEqual("sealt", VaultHome_Text(Home.Ledger))
}
Test("Ledger answers: a pause between the ledger and its marker knows which is done (ledger-answers-pause)",
	LedgerHome_Run.Bind(_KLLQ_PausedCommit))





; =========================
; =========================
; ======= 2/ Marker =======
; =========================
; =========================

; The temporary files beside the marker.
_KLLQ_Temporary(Home) {
	Names := ""
	loop files Keystats.by_device_dir . "*.tmp"
		Names .= A_LoopFileName . " "
	return Names
}

_KLLQ_Marker(Home) {
	Posture := _KL_Mig_WantedPosture(), Names := []
	AssertTrue(_KL_Mig_CommitMarker(Home.Marker, Posture) == true)
	AssertEqual("", _KLLQ_Temporary(Home))
	; Between the write and the move the new marker lies under a name of its own
	loop 2 {
		_KLLQ_PausedAt(2, () => AssertTrue(_KL_Mig_CommitMarker(Home.Marker, Posture) == false))
		KLMigration.paused := false
		Names.Push(Trim(_KLLQ_Temporary(Home)))
		AssertTrue(RegExMatch(Names[A_Index], "^\Q" . KL_MIG_MARKER_FILE . "\E\.\Q" . A_ScriptHwnd . "\E-\d+\.marker\.tmp$") > 0, Names[A_Index])
		FileDelete(Keystats.by_device_dir . "*.tmp")
	}
	AssertTrue(Names[1] != Names[2])
	_KLLQ_PausedAt(3, () => AssertTrue(_KL_Mig_CommitMarker(Home.Marker, Posture) == false, "a pause before the marker is read back"))
	KLMigration.paused := false
	Held := FileOpen(Home.Marker, "r-wd")
	try AssertTrue(_KL_Mig_CommitMarker(Home.Marker, Posture) == false, "a marker that is held")
	finally Held.Close()
	AssertEqual("", _KLLQ_Temporary(Home), "the refused one is removed")
	AssertTrue(_KL_Mig_CommitMarker(Home.Root . "\missing\marker", Posture) == false)
	AssertTrue(_KL_Mig_CommitMarker(Home.Marker, " " . Posture) == false, "what is read back is not what was asked")
}
Test("Ledger answers: the marker is written beside, moved, then read back (ledger-answers-marker)",
	LedgerHome_Run.Bind(_KLLQ_Marker))





; ==========================
; ==========================
; ======= 3/ Release =======
; ==========================
; ==========================

_KLLQ_Release(Home) {
	Closed := ""
	Fake(Name) => {Close: (*) => Closed .= Name . " "}
	KLMigration.readFh := Fake("source"), KLMigration.writeFh := Fake("stage"), KLMigration.check := Fake("check")
	KLMigration.buffer := "typed", KLMigration.active := true
	LedgerHome_TakeTimers(Home)
	_KL_Mig_Release()
	AssertEqual("source stage check ", Closed, "nothing keeps the files open")
	AssertEqual("|||0|0", KLMigration.readFh . "|" . KLMigration.writeFh . "|" . KLMigration.buffer . "|" . KLMigration.check . "|" . KLMigration.active)
	AssertEqual("KL_Mig_Tick 0", LedgerHome_TakeTimers(Home))
	AssertTrue(_KL_Mig_LogSuccess(1, 1) == true)
	_KLLQ_Owe("vault:0123456789abcdef")
	AssertTrue(_KL_Mig_RestorePendingMarkerReceipt(_KL_Mig_PendingMarkerReceipt()) == true)
	AssertTrue(_KL_Mig_ArmTimer(KL_Mig_Tick, 0) == true)
	KLMigration.timer_fn := 0
	AssertTrue(_KL_Mig_ArmTimer(KL_Mig_Tick, 0) == true)
}
_KLLQ_Owe(Posture) => (KLMigration.pendingMarker := Posture)
Test("Ledger answers: a pass that ends holds no file, no text and no timer (ledger-answers-release)",
	LedgerHome_Run.Bind(_KLLQ_Release))

_KLLQ_NotOpened(Home) {
	LedgerHome_Write(Home, "one")
	VaultHome_Block(Home.Stage)
	AssertTrue(KL_Mig_Start(false) == false)
	AssertEqual("", KLMigration.readFh, "the ledger is not held for a pass that cannot be written")
	AssertEqual(1, JournalHome_Logged(Home, "At-rest migration cannot open the ledger"))
	DirDelete(Home.Stage)
	KLMigration.commitPending := 0, KLMigration.syncPending := true
	AssertTrue(_KL_Mig_StartPass() == true)
	AssertFalse(KLMigration.syncPending)
	KL_Mig_Cancel()
	AssertEqual(0, KLMigration.commitPending)
	AssertTrue(KL_Mig_RecordNewLedgerPosture() == true)
	KLMigration.marker_commit_fn := (*) => false
	AssertTrue(KL_Mig_RecordNewLedgerPosture() == false)
	KL_Mig_Cancel()
	Suspend(true)
	try AssertTrue(KL_Mig_RecordNewLedgerPosture() == true, "a paused start has its ledger")
	finally Suspend(false)
	KL_Mig_Cancel()
	_KL_Vault_Lock("test")
	AssertTrue(KL_Mig_RecordNewLedgerPosture() == true, "rows go in in clear until the vault opens")
}
Test("Ledger answers: a stage that cannot be made gives the ledger back (ledger-answers-release)",
	LedgerHome_Run.Bind(_KLLQ_NotOpened))





; ========================
; ========================
; ======= 4/ Point =======
; ========================
; ========================

_KLLQ_Point(Home) {
	global KL_MIG_CHECKPOINT_BYTES := 1
	LedgerHome_Write(Home, "one")
	KL_Mig_Start(false)
	AssertTrue(_KL_Mig_Checkpoint(true) == false, "an empty stage has no point")
	AssertFalse(FileExist(Home.Point))
	AssertTrue(_KL_Mig_WriteStage(";") == true)
	KLMigration.sourceBytesDone := 1
	AssertTrue(_KL_Mig_Checkpoint(true) == true, "one byte is a point")
	Point := _KL_Mig_ReadCheckpoint(_KL_Mig_WantedPosture())
	AssertEqual("1 1", Point.source . " " . Point.stage)
	KLMigration.readFh.Pos := 0
	KLMigration.writeFh.Close()
	AssertTrue(_KL_Mig_Resume() == true)
	KL_Mig_Cancel()
	FileDelete(Home.Point)
	AssertEqual(0, _KL_Mig_ReadCheckpoint(_KL_Mig_WantedPosture()))
	VaultHome_Put(Home.Point, "damaged")
	AssertEqual(0, _KL_Mig_ReadCheckpoint(_KL_Mig_WantedPosture()))
	VaultHome_Put(Home.Point, "vault:x|1|1|1|1|1|" . Format("{:064}", 0))
	AssertEqual(0, _KL_Mig_ReadCheckpoint(_KL_Mig_WantedPosture()))
	KLMigration.sourcePath := Home.Root . "\missing"
	VaultHome_Put(Home.Point, _KL_Mig_WantedPosture() . "|0|0|1|1|1|" . Format("{:064}", 0))
	AssertEqual(0, _KL_Mig_ReadCheckpoint(_KL_Mig_WantedPosture()))
	VaultHome_Put(Home.Stage, "abc")
	AssertEqual("the ledger's first bytes could not be read", VaultHome_Thrown(() => _KL_Mig_Origin(Home.Stage, 5)).Message)
	; Each interval inside a pass is recorded too
	KL_Mig_Start(false)
	AssertTrue(KL_Mig_Slice() == true)
	KL_Mig_Cancel()
	global KL_MIG_STATEMENTS_PER_SLICE := 1
	FileExist(Home.Point) ? FileDelete(Home.Point) : 0
	KL_Mig_Start(false)
	KL_Mig_Slice()
	AssertTrue(FileExist(Home.Point) != "", "a killed process loses little")
}
Test("Ledger answers: a point is made of what is on the disk, from its first byte (ledger-answers-point)",
	LedgerHome_Run.Bind(_KLLQ_Point))

; The reason a pass gives when its stage takes no more text, or cannot be read.
_KLLQ_StageLost(Home) {
	Ends(Content, Spoil, Expected) {
		VaultHome_Put(Home.Ledger, Content)
		JournalHome_ForgetLines(Home)
		KL_Mig_Start(false)
		Spoil.Call()
		LedgerHome_Drain()
		AssertEqual(1, JournalHome_Logged(Home, "row(s): " . Expected), Expected)
		AssertEqual(Content, VaultHome_Text(Home.Ledger))
	}
	ReadOnly() {
		KLMigration.writeFh.Close()
		KLMigration.writeFh := FSOpenRead(Home.Ledger)
	}
	Ends(LedgerHome_Row(1, "one"), ReadOnly, "the staging ledger write was incomplete")
	Ends("-- only a remark", ReadOnly, "the staging ledger write was incomplete")
	Ends("-- only a remark", () => KLMigration.stagePath := Home.Root . "\missing", "the staging ledger could not be read back: ")
	KLMigration.sourcePath := Home.Ledger, KLMigration.stagePath := Home.Ledger, KLMigration.buffer := ""
	AssertTrue(_KL_Mig_StartCheck() == true)
	KLMigration.check.Close(), KLMigration.check := 0
}
Test("Ledger answers: a stage that takes no text is said, and dropped (ledger-answers-point)",
	LedgerHome_Run.Bind(_KLLQ_StageLost))





; ========================
; ========================
; ======= 5/ Texts =======
; ========================
; ========================

_KLLQ_Texts(Home) {
	for Row in [["a/;", 3], ["a-;", 3], ["-;", 2], ["/;-", 2], ["a--;`n;", 6]]
		AssertEqual(Row[2], _KL_Mig_StatementEnd(Row[1]), Row[1])
	for Row in [["(())", 4], ["(()())", 6], ["()", 2]]
		AssertEqual(Row[2], _KL_Mig_MatchingParen(Row[1], 1), Row[1])
	for Row in [["'a`r'", "Migration requires a canonical SQLite text literal."], ["a", "Migration requires a quoted SQLite text segment."],
		["'a", "Migration cannot decode an unfinished SQLite text segment."], ["'a'+'b'", "Migration cannot decode an unsupported SQLite text expression."]]
		AssertEqual(Row[2], VaultHome_Thrown(_KL_Mig_Unquote.Bind(Row[1])).Message)
	Row := LedgerHome_Row(1, "a")
	Converted := KL_Mig_ConvertStatement(Row, "'own'")
	AssertTrue(_KL_Mig_Holds(Row, Converted["sql"]) == true, "a text of one letter")
	AssertTrue(_KL_Mig_OpensTo("'" . KL_Enc_Encrypt("a") . "'", "'a'") == true)
	Former := KL_ENC_MARKER . ":00112233445566778899aabbccddeeff:"
	AssertEqual("", _KL_Mig_SealValue(Former, &Keep))
	AssertTrue(Keep == true)
}
Test("Ledger answers: the shortest texts and statements are read whole (ledger-answers-texts)", LedgerHome_Run.Bind(_KLLQ_Texts))
