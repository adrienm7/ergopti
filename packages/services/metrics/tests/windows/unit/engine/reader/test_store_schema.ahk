; tests/unit/metrics/engine/reader/test_store_schema.ahk

; ==============================================================================
; MODULE: Reader Store Schema Tests
; DESCRIPTION:
; How a store gets the shared schema, what is said when a part of it is missing
; or refused, and how an older store gains the column of the local time offset.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include %A_ScriptDir%/support/metrics/walker_batch.ahk
#Include %A_ScriptDir%/support/metrics/reader_ledger.ahk





; =============================
; =============================
; ======= 1/ The schema =======
; =============================
; =============================

; Runs a body with a copy of the shared schema folder it may change.
_KSS_WithSchema(Body, Home) {
	global _SharedDir
	Saved := _SharedDir, Folder := Home.Root . "metrics\data\db"
	DirCreate(Folder)
	loop files Saved . "\metrics\data\db\*.sql"
		FileCopy(A_LoopFileFullPath, Folder . "\")
	try {
		_SharedDir := RTrim(Home.Root, "\")
		Body.Call(Home, Folder . "\")
	} finally _SharedDir := Saved
}

_KSS_Load() {
	Db := ReaderStore_Open()
	try return KLR_LoadSchema(Db) . " " . KLRCache.schema_refusal
	finally SQLite_Close(Db)
}

_KSS_Parts(Home, Folder) {
	; The reader answers the full path, which spells a short folder (RUNNER~1) in full.
	FullPath := ""
	loop files Folder . "schema.sql"
		FullPath := A_LoopFileFullPath
	AssertEqual(FullPath, KLR_ResolveSchemaPath())
	KLRCache.schema_refusal := "an old one"
	AssertEqual("1  0", _KSS_Load() . " " . Home.Lines.Length, "a loaded schema clears the last refusal")
	for File, Name in Map("schema.sql", "Schema", "media_schema.sql", "Semantic media schema", "purge_schema.sql", "Metrics purge schema") {
		Text := FileRead(Folder . File, "UTF-8")
		Guard := FSOpenExclusiveGuard(Folder . File)
		ReaderStore_ForgetLines(Home.Lines)
		try AssertEqual("0 " . File . " is unreadable", _KSS_Load())
		finally FSCloseExclusiveGuard(Guard)
		AssertEqual(1, Home.Lines.Length)
		AssertContains(Home.Lines[1], "[ERROR] [KLReader] " . Name . " read failed: ")
		FileDelete(Folder . File)
		AssertEqual("0 " . File . (File = "schema.sql" ? " is missing" : " is unreadable"), _KSS_Load())
		FileAppend("CREATE TABLE broken(", Folder . File, "UTF-8-RAW")
		AssertEqual("0 " . File . " was refused by SQLite", _KSS_Load())
		FileDelete(Folder . File), FileAppend(Text, Folder . File, "UTF-8-RAW")
	}
	FileDelete(Folder . "schema.sql")
	AssertEqual(Folder . "schema.sql", KLR_ResolveSchemaPath(), "a missing file is still named")
}
Test("Reader schema: each missing or refused part is named (schema-parts)", ReaderHome_Run.Bind(_KSS_WithSchema.Bind(_KSS_Parts)))

_KSS_Refusal() {
	Saved := KLRCache.schema_refusal
	try {
		AssertEqual("0 why", _KLR_RefuseSchema("why") . " " . KLRCache.schema_refusal)
	} finally KLRCache.schema_refusal := Saved
}
Test("Reader schema: a refusal keeps its reason (schema-refusal)", _KSS_Refusal)





; ===================================
; ===================================
; ======= 2/ The local offset =======
; ===================================
; ===================================

_KSS_Offset(Db, Lines) {
	Shape := KLR_UtcOffsetShape()
	AssertEqual("events_app_switch events_av events_clipboard events_ergo events_hotstring events_llm events_mouse events_network events_roi events_session"
		. " events_shortcut events_system events_typing events_window_switch events_window_topo", _KSS_Sorted(Shape["tables"]))
	AssertEqual("INTEGER CHECK (utc_offset_min IS NULL OR (typeof(utc_offset_min) = 'integer' AND utc_offset_min BETWEEN -1499 AND 1499))", Shape["definition"])
	AssertEqual("[]", _WKB_Text(KLR_UtcOffsetMissing(Db)))
	AssertEqual("[]", _WKB_Text(KLR_UtcOffsetStatements([], "CREATE TRIGGER IF NOT EXISTS a")))
	AssertEqual("[ALTER TABLE t ADD COLUMN utc_offset_min " . Shape["definition"] . "; ALTER TABLE u ADD COLUMN utc_offset_min " . Shape["definition"]
		. "; DROP TRIGGER IF EXISTS a; DROP TRIGGER IF EXISTS b;]",
		_WKB_Text(KLR_UtcOffsetStatements(["t", "u"], "CREATE TRIGGER IF NOT EXISTS a X; CREATE TRIGGER IF NOT EXISTS b Y; CREATE TRIGGER c")))
	AssertEqual("1 0", KLR_EnsureUtcOffsetColumn(Db, "") . " " . Lines.Length, "a store that has it is left alone")
}
_KSS_Sorted(Names) {
	Text := ""
	for Name in Names
		Text .= Name . "`n"
	return StrReplace(RTrim(Sort(Text), "`n"), "`n", " ")
}
Test("Reader schema: every raw table carries the local offset (schema-offset)", ReaderStore_Run.Bind(_KSS_Offset))

global _KSS_OLD := "CREATE TABLE events_typing(ts);CREATE TABLE events_llm(ts);CREATE TABLE events_av(ts,utc_offset_min);CREATE TABLE other(ts);INSERT INTO events_typing VALUES('x');"
	. "CREATE TRIGGER old AFTER INSERT ON events_typing BEGIN SELECT 1; END;"

_KSS_OlderStore(Home) {
	Db := ReaderStore_Open()
	try {
		SQLite_Exec(Db, _KSS_OLD)
		AssertEqual("[events_llm events_typing]", _WKB_Text(KLR_UtcOffsetMissing(Db)))
		AssertEqual("0 the utc_offset_min migration could not be planned", KLR_EnsureUtcOffsetColumn(Db, Map()) . " " . KLRCache.schema_refusal)
		AssertContains(Home.Lines[1], "[ERROR] [KLReader] Metrics utc_offset_min migration could not be planned: ")
		AssertEqual(1, KLR_EnsureUtcOffsetColumn(Db, "CREATE TRIGGER IF NOT EXISTS old"))
		AssertContains(Home.Lines[2], "[INFO] [KLReader] Metrics image gained utc_offset_min on 2 raw table(s); purge triggers renewed.")
		AssertEqual("0 x  0", KLR_UtcOffsetMissing(Db).Length . " " . ReaderLedger_Read(Db, "SELECT ts,utc_offset_min FROM events_typing;") . " "
			. ReaderLedger_Read(Db, "SELECT COUNT(*) FROM sqlite_master WHERE type='trigger';"))
	} finally SQLite_Close(Db)
	Path := Home.Root . "old.sqlite"
	ReaderHome_Alter(Path, _KSS_OLD)
	Db := SQLite_Open(Path, SQLiteConst.OPEN_RO)
	try {
		AssertEqual("0 the utc_offset_min migration was refused by SQLite 1", KLR_EnsureUtcOffsetColumn(Db, "") . " " . KLRCache.schema_refusal . " " . SQLite_IsAutocommit(Db))
		AssertContains(Home.Lines[Home.Lines.Length], "[ERROR] [KLReader] Metrics utc_offset_min migration was refused by SQLite: ")
	} finally SQLite_Close(Db)
}
Test("Reader schema: an older store gains the local offset, its rows kept (schema-older-store)", ReaderHome_Run.Bind(_KSS_OlderStore))





; ============================
; ============================
; ======= 3/ The state =======
; ============================
; ============================

_KSS_Reset(Home) {
	AssertTrue(KLR_LoadSchema(KLRCache.db := ReaderStore_Open()))
	for Field in ["last_sizes", "ledger_snapshots", "pending_snapshots", "saved_sizes"]
		KLRCache.%Field% := Map("a", 1)
	for Field in ["disposable", "readonly", "saved_at", "defer_saves", "deferred_save", "unread"]
		KLRCache.%Field% := 1
	KLR_ResetCache()
	State := ""
	for Field in ["db", "last_sizes", "ledger_snapshots", "pending_snapshots", "disposable", "readonly", "saved_at", "saved_sizes", "defer_saves", "deferred_save", "unread"]
		State .= _WKB_Text(KLRCache.%Field%) . ","
	AssertEqual("0,{},{},{},0,0,,{},0,0,0,", State)
}
Test("Reader state: a reset forgets everything it held (reader-reset)", ReaderHome_Run.Bind(_KSS_Reset))

_KSS_Diagnostics(Home) {
	global _LOGGER_DEBUG_ENABLED
	AssertEqual(1, KLR_PrefetchDebug(Home.Log, "a line"))
	AssertTrue(RegExMatch(FileRead(Home.Log, "UTF-8"), "^\[\d{14}\] a line\r\n$"))
	AssertEqual(0, KLR_PrefetchDebug(Home.Log, "a line longer than its bound", 10))
	_LOGGER_DEBUG_ENABLED := false
	AssertEqual(0, KLR_PrefetchDebug(Home.Log, "unseen"))
	AssertEqual("a line", ReaderHome_Said(Home))
}
Test("Reader state: its diagnostics are dated and off by default (reader-diagnostics)", ReaderHome_Run.Bind(_KSS_Diagnostics))
