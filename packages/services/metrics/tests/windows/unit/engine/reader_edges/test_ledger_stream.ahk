; tests/unit/metrics/engine/reader_edges/test_ledger_stream.ahk

; ==============================================================================
; MODULE: Reader Ledger Stream Tests
; DESCRIPTION:
; A ledger read piece by piece into a store: what is run, what waits for the
; next piece, and what a read that cannot be trusted answers and reports.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include %A_ScriptDir%/support/metrics/walker_batch.ahk
#Include %A_ScriptDir%/support/metrics/reader_ledger.ahk
#Include %A_ScriptDir%/support/metrics/stand_ins.ahk





; ===================================
; ===================================
; ======= 1/ Piece by piece =========
; ===================================
; ===================================

_RQL_Shown(Home, Line) => RegExReplace(RegExReplace(Line, "^\[\d+\] "), "^.*\[KLReader\] ", "log: ")

_RQL_Broken(Text, *) {
	throw Error(Text)
}

; Streams a ledger whose reads and runs answer in order; an answer that is a
; function is called. The file stands at 9 and says when it is closed.
_RQL_Stream(Home, Reads, Runs, Extra*) {
	Story := "", ReaderStore_ForgetLines(Home.Lines)
	File := {Pos: 9, Close: (*) => Story .= " closed"}
	Next(List, Name) => List.Length ? ((Item := List.RemoveAt(1)) is Func ? Item() : Item) : _RQL_Broken("no more " . Name)
	Answers := [LoggerLogsDir, () => "", LoggerAppendBoundedDebug, (Path, Line, Bytes) => Story .= " // " . _RQL_Shown(Home, Line),
		FSOpenStrict, (*) => File, KLR_ReadStableLedgerChunk, (Reader, Path, Count) => (Story .= " read" . Count, Next(Reads, "reads")),
		SQLite_ExecReturnCarry, (Db, Sql) => (Story .= " run<" . (StrLen(Sql) > 99 ? StrLen(Sql) : Sql) . ">", Next(Runs, "runs")),
		SQLite_Exec, (Db, Sql) => (Story .= " last<" . (StrLen(Sql) > 99 ? StrLen(Sql) : Sql) . ">", Sql != "bad"),
		SQLite_IsAutocommit, (*) => true, KLR_LedgerContinues, (Path, Consumed) => (Story .= " same" . Consumed["size"], true), Extra*]
	Offset := "-", Snapshot := "-"
	Result := StandIns_Run(Answers, () => KLR_ExecLargeFile(7, "ledger", &Offset, &Snapshot))
	for Line in ReaderLedger_Said(Home.Lines)
		Story .= " // " . _RQL_Shown(Home, Line)
	return StrReplace("<" . Result . "@" . Offset . ">" . Story, "read4194304", "read")
}

_RQL_Read(Text, Size := 9, Written := 1) => Map("ok", true, "text", Text, "snapshot", Map("ok", true, "size", Size, "write_high", Written, "write_low", 0))

