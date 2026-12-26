; tests/unit/core/fs/sqlite/test_wrapper_results.ahk

; ==============================================================================
; MODULE: SQLite Wrapper Results
; DESCRIPTION:
; Pins what the SQLite wrapper answers, logs and leaves open: literals, scripts,
; page copies, private candidates and copy-on-write overlays, on real databases
; in memory or in a folder of the test.
; ==============================================================================

#Requires AutoHotkey v2.0
#Include %A_LineFile%\..\..\captured_log.ahk
#Include %A_LineFile%\..\..\scratch_folder.ahk

; Runs Body over an open in-memory database, closed on every path.
_SqlWra_With(Body) {
	Db := SQLite_Open(":memory:")
	AssertTrue(Db != 0, "a database in memory opens")
	try return Body.Call(Db)
	finally AssertEqual(0, SQLite_CloseChecked(Db), "no statement is left open")
}

_SqlWra_Value(Db, Sql) {
	Rows := SQLite_Query(Db, Sql)
	AssertEqual(1, Rows.Length, Sql)
	for Name, Value in Rows[1]
		return Value
}

_SqlWra_Raise(Message := "seam") {
	throw Error(Message)
}





; ===================================
; ===================================
; ======= 1/ Texts and errors =======
; ===================================
; ===================================

_SqlWra_Literals() {
	for Row in [["", "''"], ["a", "'a'"], ["it's", "'it''s'"], ["''", "''''''"], [5, "'5'"], ["a`nb", "'a`nb'"],
			["a`rb", "'a'||char(13)||'b'"], ["a" . Chr(0) . "b", "'a'||char(0)||'b'"], ["`r`n", "''||char(13)||'`n'"]]
		AssertEqual(Row[2], SQLite_Q(Row[1]), "literal " . A_Index)
	_SqlWra_With(_SqlWra_LiteralsReadBack)
}
_SqlWra_LiteralsReadBack(Db) {
	for Text in ["it's", "a`r`nb", "x" . Chr(0) . "'y" . Chr(0), Chr(0xE9) . Chr(0x1F600)] {
		Back := _SqlWra_Value(Db, "SELECT " . SQLite_Q(Text) . " AS v")
		AssertEqual(StrLen(Text), StrLen(Back), "every character, text " . A_Index)
		AssertEqual(0, DllCall("ntdll\RtlCompareMemory", "Ptr", StrPtr(Text), "Ptr", StrPtr(Back), "UPtr", StrLen(Text) * 2,
			"UPtr") - StrLen(Text) * 2, "unchanged, text " . A_Index)
	}
}
Test("sqlite literal: quotes, line ends and NULs come back exactly", _SqlWra_Literals)

_SqlWra_Marshalling() {
	Pointer := SQLite_StrToUtf8("a" . Chr(0xE9), &Bytes)
	AssertEqual(4, Bytes.Size, "the bytes and a NUL")
	AssertEqual(Bytes.Ptr, Pointer)
	AssertEqual(0, NumGet(Bytes, 3, "UChar"))
	AssertEqual("a" . Chr(0xE9), SQLite_Utf8ToStr(Pointer))
	AssertEqual("a", SQLite_Utf8ToStr(Pointer, 1), "one byte")
	AssertEqual("", SQLite_Utf8ToStr(Pointer, 0), "no byte")
	AssertEqual("", SQLite_Utf8ToStr(0), "no address")
	AssertEqual("", SQLite_Utf8ToStr(0, 5), "no address, whatever the size")
}
Test("sqlite text: UTF-8 crosses with its length", _SqlWra_Marshalling)

