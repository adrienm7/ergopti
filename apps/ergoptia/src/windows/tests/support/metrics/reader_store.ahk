; tests/support/metrics/reader_store.ahk

; ==============================================================================
; MODULE: Reader Store Fixture
; DESCRIPTION:
; A private in-memory store with the shared schema, filled row by row, and a
; metrics folder on disk whose ledgers and cached image a test owns. The reader's
; state, the app in front, the log sink and the folder are put back afterwards.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include ../filesystem_write_lock.ahk





; ====================================
; ====================================
; ======= 1/ A store in memory =======
; ====================================
; ====================================

; An empty in-memory database; the SQLite module stays loaded for its lifetime.
ReaderStore_Open() {
	static Module := 0
	if !Module
		Module := DllCall("kernel32\LoadLibraryW", "WStr", SQLiteConst.DLL, "Ptr")
	Db := SQLite_Open(":memory:")
	AssertTrue(Module != 0 && Db != 0, "the fixture opens a database")
	return Db
}

; Runs a body over an empty store with the shared schema and no app in front.
; @param Body {Func} Called with the store and an Array of the lines logged.
ReaderStore_Run(Body) {
	global _LOGGER_TEST_SINK, _LOGGER_ERROR_ENABLED
	Saved := {App: KLHook.prev_app, Entered: KLHook.app_entered_at, Tick: KLHook.last_tick, Session: KLWatch.is_session_active,
		Authorized: KLWatch.last_authorized_tick, Snapshot: KLRForegroundProjection.worker_snapshot,
		Partial: [KLRPartialRead.active, KLRPartialRead.refused], Sink: _LOGGER_TEST_SINK, Errors: _LOGGER_ERROR_ENABLED}
	Lines := []
	Db := ReaderStore_Open()
	try {
		KLHook.prev_app := "", KLRForegroundProjection.worker_snapshot := 0
		KLRPartialRead.active := false, KLRPartialRead.refused := []
		AssertTrue(KLR_LoadSchema(Db), "the store takes the shared schema")
		_LOGGER_ERROR_ENABLED := true
		ReaderStore_ForgetLines(Lines)
		LoggerSetTestSink((Line) => Lines.Push(Line))
		Body.Call(Db, Lines)
	} finally {
		LoggerSetTestSink(Saved.Sink)
		_LOGGER_ERROR_ENABLED := Saved.Errors
		KLHook.prev_app := Saved.App, KLHook.app_entered_at := Saved.Entered, KLHook.last_tick := Saved.Tick
		KLWatch.is_session_active := Saved.Session, KLWatch.last_authorized_tick := Saved.Authorized
		KLRForegroundProjection.worker_snapshot := Saved.Snapshot
		KLRPartialRead.active := Saved.Partial[1], KLRPartialRead.refused := Saved.Partial[2]
		SQLite_Close(Db)
	}
}

; Starts the logged lines again, so a line said before is logged anew.
ReaderStore_ForgetLines(Lines) {
	global _LOGGER_DEDUP_KEY
	Lines.Length := 0
	_LOGGER_DEDUP_KEY := ""
}

; Stores one row, given as column, value pairs; "" is stored as an empty text.
ReaderStore_Put(Db, Table, Fields*) {
	Columns := "", Values := ""
	loop Fields.Length // 2 {
		Value := Fields[A_Index * 2]
		Columns .= (A_Index > 1 ? "," : "") . Fields[A_Index * 2 - 1]
		Values .= (A_Index > 1 ? "," : "") . (Value is Number ? Value : SQLite_Q(Value))
	}
	AssertTrue(SQLite_Exec(Db, "INSERT INTO " . Table . " (" . Columns . ") VALUES (" . Values . ");"), "the store takes a row of " . Table)
}





; ===================================
; ===================================
; ======= 2/ A metrics folder =======
; ===================================
; ===================================

