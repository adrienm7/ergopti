; tests/unit/metrics/engine/privacy/test_vault.ahk

; ==============================================================================
; MODULE: Metrics Vault Tests (Windows)
; DESCRIPTION:
; Replays _shared/tests/corpus/keystats/vault_vectors.json, computed by an
; independent implementation, on the Windows mirror of the vault codec (the
; macOS and Linux suites replay it on vault_codec.lua), then drives the
; keyring through real CNG and DPAPI in a temporary folder: creation shows a
; recovery code, another device opens only with it, a new code retires the old
; one, and the cipher seals version 2 and refuses a tampered or locked value.
; ==============================================================================





; ==========================================
; ==========================================
; ======= 1/ Corpus vectors (shared) =======
; ==========================================
; ==========================================

_KLV_Vectors() {
	Path := A_ScriptDir . "\..\..\_shared\tests\corpus\keystats\vault_vectors.json"
	return JsonParse(FileRead(Path, "UTF-8"))
}

_KLV_Hmac() {
	Vectors := _KLV_Vectors()
	AssertEqual(Vectors["marker"], KL_VAULT_MARKER, "the codec runs the corpus envelope version")
	for Vector in Vectors["hmac"]
		AssertEqual(Vector["mac"], KL_Vault_Hex(KL_Vault_Hmac(KL_Vault_Unhex(Vector["key"]),
			KL_Vault_Unhex(Vector["message"]))), "HMAC of " . Vector["message"])
	for Vector in Vectors["keys"] {
		Key := KL_Vault_Unhex(Vector["data_key"])
		AssertEqual(Vector["mac_key"], KL_Vault_Hex(KL_Vault_MacKey(Key)))
		AssertEqual(Vector["key_id"], KL_Vault_KeyId(Key))
	}
}
Test("Metrics vault: HMAC, MAC keys and key ids match the corpus (vault-codec)", _KLV_Hmac)

_KLV_Envelopes() {
	for Vector in _KLV_Vectors()["envelopes"] {
		MacKey := KL_Vault_MacKey(KL_Vault_Unhex(Vector["data_key"]))
		AssertEqual(Vector["envelope"], KL_Vault_Wrap(Vector["key_id"], Vector["iv_hex"], Vector["ciphertext_b64"], MacKey))
		Id := Vector["key_id"]
		Fields := KL_Vault_Unwrap(Vector["envelope"], (KeyId) => KeyId == Id ? MacKey : "", &Reason)
		AssertTrue(Fields is Map, "the corpus envelope opens")
		AssertEqual(Vector["ciphertext_b64"], Fields["ciphertext_b64"])
	}
	Vector := _KLV_Vectors()["envelopes"][1]
	MacKey := KL_Vault_MacKey(KL_Vault_Unhex(Vector["data_key"]))
	Id := Vector["key_id"]
	Known := (KeyId) => KeyId == Id ? MacKey : ""
	Last := SubStr(Vector["envelope"], -1)
	KL_Vault_Unwrap(SubStr(Vector["envelope"], 1, -1) . (Last == "0" ? "1" : "0"), Known, &Reason)
	AssertEqual("mac-mismatch", Reason, "a changed MAC is refused")
	KL_Vault_Unwrap(Vector["envelope"], (KeyId) => "", &Reason)
	AssertEqual("unknown-key", Reason)
	KL_Vault_Unwrap("ergopti-enc-v1:00:AA==", Known, &Reason)
	AssertEqual("not-envelope", Reason)
}
Test("Metrics vault: corpus envelopes seal, open and refuse tampering (vault-codec)", _KLV_Envelopes)

_KLV_Recovery() {
	Vectors := _KLV_Vectors()
	for Vector in Vectors["recovery"] {
		AssertEqual(Vector["code"], KL_Vault_RecoveryCode(KL_Vault_Unhex(Vector["secret"])))
		AssertEqual(Vector["secret"], KL_Vault_Hex(KL_Vault_ParseRecoveryCode(Vector["code"], &Reason)))
		AssertEqual(Vector["secret"], KL_Vault_Hex(KL_Vault_ParseRecoveryCode(Vector["typed"], &Reason)),
			"case, spaces and look-alike letters are forgiven")
	}
	for Vector in Vectors["recovery_refused"] {
		AssertEqual("", KL_Vault_ParseRecoveryCode(Vector["code"], &Reason))
		AssertEqual(Vector["reason"], Reason, Vector["code"])
	}
}
Test("Metrics vault: recovery codes format and read back as the corpus does (vault-codec)", _KLV_Recovery)





