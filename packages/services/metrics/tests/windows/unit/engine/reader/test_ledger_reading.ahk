; tests/unit/metrics/engine/reader/test_ledger_reading.ahk

; ==============================================================================
; MODULE: Ledger Reading Tests
; DESCRIPTION:
; How the text of a ledger becomes statements: what is executed, what waits for
; its end, what is skipped, what is refused, and up to which byte it was read.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include %A_ScriptDir%/support/metrics/walker_batch.ahk
#Include %A_ScriptDir%/support/metrics/reader_ledger.ahk





; =============================
; =============================
; ======= 1/ Statements =======
; =============================
; =============================

_KLT_Statements(Db, Lines) {
	Run(Sql) => _WKB_Text(SQLite_ExecReturnCarry(Db, Sql))
	Done(Carry := "", Holes := 0) => "{carry:" . Carry . " error: nul_bytes:" . Holes . " ok:1}"
	AssertEqual("{carry: error:missing database nul_bytes:0 ok:0}", _WKB_Text(SQLite_ExecReturnCarry(0, "SELECT 1;")))
	AssertEqual(Done(), Run(""))
	AssertEqual(Done(), Run("CREATE TABLE t(x UNIQUE);INSERT INTO t VALUES(1);SELECT x FROM t;`n"))
	AssertEqual(Done("INSERT INTO t VALUES('é;`n"), Run("INSERT INTO t VALUES(2);INSERT INTO t VALUES('é;`n"), "a cut statement waits, whole")
	AssertEqual("1|2", ReaderLedger_Read(Db, "SELECT x FROM t ORDER BY x;"))
	AssertEqual(Done(, 5), Run(Chr(0) . Chr(0) . "INSERT INTO t VALUES(3);" . Chr(0) . "INSERT INTO t VALUES(4);" . Chr(0) . Chr(0)), "holes are skipped and counted")
	AssertEqual(Done(, 1), Run("-- closed`n" . Chr(0) . "INSERT INTO t VALUES(5);"))
	AssertEqual("5", ReaderLedger_Read(Db, "SELECT COUNT(*) FROM t;"))
	AssertEqual(Done("  -- open"), Run("SELECT 1;  -- open"), "a comment without its line end waits")
	AssertEqual(Done(), Run("SELECT 1;  -- closed`n"))
	AssertEqual(0, Lines.Length)
}
Test("Ledger statements: whole ones run, a cut one waits, holes are skipped (ledger-statements)", ReaderStore_Run.Bind(_KLT_Statements))

_KLT_Refused(Home) {
	Path := Home.Root . "store.sqlite"
	ReaderHome_Alter(Path, "CREATE TABLE t(x UNIQUE);INSERT INTO t VALUES(1);")
	Db := SQLite_Open(Path)
	Run(Sql) {
		ReaderStore_ForgetLines(Home.Lines)
		Result := SQLite_ExecReturnCarry(Db, Sql)
		AssertTrue(Result["error"] != "", "a refusal has its reason")
		return Result["ok"] . Result["carry"] . Result["nul_bytes"] . Result["retry"] . " " . Home.Lines.Length
	}
	try {
		AssertEqual("0" . "2" . "0 1", Run(Chr(0) . Chr(0) . "INSERT INTO none VALUES(1);"), "a wrong statement stays wrong")
		AssertContains(Home.Lines[1], "[ERROR] [KLReader] Metrics SQL prepare failed (rc=1): ")
		AssertEqual("0" . "0" . "1 1", Run("INSERT INTO t VALUES(1);"), "a refused row may be accepted later")
		AssertContains(Home.Lines[1], "[ERROR] [KLReader] Metrics SQL step failed (rc=")
	} finally SQLite_Close(Db)
	Writer := SQLite_Open(Path), Db := SQLite_Open(Path)
	try {
		SQLite_Exec(Writer, "BEGIN EXCLUSIVE;")
		AssertEqual("0" . "0" . "1 1", Run("SELECT x FROM t;"), "a busy store may answer later")
		AssertContains(Home.Lines[1], "Metrics SQL prepare failed (rc=5): ")
	} finally {
		SQLite_Close(Db), SQLite_Close(Writer)
	}
}
Test("Ledger statements: a refusal says whether it may pass later (ledger-statements-refused)", ReaderHome_Run.Bind(_KLT_Refused))

_KLT_Comments() {
	for Text in ["", " `n`t", "-- a`n", "/* a */", "/* -- */ `n", "-- /*`n", "/* a */ -- b`n /**/", "--`n"]
		AssertEqual("", _SQLite_TriviaCarry(Text), "closed: <" . Text . ">")
	for Text in ["-- a", "-- a`r", "/* a", "/* a *", "/*/", "-- a`n/* b", "/* a */ -- b", "/* `n -- `n"]
		AssertEqual(Text, _SQLite_TriviaCarry(Text), "open: <" . Text . ">")
}
Test("Ledger statements: only an open comment waits for its end (ledger-comments)", _KLT_Comments)





; =================================
; =================================
; ======= 2/ A whole ledger =======
; =================================
; =================================

; Reads a whole ledger into a fresh store: "answer offset rows".
_KLT_Whole(Home, Path) {
	Db := ReaderStore_Open()
	try {
		SQLite_Exec(Db, "CREATE TABLE t(x);")
		ReaderStore_ForgetLines(Home.Lines)
		Answer := KLR_ExecLargeFile(Db, Path, &Offset, &Snapshot)
		if Answer
			AssertEqual(_WKB_Text(KLR_LedgerSnapshot(Path)), _WKB_Text(Snapshot))
		return Answer . " " . Offset . " " . ReaderLedger_Read(Db, "SELECT COUNT(*) FROM t;")
	} finally SQLite_Close(Db)
}