; Runs a body over an empty metrics folder and an empty reader state.
; @param Body {Func} Called with a Home: Root {String, separator included}, Log
;   {String}, the reader's diagnostic file, and Lines {Array}, the logger's.
ReaderHome_Run(Body) {
	global _LOGGER_TEST_SINK, _LOGGER_DEBUG_ENABLED, _LOGGER_ERROR_ENABLED, _LOGGER_WARN_ENABLED, _LOGGER_INFO_ENABLED
	Saved := [_LOGGER_TEST_SINK, _LOGGER_DEBUG_ENABLED, _LOGGER_ERROR_ENABLED, _LOGGER_WARN_ENABLED, _LOGGER_INFO_ENABLED]
	Home := {Root: _FSWL_Path() . "-reader\", Lines: []}
	Home.Log := Home.Root . "reader.log"
	DirCreate(Home.Root . "by_device")
	KLR_ResetCache()
	try {
		_LOGGER_DEBUG_ENABLED := _LOGGER_ERROR_ENABLED := _LOGGER_WARN_ENABLED := _LOGGER_INFO_ENABLED := true
		ReaderStore_ForgetLines(Home.Lines)
		LoggerSetTestSink((Line) => Home.Lines.Push(Line))
		Body.Call(Home)
	} finally {
		LoggerSetTestSink(Saved[1])
		_LOGGER_DEBUG_ENABLED := Saved[2], _LOGGER_ERROR_ENABLED := Saved[3]
		_LOGGER_WARN_ENABLED := Saved[4], _LOGGER_INFO_ENABLED := Saved[5]
		KLR_ResetCache()
		DirDelete(RTrim(Home.Root, "\"), true)
	}
}

; Writes a device's ledger and returns its path.
ReaderHome_Ledger(Home, Device, Text := "-- ledger`n") {
	Path := Home.Root . "by_device\" . Device . "\data.sql"
	DirCreate(Home.Root . "by_device\" . Device)
	FileAppend(Text, Path, "UTF-8-RAW")
	return Path
}

; What a snapshot said of a ledger when it held only its first Size bytes.
ReaderHome_Shorter(Path, Size) {
	Bytes := FileRead(Path, "RAW m" . Size)
	return Map("write_low", 1, "size", Size, "tail", CryptoSha256Bytes(Bytes))
}

; What the reader consumed of every ledger: sizes and snapshots, both by path.
ReaderHome_Consumed(Home) {
	Consumed := {Sizes: Map(), Snapshots: Map()}
	for Path in KLR_ListLedgerPaths(Home.Root) {
		Snapshot := KLR_LedgerSnapshot(Path)
		Consumed.Sizes[Path] := Snapshot["size"], Consumed.Snapshots[Path] := Snapshot
	}
	return Consumed
}

; Publishes an image whose one app day holds Chars typed characters; Sql, when
; given, runs on the published file, as another version would have left it.
; @returns {String} The image's path.
ReaderHome_Image(Home, Chars := 3, Sql := "") {
	Consumed := ReaderHome_Consumed(Home)
	Db := ReaderStore_Open()
	try {
		AssertTrue(KLR_LoadSchema(Db))
		ReaderStore_Put(Db, "agg_app_day", "device_id", "pc", "date", "2026-03-04", "app", "a.exe", "chars", Chars)
		AssertEqual(1, KLR_CacheSave(Db, Consumed.Sizes, Home.Root, "", Consumed.Snapshots), "the fixture publishes an image")
	} finally SQLite_Close(Db)
	if Sql != ""
		ReaderHome_Alter(KLR_CachePath(Home.Root), Sql)
	return KLR_CachePath(Home.Root)
}

ReaderHome_Alter(Path, Sql) {
	Db := SQLite_Open(Path)
	try AssertTrue(SQLite_Exec(Db, Sql), "the fixture changes its image")
	finally SQLite_Close(Db)
}

; The typed characters an open image holds.
ReaderHome_Chars(Db) => SQLite_Query(Db, "SELECT SUM(chars) AS n FROM agg_app_day;")[1]["n"]

; A path of the folder as the diagnostic lines below spell it.
ReaderHome_Name(Home, Path) => StrReplace(Path, Home.Root, "<home>\")

; The reader's diagnostic lines since the last call, without their times and with
; the folder's path, which the log shortens on some machines, as <home>.
ReaderHome_Said(Home) {
	if !FileExist(Home.Log)
		return ""
	Folder := "[^ ]*\Q" . SubStr(Home.Root, InStr(Home.Root, "\", , -2) + 1) . "\E"
	Text := ""
	loop parse FileRead(Home.Log, "UTF-8"), "`n", "`r"
		if A_LoopField != ""
			Text .= (Text = "" ? "" : "|") . RegExReplace(RegExReplace(A_LoopField, "^\[\d+\] "), "\d+ms", "Nms")
	FileDelete(Home.Log)
	return RegExReplace(Text, Folder, "<home>\")
}
