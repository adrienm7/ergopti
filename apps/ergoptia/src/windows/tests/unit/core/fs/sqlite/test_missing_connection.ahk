; tests/unit/core/fs/sqlite/test_missing_connection.ahk

; ==============================================================================
; MODULE: Missing SQLite Connection
; DESCRIPTION:
; Every entry of the SQLite wrapper answers a missing connection itself, so that no
; null pointer reaches the library.
; ==============================================================================

#Requires AutoHotkey v2.0


_SqlMc_Answers() {
	AssertThrows(() => SQLite_CloseChecked(0), "a checked close needs its connection")
	AssertThrows(() => SQLite_LastErrorCode(0), "an error code needs its connection")
	AssertEqual(false, SQLite_IsAutocommit(0))
	AssertEqual("", SQLite_LastError(0))
	AssertEqual(false, SQLite_Exec(0, ""), "an empty script still needs a connection")
	AssertEqual(0, SQLite_Query(0, "SELECT 1").Length)
}
Test("SQLite: a missing connection is answered without the library", _SqlMc_Answers)