; =====================================
; =====================================
; ======= 2/ Keyring and cipher =======
; =====================================
; =====================================

; Runs Body against a fresh vault folder and device key path, then cleans up.
_KLV_WithVault(Body) {
	Root := A_Temp . "\ergopti_vault_" . DllCall("GetCurrentProcessId") . "_" . A_TickCount
	DirCreate(Root)
	try {
		KL_Vault_ResetForTest()
		KL_Vault_Init(Root, Root . "\device_a.key")
		Body(Root)
	} finally {
		KL_Vault_ResetForTest()
		KL_Enc_SetEnabled(false)
		DirDelete(Root, true)
	}
}

; Reopens the vault of Root as the device whose key is at DeviceKey.
_KLV_AsDevice(Root, DeviceKey) {
	KL_Vault_ResetForTest()
	KL_Vault_Init(Root, Root . "\" . DeviceKey)
	return KL_Vault_Load()
}

_KLV_CreateAndReopen() {
	_KLV_WithVault(_KLV_CreateAndReopenBody)
}
_KLV_CreateAndReopenBody(Root) {
	AssertEqual("absent", KL_Vault_Load())
	Code := KL_Vault_Create(&Reason)
	AssertTrue(KL_Vault_ParseRecoveryCode(Code, &Reason) is Buffer, "the recovery code reads back")
	AssertEqual("unlocked", KL_VAULT_State)
	AssertEqual("", KL_Vault_Create(&Reason))
	AssertEqual("exists", Reason)
	AssertEqual("unlocked", _KLV_AsDevice(Root, "device_a.key"), "the same device reopens it")
	AssertEqual("locked", _KLV_AsDevice(Root, "device_b.key"))
	AssertEqual("needs-recovery", KL_VAULT_LockedReason)
	AssertTrue(KL_Vault_UnlockWithRecovery(StrLower(Code), &Reason), "the second device opens with the code")
	AssertEqual("unlocked", _KLV_AsDevice(Root, "device_b.key"), "the second device now has its own copy")
	NewCode := KL_Vault_RenewRecovery(&Reason)
	AssertTrue(NewCode != "" && NewCode != Code, "a new code replaces the old one")
	_KLV_AsDevice(Root, "device_c.key")
	AssertFalse(KL_Vault_UnlockWithRecovery(Code, &Reason))
	AssertEqual("wrong-code", Reason, "the old code is retired")
	AssertTrue(KL_Vault_UnlockWithRecovery(NewCode, &Reason))
}
Test("Metrics vault: a recovery code opens a second device and a new code retires the old (vault-keyring)",
	_KLV_CreateAndReopen)

_KLV_CipherV2() {
	_KLV_WithVault(_KLV_CipherV2Body)
}
_KLV_CipherV2Body(Root) {
	KL_Vault_Load()
	KL_Vault_Create(&Reason)
	KL_Enc_SetEnabled(true)
	Stored := KL_Enc_Encrypt("dev", 7, "texte tapé")
	AssertTrue(KL_Vault_IsEnvelope(Stored), "a vault seals version 2")
	AssertEqual("texte tapé", KL_Enc_Decrypt(Stored))
	Last := SubStr(Stored, -1)
	AssertEqual("", KL_Enc_Decrypt(SubStr(Stored, 1, -1) . (Last == "0" ? "1" : "0")), "a MAC mismatch is refused")
	AssertEqual("plain", KL_Enc_Decrypt("plain"))
	_KLV_AsDevice(Root, "device_b.key")
	AssertEqual("", KL_Enc_Encrypt("dev", 8, "typed"), "a locked vault refuses, with no version 1 fallback")
	AssertFalse(KL_Enc_IsAvailable())
}
Test("Metrics vault: the cipher seals version 2 and refuses a tampered or locked value (vault-keyring)", _KLV_CipherV2)
