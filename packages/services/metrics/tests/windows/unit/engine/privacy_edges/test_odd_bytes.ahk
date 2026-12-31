; tests/unit/metrics/engine/privacy_edges/test_odd_bytes.ahk

; ==============================================================================
; MODULE: Odd Bytes of the Vault Tests
; DESCRIPTION:
; Sealed values of a single byte, texts outside the common characters, and the
; chaining of the blocks of a transfer file.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include %A_ScriptDir%/support/metrics/vault_home.ahk
#Include %A_ScriptDir%/support/metrics/child_cases.ahk

; One byte is no whole block: the system is asked, refuses it, and that is said.
_ODBY_OneByte(Home) {
	AssertTrue(KL_Vault_Create() != "")
	Iv := "00112233445566778899aabbccddeeff"
	for Sealed in ["ergopti-enc-v1:" . Iv . ":AA==", KL_Vault_Wrap(KL_VAULT_FolderId, Iv, "AA==", KL_Vault_MacKeyFor(KL_VAULT_FolderId))] {
		JournalHome_ForgetLines(Home)
		AssertEqual("", KL_Enc_Decrypt(Sealed))
		AssertEqual(1, JournalHome_Logged(Home, "[Crypto] CryptoAesCbc failed"), Sealed)
	}
}
Test("Odd bytes: a sealed value of one byte is refused aloud (odd-bytes)", VaultHome_Run.Bind(_ODBY_OneByte))

_ODBY_Same() {
	AssertEqual(true, _KL_Vault_Same(Chr(0x1F600), Chr(0x1F600)), "a character of two units is itself")
	AssertEqual(false, _KL_Vault_Same(Chr(0x1F600), Chr(0x1F601)))
}
Test("Odd bytes: two texts are compared to their last unit (odd-bytes)", _ODBY_Same)

Test("Odd bytes: a slice starts from the sixteen last bytes of the one before (odd-bytes)",
	ChildCases_Run.Bind("transfer\chaining_body.ahk", 1))
