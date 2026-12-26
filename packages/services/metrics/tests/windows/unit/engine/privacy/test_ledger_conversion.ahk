; tests/unit/metrics/engine/privacy/test_ledger_conversion.ahk

; ==============================================================================
; MODULE: Ledger Row Conversion Tests
; DESCRIPTION:
; Which values of a stored row are sealed, which stay as they are and which stop
; the pass, then the marker that says a ledger is sealed: it is never there while
; a row in clear is.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include %A_ScriptDir%/support/metrics/ledger_home.ahk





; ===============================
; ===============================
; ======= 1/ A stored row =======
; ===============================
; ===============================

; A row of any table: Columns and Values are what follows the device.
_KLLV_Row(Table, Columns, Values) {
	return KL_MIG_INSERT_PREFIX . Table . " (device_id, " . Columns . ") VALUES ( 'own' , " . Values . ") `;"
}

; "ok changed" of a conversion.
_KLLV_Status(Result) {
	return Result["ok"] . " " . Result["changed"]
}

_KLLV_Tables(Home) {
	Tables := Map("events_typing", ["text", "events_json"], "events_hotstring", ["trigger", "replacement"], "events_roi", ["meta_json"],
		"events_llm", ["context", "predictions_json", "prediction", "all_predictions_json", "deleted_text"])
	for Table, Columns in Tables {
		for Column in Columns {
			Result := KL_Mig_ConvertStatement(_KLLV_Row(Table, "app, " . Column . ", n", "'App' ,'it''s', 7"), "'own'")
			AssertEqual("1 1", _KLLV_Status(Result), Table . "." . Column)
			AssertTrue(RegExMatch(Result["sql"], "VALUES \( 'own' , 'App' ,'([^']+)', 7\) `;\z", &Found) > 0, Result["sql"])
			AssertEqual("it's", KL_Enc_Decrypt(Found[1]), "the other fields keep their very text")
		}
	}
}
Test("Ledger conversion: each text column is sealed and nothing else moves (ledger-convert)",
	LedgerHome_Run.Bind(_KLLV_Tables))

_KLLV_Untouched(Home) {
	Envelope := KL_SqlStr(KL_Enc_Encrypt("sealed"))
	for Sql in ["COMMIT;", _KLLV_Row("events_typing", "text", "NULL"), _KLLV_Row("events_typing", "text", "12"),
		_KLLV_Row("events_typing", "text", "''"), _KLLV_Row("events_typing", "text", Envelope), _KLLV_Row("events_typing", "app", "'App'"),
		_KLLV_Row("events_shortcut", "text", "'text'"), LedgerHome_Row(1, "theirs", "other")] {
		Result := KL_Mig_ConvertStatement(Sql, "'own'")
		AssertEqual("1 0", _KLLV_Status(Result), Sql)
		AssertEqual(Sql, Result["sql"])
	}
	AssertEqual(0, KLMigration.kept)
}
Test("Ledger conversion: no text, a sealed text and another device's row stay (ledger-convert)",
	LedgerHome_Run.Bind(_KLLV_Untouched))

_KLLV_Refused(Home) {
	Refused(Sql, Message) {
		Result := KL_Mig_ConvertStatement(Sql, "'own'")
		AssertEqual("0 0", _KLLV_Status(Result), Message)
		AssertEqual(Sql, Result["sql"], Message)
	}
	Refused(_KLLV_Row("events_typing", "text", "'a', 1"), "more values than columns")
	Refused(KL_MIG_INSERT_PREFIX . "events_typing (id, text) VALUES (1, 'a');", "no device")
	Refused(_KLLV_Row("events_typing", "text", "upper('a')"), "an expression")
	Refused(_KLLV_Row("events_typing", "text", "'a" . Chr(0) . "'"), "a hole in the file")
	Refused(_KLLV_Row("events_typing", "text", "NULL" . Chr(0)), "a hole after a value")
	_KL_Vault_Lock("test")
	Refused(_KLLV_Row("events_typing", "text", "'a'"), "nothing seals it")
	OpenVault_Attach()
	Former := _KLLV_Row("events_typing", "text", "'" . OpenVault_FormerSeal(1, "former") . "'")
	KL_Enc_SetMachineIdOverride("")
	Refused(Former, "a former text without its key may be read again one day")
}
Test("Ledger conversion: what cannot be converted exactly stops the pass (ledger-convert)",
	LedgerHome_Run.Bind(_KLLV_Refused))

