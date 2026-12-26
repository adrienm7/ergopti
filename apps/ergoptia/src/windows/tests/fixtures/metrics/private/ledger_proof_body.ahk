; tests/fixtures/metrics/private/ledger_proof_body.ahk

; ==============================================================================
; MODULE: Ledger Proof Child
; DESCRIPTION:
; A sealed text replaces the clear one only when it opens to that very text: the
; cipher is a double here, so that it can seal something else.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include ../child_harness.ahk
#Include ../../../../core/fs/adapters/file_system.ahk
#Include ../../../../metrics/engine/privacy/text_migration_sql.ahk
#Include ../../../../metrics/engine/privacy/text_migration_check.ahk
#Include ../../../../metrics/engine/privacy/text_migration.ahk

SQLite_Q(Text) => "'" . Text . "'"
KL_Enc_IsVersion1(Value) => false
KL_Enc_Encrypt(Plain) => Child.answers["sealed"]
KL_Enc_Decrypt(Sealed) => Child.answers["opened"]
KL_Vault_IsEnvelope(Value) => Value == "envelope"

Case_Proof() {
	Keep := "stale"
	for Row in [["envelope", "abc", "envelope"], ["envelope", "abd", ""], ["envelope", "ABC", ""], ["envelope", "ab", ""],
		["envelope", "abcd", ""], ["envelope", "", ""], ["abc", "abc", ""]] {
		Child.answers["sealed"] := Row[1], Child.answers["opened"] := Row[2]
		Same(Row[3], _KL_Mig_SealValue("abc", &Keep), "opens to " . Row[2])
		Same(false, Keep)
	}
}

Child_RunCases(() => 0, Case_Proof)
