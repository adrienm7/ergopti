; tests/unit/metrics/engine/privacy/test_cipher_words.ahk

; ==============================================================================
; MODULE: Cipher Word Tests
; DESCRIPTION:
; What the cipher answers and logs when a stored value holds nothing to open, when
; the system refuses a key, and once a key that could not be made can be.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include %A_ScriptDir%/support/metrics/vault_home.ahk

; A sealed value without a readable content is empty; it is no failure of the system.
_KLCQ_Empty(Home) {
	AssertTrue(KL_Vault_Create() != "")
	Iv := "00112233445566778899aabbccddeeff"
	JournalHome_ForgetLines(Home)
	AssertEqual("", KL_Enc_Decrypt("ergopti-enc-v1:" . Iv . ":"))
	AssertEqual("", KL_Enc_Decrypt(KL_Vault_Wrap(KL_VAULT_FolderId, Iv, "AAAAA=", KL_Vault_MacKeyFor(KL_VAULT_FolderId))))
	AssertEqual("", Home.Lines.Length ? Home.Lines[1] : "")
	AssertEqual("", KL_Enc_Decrypt(KL_Vault_Wrap(KL_VAULT_FolderId, Iv, "AAAA", KL_Vault_MacKeyFor(KL_VAULT_FolderId))))
	AssertEqual(1, JournalHome_Logged(Home, "[Crypto] CryptoAesCbc failed"), "a content cut short is one")
}
Test("Cipher words: a value without content is empty and says nothing (cipher-words)", VaultHome_Run.Bind(_KLCQ_Empty))

_KLCQ_Refused(Home) {
	global KL_VAULT_FolderKey
	Failure := VaultHome_Thrown(() => _KL_Enc_Aes(Buffer(5, 1), "typed", &Iv))
	AssertTrue(Failure is OSError)
	AssertEqual(0, Failure.Number)
	AssertContains(Failure.Message . Failure.Extra, "AES refused")
	KL_Enc_SetMachineIdOverride("")
	MetricsFilters.never_clear := true
	AssertEqual("A text could not be sealed, and may not be written in clear.",
		VaultHome_Thrown(() => KL_Enc_Encrypt("typed")).Message)
	KL_Enc_SetMachineIdOverride("another id")
	Sealed := KL_Enc_Encrypt("typed")
	AssertTrue(KL_Enc_IsVersion1(Sealed), "a machine that has its id again has its key")
	AssertEqual("typed", KL_Enc_Decrypt(Sealed))
}
Test("Cipher words: a refusal of the system is said, and forgotten once it ends (cipher-words)", VaultHome_Run.Bind(_KLCQ_Refused))
