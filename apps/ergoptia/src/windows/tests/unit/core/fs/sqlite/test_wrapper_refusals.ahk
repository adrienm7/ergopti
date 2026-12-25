; tests/unit/core/fs/sqlite/test_wrapper_refusals.ahk

; ==============================================================================
; MODULE: SQLite Wrapper Refusals
; DESCRIPTION:
; Each call to the SQLite library fails in turn, over a stand-in of it
; (sqlite_refusals_body.ahk): the answer says so, the log names the code, and no
; database, statement, backup or library reference stays open.
; ==============================================================================

#Requires AutoHotkey v2.0
#Include %A_LineFile%\..\..\..\..\..\support\core\report_child.ahk

; One line of the report: the answer, the calls that matter, what is left open, the log.
_SqlRef_Line(Answer, Calls := "", Left := "", Log := "", Naps := 0) {
	return Answer . " |" . Calls . " | left=" . Left . " faults= naps=" . Naps . " |" . (Log == "" ? "" : " E[sqlite3] " . Log)
}
_SqlRef_Expect(Rows) {
	Report := TestReportOfChild("fixtures\core\fs\sqlite_refusals_body.ahk")
	for Row in Rows {
		Label := Row.RemoveAt(1)
		AssertEqual(_SqlRef_Line(Row*), Report.Get(Label, "(no such line)"), Label)
	}
}





; ==============================
; ==============================
; ======= 1/ The library =======
; ==============================
; ==============================

_SqlRef_Module() {
	Load := " load:a.dll", Kept := "SQLite module cleanup failed; its reference remains owned.", Text := "raised ValueError SQLite module path must be a nonempty string."
	Unread := "raised Error SQLite module version validation failed."
	_SqlRef_Expect([["module", "3.é", Load, "library"], ["module LoadLibraryW1", "raised OSError 126", Load],
		["module GetProcAddress1", "raised OSError 126", Load], ["module sqlite3_libversion1", Unread, Load],
		["module raise sqlite3_libversion1", "raised Error broken", Load],
		["module fresh", "//0/0/0"], ["module kept", "3.é3.é3.é", Load, "library"], ["module path ", Text], ["module path 5", Text],
		["module moved", "raised Error SQLite module path cannot change after initialization begins."],
		["module busy", "raised Error SQLite module initialization cannot reenter."],
		["module freed", "1"], ["module not freed FreeLibrary1", "raised OSError 126", , "library"],
		["module debt", Unread . " Cleanup failed: " . Kept], ["module odd failure", Kept],
		["module not loaded", "raised Error SQLite module load failed."]])
}
Test("sqlite refusals: a library that cannot be used is given back and named (sqlite-refusals)", _SqlRef_Module)

_SqlRef_Handles() {
	Bound := "raised ValueError A private disk database needs a positive page cache bound in KiB."
	_SqlRef_Expect([["open", "handle", " open:dé/6/0", "database"], ["open read-only", "handle", " open:d/1/0", "database"],
		["open sqlite3_open_v21", "0", " open:d/6/0 close_v2"], ["open without a handle", "0", " open:d/6/0"],
		["close nothing", ""], ["close", "", " close_v2"],
		["checked close of nothing", "raised ValueError A checked SQLite close requires its owned connection."],
		["error of nothing", "raised ValueError A database error code requires an open handle."],
		["error text", "refusé (rc=787)"], ["yield", "0", , , , 1],
		["private disk", "handle", " open:/6/0 sql:PRAGMA cache_size=-64;", "database"],
		["private disk one", "handle", " open:/6/0 sql:PRAGMA cache_size=-1;", "database"],
		["private disk sqlite3_open_v21", "0", " open:/6/0 close_v2"],
		["private disk sqlite3_prepare_v21", "0", " open:/6/0 sql:PRAGMA cache_size=-64; close_v2", , "sqlite3_prepare_v2 failed (rc=1): refusé (rc=787)"],
		["private disk of Integer", Bound], ["private disk of String", Bound]])
}
Test("sqlite refusals: a database that does not open leaves no handle (sqlite-refusals)", _SqlRef_Handles)





; =================================
; =================================
; ======= 2/ The statements =======
; =================================
; =================================

_SqlRef_Scripts() {
	Both := " sql:a;é; sql:é;", One := " sql:a;", On := " progress:1/1/0 sql:a; progress:0/0/0", Stuck := "sqlite3_prepare_v2 made no forward progress."
	Named := (Name, Code) => "sqlite3_" . Name . " failed (rc=" . Code . "): refusé (rc=787)"
	_SqlRef_Expect([["script", "1", Both], ["script sqlite3_prepare_v21", "0", " sql:a;é;", , Named("prepare_v2", 1)],
		["script sqlite3_prepare_v22", "0", Both, , Named("prepare_v2", 1)], ["script sqlite3_step1", "0", " sql:a;é;", , Named("step", 19)],
		["script sqlite3_finalize1", "0", " sql:a;é;", , Named("finalize", 10)], ["script raise sqlite3_step1", "raised Error broken", " sql:a;é;"],
		["script yielding", "1", On], ["script yielding raise sqlite3_step1", "raised Error broken", On],
		["script of nothing", "0"], ["script empty", "1"], ["script with rows", "1", One], ["script comment", "1", " sql:--;a; sql:a;"],
		["script stuck null", "0", One, , Stuck], ["script stuck same", "0", One, , Stuck]])
}
Test("sqlite refusals: a script stops at the refused statement, closed and named (sqlite-refusals)", _SqlRef_Scripts)

