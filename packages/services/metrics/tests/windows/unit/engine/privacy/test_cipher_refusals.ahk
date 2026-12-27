; tests/unit/metrics/engine/privacy/test_cipher_refusals.ahk

; ==============================================================================
; MODULE: Text Cipher Refusal Tests (Windows)
; DESCRIPTION:
; When a text can and cannot be sealed or read: which values are envelopes, what
; the former key is derived from, what happens when the vault cannot seal, and
; what a reader logs for a value it cannot open.
; ==============================================================================

#Include %A_ScriptDir%/support/metrics/vault_home.ahk





; =============================
; =============================
; ======= 1/ Former key =======
; =============================
; =============================

global _KLCR_IV := "000102030405060708090a0b0c0d0e0f"

_KLCR_Derivation(Home) {
	global KL_ENC_KDF_ITERATIONS
	KL_ENC_KDF_ITERATIONS := 600000
	; PBKDF2-HMAC-SHA256 of the machine id and "ergopti-metrics1", computed by another implementation
	AssertEqual("947c76b855881d6bf188ee36555100f0e652c0275db62f1ee2ca9fe1759317a2", KL_Vault_Hex(_KL_Enc_EnsureKey()))
}
Test("Text cipher: the former key is the one openssl derives (cipher-former-key)", VaultHome_Run.Bind(_KLCR_Derivation))

_KLCR_KeyOnce(Home) {
	global KL_ENC_KDF_ITERATIONS, KL_ENC_MachineIdOverride
	AssertTrue(KL_Enc_LegacyAvailable())
	Key := _KL_Enc_EnsureKey()
	KL_ENC_MachineIdOverride := "another machine"
	AssertEqual(ObjPtr(Key), ObjPtr(_KL_Enc_EnsureKey()), "it is derived once a session")
	KL_Enc_SetMachineIdOverride("")
	AssertFalse(KL_Enc_LegacyAvailable())
	KL_ENC_MachineIdOverride := "another machine"
	AssertFalse(KL_Enc_LegacyAvailable(), "a refused derivation is not tried again at each row")
	AssertEqual(1, JournalHome_Logged(Home, "[ERROR] [Keystats] At-rest encryption: no MachineGuid available"))
	KL_Enc_SetMachineIdOverride("another machine")
	AssertTrue(KL_Vault_Hex(Key) != KL_Vault_Hex(_KL_Enc_EnsureKey()), "another machine has another key")
	KL_ENC_KDF_ITERATIONS := 0
	KL_Enc_SetMachineIdOverride("a third machine")
	AssertFalse(KL_Enc_LegacyAvailable())
	KL_ENC_KDF_ITERATIONS := 4
	AssertFalse(KL_Enc_LegacyAvailable(), "nor is one that the system refused")
	AssertEqual(1, JournalHome_Logged(Home, "[ERROR] [Keystats] At-rest key derivation failed"))
}
Test("Text cipher: the former key is derived once, refused or not (cipher-former-key)", VaultHome_Run.Bind(_KLCR_KeyOnce))

_KLCR_MachineId(Home) {
	global KL_ENC_MachineIdOverrideActive
	AssertEqual("00000000-0000-0000-0000-000000000001", _KL_Enc_MachineId())
	KL_Enc_SetMachineIdOverride("")
	AssertEqual("", _KL_Enc_MachineId())
	Guid := RegRead("HKLM\SOFTWARE\Microsoft\Cryptography", "MachineGuid", "")
	KL_ENC_MachineIdOverrideActive := false
	AssertEqual(Guid, _KL_Enc_MachineId(), "without the test seam it is the system's own identifier")
}
Test("Text cipher: the machine is named by the system (cipher-former-key)", VaultHome_Run.Bind(_KLCR_MachineId))

_KLCR_Bytes() {
	Empty := _KL_Enc_Utf8Buffer("")
	AssertEqual("0 1", Empty.UsedSize . " " . Empty.Size, "no byte, and an address that CNG accepts")
	One := _KL_Enc_Utf8Buffer("a")
	AssertEqual("1 1 97", One.UsedSize . " " . One.Size . " " . NumGet(One, 0, "UChar"))
	AssertEqual("00ff1a", KL_Vault_Hex(_KL_Enc_HexToBuffer("00ff1A")))
	AssertEqual(0, _KL_Enc_HexToBuffer("").Size)
}
Test("Text cipher: a text and its bytes have the same length (cipher-bytes)", _KLCR_Bytes)





; =================================
; =================================
; ======= 2/ What is sealed =======
; =================================
; =================================

_KLCR_Recognized() {
	V1 := KL_ENC_MARKER . ":" . _KLCR_IV . ":"
	AssertEqual(true, KL_Enc_IsVersion1(V1))
	AssertTrue(KL_Enc_IsEncrypted(V1 . "AA=="))
	AssertTrue(KL_Enc_IsEncrypted(KL_VAULT_MARKER . ":"))
	AssertFalse(KL_Enc_IsVersion1(KL_VAULT_MARKER . ":" . _KLCR_IV . ":"))
	for Other in [SubStr(V1, 1, -1), " " . V1, KL_ENC_MARKER . ":" . SubStr(_KLCR_IV, 2) . ":", KL_ENC_MARKER . ":0" . _KLCR_IV . ":",
		"", 12, Map(), KL_VAULT_MARKER] {
		AssertEqual(false, KL_Enc_IsVersion1(Other), "item " . A_Index)
		AssertFalse(KL_Enc_IsEncrypted(Other), "item " . A_Index)
	}
}
Test("Text cipher: only a marker and its separator make an envelope (cipher-envelope)", _KLCR_Recognized)