_SqlWra_Errors(Db) {
	AssertEqual(0, SQLite_LastErrorCode(Db))
	AssertEqual("not an error (rc=0)", SQLite_LastError(Db))
	AssertTrue(SQLite_Exec(Db, "CREATE TABLE t(id INTEGER PRIMARY KEY, s TEXT CHECK(s<>'secret'))"))
	Answers := []
	Lines := CoreCapturedLog(() => Answers.Push(SQLite_Exec(Db, "INSERT INTO t VALUES(1,'a'); INSERT INTO t VALUES(1,'b'); INSERT INTO t VALUES(2,'c')")))
	AssertTrue(Answers[1] is Integer && Answers[1] == 0, "a rejected row fails the script")
	AssertEqual(1, _SqlWra_Value(Db, "SELECT COUNT(*) FROM t"), "which stops there")
	AssertEqual(1, CoreCapturedLogCount(Lines, "[ERROR] [sqlite3]", "sqlite3_step failed (rc=19)"), "and says why")
	Lines := CoreCapturedLog(() => Answers.Push(SQLite_Exec(Db, "INSERT INTO t VALUES(3,'secret')")))
	AssertEqual(0, CoreCapturedLogCount(Lines, "secret"), "without the data")
	Lines := CoreCapturedLog(() => Answers.Push(SQLite_Exec(Db, "SELECT * FROM absent")))
	AssertEqual(0, Answers[3])
	AssertEqual(1, CoreCapturedLogCount(Lines, "[ERROR] [sqlite3]", "sqlite3_prepare_v2 failed (rc=1): SQL logic error (rc=1)"))
	AssertEqual(1, SQLite_LastErrorCode(Db))
	AssertEqual("SQL logic error (rc=1)", SQLite_LastError(Db))
	AssertEqual("", SQLite_LastError(0), "no database, no text")
	AssertEqual("ValueError", CoreThrownType(SQLite_LastErrorCode, 0))
}
Test("sqlite errors: a refused statement is named by its code only", () => _SqlWra_With(_SqlWra_Errors))

_SqlWra_Scripts(Db) {
	AssertEqual(1, SQLite_Exec(Db, "CREATE TABLE t(v); INSERT INTO t VALUES(1); SELECT * FROM t; INSERT INTO t VALUES(2);`n -- end`n"),
		"a script of several statements")
	AssertEqual(2, _SqlWra_Value(Db, "SELECT COUNT(*) FROM t"))
	AssertEqual(1, SQLite_Exec(Db, ""), "an empty script")
	AssertEqual(0, SQLite_Exec(Db, "SELECT 1;x"), "a last statement of one character is read too")
	AssertEqual(1, SQLite_Exec(Db, "INSERT INTO t VALUES(3)", 1), "with a yield")
	AssertEqual(3, _SqlWra_Value(Db, "SELECT COUNT(*) FROM t"))
	Refused := SQLite_Exec(0, "SELECT 1")
	AssertTrue(Refused is Integer && Refused == 0, "no database")
	AssertEqual(0, SQLite_Query(0, "SELECT 1").Length)
	AssertEqual(-1, SQLite_EachRow(0, "SELECT 1", (*) => 1))
	AssertEqual(-1, SQLite_EachRow(Db, "SELECT 1", 0), "no consumer")
	AssertEqual(0, SQLite_EachRow(Db, "SELECT 1 WHERE 0", (*) => 1), "no row is no failure")
	AssertEqual(3, SQLite_EachRow(Db, "SELECT v FROM t", (*) => "", 2), "a consumer that answers nothing goes on")

	AssertEqual(1, SQLite_IsAutocommit(Db))
	SQLite_Exec(Db, "BEGIN")
	Inside := SQLite_IsAutocommit(Db)
	AssertTrue(Inside is Integer && Inside == 0, "inside a transaction")
	SQLite_Exec(Db, "COMMIT")
	AssertEqual(0, SQLite_IsAutocommit(0))
	AssertEqual(0, SQLite_FinalizeStatement(0), "nothing to finalize")
	Failure := Map()
	AssertEqual(-1, SQLite_EachRow(Db, "SELECT v FROM t", (*) => _SqlWra_Raise(), 0, Failure))
	AssertEqual("unknown", Failure["row_id"], "a row without an id")
	AssertEqual("unknown", Failure["timestamp"], "or a time")
	AssertEqual("seam", Failure["error"].Message)
}
Test("sqlite scripts: every statement runs, and no database runs none", () => _SqlWra_With(_SqlWra_Scripts))

_SqlWra_MissingExport() {
	Module := DllCall("LoadLibraryW", "Str", SQLiteConst.DLL, "Ptr")
	try {
		AssertTrue(SQLite_ReadAddress(Module, "sqlite3_step") != 0, "an export of the library")
		Message := ""
		try SQLite_ReadAddress(Module, "sqlite3_absent")
		catch OSError as Err
			Message := Err.Message . Err.Extra
		AssertContains(Message, "Missing SQLite procedure: sqlite3_absent", "another one is named")
	} finally
		DllCall("FreeLibrary", "Ptr", Module, "Int")
}
Test("sqlite scripts: a missing export is named", _SqlWra_MissingExport)

