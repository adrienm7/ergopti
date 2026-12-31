; tests/unit/metrics/engine/journal_edges/test_half_batch.ahk

; ==============================================================================
; MODULE: Half a Batch Without a State Tests
; DESCRIPTION:
; A crash that cuts a write and also loses state.json leaves half a batch at the end of the
; history: an open quote, or a transaction that never ends. The start cuts what no reader
; could use, and nothing else: the journal gives the rows again, and the next ones are read.
; ==============================================================================

#Requires AutoHotkey v2.0

; What a person types: doubled quotes, a statement's end, two bytes a letter, two lines.
global _HALF_TEXT := "l'été; it''s -- '); COMMIT;`nend'"

_HALF_Put(Path, Bytes, Size) {
	Fh := FileOpen(Path, "w", "UTF-8-RAW")
	try Fh.RawWrite(Bytes, Size)
	finally Fh.Close()
}

; The start of a driver that knows nothing of its last write.
; @returns {String} What it says.
_HALF_Start(Home) {
	FSDelete(Keystats.state_json_path)
	Keystats.data_sql_receipt := 0, Keystats.today_log_offset := 0
	AssertFalse(KL_LoadState(), "nothing is left of the state")
	JournalHome_ForgetLines(Home)
	AssertTrue(KL_AdmitExistingDataSql(), "the history is taken")
	return ArrayJoin(Home.Lines, "`n")
}

_HALF_EveryCut(Home) {
	global _HALF_TEXT
	Path := Keystats.data_sql_path
	_PGFL_Type("2099-01-01 10:00:00.000", "first")
	First := FileGetSize(Path)
	_PGFL_Type("2099-01-02 10:00:00.000", _HALF_TEXT)
	Whole := FileRead(Path, "RAW"), Text := StrGet(Whole, Whole.Size, "CP28591")
	AssertEqual("COMMIT;`n", SubStr(Text, -8), "control: the history ends with its batch")
	Cut := 0
	loop Whole.Size - First + 1 {
		; The heading of a batch is a comment, which hurts nobody
		Size := First + A_Index - 1
		Wanted := Size >= Whole.Size - 1 || _KL_Mig_TailIsTrivia(SubStr(Text, First + 1, Size - First)) ? Size : First
		_HALF_Put(Path, Whole, Size)
		if Size - Wanted != KL_DataSqlCutHalfBatch(Path, 7 + Mod(A_Index, 90)) || Wanted != FileGetSize(Path)
			AssertEqual(Wanted, FileGetSize(Path), "what is left of the first " . Size . " bytes")
		Cut += Size > Wanted
	}
	AssertTrue(Cut > 300, "most cuts leave half a batch: " . Cut)
	Kept := FileRead(Path, "RAW")
	AssertEqual(Whole.Size, Kept.Size)
	AssertEqual(Kept.Size, DllCall("ntdll\RtlCompareMemory", "Ptr", Whole, "Ptr", Kept, "UPtr", Kept.Size, "UPtr"),
		"a whole history keeps each of its bytes")
}
Test("Half a batch: a write cut at any byte leaves whole batches (half-batch)",
	JournalHome_Run.Bind(_PGFL_Run.Bind(_HALF_EveryCut)))

_HALF_Restarted(Home) {
	global _HALF_TEXT
	Path := Keystats.data_sql_path
	_PGFL_Type("2099-01-01 10:00:00.000", "first")
	_PGFL_Type("2099-01-02 10:00:00.000", _HALF_TEXT)
	Whole := FileRead(Path, "RAW"), Text := StrGet(Whole, Whole.Size, "CP28591")
	; Inside what was typed, then between two whole statements
	for Mark in ["it''''s", "COMMIT;`n"] {
		At := InStr(Text, Mark, true, -1)
		AssertTrue(At > 0, "control: the history holds " . Mark)
		_HALF_Put(Path, Whole, At - 1)
		Said := _HALF_Start(Home)
		AssertContains(Said, "of an interrupted data.sql append; the journal replays them.")
		AssertFalse(InStr(Said, "VALUES"), "without a word of the row")
		_PGFL_Type("2099-01-03 10:00:0" . A_Index . ".000", "next")
		AssertEqual(2 + A_Index, _PGFL_Read(Home), "the row that was cut is written again, and the next one follows it")
	}
}
Test("Half a batch: the next start writes readable rows after it (half-batch)",
	JournalHome_Run.Bind(_PGFL_Run.Bind(_HALF_Restarted)))