_KLT_WholeLedger(Home) {
	One := "INSERT INTO t VALUES('é');"
	Expect(Answer, Text, Logged := "") {
		Path := ReaderHome_Ledger(Home, "pc", Text)
		AssertEqual(Answer, _KLT_Whole(Home, Path), "a ledger of <" . Text . ">")
		if Logged = ""
			AssertEqual(0, Home.Lines.Length)
		else
			AssertContains(Home.Lines[Home.Lines.Length], Logged)
		FileDelete(Path)
	}
	Expect("1 0 0", "")
	Expect("1 27 1", One)
	Expect("1 55 2", One . "`n" . One)
	Expect("1 69 1", "BEGIN;" . One . "COMMIT;`n-- a comment left open bytes")
	Expect("0 24 0", "INSERT INTO t VALUES('é", "[ERROR] ")
	Expect("0 0 1", One . "INSERT INTO none VALUES(1);", "Metrics SQL prepare failed (rc=1): ")
	Expect("0 33 1", "BEGIN;" . One, "[ERROR] [KLReader] Metrics ledger ended inside an open transaction; retaining the last-good projection.")
}
Test("Ledger reading: a whole ledger is read to its last byte (ledger-whole)", ReaderHome_Run.Bind(_KLT_WholeLedger))

_KLT_Holes(Home) {
	Path := ReaderHome_Ledger(Home, "pc", "INSERT INTO t VALUES(1);")
	File := FileOpen(Path, "a"), File.RawWrite(Buffer(4, 0)), File.Close()
	FileAppend("INSERT INTO t VALUES(2);", Path, "UTF-8-RAW")
	AssertEqual("1 52 2", _KLT_Whole(Home, Path))
	AssertEqual(1, Home.Lines.Length)
	AssertContains(Home.Lines[1], "[WARNING] [KLReader] Metrics ledger '" . Path . "' contains 4 NUL byte(s) from an interrupted append; the hole was skipped.")
	FileDelete(Path)
	AssertEqual("0 0 0", _KLT_Whole(Home, Path))
	AssertContains(Home.Lines[1], "[ERROR] [KLReader] Metrics ledger open failed: ")
}
Test("Ledger reading: the hole of an interrupted write is skipped and told (ledger-holes)", ReaderHome_Run.Bind(_KLT_Holes))





; ============================
; ============================
; ======= 3/ New bytes =======
; ============================
; ============================

_KLT_Chunk(Home) {
	Path := ReaderHome_Ledger(Home, "pc", "é23456"), Other := ReaderHome_Ledger(Home, "mac", "other")
	Reader := FileOpen(Path, "r", "UTF-8")
	Read(From, Args*) {
		Result := KLR_ReadStableLedgerChunk(Reader, From, Args*)
		return Result["ok"] . " " . Result.Get("text", "-") . " " . (Result.Has("snapshot") ? _WKB_Text(Result["snapshot"]) = _WKB_Text(KLR_LedgerSnapshot(Path)) : "")
	}
	try {
		AssertEqual("1 é2 1", Read(Path, 2), "as many characters as asked")
		AssertEqual("0 - ", Read(Other), "the bytes of another file are not these")
		AssertEqual("1 3456 1", Read(Path))
		AssertEqual("1  1", Read(Path))
		AssertEqual(0, Home.Lines.Length)
		AssertEqual("0 - ", Read(Home.Root . "none"))
		AssertContains(Home.Lines[1], "[ERROR] [KLReader] Stable ledger read failed; retaining the last-good projection: ")
		Writer := FileOpen(Path, "a")
		try AssertEqual("0 - ", Read(Path), "a ledger being written waits")
		finally Writer.Close()
	} finally Reader.Close()
	FileAppend("more", Path)
	AssertEqual(11, FileGetSize(Path), "every read lets the writer in again")
}
Test("Ledger reading: a chunk is read while nobody writes (ledger-chunk)", ReaderHome_Run.Bind(_KLT_Chunk))

_KLT_Tail(Home) {
	Path := ReaderHome_Ledger(Home, "pc", "é23456")
	Expected(Text) => "{end_offset:7 ok:1 snapshot:" . _WKB_Text(KLR_LedgerSnapshot(Path)) . " sql:" . Text . "}"
	AssertEqual(Expected("é23456"), _WKB_Text(KLR_ReadLedgerTail(Path, 0)))
	AssertEqual(Expected("3456"), _WKB_Text(KLR_ReadLedgerTail(Path, 3)))
	AssertEqual(Expected(""), _WKB_Text(KLR_ReadLedgerTail(Path, 7)))
	AssertEqual("{end_offset:3 ok:0 sql:}", _WKB_Text(KLR_ReadLedgerTail(Home.Root . "none", 3)))
	AssertContains(Home.Lines[1], "[ERROR] [KLReader] Incremental ledger open failed: ")
	Writer := FileOpen(Path, "a")
	try AssertEqual("{end_offset:3 ok:0 sql:}", _WKB_Text(KLR_ReadLedgerTail(Path, 3)))
	finally Writer.Close()
}
Test("Ledger reading: a tail starts at the byte it is given (ledger-tail)", ReaderHome_Run.Bind(_KLT_Tail))