_SqlWra_Complete() {
	for Row in [["SELECT 1;", 1], ["SELECT 1", 0], ["SELECT ';'", 0], ["", 0]] {
		SQLite_StrToUtf8(Row[1], &Bytes)
		Answer := SQLiteNativeIsComplete(Bytes)
		AssertTrue(Answer is Integer && Answer == Row[2], "<" . Row[1] . ">")
	}
}
Test("sqlite scripts: a statement is complete with its final semicolon", _SqlWra_Complete)





; =================================
; =================================
; ======= 2/ Open and close =======
; =================================
; =================================

_SqlWra_Opens(Folder) {
	Path := Folder . "\a.db"
	AssertEqual(0, SQLite_Open(Path, 0x1), "an absent file, read only")
	AssertEqual(0, SQLite_Open(Path, 0x2), "an absent file is not created unless asked")
	AssertEqual("", FileExist(Path))
	Db := SQLite_Open(Path)
	AssertTrue(Db != 0, "by default it is created")
	AssertTrue(SQLite_Exec(Db, "CREATE TABLE t(v)"))
	AssertEqual(0, SQLite_CloseChecked(Db))
	Db := SQLite_Open(Path, 0x1)
	Lines := CoreCapturedLog(() => AssertFalse(SQLite_Exec(Db, "INSERT INTO t VALUES(1)"), "read only"))
	SQLite_Close(Db)
	AssertEqual(0, SQLite_Open(Folder . "\none\a.db"), "an absent folder")
	SQLite_Close(0)
	AssertEqual("ValueError", CoreThrownType(SQLite_CloseChecked, 0), "a checked close needs a database")
	FileDelete(Path)
	AssertEqual("", FileExist(Path), "a closed file is free")
}
Test("sqlite handles: the opening flags are respected", () => CoreScratchFolder(_SqlWra_Opens))

_SqlWra_BusyClose() {
	Db := SQLite_Open(":memory:")
	SQLite_StrToUtf8("SELECT 1", &Sql)
	Statement := 0
	DllCall(SQLiteConst.DLL . "\sqlite3_prepare_v2", "Ptr", Db, "Ptr", Sql, "Int", -1, "Ptr*", &Statement, "Ptr", 0, "Int")
	try AssertEqual(5, SQLite_CloseChecked(Db), "a database with a live statement is busy")
	finally SQLite_FinalizeStatement(Statement)
	AssertEqual(0, SQLite_CloseChecked(Db), "and closes after it")
}
Test("sqlite handles: a checked close refuses a live statement", _SqlWra_BusyClose)

_SqlWra_PrivateDisk() {
	for Bound in [0, -1, "5", 1.5]
		AssertEqual("ValueError", CoreThrownType(SQLite_OpenPrivateDisk, Bound), "the bound " . Bound)
	Db := SQLite_OpenPrivateDisk(1)
	try {
		AssertTrue(Db != 0, "one KiB is a bound")
		AssertEqual(-1, _SqlWra_Value(Db, "PRAGMA cache_size"), "the cache is bounded in KiB")
		AssertTrue(SQLite_Exec(Db, "CREATE TABLE t(v)"))
	} finally
		SQLite_Close(Db)
}
Test("sqlite handles: a private disk database is bounded", _SqlWra_PrivateDisk)





; ==============================
; ==============================
; ======= 3/ Page copies =======
; ==============================
; ==============================

_SqlWra_Backups(Source) {
	SQLite_Exec(Source, "CREATE TABLE t(v); INSERT INTO t VALUES('kept')")
	_SqlWra_With(_SqlWra_BackupInto.Bind(Source))
}
_SqlWra_BackupInto(Source, Target) {
	for Pair in [[0, Source], [Target, 0]] {
		Refused := SQLite_BackupInto(Pair[1], Pair[2])
		AssertTrue(Refused is Integer && Refused == 0, "a missing database, case " . A_Index)
	}
	Stages := []
	AssertEqual(1, SQLite_BackupInto(Target, Source, (Stage) => Stages.Push(Stage)))
	AssertEqual("kept", _SqlWra_Value(Target, "SELECT v FROM t"))
	AssertEqual(3, Stages.Length)
	for Index, Stage in ["backup_init", "backup_step", "backup_finish"]
		AssertEqual(Stage, Stages[Index])
	AssertEqual(0, SQLite_BackupInto(Target, Target), "a database is not copied onto itself")
}
_SqlWra_FailAt(Seen, Failing, Stage) {
	Seen.Push(Stage)
	if Stage == Failing
		throw Error("seam " . Stage)
}