_HALF_Batch(Values) => "`n-- === ingest batch x (offset 0 -> 9, 1 entry(ies)) ===`nBEGIN TRANSACTION;`nINSERT INTO t VALUES (" . Values

; What a file of the last batch keeps, and how many bytes go.
_HALF_Judge(Path, Before, Last, Kept, PieceBytes := 9) {
	FileDelete(Path), FileAppend(Before . Last, Path, "UTF-8-RAW")
	Label := StrReplace(SubStr(Before . Last, -60), "`n", "~")
	AssertExact(StrLen(Before . Last) - StrLen(Before . Kept), KL_DataSqlCutHalfBatch(Path, PieceBytes), Label)
	AssertExact(Before . Kept, FileRead(Path, "UTF-8-RAW"), Label)
}

_HALF_Places(Home) {
	Path := Keystats.data_sql_path
	Whole := (Values) => _HALF_Batch(Values) . ");`nCOMMIT;`n"
	; One, two and three texts before the last batch: only an odd count of quotes is an open one
	for Before in ["-- h`nPRAGMA a;`n", "-- h`n" . Whole("'a'"), "-- h`n" . Whole("'a', 'b'"), "-- h`n" . Whole("'a', 'b', 'c'")] {
		_HALF_Judge(Path, Before, Whole("'x'"), Whole("'x'"))
		_HALF_Judge(Path, Before, _HALF_Batch("'x"), "")
		; The end of a batch, but typed
		_HALF_Judge(Path, Before, _HALF_Batch("'COMMIT;"), "")
		_HALF_Judge(Path, Before, _HALF_Batch("'x', 'COMMIT;"), "")
		_HALF_Judge(Path, Before, Whole("'x'") . "INSERT", Whole("'x'"))
		_HALF_Judge(Path, Before, _HALF_Batch("'x'") . ");`n", "")
		; The heading of a batch in other letters is a typed text
		_HALF_Judge(Path, Before, Whole("'`n-- === INGEST BATCH y'"), Whole("'`n-- === INGEST BATCH y'"))
		_HALF_Judge(Path, Before, Whole("'`n-- === INGEST BATCH y'") . "INSERT", Whole("'`n-- === INGEST BATCH y'"))
		; A statement's end that is typed after the batch: the nearest true one before it counts
		_HALF_Judge(Path, Before, Whole("'x'") . "SELECT 'b;", Whole("'x'"))
		; The heading alone is the last batch, and the open quote before it is older
		Older := _HALF_Batch("'cut") . "`n" . KeystatsConst.BATCH_MARKER
		_HALF_Judge(Path, Before, Older, Older)
	}
	; The very first byte counts as well
	_HALF_Judge(Path, "'a';`n", _HALF_Batch("'x"), "")
	_HALF_Judge(Path, "", "'a;b", "'a;b")
	; Before the first batch each whole statement stays, and one letter more is half of the next
	for Row in [["PRAGMA a;`nI", "PRAGMA a;`n"], ["PRAGMA a;I", "PRAGMA a;"], ["PRAGMA a;`nPRAGMA b;`n", "PRAGMA a;`nPRAGMA b;`n"],
			["SELECT ';';`nx", "SELECT ';';`n"], ["PRAGMA a;`nSELECT 'b;", "PRAGMA a;`n"], ["SELECT 'a', 'b;", "SELECT 'a', 'b;"]]
		_HALF_Judge(Path, "", Row[1], Row[2])
	; A hole of zeros keeps its place
	FileDelete(Path), FileAppend("PRAGMA a", Path, "UTF-8-RAW")
	Fh := FileOpen(Path, "a", "UTF-8-RAW"), Fh.RawWrite(Buffer(4, 0)), Fh.Write(";`nSELECT"), Fh.Close()
	AssertExact(6, KL_DataSqlCutHalfBatch(Path))
	AssertEqual(14, FileGetSize(Path))
}
Test("Half a batch: only what follows the last whole one goes (half-batch)",
	JournalHome_Run.Bind(_PGFL_Run.Bind(_HALF_Places)))

