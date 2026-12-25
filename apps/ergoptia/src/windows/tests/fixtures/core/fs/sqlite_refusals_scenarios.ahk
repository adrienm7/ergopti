; tests/fixtures/core/fs/sqlite_refusals_scenarios.ahk

; ==============================================================================
; MODULE: SQLite Wrapper Scenarios
; DESCRIPTION:
; What sqlite_refusals_body.ahk tries over its stand-in, one line each. Included by
; that script only.
; ==============================================================================

#Requires AutoHotkey v2.0

; The library of the process, before anything opened it.
Native := SQLiteModuleNative, Owner := SQLiteModuleOwner()
for Step in ["", "LoadLibraryW1", "GetProcAddress1", "sqlite3_libversion1", "raise sqlite3_libversion1", "FreeLibrary1"]
	FSQ_Tell("module", () => SQLiteModuleOwner().Ensure("a.dll"), Step)
FSQ_Tell("module fresh", () => Owner.Version . "/" . Owner.Path . "/" . Owner.Module . "/" . Owner.PendingModule . "/" . Owner.Busy)
FSQ_Tell("module kept", () => Owner.Ensure("a.dll") . Owner.Ensure("a.dll") . Owner.Version)
for Path in ["", 5]
	FSQ_Tell("module path " . Path, Owner.Ensure.Bind(Owner, Path))
FSQ_Tell("module moved", () => Owner.Ensure("b.dll"))
Owner.Busy := true
FSQ_Tell("module busy", () => Owner.Ensure("a.dll"))
FSQ_Tell("module freed", () => Native.Free(FSQ.Give("library")))
FSQ_Tell("module not freed", () => Native.Free(FSQ.Give("library")), "FreeLibrary1")
; A library that answers without a version and cannot be given back.
FSQ_Tell("module debt", () => SQLiteModuleOwner({ Load: (*) => 7, Resolve: (*) => 8, Version: (*) => "", Free: (*) => false }).Ensure("a.dll"))
FSQ_Tell("module not loaded", () => SQLiteModuleOwner({ Load: (*) => 0 }).Ensure("a.dll"))
FSQ_Tell("module odd failure", () => FSQ_OddFailure())
FSQ_OddFailure() {
	Thrower(*) {
		throw "text"
	}
	try SQLiteModuleOwner({ Load: (*) => 7, Resolve: Thrower, Version: 0, Free: (*) => false }).Ensure("a.dll")
	catch Any as Thrown
		return (Thrown is Error) ? Thrown.Message : "only " . Thrown
}

SQLite_EnsureModule()
FSQ_Tell("open", () => SQLite_Open("dé"))
FSQ_Tell("open read-only", () => SQLite_Open("d", 1))
FSQ_Tell("open", () => SQLite_Open("d"), "sqlite3_open_v21")
FSQ.Reset("sqlite3_open_v21"), FSQ.NoPointer := "open"
FSQ_Told("open without a handle", () => SQLite_Open("d"))
FSQ_Tell("close nothing", () => SQLite_Close(0))
FSQ_Tell("close", () => SQLite_Close(FSQ.Give("database")))
FSQ_Tell("checked close of nothing", () => SQLite_CloseChecked(0))
FSQ_Tell("error of nothing", () => SQLite_LastErrorCode(0))
FSQ_Tell("error text", () => SQLite_LastError(5) . SQLite_LastError(0))
FSQ_Tell("yield", () => _SQLite_ProgressYield(0))

for Step in ["", "sqlite3_open_v21", "sqlite3_prepare_v21"]
	FSQ_Tell("private disk", () => SQLite_OpenPrivateDisk(64), Step)
FSQ_Tell("private disk one", () => SQLite_OpenPrivateDisk(1))
for Size in [0, "8"]
	FSQ_Tell("private disk of " . Type(Size), SQLite_OpenPrivateDisk.Bind(Size))

for Step in ["", "sqlite3_prepare_v21", "sqlite3_prepare_v22", "sqlite3_step1", "sqlite3_finalize1", "raise sqlite3_step1"]
	FSQ_Tell("script", () => SQLite_Exec(5, "a;é;"), Step)
