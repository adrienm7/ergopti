; tests/unit/metrics/engine/privacy/test_ledger_statements.ahk

; ==============================================================================
; MODULE: Ledger Statement Parser Tests
; DESCRIPTION:
; Where a statement, a literal, a parenthesis and a field end, at each boundary:
; an unfinished form always answers "not yet" or a refusal, never a wrong cut.
; ==============================================================================

#Requires AutoHotkey v2.0





; ============================
; ============================
; ======= 1/ Positions =======
; ============================
; ============================

; That a parser function answers each [arguments..., expected].
_KLLS_AssertEach(Parser, Rows) {
	for Row in Rows {
		Arguments := Row.Clone(), Expected := Arguments.Pop()
		AssertEqual(Expected, Parser.Call(Arguments*), Parser.Name . " of <" . Row[1] . ">")
	}
}

_KLLS_StatementEnd() {
	_KLLS_AssertEach(_KL_Mig_StatementEnd, [["", 0], ["a", 0], [";", 1], ["ab;c;", 3], ["';';", 4], ["'it'';';", 8],
		["'open;", 0], ["a-b;", 4], ["a/b;", 4], ["a*/b;", 5], ["a/-b;", 5], ["a-*b;", 5],
		 ["-- c;`nx;", 8], ["--`n;", 4], ["-- c;", 0], ["/* `; ' */;", 10],
		["/**/;", 5], ["/*/;", 0], ["/* `;", 0], ["-", 0], ["/", 0], ["'a' -- '`n 'b;' `;", 16]])
}
Test("Ledger statements: one ends at its own semicolon, or not yet (ledger-statement-end)", _KLLS_StatementEnd)

_KLLS_LiteralEnd() {
	_KLLS_AssertEach(_KL_Mig_LiteralEnd, [["'a'", 1, 4], ["''", 1, 3], ["'a''b'", 1, 7], ["'a'''", 1, 6], ["'a", 1, 0], ["'a''", 1, 0],
		["'", 1, 0], ["x'a' 'b'", 2, 5], ["'a'''''b'c'", 1, 8]])
}
Test("Ledger statements: a doubled quote does not end a literal (ledger-literal-end)", _KLLS_LiteralEnd)

_KLLS_StatementStart() {
	_KLLS_AssertEach(_KL_Mig_StatementStart, [["", 1], ["X", 1], [" `t`r`nX", 5], [Chr(0) . "X", 2], ["-- c`nX", 6], ["--X", 4],
		["-X", 1], ["/X", 1], ["/* *x **/Y", 10], ["/* X", 5], ["/**/ -- a`n/* b */ X", 19]])
	AssertTrue(_KL_Mig_TailIsTrivia("-- c"))
	AssertFalse(_KL_Mig_TailIsTrivia("-- c`nX"))
	AssertFalse(_KL_Mig_TailIsTrivia("X"))
}
Test("Ledger statements: comments and blanks come before the first word (ledger-statement-start)", _KLLS_StatementStart)

_KLLS_MatchingParen() {
	_KLLS_AssertEach(_KL_Mig_MatchingParen, [["()", 1, 2], ["(a)", 1, 3], ["(a(b)c)d)", 1, 7], ["(')')", 1, 5], ["(''')')", 1, 7], ["(a", 1, 0],
		["('a", 1, 0], ["((a)", 1, 0], ["x (a) (b)", 3, 5], ["x (a) (b)", 7, 9]])
}
Test("Ledger statements: a parenthesis inside a text closes nothing (ledger-parenthesis)", _KLLS_MatchingParen)





; =========================
; =========================
; ======= 2/ Fields =======
; =========================
; =========================