_HALF_ShortRead() {
	Said := ""
	try _KL_ReadLedgerBytes({RawRead: (*) => 3}, 5)
	catch Error as Err
		Said := Err.Message
	AssertEqual("data.sql could not be read to its end", Said)
}
Test("Half a batch: a file that is not read whole is not judged (half-batch)", _HALF_ShortRead)

; A power cut can leave the reserved end of the file as zeros.
_HALF_Zeros(Home) {
	Path := Keystats.data_sql_path, Before := FileRead(Path, "UTF-8")
	FileAppend(_HALF_Batch("'a"), Path, "UTF-8-RAW")
	Fh := FileOpen(Path, "a", "UTF-8-RAW")
	Fh.RawWrite(Buffer(5000, 0)), Fh.Close()
	_HALF_Start(Home)
	AssertEqual(Before, FileRead(Path, "UTF-8"), "the zeros go with the text they are in")
}
Test("Half a batch: zeros after it go too (half-batch)", JournalHome_Run.Bind(_PGFL_Run.Bind(_HALF_Zeros)))

; An older version could write after an open quote. Nobody can tell its rows from its text any
; more, and they may be all that is left of them: nothing is cut.
_HALF_OlderDamage(Home) {
	Path := Keystats.data_sql_path
	for Last in ["'a; b');`nCOMMIT;`n", "'a; b"] {
		FileAppend(_HALF_Batch("'cut") . _HALF_Batch(Last), Path, "UTF-8-RAW")
		Before := FileRead(Path, "UTF-8"), Said := _HALF_Start(Home)
		AssertEqual(Before, FileRead(Path, "UTF-8"), "each byte stays")
		AssertExact(0, KL_DataSqlCutHalfBatch(Path))
		AssertContains(Said, "[WARN")
		AssertFalse(InStr(Said, "Discarded"), "nothing was cut")
		AssertContains(Said, "data.sql holds an open quote older than its last batch")
		FileDelete(Path), FileAppend("-- heading`n", Path, "UTF-8")
	}
}
Test("Half a batch: rows written after an older one stay (half-batch)",
	JournalHome_Run.Bind(_PGFL_Run.Bind(_HALF_OlderDamage)))

_HALF_Refusals(Home) {
	Path := Keystats.data_sql_path, Heading := FileRead(Path, "UTF-8")
	AssertEqual("", _HALF_Start(Home), "a whole history is admitted without a word")
	FileDelete(Path), FileAppend("not a history", Path, "UTF-8")
	AssertEqual("", _HALF_Start(Home), "nor is a file of something else judged")
	AssertEqual("not a history", FileRead(Path, "UTF-8"))
	FileDelete(Path), FileAppend(Heading, Path, "UTF-8")
	FileAppend("INSERT INTO t VALUES ('a", Path, "UTF-8-RAW")
	Said := ""
	try KL_DataSqlCutHalfBatch(Path, 100, (*) => false)
	catch Error as Err
		Said := Err.Message
	AssertEqual("data.sql tail repair could not cut half a batch", Said, "a cut that is not on the disk is refused")
	FileDelete(Path), FileAppend(Heading . "INSERT INTO t VALUES ('a", Path, "UTF-8")
	Held := FileOpen(Path, "r-w")
	try AssertFalse(KL_AdmitExistingDataSql(), "a history nobody could repair takes no row")
	finally Held.Close()
	AssertTrue(KL_AdmitExistingDataSql())
	AssertEqual(Heading, FileRead(Path, "UTF-8"), "a history without a batch keeps its heading")
}
Test("Half a batch: one that cannot be cut is refused (half-batch)",
	JournalHome_Run.Bind(_PGFL_Run.Bind(_HALF_Refusals)))