_KLCR_Sealing(Home) {
	AssertFalse(KL_Enc_IsEnabled())
	AssertFalse(KL_Enc_IsSealing())
	MetricsFilters.never_clear := true
	AssertFalse(KL_Enc_IsEnabled())
	AssertTrue(KL_Enc_IsSealing(), "the former key seals for whoever may never be in clear")
	OpenVault_Attach()
	AssertTrue(KL_Enc_IsEnabled())
	AssertTrue(KL_Enc_IsSealing())
	AssertTrue(KL_Vault_IsWholeEnvelope(KL_Enc_Encrypt("text")), "an open vault comes before the former key")
	MetricsFilters.never_clear := false
	AssertTrue(KL_Enc_IsSealing())
	for Untouched in ["", 42, 1.5]
		AssertEqual(Untouched, KL_Enc_Encrypt(Untouched), "a value that holds no text is not sealed")
	AssertEqual("String", Type(KL_Enc_Encrypt("0")))
	AssertTrue(KL_Vault_IsWholeEnvelope(KL_Enc_Encrypt("0")), "one character is a text, whatever it looks like")
}
Test("Text cipher: every text is sealed once something can seal it (cipher-sealing)", VaultHome_Run.Bind(_KLCR_Sealing))

_KLCR_SealFails(Home) {
	global KL_VAULT_FolderKey
	OpenVault_Attach()
	KL_VAULT_FolderKey := Buffer(5, 1)
	AssertEqual("typed", KL_Enc_Encrypt("typed"), "a row is recorded in clear rather than lost")
	AssertEqual(1, JournalHome_Logged(Home, "[ERROR] [Keystats] The vault could not seal a text ("))
	MetricsFilters.never_clear := true
	Stored := KL_Enc_Encrypt("typed")
	AssertTrue(KL_Enc_IsVersion1(Stored), "and never in clear for whoever asked so")
	AssertEqual("typed", KL_Enc_Decrypt(Stored))
	KL_Enc_SetMachineIdOverride("")
	AssertThrows(() => KL_Enc_Encrypt("typed"))
}
Test("Text cipher: a vault that cannot seal loses and leaks nothing (cipher-sealing)", VaultHome_Run.Bind(_KLCR_SealFails))





; =============================
; =============================
; ======= 3/ What reads =======
; =============================
; =============================

; That the value reads as nothing, and what is logged: once aloud, never when quiet.
_KLCR_AssertUnread(Home, Value, Line, Message) {
	Before := Home.Lines.Length
	AssertEqual("", KL_Enc_Decrypt(Value, true), Message)
	AssertEqual(Before, Home.Lines.Length, Message . ": a reader of many rows logs none")
	AssertEqual("", KL_Enc_Decrypt(Value), Message)
	AssertEqual(1, Home.Lines.Length - Before, Message)
	AssertContains(Home.Lines[Home.Lines.Length], Line, Message)
}

_KLCR_Unread(Home) {
	OpenVault_Attach()
	Whole := KL_Enc_Encrypt("typed"), Last := SubStr(Whole, -1)
	Changed := SubStr(Whole, 1, -1) . (Last == "0" ? "1" : "0")
	_KLCR_AssertUnread(Home, Changed, "[ERROR] [Keystats] A vault value failed its integrity check (mac-mismatch)", "changed")
	_KLCR_AssertUnread(Home, SubStr(Whole, 1, -4),
		"[ERROR] [Keystats] A vault value failed its integrity check (malformed)", "cut")
	_KL_Vault_Lock("needs-recovery")
	_KLCR_AssertUnread(Home, Whole, "[WARNING] [Keystats] A vault value cannot be read here: its key is not unlocked", "locked")
	Former := KL_ENC_MARKER . ":" . _KLCR_IV . ":AAAAAAAAAAAAAAAAAAAAAA=="
	KL_Enc_SetMachineIdOverride("")
	KL_Enc_LegacyAvailable()
	_KLCR_AssertUnread(Home, Former, "[WARNING] [Keystats] Encrypted row cannot be read: no key on this machine.", "no key")
}
Test("Text cipher: a value that cannot be read is told once, or counted in silence (cipher-reading)",
	VaultHome_Run.Bind(_KLCR_Unread))

_KLCR_NoCipher(Home) {
	OpenVault_Attach()
	KL_Enc_LegacyAvailable()
	Seal(CipherB64) => KL_Vault_Wrap(KL_VAULT_FolderId, _KLCR_IV, CipherB64, KL_Vault_MacKeyFor(KL_VAULT_FolderId))
	Before := Home.Lines.Length
	AssertEqual("", KL_Enc_Decrypt(Seal("A=")), "an authentic envelope of nothing")
	AssertEqual("", KL_Enc_Decrypt(KL_ENC_MARKER . ":" . _KLCR_IV . ":"), "a former one that was cut")
	AssertEqual(Before, Home.Lines.Length, "nothing is handed to AES, so nothing is refused by it")
	AssertEqual("", KL_Enc_Decrypt(Seal("AAEC")), "a ciphertext that is no whole block")
	AssertEqual("", KL_Enc_Decrypt(KL_ENC_MARKER . ":" . _KLCR_IV . ":AAEC"))
	AssertEqual("former é", KL_Enc_Decrypt(OpenVault_FormerSeal(3, "former é"), true), "a former value beside them still reads")
	Whole := KL_Enc_Decrypt(OpenVault_FormerSeal(3, "a" . Chr(0) . "b"), true)
	AssertEqual("3 98", StrLen(Whole) . " " . NumGet(StrPtr(Whole), 4, "UShort"), "what follows a NUL is read too")
}
Test("Text cipher: a damaged ciphertext reads as nothing (cipher-reading)", VaultHome_Run.Bind(_KLCR_NoCipher))