_RQL_Pieces(Home) {
	Ran() => Map("ok", true)
	AssertEqual("<1@9> read run<a> read run<ab> read closed", _RQL_Stream(Home, [_RQL_Read("a"), _RQL_Read("b"), _RQL_Read("")], [Map("ok", true, "carry", "a"), Ran()]), "two")
	AssertEqual("<0@0>", _RQL_Stream(Home, [_RQL_Read("a"), _RQL_Read("")], [Ran()], FSOpenStrict, (*) => 0), "no file")
	AssertEqual("<0@0> read closed", _RQL_Stream(Home, [Map("ok", false)], []), "refused")
	AssertEqual("<0@0> read run<a> read // KLR ledger changed between streamed chunks closed", _RQL_Stream(Home, [_RQL_Read("a", 9), _RQL_Read("b", 8), _RQL_Read("")], [Ran(), Ran()]), "smaller")
	AssertEqual("<0@0> read run<a> read // KLR ledger changed between streamed chunks closed", _RQL_Stream(Home, [_RQL_Read("a", 9), _RQL_Read("b", 9, 2), _RQL_Read("")], [Ran(), Ran()]), "rewritten")
	Grown() => [_RQL_Read("a", 9), _RQL_Read("b", 10, 2), _RQL_Read("", 10, 2)]
	AssertEqual("<1@9> read run<a> read same9 run<b> read closed", _RQL_Stream(Home, Grown(), [Ran(), Ran()]), "grown")
	AssertEqual("<0@0> read run<a> read // KLR ledger changed between streamed chunks closed", _RQL_Stream(Home, Grown(), [Ran(), Ran()], KLR_LedgerContinues, (*) => false), "grown over other bytes")
	Bare(Text, Size) => Map("ok", true, "text", Text, "snapshot", Map("size", Size))
	AssertEqual("<0@9> read run<a> read run<b> read closed", _RQL_Stream(Home, [Bare("a", 9), Bare("b", 8), Bare("", 9)], [Ran(), Ran()]), "bare")
	AssertEqual("<0@9> read run<a> read closed", _RQL_Stream(Home, [_RQL_Read("a", 8), _RQL_Read("", 8)], [Ran()]), "short")
	NoSize := Map("ok", true, "text", "", "snapshot", Map("ok", true))
	AssertEqual("<0@0> read", _RQL_Stream(Home, [NoSize], [], FSOpenStrict, (*) => {Pos: 0, Close: (*) => 0}), "no size")
	AssertEqual("<0@0> read run<a> read run<ab> // KLR chunk exec FAILED at pos=9 carry_len=1 err= closed", _RQL_Stream(Home, [_RQL_Read("a"), _RQL_Read("b")], [Map("ok", true, "carry", "a"), Map()]), "fails")
	AssertEqual("<0@0> read run<a> // KLR chunk exec FAILED at pos=9 carry_len=0 err=why closed", _RQL_Stream(Home, [_RQL_Read("a")], [Map("error", "why")]), "fails")
	AssertEqual("<0@0> read // KLR ledger read threw: lost closed // log: Metrics ledger read failed: lost.", _RQL_Stream(Home, [_RQL_Broken.Bind("lost")], []), "throws")
	AssertEqual("<1@9> read run<a> read run<b> read closed // KLR skipped 5 NUL byte(s) // log: Metrics ledger 'ledger' contains 5 NUL byte(s) from an interrupted append; the hole was skipped.", _RQL_Stream(Home, [_RQL_Read("a"), _RQL_Read("b"), _RQL_Read("")], [Map("ok", true, "nul_bytes", 2), Map("ok", true, "nul_bytes", 3)]), "holes")
	AssertEqual("<0@9> read run<a> read closed last<bad> // KLR trailing carry exec FAILED len=3", _RQL_Stream(Home, [_RQL_Read("a"), _RQL_Read("")], [Map("ok", true, "carry", "bad")]), "tail")
	AssertEqual("<0@9> read run<a> read closed // KLR ledger ended mid-transaction // log: Metrics ledger ended inside an open transaction; retaining the last-good projection.", _RQL_Stream(Home, [_RQL_Read("a"), _RQL_Read("")], [Ran()], SQLite_IsAutocommit, (*) => false), "open")
	Long := Format("{:33554432}", "")
	AssertEqual("<1@9> read run<a> read closed last<33554432>", _RQL_Stream(Home, [_RQL_Read("a"), _RQL_Read("")], [Map("ok", true, "carry", Long)]), "long")
	AssertEqual("<0@0> read run<a> // KLR carry exceeded 33554432 chars at pos=9 closed // log: Metrics ledger parsing stalled at byte 9 of 'ledger'; retaining the last-good projection.", _RQL_Stream(Home, [_RQL_Read("a"), _RQL_Read("")], [Map("ok", true, "carry", Long . " ")]), "too long")
}
Test("Reader stream: each piece is run and what is cut short waits for the next (reader-stream-pieces)", ReaderLedger_Build.Bind(_RQL_Pieces))





; ===============================
; ===============================
; ======= 2/ What waits =========
; ===============================
; ===============================

