; tests/unit/metrics/engine/privacy/test_released_files_update.ahk

; ==============================================================================
; MODULE: Update Of Released Metrics Files (Windows)
; DESCRIPTION:
; Seals copies of the ledger that the released 1.2.0 wrote
; (_shared/tests/corpus/keystats/released_files): never encrypted, encrypted from
; the start, and stopped inside its own conversion, with the stage it left. The
; process is stopped after every step, then reads the journal rows 1.2.0 had not
; stored yet. Uses the fixtures of test_text_migration.ahk.
; ==============================================================================

#Requires AutoHotkey v2.0

global _KLRel_Folder := A_ScriptDir . "\..\..\_shared\tests\corpus\keystats\released_files\"
global KLREL_DEVICE := "00000000-0000-4000-8000-00000000000a"
; More processes than one update can need.
global KLREL_MOST_STARTS := 120

; Lays the files of one state out in the throwaway metrics folder.
_KLRel_LayOut(State, Content) {
	Source := _KLRel_Folder . "windows\" . State . "\"
	Keystats.device_id := KLREL_DEVICE
	Keystats._device_id_lit := KL_SqlStr(KLREL_DEVICE)
	KL_Enc_SetMachineIdOverride(Content["machine_id"])
	FileCopy(Source . "ledger.sql", Keystats.data_sql_path, true)
	FileCopy(Source . "posture.txt", KL_Mig_MarkerPath(), true)
	if FileExist(Source . "stage.sql")
		FileCopy(Source . "stage.sql", Keystats.data_sql_path . KL_MIG_STAGING_SUFFIX, true)
	Keystats.today_log_path := _KLMigDir . "\today.log"
	Keystats.state_json_path := _KLMigDir . "\state.json"
	FileCopy(Source . "journal.txt", Keystats.today_log_path, true)
	FileCopy(Source . "state.txt", Keystats.state_json_path, true)
	Stored := KL_JsonDecode(FileRead(Keystats.state_json_path, "UTF-8"))
	Keystats.today_log_offset := Stored["today_log_offset"]
	; The day of the files is today: a rollover is not what this checks
	Keystats.today_log_date := KL_Today()
	Keystats.next_event_id := Stored["next_event_id"]
	Keystats._pending_entries := []
	Keystats._ingest_drained_mark := ""
	Keystats._today_fh := unset
	Keystats._today_fh_date := ""
}

; Checks the first Count texts of the ledger through a real SQLite database.
_KLRel_Check(Content, Count, Where) {
	Db := _WJFM_OpenMemory()
	try {
		AssertTrue(KLR_LoadSchema(Db))
		AssertTrue(SQLite_Exec(Db, FileRead(Keystats.data_sql_path, "UTF-8")), Where . ": the ledger is valid SQL")
		Typing := SQLite_Query(Db, "SELECT text, events_json FROM events_typing ORDER BY id;")
		Hot := SQLite_Query(Db, "SELECT trigger, replacement FROM events_hotstring ORDER BY id;")
		Llm := SQLite_Query(Db, "SELECT context, prediction, deleted_text, predictions_json FROM events_llm ORDER BY id;")
	} finally SQLite_Close(Db)
	for Rows in [Typing, Hot, Llm]
		AssertEqual(Count, Rows.Length, Where . ": no row is lost or repeated")
	loop Count {
		Text := Content["texts"][A_Index], Label := Where . ", text " . A_Index, Row := A_Index
		AssertEqual(Text, KL_Enc_Decrypt(Typing[Row]["text"]), Label)
		AssertEqual(Text, KL_JsonDecode(KL_Enc_Decrypt(Typing[Row]["events_json"]))[1][1], Label)
		AssertEqual(Text, KL_Enc_Decrypt(Hot[Row]["trigger"]), Label)
		AssertEqual(Text . "!", KL_Enc_Decrypt(Hot[Row]["replacement"]), Label)
		for Field in ["context", "prediction", "deleted_text"]
			AssertEqual(Text, KL_Enc_Decrypt(Llm[Row][Field]), Label . ", " . Field)
		AssertEqual(Text, KL_JsonDecode(KL_Enc_Decrypt(Llm[Row]["predictions_json"]))[1], Label)
	}
}

; No text and no former value is readable in the ledger.
_KLRel_CheckSealed(Content, Count, Where) {
	Ledger := FileRead(Keystats.data_sql_path, "UTF-8")
	loop Count {
		RegExMatch(Content["texts"][A_Index], "[^`n']+$", &Part)
		AssertTrue(!InStr(Ledger, Part[0], true), Where . ": text " . A_Index . " is left in clear")
	}
	AssertTrue(!InStr(Ledger, "'" . KL_ENC_MARKER . KL_ENC_SEPARATOR), Where . ": no former value is left")
}