_KLLS_SplitTuple() {
	for Row in [["", [""]], ["1", ["1"]], ["1, 'a'", ["1", " 'a'"]], ["1,,2", ["1", "", "2"]], [",", ["", ""]],
		["f(1,(2,3)),4", ["f(1,(2,3))", "4"]], ["'a,b','c'',d'", ["'a,b'", "'c'',d'"]], ["1,'open, x", ["1", "'open, x"]]] {
		Fields := _KL_Mig_SplitTuple(Row[1])
		AssertEqual(Row[2].Length, Fields.Length, Row[1])
		for Expected in Row[2]
			AssertEqual(Expected, Fields[A_Index], Row[1])
	}
}
Test("Ledger statements: only a comma between two fields separates them (ledger-fields)", _KLLS_SplitTuple)

_KLLS_IndexOf() {
	AssertEqual(1, _KL_Mig_IndexOf(["id", "text"], "id"))
	AssertEqual(2, _KL_Mig_IndexOf(["id", " text "], "text"))
	AssertEqual(0, _KL_Mig_IndexOf(["id", "text_json"], "text"))
	AssertEqual(0, _KL_Mig_IndexOf([], "text"))
}
Test("Ledger statements: a column is found by its whole name (ledger-fields)", _KLLS_IndexOf)

_KLLS_Unquote() {
	for Text in ["", "a", "it's", "''", "'", Chr(0), Chr(13), "a" . Chr(13) . "`nb", Chr(0) . Chr(13) . "'" . Chr(0), "a" . Chr(0),
		"'||char(0)||'", "é世"]
		AssertTrue(FSSameText(Text, _KL_Mig_Unquote(SQLite_Q(Text))), "text " . A_Index . " comes back whole")
	for Refused in ["", "a", "a'b'", "'a", "'a''", "'", "'a'b", "'a' ", "'a'||'b'", "'a'||x'00'", "'a'||char(0)||", "'a'||char(0)||b",
		"'a'||CHAR(0)||'b'", "'a'||char(1)||'b'", "'a" . Chr(13) . "'", "'a" . Chr(0) . "'", 12, Map()] {
		Threw := false
		try _KL_Mig_Unquote(Refused)
		catch ValueError
			Threw := true
		AssertTrue(Threw, "expression " . A_Index . " is not a text the ledger writes")
	}
}
Test("Ledger statements: a text is decoded exactly, or refused (ledger-unquote)", _KLLS_Unquote)

_KLLS_ParseRow() {
	Head := KL_MIG_INSERT_PREFIX . "events_typing "
	Comment := "-- (x) VALUES (1)`n"
	Sql := Comment . Head . "(device_id, text)`n VALUES ('a', 'b)');"
	Row := _KL_Mig_ParseRow(Sql)
	AssertEqual("events_typing", Row.table)
	AssertEqual("2 device_id text", Row.columns.Length . " " . Row.columns[1] . " " . Row.columns[2])
	AssertEqual("2 'a' 'b)'", Row.fields.Length . " " . Row.fields[1] . Row.fields[2])
	AssertEqual("('a', 'b)')", SubStr(Sql, Row.valuesOpen, Row.valuesClose - Row.valuesOpen + 1))
	for Other in ["COMMIT;", "", KL_MIG_INSERT_PREFIX . "events_shortcut (a) VALUES (1);", "x" . Head . "(a) VALUES (1);",
		"insert or ignore into events_typing (a) VALUES (1);", KL_MIG_INSERT_PREFIX . "events_typing(a) VALUES (1);"]
		AssertEqual(0, _KL_Mig_ParseRow(Other), "statement " . A_Index . " holds no text of ours")
	for Broken in ["", "(a", "(a) (1)", "(a) VALUES", "(a) VALUES (1", "(a, b) VALUES (1);", "(a) VALUES (1, 2);"]
		AssertEqual(-1, _KL_Mig_ParseRow(Head . Broken), "row " . A_Index . " is not understood")
	for Table in ["events_typing", "events_hotstring", "events_roi", "events_llm"]
		AssertEqual(Table, _KL_Mig_ParseRow(KL_MIG_INSERT_PREFIX . Table . " (a) VALUES (1);").table)
}
Test("Ledger statements: a row is read whole, passed over or refused (ledger-row)", _KLLS_ParseRow)