_KLLV_Kept(Home) {
	Former := OpenVault_FormerSeal(1, "former")
	Result := KL_Mig_ConvertStatement(_KLLV_Row("events_typing", "text, events_json", "'" . Former . "', 'mine'"), "'own'")
	AssertTrue(RegExMatch(Result["sql"], "'own' ,\s*'([^']+)',\s*'([^']+)'\)", &Found) > 0, Result["sql"])
	AssertTrue(KL_Vault_IsEnvelope(Found[1]))
	AssertEqual("former mine", KL_Enc_Decrypt(Found[1]) . " " . KL_Enc_Decrypt(Found[2]))
	AssertEqual(0, KLMigration.kept)
	KL_Enc_SetMachineIdOverride("another machine")
	Result := KL_Mig_ConvertStatement(_KLLV_Row("events_typing", "text, events_json", "'" . Former . "', 'mine'"), "'own'")
	AssertEqual("1 1", _KLLV_Status(Result))
	AssertContains(Result["sql"], Former, "a value of another machine stays as it is")
	AssertFalse(InStr(Result["sql"], "'mine'"), "and the one beside it is sealed")
	AssertEqual(1, KLMigration.kept)
}
Test("Ledger conversion: a former text is sealed again, another machine's is kept (ledger-convert)",
	LedgerHome_Run.Bind(_KLLV_Kept))

_KLLV_SealValue(Home) {
	Keep := "stale"
	AssertEqual("typed é", KL_Enc_Decrypt(_KL_Mig_SealValue("typed é", &Keep)))
	AssertFalse(Keep)
	; What was sealed must open again before the clear form is dropped
	KL_VAULT_Known[KL_VAULT_FolderId]["key"] := Buffer(32, 1)
	AssertEqual("", _KL_Mig_SealValue("typed é", &Keep))
	AssertFalse(Keep)
}
Test("Ledger conversion: a seal that does not open again replaces nothing (ledger-convert)",
	LedgerHome_Run.Bind(_KLLV_SealValue))





; ============================
; ============================
; ======= 2/ A new row =======
; ============================
; ============================

_KLLV_Slots(Home) {
	VaultHome_Put(Home.Marker, "sealed")
	Slots := Map("trigger", "abc", "replacement", "", "app", "App")
	KL_Mig_SealSlots(Slots, "events_hotstring")
	AssertEqual("abc||App", KL_Enc_Decrypt(Slots["trigger"]) . "|" . Slots["replacement"] . "|" . Slots["app"])
	AssertTrue(KL_Vault_IsEnvelope(Slots["trigger"]))
	AssertTrue(FileExist(Home.Marker), "a sealed row leaves the marker")
	_KL_Vault_Lock("test")
	Slots := Map("trigger", "", "replacement", 12)
	KL_Mig_SealSlots(Slots, "events_hotstring")
	AssertEqual(12, Slots["replacement"])
	AssertTrue(FileExist(Home.Marker), "so does a row without a text")
	; The first text is in clear and the last one is sealed already: the row is in clear
	OpenVault_Attach()
	Known := KL_Enc_Encrypt("x")
	_KL_Vault_Lock("test")
	Slots := Map("trigger", "abc", "replacement", Known)
	KL_Mig_SealSlots(Slots, "events_hotstring")
	AssertEqual("abc", Slots["trigger"])
	AssertFalse(FileExist(Home.Marker), "nothing says any more that the ledger is sealed")
	KL_Mig_SealSlots(Slots, "events_hotstring")
	DirCreate(Home.Marker)
	Failure := VaultHome_Thrown(() => KL_Mig_SealSlots(Slots, "events_hotstring"))
	AssertContains(Failure.Message, "could not be removed", "a marker that would lie keeps the row in the journal")
}
Test("Ledger rows: a row written in clear removes the marker of a sealed ledger (ledger-new-row)",
	LedgerHome_Run.Bind(_KLLV_Slots))





; =============================
; =============================
; ======= 3/ The marker =======
; =============================
; =============================