_SqlWra_FailedBackup(Stage, Cleanups) {
	Source := SQLite_Open(":memory:"), Target := SQLite_Open(":memory:")
	try {
		SQLite_Exec(Source, "CREATE TABLE t(v)")
		Seen := [], Answers := []
		Lines := CoreCapturedLog(() => Answers.Push(SQLite_BackupInto(Target, Source, _SqlWra_FailAt.Bind(Seen, Stage))))
		AssertTrue(Answers[1] is Integer && Answers[1] == 0, "a copy that failed at " . Stage)
		AssertEqual(1, CoreCapturedLogCount(Lines, "[ERROR] [sqlite3]", "Database page copy failed: seam " . Stage))
		Count := 0
		for Name in Seen
			Count += Name == "cleanup_finish" ? 1 : 0
		AssertEqual(Cleanups, Count, "an unfinished copy is finished once")
		AssertEqual(1, SQLite_BackupInto(Target, Source), "and both databases are free again")
	} finally {
		AssertEqual(0, SQLite_CloseChecked(Source))
		AssertEqual(0, SQLite_CloseChecked(Target))
	}
}
_SqlWra_FailedBackups() {
	_SqlWra_FailedBackup("backup_init", 0)
	_SqlWra_FailedBackup("backup_step", 1)
	_SqlWra_FailedBackup("backup_finish", 1)
}
Test("sqlite copy: a page copy is complete", () => _SqlWra_With(_SqlWra_Backups))
Test("sqlite copy: a copy that fails is finished and logged", _SqlWra_FailedBackups)

_SqlWra_Clones(Source) {
	SQLite_Exec(Source, "CREATE TABLE t(v); INSERT INTO t VALUES(1)")
	Refused := SQLite_CloneInto(0, () => _SqlWra_Raise())
	AssertTrue(Refused is Integer && Refused == 0, "no source opens no candidate")
	AssertEqual(0, SQLite_CloneInto(Source, () => 0), "no candidate")
	Closed := [], Opened := 0
	Open := () => Opened := SQLite_Open(":memory:")
	Close := (Db) => (Closed.Push(Db), SQLite_Close(Db))
	Clone := SQLite_CloneInto(Source, Open, 0, Close)
	AssertEqual(Opened, Clone, "the candidate is handed over")
	AssertEqual(0, Closed.Length, "open")
	AssertEqual(1, _SqlWra_Value(Clone, "SELECT v FROM t"))
	SQLite_Exec(Clone, "UPDATE t SET v=2")
	AssertEqual(1, _SqlWra_Value(Source, "SELECT v FROM t"), "a change of the clone stays its own")
	AssertEqual(0, SQLite_CloseChecked(Clone))

	CoreCapturedLog(() => Clone := SQLite_CloneInto(Source, Open, (*) => _SqlWra_Raise(), Close))
	AssertEqual(0, Clone, "a failed copy")
	AssertEqual(1, Closed.Length)
	AssertEqual(Opened, Closed[1], "closes its candidate")
	Lines := CoreCapturedLog(() => Clone := SQLite_CloneInto(Source, () => _SqlWra_Raise("no room")))
	AssertEqual(0, Clone)
	AssertEqual(1, CoreCapturedLogCount(Lines, "[ERROR] [sqlite3]", "Private database clone failed: no room"))
	Lines := CoreCapturedLog(() => SQLite_CloneInto(Source, Open, (*) => _SqlWra_Raise(), (*) => _SqlWra_Raise("stuck")))
	AssertEqual(1, CoreCapturedLogCount(Lines, "[ERROR] [sqlite3]", "could not close its failed candidate: stuck"))
	SQLite_Close(Opened)
}
Test("sqlite copy: a private clone is handed over whole or closed", () => _SqlWra_With(_SqlWra_Clones))





