; tests/fixtures/metrics/private/vault_store_body.ahk

; ==============================================================================
; MODULE: Vault Store Child
; DESCRIPTION:
; Windows refuses to protect this device's key: no vault is made, since the key of
; its statistics would be gone at the next start. The protection is a double.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include ../child_harness.ahk
#Include ../../../../metrics/engine/privacy/vault.ahk

CryptoRandomBytes(Count) => Buffer(Count, 7)
CryptoDpapiProtect(Plain, Entropy) => Called("protect", Plain.Size)
FSWriteReplaceOwned(Path, Args*) => Called("write", Path)
FSStrictExists(Path) => false

Case_NotProtected() {
	KL_Vault_Init("C:\metrics", "C:\local")
	Reason := "stale"
	for Refused in ["", 0] {
		Child.answers["protect"] := Refused
		Same("", _KL_Vault_DeviceKey(true, &Reason))
		Same("store-failed", Reason)
		Same("protect 32", Calls(), "no unprotected key is written")
	}
}

Child_RunCases(() => 0, Case_NotProtected)
