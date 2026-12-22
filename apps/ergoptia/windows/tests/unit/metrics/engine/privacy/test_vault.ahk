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
		_KLV_InitDevice(Root, "device_a")
		Body(Root)
	} finally {
		KL_Vault_ResetForTest()
		KL_Enc_SetEnabled(false)
		DirDelete(Root, true)
	}
}

; Points the keyring at Root as the device whose local folder is Device.
_KLV_InitDevice(Root, Device) {
	DirCreate(Root . "\" . Device)
	KL_Vault_Init(Root, Root . "\" . Device)
}

; Reopens the vault of Root as the device whose local folder is Device.
_KLV_AsDevice(Root, Device) {
	KL_Vault_ResetForTest()
	_KLV_InitDevice(Root, Device)
	return KL_Vault_Load()
}

; Replaces a file's text exactly.
_KLV_Put(Path, Text) {
	if FileExist(Path)
		FileDelete(Path)
	FileAppend(Text, Path, "UTF-8-RAW")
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
	AssertEqual("unlocked", _KLV_AsDevice(Root, "device_a"), "the same device reopens it")
	AssertEqual("locked", _KLV_AsDevice(Root, "device_b"))
	AssertEqual("needs-recovery", KL_VAULT_LockedReason)
	AssertTrue(KL_Vault_UnlockWithRecovery(StrLower(Code), &Reason), "the second device opens with the code")
	AssertEqual("unlocked", _KLV_AsDevice(Root, "device_b"), "the second device now has its own copy")
	NewCode := KL_Vault_RenewRecovery(&Reason)
	AssertTrue(NewCode != "" && NewCode != Code, "a new code replaces the old one")
	_KLV_AsDevice(Root, "device_c")
	AssertFalse(KL_Vault_UnlockWithRecovery(Code, &Reason))
	AssertEqual("wrong-code", Reason, "the old code is retired")
	AssertTrue(KL_Vault_UnlockWithRecovery(NewCode, &Reason))
}
Test("Metrics vault: a recovery code opens a second device and a new code retires the old (vault-keyring)",
	_KLV_CreateAndReopen)

_KLV_SealedCorpus() {
	Vectors := _KLV_Vectors()
	AssertTrue(Vectors["sealed"].Length >= 4, "the corpus keeps its sealed values")
	for Vector in Vectors["sealed"] {
		Key := KL_Vault_Unhex(Vector["data_key"]), Iv := KL_Vault_Unhex(Vector["iv_hex"])
		Plain := _KL_Vault_Utf8(Vector["plaintext"])
		Cipher := CryptoAesCbc(Key, Iv, Plain.Ptr, Plain.Size, true)
		Cipher.Size := Cipher.UsedSize
		AssertEqual(Vector["envelope"], KL_Vault_Wrap(KL_Vault_KeyId(Key), Vector["iv_hex"],
			CryptoBase64Encode(Cipher), KL_Vault_MacKey(Key)), "CNG writes the corpus bytes")
	}
}
Test("Metrics vault: sealed corpus values match CNG's AES (vault-codec)", _KLV_SealedCorpus)

_KLV_CorpusFile() {
	_KLV_WithVault(_KLV_CorpusFileBody)
}
_KLV_CorpusFileBody(Root) {
	Expected := _KLV_Vectors()["vault_file"]
	_KLV_Put(Root . "\vault.key", Expected["text"])
	AssertEqual("locked", KL_Vault_Load())
	AssertTrue(KL_Vault_UnlockWithRecovery(Expected["recovery_code"], &Reason), "the corpus code opens it: " . Reason)
	AssertEqual(Expected["folder_key"], KL_Vault_Hex(KL_VAULT_FolderKey))
	Former := KL_Vault_Unhex(Expected["former_key"])
	AssertEqual(Expected["former_key"], KL_Vault_Hex(KL_Vault_KeyFor(KL_Vault_KeyId(Former))), "the former key opens")
}
Test("Metrics vault: the vault file another system wrote opens with its code (vault-keyring)", _KLV_CorpusFile)

_KLV_OwnCopy() {
	_KLV_WithVault(_KLV_OwnCopyBody)
}
_KLV_OwnCopyBody(Root) {
	Path := Root . "\vault.key"
	KL_Vault_Load()
	AssertTrue(KL_Vault_Create(&Reason) != "", "created: " . Reason)
	Whole := FileRead(Path, "UTF-8"), Key := KL_Vault_Hex(KL_VAULT_FolderKey)
	for Damaged in ["", SubStr(Whole, 1, 120)] {
		_KLV_Put(Path, Damaged)
		AssertEqual("exists", (KL_Vault_Create(&Reason), Reason), "an empty or cut file is not an absent vault")
		AssertEqual("unlocked", _KLV_AsDevice(Root, "device_a"))
		AssertEqual(Key, KL_Vault_Hex(KL_VAULT_FolderKey))
		AssertEqual(Whole, FileRead(Path, "UTF-8"), "the copy restores the damaged file")
	}
	FileDelete(Path)
	AssertEqual("", KL_Vault_Create(&Reason), "no second vault replaces a lost one")
	AssertEqual("exists", Reason)
	AssertEqual("unlocked", _KLV_AsDevice(Root, "device_a"))
	AssertEqual(Whole, FileRead(Path, "UTF-8"))
	_KLV_Put(Path, "ergopti-vault-v9`nfuture`n")
	AssertEqual("locked", _KLV_AsDevice(Root, "device_a"))
	AssertEqual("unknown-format", KL_VAULT_LockedReason)
	AssertEqual("ergopti-vault-v9`nfuture`n", FileRead(Path, "UTF-8"), "a later format is left untouched")
}
Test("Metrics vault: this device's copy restores a lost or damaged vault file (vault-own-copy)", _KLV_OwnCopy)

_KLV_WriteRefused() {
	_KLV_WithVault(_KLV_WriteRefusedBody)
}
_KLV_WriteRefusedBody(Root) {
	KL_Vault_ResetForTest()
	DirCreate(Root . "\local")
	KL_Vault_Init(Root . "\missing", Root . "\local")
	AssertEqual("absent", KL_Vault_Load())
	AssertEqual("", KL_Vault_Create(&Reason), "no code is shown for a vault that is not on disk")
	AssertTrue(InStr(Reason, "write-failed") == 1, Reason)
	AssertEqual("absent", KL_VAULT_State, "and nothing is sealed under its key")
}
Test("Metrics vault: a vault that cannot be written is not created (vault-durable-write)", _KLV_WriteRefused)

_KLV_TwoCreations() {
	_KLV_WithVault(_KLV_TwoCreationsBody)
}
_KLV_TwoCreationsBody(Root) {
	Path := Root . "\vault.key"
	KL_Enc_SetEnabled(true)
	KL_Vault_Load()
	Code := KL_Vault_Create(&Reason)
	Surviving := FileRead(Path, "UTF-8"), SurvivingId := KL_VAULT_FolderId
	FileDelete(Path)
	AssertEqual("absent", _KLV_AsDevice(Root, "device_b"))
	KL_Vault_Create(&Reason)
	Row := KL_Enc_Encrypt("b", 1, "typed before the sync")
	_KLV_Put(Path, Surviving)
	AssertEqual("locked", _KLV_AsDevice(Root, "device_b"))
	AssertEqual("needs-recovery", KL_VAULT_LockedReason)
	AssertTrue(KL_Vault_UnlockWithRecovery(Code, &Reason), Reason)
	AssertEqual(SurvivingId, KL_VAULT_FolderId, "new rows use the surviving vault")
	AssertEqual("typed before the sync", KL_Enc_Decrypt(Row), "the former key is kept")
	_KLV_AsDevice(Root, "device_c")
	AssertTrue(KL_Vault_UnlockWithRecovery(Code, &Reason), Reason)
	AssertEqual("typed before the sync", KL_Enc_Decrypt(Row), "every device reads the former vault's rows")
	; A sync brings back the file without the two joined devices
	_KLV_Put(Path, Surviving)
	AssertEqual("unlocked", _KLV_AsDevice(Root, "device_c"), "a dropped device heals its line")
	AssertEqual("typed before the sync", KL_Enc_Decrypt(Row))
}
Test("Metrics vault: two vaults created before a sync keep both keys (vault-two-creations)", _KLV_TwoCreations)

_KLV_KdfBound() {
	Reason := ""
	Hostile := RegExReplace(_KLV_Vectors()["vault_file"]["text"], "(recovery:[0-9a-f]+:)\d+:", "${1}999999999:")
	AssertEqual("", KL_Vault_ParseFile(Hostile, &Reason), "a hostile count would freeze the driver")
	AssertEqual("malformed", Reason)
}
Test("Metrics vault: a derivation count beyond the bound is refused (vault-kdf-bound)", _KLV_KdfBound)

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
	AssertTrue(KL_Enc_Encrypt("dev", 7, "texte tapé") != Stored, "one row written again gets a fresh IV (vault-random-iv)")
	Last := SubStr(Stored, -1)
	AssertEqual("", KL_Enc_Decrypt(SubStr(Stored, 1, -1) . (Last == "0" ? "1" : "0")), "a MAC mismatch is refused")
	AssertEqual("plain", KL_Enc_Decrypt("plain"))
	_KLV_AsDevice(Root, "device_b")
	AssertEqual("", KL_Enc_Encrypt("dev", 8, "typed"), "a locked vault refuses, with no version 1 fallback")
	AssertFalse(KL_Enc_IsAvailable())
}
Test("Metrics vault: the cipher seals version 2 and refuses a tampered or locked value (vault-keyring)", _KLV_CipherV2)





; =========================================
; =========================================
; ======= 3/ Every text of a ledger =======
; =========================================
; =========================================

; One journal entry of each family that holds a text, "zq-" in each of them.
_KLV_TextEntries() {
	Base := (Type) => Map("type", Type, "timestamp", "2026-11-07 10:00:00.000", "app", "Editor")
	Hotstring := Base("hotstring"), Candidate := Base("new_trigger_candidate"), Prediction := Base("llm_accepted")
	Hotstring["trigger"] := "zq-one", Hotstring["replacement"] := "zq-two", Hotstring["net_saved_chars"] := 42
	Candidate["word"] := "zq-word", Candidate["occurrences"] := 5
	Prediction["context"] := "zq-context", Prediction["all_predictions"] := ["zq-a", "zq-b"], Prediction["deletes"] := 42
	return [Hotstring, Candidate, Prediction]
}

_KLV_SealsHistory() {
	_KLV_WithVault(_KLV_SealsHistoryBody)
}
_KLV_SealsHistoryBody(Root) {
	SavedDevice := Keystats.device_id, SavedLiteral := Keystats._device_id_lit
	Keystats.device_id := "device-a", Keystats._device_id_lit := KL_SqlStr("device-a")
	try {
		Clear := ""
		for Entry in _KLV_TextEntries()
			Clear .= KL_BuildInserts(Entry)[1] . "`n"
		AssertTrue(InStr(Clear, "zq-") > 0, "without a vault the rows stay as they were")
		KL_Vault_Create(&Reason)
		for Entry in _KLV_TextEntries() {
			Sql := KL_BuildInserts(Entry)[1]
			AssertFalse(InStr(Sql, "zq-"), Sql)
			AssertTrue(InStr(Sql, KL_VAULT_MARKER) > 0)
		}
		AssertTrue(InStr(KL_BuildInserts(_KLV_TextEntries()[1])[1], "42") > 0, "the numbers stay in clear")
		; The rows stored before the vault, one statement at a time
		loop parse RTrim(Clear, "`n"), "`n" {
			Converted := KL_Mig_ConvertStatement(A_LoopField, Keystats._device_id_lit, KL_MIG_MODE_VAULT)
			AssertTrue(Converted["ok"] && Converted["changed"], A_LoopField)
			AssertFalse(InStr(Converted["sql"], "zq-"))
			AssertFalse(KL_Mig_ConvertStatement(Converted["sql"], Keystats._device_id_lit, KL_MIG_MODE_VAULT)["changed"],
				"a sealed row is not sealed again")
			AssertFalse(KL_Mig_ConvertStatement(A_LoopField, Keystats._device_id_lit, KL_MIG_MODE_ENCRYPT)["changed"],
				"the version 1 option keeps its scope")
		}
		_KL_Vault_Lock("test")
		AssertThrows(() => KL_BuildInserts(_KLV_TextEntries()[1]), "a locked vault keeps the journal, never a clear row")
	} finally Keystats.device_id := SavedDevice, Keystats._device_id_lit := SavedLiteral
}
Test("Metrics vault: hotstrings, word candidates and predictions are sealed too (vault-history)", _KLV_SealsHistory)

_KLV_SealsJournal() {
	_KLV_WithVault(_KLV_SealsJournalBody)
}
_KLV_SealsJournalBody(Root) {
	KL_Vault_Create(&Reason)
	for Entry in _KLV_TextEntries() {
		Entry["_event_id"] := A_Index
		Line := KL_JsonEncode(KL_JournalSealEntry(Entry))
		AssertFalse(InStr(Line, "zq-"), Line)
		AssertEqual(KL_JsonEncode(Entry), KL_JsonEncode(KL_JournalUnsealEntry(KL_JsonDecode(Line))), "the row comes back whole")
	}
}
Test("Metrics vault: today.log keeps no text in clear (vault-journal)", _KLV_SealsJournal)

_KLV_CollectsCandidates() {
	_KLV_WithVault(_KLV_CollectsCandidatesBody)
}
_KLV_CollectsCandidatesBody(Root) {
	SavedKnown := KLRoiPrivacy.canonical_known, SavedEncrypt := MetricsFilters.encrypt, SavedBlocked := KLRoiPrivacy.blocked
	KLRoiPrivacy.canonical_known := true, MetricsFilters.encrypt := 1
	try {
		KL_Enc_SetEnabled(true)
		AssertFalse(KL_Roi_TextPostureOff(), "the version 1 option does not seal these words")
		KL_Vault_Create(&Reason)
		AssertTrue(KL_Roi_TextPostureOff(), "a vault does, so they are collected")
		_KL_Vault_Lock("test")
		AssertFalse(KL_Roi_TextPostureOff(), "nothing could seal them while it is locked")
	} finally KLRoiPrivacy.canonical_known := SavedKnown, MetricsFilters.encrypt := SavedEncrypt, KLRoiPrivacy.blocked := SavedBlocked
}
Test("Metrics vault: word candidates are collected again under a vault (vault-history)", _KLV_CollectsCandidates)

; The process that builds a dashboard reads the driver's rows and writes nothing.
_KLV_ReadOnly() {
	_KLV_WithVault(_KLV_ReadOnlyBody)
}
_KLV_ReadOnlyBody(Root) {
	KL_Vault_Create(&Reason)
	Sealed := KL_Enc_Encrypt("device", "1", "typed text")
	FileDelete(Root . "\vault.key")
	KL_Vault_ResetForTest()
	_KLV_InitDevice(Root, "device_a")
	AssertEqual("unlocked", KL_Vault_Load(true), "this device's copy opens the vault")
	AssertEqual("typed text", KL_Enc_Decrypt(Sealed))
	AssertFalse(FileExist(Root . "\vault.key"), "the driver alone heals the file")
	AssertEqual("unlocked", _KLV_AsDevice(Root, "device_a"))
	AssertTrue(FileExist(Root . "\vault.key"))
	Body := _DriverFuncBody("KLPF_WorkerMain")
	AssertTrue(InStr(Body, "KL_Vault_Load(true)") > 0 && InStr(Body, "KL_Vault_Load(true)") < InStr(Body, "KLR_BuildDatabase"),
		"the dashboard's process opens the vault before it reads a row")
}
Test("Metrics vault: the dashboard's process opens it without writing (vault-keyring)", _KLV_ReadOnly)