_SqlRef_Reads() {
	Load := " load:vendor\sqlite3.dll", Whole := Load . " sql:é", Text := Load . " sql:a", On := Load . " progress:1/1/0 sql:a progress:0/0/0"
	Missing := "raised OSError 126Missing SQLite procedure: sqlite3_"
	_SqlRef_Expect([["query", "rows 2", Whole], ["stream", "2", Whole],
		["query LoadLibraryW1", "raised OSError 126", Load], ["stream LoadLibraryW1", "raised OSError 126", Load],
		["query GetProcAddress1", Missing . "step", Load], ["stream GetProcAddress1", Missing . "step", Load],
		["query GetProcAddress6", Missing . "column_bytes", Load], ["stream GetProcAddress6", Missing . "column_bytes", Load],
		["query sqlite3_prepare_v21", "raised Error SQLite query prepare failed (rc=1).", Whole], ["stream sqlite3_prepare_v21", "-1", Whole],
		["query sqlite3_step2", "raised Error SQLite query step failed (rc=19).", Whole], ["stream sqlite3_step2", "-1", Whole],
		["query raise sqlite3_step1", "raised Error broken", Whole], ["stream raise sqlite3_step1", "raised Error broken", Whole],
		["query FreeLibrary1", "raised OSError 126", Whole, "library"], ["stream FreeLibrary1", "raised OSError 126", Whole, "library"],
		["query yielding", "rows 1", On], ["query yielding raise sqlite3_step1", "raised Error broken", On],
		["query of nothing", "rows 0"], ["stream of nothing", "-1"], ["stream to nobody", "-1"],
		["query comment", "rows 0", Load . " sql:--"], ["stream comment", "-1", Load . " sql:--"],
		["stream yielding 0", "5", Text], ["stream yielding 1", "5", Text, , , 5], ["stream yielding 2", "5", Text, , , 2],
		["stream refused", "-1", Text], ["stream refused to a map", "-11unknownunknownno", Text]])
}
Test("sqlite refusals: a read that fails gives no rows and closes what it opened (sqlite-refusals)", _SqlRef_Reads)





; =============================
; =============================
; ======= 3/ The copies =======
; =============================
; =============================

_SqlRef_Copies() {
	Init := " init:main/main", Pages := Init . " pages:-1", Memory := " open::memory:/6/0", Failed := "Database page copy failed: "
	_SqlRef_Expect([["copy", "1", Pages], ["copy sqlite3_backup_init1", "0", Init], ["copy sqlite3_backup_step1", "0", Pages],
		["copy sqlite3_backup_finish1", "0", Pages], ["copy raise sqlite3_backup_step1", "0", Init, , Failed . "broken"],
		["copy raise sqlite3_backup_finish1", "0", Pages, , Failed . "broken"], ["copy 1", "0"], ["copy 2", "0"],
		["copy cleanup", "0", Init, "backup", Failed . "no E[sqlite3] Database page copy could not finish its failed backup: no"],
		["clone", "handle", Memory . Pages, "database"], ["clone sqlite3_open_v21", "0", Memory . " close_v2"],
		["clone sqlite3_backup_init1", "0", Memory . Init . " close_v2"],
		["clone raise sqlite3_backup_step1", "0", Memory . Init . " close_v2", , Failed . "broken"],
		["clone raise sqlite3_open_v21", "0", , , "Private database clone failed: broken"], ["clone of nothing", "0"],
		["clone close raised", "0", , , Failed . "no E[sqlite3] Private database clone could not close its failed candidate: no"]])
}
Test("sqlite refusals: a copy that fails is finished, and its candidate closed (sqlite-refusals)", _SqlRef_Copies)

; The codes a reader tells a damaged file by, as the library itself describes them.
_SqlRef_Codes() {
	SQLite_EnsureModule()
	for Row in [[SQLiteConst.CORRUPT, "database disk image is malformed"], [SQLiteConst.NOTADB, "file is not a database"]]
		AssertEqual(Row[2], StrGet(DllCall(SQLiteConst.DLL . "\sqlite3_errstr", "Int", Row[1], "Ptr"), "UTF-8"))
}
Test("sqlite refusals: a damaged file is told by the library's own codes (sqlite-refusals)", _SqlRef_Codes)
