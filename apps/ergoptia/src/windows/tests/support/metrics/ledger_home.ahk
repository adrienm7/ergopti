; tests/support/metrics/ledger_home.ahk

; ==============================================================================
; MODULE: Ledger Home Fixture
; DESCRIPTION:
; Runs a test body over a data.sql of its own, on the computer of vault_home.ahk
; with an open vault, and a migration that remembers nothing. Timers are recorded
; instead of armed. Every field of the migration and of the keystats it reads is
; put back afterwards.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include vault_home.ahk
#Include open_vault.ahk

; @param Body {Func} Called with the Home of VaultHome_Run, and Ledger, Stage,
;   Point and Marker {String}, Timers {Array} of "name period".
LedgerHome_Run(Body) {
	VaultHome_Run(_LedgerHome_Body.Bind(Body))
}

_LedgerHome_Body(Body, Home) {
	global KL_MIG_STATEMENTS_PER_SLICE, KL_MIG_CHECKPOINT_BYTES, KL_MIG_READ_CHUNK_CHARS
	Slice := KL_MIG_STATEMENTS_PER_SLICE, Bytes := KL_MIG_CHECKPOINT_BYTES, Chunk := KL_MIG_READ_CHUNK_CHARS
	Fields := Map(), Names := ["device_id", "_device_id_lit", "data_sql_path", "next_event_id"]
	for Name in KLMigration.OwnProps()
		if KLMigration.GetOwnPropDesc(Name).HasOwnProp("Value") && Name != "Prototype" && Name != "__Init"
			Fields[Name] := KLMigration.%Name%
	Saved := Map()
	for Name in Names
		Saved[Name] := Keystats.%Name%
	try {
		_LedgerHome_Open(Home)
		Body.Call(Home)
	} finally {
		Suspend(false)
		_LedgerHome_Close()
		for Name, Value in Fields
			KLMigration.%Name% := Value
		for Name, Value in Saved
			Keystats.%Name% := Value
		KL_MIG_STATEMENTS_PER_SLICE := Slice, KL_MIG_CHECKPOINT_BYTES := Bytes, KL_MIG_READ_CHUNK_CHARS := Chunk
	}
}

_LedgerHome_Open(Home) {
	DirCreate(Keystats.by_device_dir)
	Home.Ledger := Keystats.by_device_dir . "data.sql"
	Home.Stage := Home.Ledger . KL_MIG_STAGING_SUFFIX, Home.Point := Home.Ledger . KL_MIG_CHECKPOINT_SUFFIX
	Home.Marker := Keystats.by_device_dir . KL_MIG_MARKER_FILE
	Home.Timers := []
	Keystats.initialized := true
	Keystats.device_id := "own", Keystats._device_id_lit := "'own'"
	Keystats.data_sql_path := Home.Ledger, Keystats.next_event_id := 1
	for Name in ["check", "commitPending", "scanned", "converted", "kept", "stageBytesWritten", "stageTailBytes",
		"sourceBytesDone", "checkpointBytes", "pendingMarkerScanned", "pendingMarkerConverted", "marker_commit_fn",
		"success_fn", "flush_fn", "size_fn"]
		KLMigration.%Name% := 0
	for Name in ["posture", "sourcePath", "stagePath", "readFh", "writeFh", "buffer", "pendingMarker"]
		KLMigration.%Name% := ""
	for Name in ["active", "inSlice", "eof", "paused", "syncPending", "pendingMarkerAnnounceSuccess"]
		KLMigration.%Name% := false
	KLMigration.timer_fn := (Callback, Period) => (Home.Timers.Push(Callback.Name . " " . Period), true)
	OpenVault_Attach()
}

; Closes what a failed test left open, so that the folder can be removed.
_LedgerHome_Close() {
	for Name in ["readFh", "writeFh", "check"]
		if IsObject(KLMigration.%Name%)
			KLMigration.%Name%.Close()
}

; A row of the typed table as the ledger holds one, with a clear text.
LedgerHome_Row(Id, Text, Device := "own", App := "Editor") {
	return KL_MIG_INSERT_PREFIX . "events_typing (device_id, id, app, text, events_json) VALUES ('" . Device . "', " . Id
		. ", '" . App . "', " . KL_SqlStr(Text) . ", NULL);"
}

; Writes a ledger of one row per text and returns its content.
LedgerHome_Write(Home, Texts*) {
	Content := "-- ledger`n"
	for Text in Texts
		Content .= LedgerHome_Row(A_Index, Text) . "`n"
	VaultHome_Put(Home.Ledger, Content)
	return Content
}

; The text of the row with this id, opened when it is sealed.
LedgerHome_Text(Sql, Id) {
	if !RegExMatch(Sql, "VALUES \('own', " . Id . ", '\w+',\s*'([^']*)'", &Found)
		throw Error("The ledger has no row " . Id . ".")
	return KL_Enc_Decrypt(Found[1])
}

; Runs the pass in flight to its end.
LedgerHome_Drain() {
	loop 200
		if !KL_Mig_Slice()
			return
	throw Error("The pass does not end.")
}

; Whether a timer was armed as "name period"; forgets what was recorded.
LedgerHome_TakeTimers(Home) {
	Text := ""
	for Timer in Home.Timers
		Text .= (Text == "" ? "" : ", ") . Timer
	Home.Timers.Length := 0
	return Text
}