FSQ_Tell("script yielding", () => SQLite_Exec(5, "a;", 1))
FSQ_Tell("script yielding", () => SQLite_Exec(5, "a;", 1), "raise sqlite3_step1")
FSQ_Tell("script of nothing", () => SQLite_Exec(0, "a;"))
FSQ_Tell("script empty", () => SQLite_Exec(5, ""))
FSQ_Tell("script with rows", () => SQLite_Exec(5, "a;"), , 3)
FSQ.Reset(), FSQ.NoPointer := "prepare"
FSQ_Told("script comment", () => SQLite_Exec(5, "--;a;"))
for Stuck in ["null", "same"] {
	FSQ.Reset(), FSQ.Stuck := Stuck
	FSQ_Told("script stuck " . Stuck, () => SQLite_Exec(5, "a;"))
}

for Step in ["", "LoadLibraryW1", "GetProcAddress1", "GetProcAddress6", "sqlite3_prepare_v21", "sqlite3_step2", "raise sqlite3_step1", "FreeLibrary1"] {
	FSQ_Tell("query", () => SQLite_Query(5, "é"), Step, 2)
	FSQ_Tell("stream", () => SQLite_EachRow(5, "é", (Row) => true), Step, 2)
}
FSQ_Tell("query yielding", () => SQLite_Query(5, "a", 1), , 1)
FSQ_Tell("query yielding", () => SQLite_Query(5, "a", 1), "raise sqlite3_step1")
FSQ_Tell("query of nothing", () => SQLite_Query(0, "a"))
FSQ_Tell("stream of nothing", () => SQLite_EachRow(0, "a", (Row) => true))
FSQ_Tell("stream to nobody", () => SQLite_EachRow(5, "a", 0))
FSQ.Reset(, 2), FSQ.NoPointer := "prepare"
FSQ_Told("query comment", () => SQLite_Query(5, "--"))
FSQ.Trace := ""
FSQ_Told("stream comment", () => SQLite_EachRow(5, "--", (Row) => true))
for Every in [0, 1, 2]
	FSQ_Tell("stream yielding " . Every, SQLite_EachRow.Bind(5, "a", (Row) => true, Every), , 5)
FSQ_Tell("stream refused", () => SQLite_EachRow(5, "a", FSQ_Refuse), , 5)
Failure := Map()
FSQ_Tell("stream refused to a map", () => SQLite_EachRow(5, "a", FSQ_Refuse, 0, Failure) . Failure["row_index"] . Failure["row_id"] . Failure["timestamp"] . Failure["error"].Message, , 5)
FSQ_Refuse(Row) {
	throw Error("no")
}

for Step in ["", "sqlite3_backup_init1", "sqlite3_backup_step1", "sqlite3_backup_finish1", "raise sqlite3_backup_step1", "raise sqlite3_backup_finish1"]
	FSQ_Tell("copy", () => SQLite_BackupInto(5, 6), Step)
for Pair in [[0, 6], [5, 0]]
	FSQ_Tell("copy " . A_Index, SQLite_BackupInto.Bind(Pair*))
FSQ_Tell("copy cleanup", () => SQLite_BackupInto(5, 6, (Stage) => Stage == "backup_step" || Stage == "cleanup_finish" ? FSQ_Refuse(0) : 0))
for Step in ["", "sqlite3_open_v21", "sqlite3_backup_init1", "raise sqlite3_backup_step1", "raise sqlite3_open_v21"]
	FSQ_Tell("clone", () => SQLite_CloneMemory(5), Step)
FSQ_Tell("clone of nothing", () => SQLite_CloneMemory(0))
FSQ_Tell("clone not closed", () => SQLite_CloneInto(5, _SQLite_OpenMemory), "sqlite3_backup_init1")
FSQ_Tell("clone close raised", () => SQLite_CloneInto(5, () => 5, (*) => FSQ_Refuse(0), (*) => FSQ_Refuse(0)))
ExitApp(0)
