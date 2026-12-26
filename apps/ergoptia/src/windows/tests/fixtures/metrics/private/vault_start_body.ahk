; tests/fixtures/metrics/private/vault_start_body.ahk

; ==============================================================================
; MODULE: Vault Start Child
; DESCRIPTION:
; What a new process holds of the vault, the cipher, the migration and the trigger
; savings before any of them is asked: nothing read, nothing noted, nothing under way.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include ../child_harness.ahk
#Include ../../../../core/logger/engine/tick_count.ahk
RegRead(Key, Name) => Called("registry", Key, Name)
SQLite_Q(Text) => "'" . Text . "'"
#Include ../../../../metrics/engine/privacy/vault.ahk
#Include ../../../../metrics/engine/privacy/text_cipher.ahk
#Include ../../../../metrics/engine/privacy/text_migration_sql.ahk
#Include ../../../../metrics/engine/privacy/text_migration_check.ahk
#Include ../../../../metrics/engine/privacy/text_migration.ahk
#Include ../../../../metrics/engine/privacy/vault_keeper.ahk
#Include ../../../../metrics/engine/privacy/roi_prune.ahk
#Include ../../../../metrics/engine/privacy/trigger_roi.ahk

; The values of these fields of Owner, one space between two.
Fields(Owner, Names*) {
	Text := ""
	for Name in Names
		Text .= (A_Index > 1 ? " " : "") . Child_Spell(Owner.%Name%)
	return Text
}

Case_Vault() {
	Same(", , , , , , , , 0", KL_VAULT_State . ", " . KL_VAULT_LockedReason . ", " . KL_VAULT_FolderKey . ", " . KL_VAULT_FolderId . ", "
		. KL_VAULT_FilePath . ", " . KL_VAULT_DeviceKeyPath . ", " . KL_VAULT_CopyPath . ", " . KL_VAULT_NotedPath . ", " . KL_VAULT_Known.Count)
	Same("0  0 0 0", Fields(KLVaultKeeper, "next_attempt", "refused", "noted", "reminded") . " " . KLVaultKeeper.ports.Count)
	Same(" 0", KL_Vault_KnownIds() . " " . KL_Vault_IsInitialized())
}

; What the rows of a former version need to be opened must never change.
Case_FormerKey() {
	Same("ergopti-enc-v1 : 600000 6572676f7074692d6d65747269637331 32 16", KL_ENC_MARKER . " " . KL_ENC_SEPARATOR . " "
		. KL_ENC_KDF_ITERATIONS . " " . KL_ENC_KDF_SALT_HEX . " " . KL_ENC_KEY_BYTES . " " . KL_ENC_IV_BYTES)
	Same(" 0  0", KL_ENC_KeyBuffer . " " . KL_ENC_DerivationFailed . " " . KL_ENC_MachineIdOverride . " " . KL_ENC_MachineIdOverrideActive)
}

Case_Machine() {
	Child.answers["registry"] := "id"
	Same("id", _KL_Enc_MachineId())
	Same("registry HKLM\SOFTWARE\Microsoft\Cryptography MachineGuid", Calls())
	Child.answers["registry"] := (*) => ThrowIt()
	Same("", _KL_Enc_MachineId(), "a computer without an id has no key")
}

ThrowIt() {
	throw Error("no access")
}

Case_Migration() {
	Same("0 0 0 0 0", Fields(KLMigration, "active", "inSlice", "eof", "paused", "syncPending"))
	Same("      ", Fields(KLMigration, "posture", "sourcePath", "stagePath", "readFh", "writeFh", "buffer", "pendingMarker"))
	Same("0 0 0 0 0 0 0 0 0", Fields(KLMigration, "stageBytesWritten", "stageTailBytes", "check", "scanned", "converted", "kept",
		"sourceBytesDone", "checkpointBytes", "commitPending"))
	Same("0 0 0", Fields(KLMigration, "pendingMarkerScanned", "pendingMarkerConverted", "pendingMarkerAnnounceSuccess"))
	Same("0 0 0 0 0", Fields(KLMigration, "timer_fn", "marker_commit_fn", "success_fn", "flush_fn", "size_fn"))
	Same("vault: .migrating.state .migrating encrypt_migrated.txt", KL_MIG_VAULT_POSTURE . " " . KL_MIG_CHECKPOINT_SUFFIX . " "
		. KL_MIG_STAGING_SUFFIX . " " . KL_MIG_MARKER_FILE)
	Same("200 25 1000 65536 3000 30000", KL_MIG_STATEMENTS_PER_SLICE . " " . KL_MIG_SLICE_INTERVAL_MS . " " . KL_MIG_MARKER_RETRY_MS . " "
		. KL_MIG_READ_CHUNK_CHARS . " " . KL_MIG_BOOT_DELAY_MS . " " . KL_MIG_POSTURE_RETRY_MS)
	Text := ""
	for Table, Columns in KL_MIG_TABLES {
		Text .= Table . ":"
		for Column in Columns
			Text .= Column . " "
	}
	Same("events_hotstring:trigger replacement events_llm:context predictions_json prediction all_predictions_json deleted_text "
		. "events_roi:meta_json events_typing:text events_json ", Text)
}

Case_Savings() {
	Same("0 0 0 0  0 0 0 0", Fields(KLRoi, "session_saved_chars", "session_fired_count", "total_saved_snapshot", "word_counts_generation",
		"current_word", "word_context", "word_overflowed") . " " . KLRoi.word_counts.Count . " " . KLRoi.trigger_last_use.Count)
	Same("4 5 500 250 64 10 3600000 30", Fields(KLRoiConst, "MIN_WORD_LEN", "REPEAT_THRESHOLD", "MAX_TRACKED_WORDS", "PRUNE_TARGET_WORDS",
		"MAX_INPROGRESS_WORD_LEN", "ROI_SNAPSHOT_EVERY", "HALFLIFE_CHECK_MS", "HALFLIFE_WARN_DAYS"))
}

Child_RunCases(() => 0, Case_Vault, Case_FormerKey, Case_Machine, Case_Migration, Case_Savings)