_RQL_Carry(Home) {
	Db := ReaderStore_Open()
	try {
		SQLite_Exec(Db, "CREATE TABLE t(x);")
		Waits(Sql) => _WKB_Text(SQLite_ExecReturnCarry(Db, Sql))
		for Sql, Rest in Map("", "", "a", "a", "(", "(", "-- é", "-- é", "/* a */ /* b */", "", "/* a *//* b", "/* a *//* b", "/* --*/", "", "-- a`n", "",
			"-- a`n-- b", "-- a`n-- b", "INSERT INTO t VALUES('é');INSERT INTO t VAL", "INSERT INTO t VAL", "SELECT 1 UNION SELECT 2;", "")
			AssertEqual("{carry:" . Rest . " error: nul_bytes:0 ok:1}", Waits(Sql), "after " . Sql)
		AssertEqual("é", SQLite_Query(Db, "SELECT x FROM t;")[1]["x"], "what is whole is run")
		Failed := "{carry: error:SQL logic error (rc=1) nul_bytes:0 ok:0 retry:"
		AssertEqual(Failed . "0}", Waits("SELECT nothing;"), "a statement that means nothing")
		AssertEqual(Failed . "1}", Waits("INSERT INTO t SELECT abs(-9223372036854775807-1);"), "one the store refuses")
		AssertEqual("{carry: error:no more rows available (rc=101) nul_bytes:0 ok:0 retry:1}", _WKB_Text(StandIns_Run([SQLite_FinalizeStatement, (*) => 1], () => SQLite_ExecReturnCarry(Db, "SELECT 1;"))), "finalize")
		Said := ""
		for Line in ReaderLedger_Said(Home.Lines)
			Said .= " // " . _RQL_Shown(Home, Line)
		AssertEqual(" // log: Metrics SQL prepare failed (rc=1): SQL logic error (rc=1) // log: Metrics SQL step failed (rc=1): SQL logic error (rc=1)"
			. " // log: Metrics SQL finalize failed (rc=1): no more rows available (rc=101)", Said, "each refusal is reported")
	} finally SQLite_Close(Db)
	; A parser that answers a statement, then Second: what it says it read past.
	Parse(Second) {
		Calls := 0
		Prepare(This, Name, Types*) {
			if InStr(Name, "step")
				return SQLiteConst.DONE
			if ++Calls > 3
				throw Error("asked again")
			if Calls = 1
				NumPut("Ptr", 8, Types[8]), NumPut("Ptr", Types[4] + 2, Types[10])
			else if Second != ""
				NumPut("Ptr", Second.Statement, Types[8]), NumPut("Ptr", Types[4] + Second.Past, Types[10])
			return 0
		}
		ReaderStore_ForgetLines(Home.Lines)
		try Result := _WKB_Text(StandIns_Run([SQLite_FinalizeStatement, (*) => 0, DllCall, {call: Prepare}], () => SQLite_ExecReturnCarry(1, "a;b;")))
		catch Error as Failure
			Result := Failure.Message
		for Line in ReaderLedger_Said(Home.Lines)
			Result .= " // " . _RQL_Shown(Home, Line)
		return Result
	}
	AssertEqual("{carry: error: nul_bytes:0 ok:1}", Parse(""), "parser silent")
	AssertEqual("{carry: error: nul_bytes:0 ok:1}", Parse({Statement: 0, Past: 0}), "parser still")
	AssertEqual("{carry: error:no parser progress nul_bytes:0 ok:0}", Parse({Statement: 8, Past: 0}), "parser stuck")
}
Test("Reader stream: only what a statement still misses is carried (reader-stream-carry)", ReaderLedger_Build.Bind(_RQL_Carry))

; Reads what waits after Sql, whose code the parser answers with Code.
; @returns {String} The bytes asked for, then the text that waits.
_RQL_Asked(Sql, Code) {
	Asked := ""
	Prepare(This, Name, Types*) => InStr(Name, "complete") ? 0 : Code
	Waiting := StandIns_Run([DllCall, {call: Prepare}, StrGet, (Source, Length, Encoding) => (Asked .= Length . " " . Encoding, "what waits --")],
		() => SQLite_ExecReturnCarry(1, Sql))
	return Asked . " / " . Waiting["carry"]
}

_RQL_Bounds() {
	AssertEqual("4 UTF-8 / what waits --", _RQL_Asked("a é", SQLiteConst.ERROR), "a statement cut short")
	AssertEqual("5 UTF-8 / what waits --", _RQL_Asked("-- é", SQLiteConst.OK), "a comment cut short")
}
Test("Reader stream: what waits is read up to its last byte, never past it (reader-stream-bounds)", _RQL_Bounds)
