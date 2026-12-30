; tests/support/metrics/reader_ledger.ahk

; ==============================================================================
; MODULE: Reader Ledger Fixture
; DESCRIPTION:
; Writes the text of a device's ledger batch by batch, puts raw events straight
; into a store, and runs a rebuild body whose seams and clock are put back.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include reader_store.ahk

; One batch as the writer appends it: its header, a transaction and its COMMIT.
ReaderLedger_Batch(Day, Statements*) {
	Text := "`n-- === ingest batch " . Day . " 10:00:00.000 ===`nBEGIN TRANSACTION;`n"
	for Statement in Statements
		Text .= Statement . "`n"
	return Text . "COMMIT;`n"
}

; The keystrokes of Text, each after the same delay, as the stored JSON.
ReaderLedger_Keys(Text, Delay := 100) {
	Json := ""
	for Character in StrSplit(Text)
		Json .= (A_Index > 1 ? "," : "") . '["' . Character . '",' . Delay . ',{"kc":65,"sk":30}]'
	return "[" . Json . "]"
}

; The columns of a typing event, as column, value pairs.
ReaderLedger_TypingFields(Device, Id, Day, App, Json, Extra*) {
	return ["device_id", Device, "id", Id, "ts", Day . " 09:37:00.000", "date", Day, "app", App, "is_fullscreen", 0, "in_meeting", 0,
		"mouse_clicks", 0, "mouse_scrolls", 0, "mouse_distance_px", 0, "text", "x", "events_json", Json, Extra*]
}

; One typing event of the device "pc", as a ledger statement.
ReaderLedger_Typing(Id, Day, App, Text, Extra*) {
	return ReaderLedger_Insert("events_typing", ReaderLedger_TypingFields("pc", Id, Day, App, ReaderLedger_Keys(Text), Extra*)*)
}

ReaderLedger_Insert(Table, Fields*) {
	Columns := "", Values := ""
	loop Fields.Length // 2 {
		Value := Fields[A_Index * 2]
		Columns .= (A_Index > 1 ? ", " : "") . Fields[A_Index * 2 - 1]
		Values .= (A_Index > 1 ? ", " : "") . (Value is Number ? Value : SQLite_Q(Value))
	}
	return "INSERT OR IGNORE INTO " . Table . " (" . Columns . ") VALUES (" . Values . ");"
}

; Puts a typing event straight into a store.
ReaderLedger_PutTyping(Db, Device, Id, Day, App, Json, Extra*) {
	ReaderStore_Put(Db, "events_typing", ReaderLedger_TypingFields(Device, Id, Day, App, Json, Extra*)*)
}

; Registers a device of an operating system: darwin, windows or linux.
ReaderLedger_Device(Db, Device, Os) {
	ReaderStore_Put(Db, "devices", "device_id", Device, "name", Device, "os", Os, "host_signature", "x", "created_at", "x", "updated_at", "x")
}

; Every value of a query's rows, "a b|c d" in column-name order.
ReaderLedger_Read(Db, Sql) {
	Text := ""
	for Row in SQLite_Query(Db, Sql) {
		Text .= A_Index > 1 ? "|" : ""
		for , Value in Row
			Text .= (A_Index > 1 ? " " : "") . Value
	}
	return Text
}

; Runs a body over a metrics folder with the rebuild's seams free to change. Its
; clock stands still at 1000 unless the body moves it.
; @param Body {Func} Called with a Home as ReaderHome_Run gives it.
ReaderLedger_Rebuild(Body) {
	Names := ["min_ledger_bytes", "chunk_bytes", "round_interval_ms", "checkpoint_interval_ms", "stop_after_rounds", "observer", "index_observer", "now_fn"]
	Saved := []
	for Name in Names
		Saved.Push(KLRRebuild.%Name%)
	Context := KLW.ctx, Batch := KLW.batch
	try {
		KLRRebuild.observer := 0, KLRRebuild.index_observer := 0, KLRRebuild.stop_after_rounds := 0
		KLRRebuild.now_fn := () => 1000
		ReaderHome_Run(Body)
	} finally {
		for Index, Name in Names
			KLRRebuild.%Name% := Saved[Index]
		KLW.ctx := Context, KLW.batch := Batch
	}
}

; The reader's own lines among the logged ones, SQLite's left out.
ReaderLedger_Said(Lines) {
	Said := []
	for Line in Lines
		if InStr(Line, "[KLReader]", true)
			Said.Push(Line)
	return Said
}

; What a call is refused with, "Type: message", "" when it answered.
ReaderLedger_Refusal(Callback) {
	try Callback()
	catch Error as Err
		return Type(Err) . ": " . Err.Message
	return ""
}

; Runs a body over a metrics folder that also holds the reader's own diagnostic
; file, with the live walker empty and the rebuild's seams free to change.
ReaderLedger_Build(Body) {
	ReaderLedger_Rebuild(_ReaderLedger_WithLogs.Bind(Body))
}

_ReaderLedger_WithLogs(Body, Home) {
	global _LogsDir
	Set := IsSet(_LogsDir), Saved := Set ? _LogsDir : ""
	try {
		_LogsDir := Home.Root, Home.Log := Home.Root . "prefetch.log"
		KLW.ctx := Map(), KLW_ResetBatch()
		Body.Call(Home)
	} finally _LogsDir := Set ? Saved : unset
}
