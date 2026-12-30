; tests/support/metrics/open_vault.ahk

; ==============================================================================
; MODULE: Open Vault Double
; DESCRIPTION:
; Gives the cipher a metrics vault that is open, over a fixed folder key and no
; file: what every driver has once statistics are on. It also writes the values a
; former version stored under the key derived from the machine.
; ==============================================================================

#Requires AutoHotkey v2.0

; Opens a vault in memory. The same key each time, so a value sealed before a
; detach reads after the next attach.
OpenVault_Attach() {
	Key := Buffer(KL_VAULT_KEY_BYTES, 0xCD)
	_KL_Vault_Unlock(Key, _KL_Vault_NewFile(KL_Vault_KeyId(Key)))
}

; Back to a process without a vault.
OpenVault_Detach() {
	global KL_VAULT_State
	_KL_Vault_Lock("absent")
	KL_VAULT_State := ""
}

; A version 1 envelope, as a former version stored one.
; @param EventId {Any} The row's identity, which its IV came from.
OpenVault_FormerSeal(EventId, Text) {
	IvHex := SubStr(CryptoSha256("device" . KL_ENC_SEPARATOR . EventId), 1, KL_ENC_IV_BYTES * 2)
	Data := _KL_Enc_Utf8Buffer(Text)
	Cipher := CryptoAesCbc(_KL_Enc_EnsureKey(), _KL_Enc_HexToBuffer(IvHex), Data.Ptr, Data.UsedSize, true)
	if !(Cipher is Buffer)
		throw Error("The former envelope could not be written.")
	Cipher.Size := Cipher.UsedSize
	return KL_ENC_MARKER . KL_ENC_SEPARATOR . IvHex . KL_ENC_SEPARATOR . CryptoBase64Encode(Cipher)
}