_KLLV_Marker(Home) {
	AssertEqual("", KL_Mig_ReadMarker())
	AssertEqual(KL_MIG_VAULT_POSTURE . KL_VAULT_FolderId, _KL_Mig_WantedPosture())
	AssertEqual(Home.Marker, KL_Mig_MarkerPath())
	Posture := "vault:0123456789abcdef"
	for Refused in ["", "on", "vault:", "vault:0123456789abcde", "vault:0123456789abcdef0", "vault:0123456789abcdeg", " " . Posture]
		AssertFalse(KL_Mig_WriteMarker(Refused), "posture " . A_Index)
	AssertFalse(FileExist(Home.Marker))
	AssertEqual(true, KL_Mig_WriteMarker(Posture))
	AssertEqual(Posture, VaultHome_Text(Home.Marker))
	VaultHome_Put(Home.Marker, " " . Posture . " ")
	AssertEqual(Posture, KL_Mig_ReadMarker())
	KLMigration.syncPending := true, KLMigration.paused := true
	AssertFalse(KL_Mig_WriteMarker("vault:0000000000000000"), "a pause writes nothing")
	AssertEqual(Posture, KL_Mig_ReadMarker())
	KLMigration.paused := false
	VaultHome_Block(Home.Marker)
	AssertFalse(KL_Mig_WriteMarker(Posture))
	loop files Keystats.by_device_dir . "*.tmp"
		AssertTrue(false, "an unfinished marker is left: " . A_LoopFileName)
	Keystats.by_device_dir := Home.Root . "\missing\"
	AssertFalse(KL_Mig_WriteMarker(Posture))
	AssertEqual("", KL_Mig_ReadMarker())
	_KL_Vault_Lock("test")
	AssertEqual("", _KL_Mig_WantedPosture())
}
Test("Ledger marker: it names one vault and is written whole or not (ledger-marker)", LedgerHome_Run.Bind(_KLLV_Marker))

_KLLV_MarkerPort(Home) {
	Asked := []
	KLMigration.marker_commit_fn := (Path, Posture) => (Asked.Push(Path, Posture), 5)
	AssertEqual(true, KL_Mig_WriteMarker("vault:0123456789abcdef"))
	AssertEqual(Home.Marker . " vault:0123456789abcdef", Asked[1] . " " . Asked[2])
	Fail(*) {
		throw Error("the disk is gone")
	}
	KLMigration.marker_commit_fn := Fail
	AssertEqual(false, KL_Mig_WriteMarker("vault:0123456789abcdef"))
	AssertEqual(1, JournalHome_Logged(Home, "[ERROR] [Keystats] At-rest migration marker commit threw: the disk is gone"))
}
Test("Ledger marker: a commit that throws is a refusal (ledger-marker)", LedgerHome_Run.Bind(_KLLV_MarkerPort))

_KLLV_NewLedger(Home) {
	Posture := _KL_Mig_WantedPosture()
	AssertTrue(KL_Mig_RecordNewLedgerPosture())
	AssertEqual(Posture, KL_Mig_ReadMarker())
	AssertEqual("", KLMigration.pendingMarker)
	KLMigration.marker_commit_fn := (*) => false
	AssertFalse(KL_Mig_RecordNewLedgerPosture())
	AssertEqual(Posture . " 0 0 0", KLMigration.pendingMarker . " " . KLMigration.pendingMarkerScanned . " "
		. KLMigration.pendingMarkerConverted . " " . KLMigration.pendingMarkerAnnounceSuccess)
	AssertEqual("KL_Mig_RetryMarker -1000", LedgerHome_TakeTimers(Home))
	AssertEqual(1, JournalHome_Logged(Home, "[ERROR] [Keystats] Created data.sql but could not commit its initial posture marker"))
	KLMigration.paused := true
	AssertTrue(KL_Mig_RecordNewLedgerPosture(), "a paused start keeps its new ledger")
	AssertEqual(1, JournalHome_Logged(Home, "[INFO] [Keystats] Created data.sql while paused"))
	KLMigration.paused := false, KLMigration.pendingMarker := ""
	_KL_Vault_Lock("test")
	AssertTrue(KL_Mig_RecordNewLedgerPosture())
	AssertEqual("", KLMigration.pendingMarker, "without a vault there is no posture to record")
}
Test("Ledger marker: a new ledger is recorded at once, or as soon as it can be (ledger-marker)",
	LedgerHome_Run.Bind(_KLLV_NewLedger))