; The keys typed, whose JSON no other family holds, are readable in no file.
_KLRel_CheckNoKeysInClear(Content, Where) {
	loop files, _KLMigDir . "\*", "FR" {
		Bytes := FileRead(A_LoopFileFullPath, "UTF-8")
		for Index, Text in Content["texts"] {
			RegExMatch(Text, "^[^`n'" . Chr(34) . "]+", &Part)
			AssertTrue(!InStr(Bytes, "[[" . Chr(34) . Part[0], true),
				Where . ": typed text " . Index . " is in clear in " . A_LoopFileName)
		}
	}
}

; Stops the process after 1, 2, 3... slices until the ledger is replaced.
_KLRel_Seal(Content, Original, Where) {
	Starts := 0
	loop {
		Starts += 1
		AssertTrue(Starts <= KLREL_MOST_STARTS, Where . ": the update never ends")
		AssertTrue(KL_Mig_SyncToPosture(), Where . ": the start finds a ledger to seal")
		; The slices below are the only ones: a timer's own could end the pass between two
		SetTimer(KL_Mig_Tick, 0)
		Running := true
		loop Starts
			if !(Running := KL_Mig_Slice())
				break
		if !Running
			break
		; A clean stop records its place; a killed process only loses its handles
		if Mod(Starts, 2)
			KL_Mig_Cancel()
		else
			_KL_Mig_Release()
		AssertTrue(FileRead(Keystats.data_sql_path, "UTF-8") == Original,
			Where . ": data.sql is untouched before the move, stop " . Starts)
		; What was sealed never goes back in clear, not even in a stage
		if (Where = "v1")
			_KLRel_CheckNoKeysInClear(Content, Where . ", stop " . Starts)
	}
	AssertTrue(Starts > 5, Where . ": the update is cut into steps")
	AssertEqual("vault:" . KL_VAULT_FolderId, KL_Mig_ReadMarker())
	AssertFalse(KL_Mig_SyncToPosture(), Where . ": a sealed ledger is not rewritten again")
}

_KLRel_Update(State) {
	Names := ["today_log_path", "today_log_offset", "today_log_date", "state_json_path", "_today_fh",
		"_today_fh_date", "_pending_entries", "_ingest_drained_mark", "next_event_id", "_shutting_down"]
	Saved := Map(), Windows := KLWV.windows
	for Name in Names
		if Keystats.HasOwnProp(Name)
			Saved[Name] := Keystats.%Name%
	try {
		Keystats._shutting_down := false
		KLWV.windows := Map()
		_KLMig_WithVault(_KLRel_UpdateBody.Bind(State))
	} finally {
		if Keystats.HasOwnProp("_today_fh") && IsObject(Keystats._today_fh)
			try Keystats._today_fh.Close()
		for Name in Names {
			if Saved.Has(Name)
				Keystats.%Name% := Saved[Name]
			else if Keystats.HasOwnProp(Name)
				Keystats.DeleteProp(Name)
		}
		KLWV.windows := Windows
		for File in ["today.log", "state.json"]
			try FileDelete(_KLMigDir . "\" . File)
	}
}
_KLRel_UpdateBody(State) {
	global KL_MIG_STATEMENTS_PER_SLICE
	Content := KL_JsonDecode(FileRead(_KLRel_Folder . "content.json", "UTF-8"))
	Count := Content["texts"].Length
	_KLRel_LayOut(State, Content)
	AssertTrue(KL_Vault_Create(&Reason) != "", Reason)
	Slice := KL_MIG_STATEMENTS_PER_SLICE
	try {
		KL_MIG_STATEMENTS_PER_SLICE := 1
		_KLRel_Seal(Content, FileRead(Keystats.data_sql_path, "UTF-8"), State)
	} finally KL_MIG_STATEMENTS_PER_SLICE := Slice
	_KLRel_Check(Content, Count - 1, State)
	_KLRel_CheckSealed(Content, Count - 1, State)
	Ingested := KL_IngestOnce(true, true)
	AssertTrue(Ingested["ok"], State . ": the journal is read: " . Ingested.Get("reason", ""))
	_KLRel_Check(Content, Count, State . ", after the journal")
	_KLRel_CheckSealed(Content, Count, State . ", after the journal")
}
for _KLRelState in ["clear", "v1", "mixed"]
	Test("KL_Mig released: the files of 1.2.0 are sealed through a stop after every step: " . _KLRelState . " (vault-released)",
		_KLRel_Update.Bind(_KLRelState))