; ================================
; ================================
; ======= 4/ Copy on write =======
; ================================
; ================================

_SqlWra_OverlayInputs(Memory) {
	for Row in [[0, 65536, 64], [Memory, 0, 64], [Memory, -1, 64], [Memory, "65536", 64], [Memory, 65536, 0], [Memory, 65536, -1],
			[Memory, 65536, 1.5]]
		AssertEqual("ValueError", CoreThrownType(SQLite_OpenCopyOnWrite, Row*), "input " . A_Index)
	AssertEqual("Error", CoreThrownType(SQLite_OpenCopyOnWrite, Memory, 65536, 64), "a database without a file")
	AssertEqual(0, SQLite_IsCopyOnWrite(Memory) ? 1 : 0)
}
Test("sqlite overlay: a source, a growth and a cache are needed", () => _SqlWra_With(_SqlWra_OverlayInputs))

; One overlay of a file of Rows large rows, checked, changed and closed.
_SqlWra_Overlay(Rows, Folder) {
	Path := Folder . "\a.db"
	Source := SQLite_Open(Path)
	AssertTrue(SQLite_Exec(Source, "PRAGMA page_size=4096; CREATE TABLE t(id INTEGER PRIMARY KEY, v)"))
	loop Rows
		AssertTrue(SQLite_Exec(Source, "INSERT INTO t VALUES(" . A_Index . ", zeroblob(20000))"))
	SQLite_Close(Source)
	Before := CryptoSha256Bytes(FileRead(Path, "RAW"))
	Source := SQLite_Open(Path, 0x1), Overlay := 0
	try {
		AssertEqual(Rows, _SqlWra_Value(Source, "SELECT COUNT(*) FROM t"))
		try Overlay := SQLite_OpenCopyOnWrite(Source, 1048576, 64)
		catch as Err {
			if DllCall("kernel32\GetProcAddress", "Ptr", DllCall("kernel32\GetModuleHandleW", "Str", "ntdll.dll", "Ptr"),
					"AStr", "wine_get_version", "Ptr")
				TestNotExecuted("Memory placeholders are incomplete on this Wine host (" . Err.Message . "); run on Windows.")
			throw Err
		}
		AssertEqual(1, SQLite_IsCopyOnWrite(Overlay))
		AssertEqual(-64, _SqlWra_Value(Overlay, "PRAGMA cache_size"), "the asked cache")
		AssertEqual("ok", _SqlWra_Value(Overlay, "PRAGMA integrity_check"), "the whole file is there")
		AssertEqual(Rows, _SqlWra_Value(Overlay, "SELECT COUNT(*) FROM t"))
		AssertTrue(SQLite_Exec(Overlay, "DELETE FROM t WHERE id=1; INSERT INTO t VALUES(1000, zeroblob(500000))"), "it can grow")
		AssertEqual(500000, _SqlWra_Value(Overlay, "SELECT length(v) FROM t WHERE id=1000"))
		AssertEqual(1, _SqlWra_Value(Source, "SELECT COUNT(*) FROM t WHERE id=1"), "the source sees no change")
		AssertEqual(0, SQLite_CloseChecked(Overlay), "and closes")
		AssertEqual(0, SQLite_IsCopyOnWrite(Overlay) ? 1 : 0, "as an overlay no more")
		Overlay := 0
		Overlay := SQLite_OpenCopyOnWrite(Source, 1, 64)
		CoreCapturedLog(() => AssertFalse(SQLite_Exec(Overlay, "INSERT INTO t VALUES(2000, zeroblob(900000))"),
			"growth above its allowance fails"))
		SQLite_Close(Overlay)
		AssertEqual(0, SQLite_IsCopyOnWrite(Overlay) ? 1 : 0)
		Overlay := 0
	} finally {
		if Overlay
			SQLite_Close(Overlay)
		SQLite_Close(Source)
	}
	AssertEqual(Before, CryptoSha256Bytes(FileRead(Path, "RAW")), "the file never changed")
}
Test("sqlite overlay: a file below one granule", () => CoreScratchFolder(_SqlWra_Overlay.Bind(1)))
Test("sqlite overlay: a file of several granules and a rest", () => CoreScratchFolder(_SqlWra_Overlay.Bind(20)))
