; tests/unit/metrics/engine/privacy/test_vault_losses.ahk

; ==============================================================================
; MODULE: Vault Loss Tests
; DESCRIPTION:
; What the vault keeps when a device changes vault, what it answers when a part of
; it is missing, and the exact words of its refusals.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include %A_ScriptDir%/support/metrics/vault_home.ahk
#Include %A_ScriptDir%/support/metrics/child_cases.ahk





; ================================
; ================================
; ======= 1/ Another vault =======
; ================================
; ================================

; Vault A in the metrics folder, then vault B made by the device "other" while A was
; away. Answers {code, file, id} of A and {row, id} of B.
_KLVL_TwoVaults(Home) {
	First := {code: KL_Vault_Create(), file: VaultHome_Text(KL_VAULT_FilePath), id: KL_VAULT_FolderId}
	FileDelete(KL_VAULT_FilePath)
	AssertEqual("absent", VaultHome_Restart(Home, "other"))
	AssertTrue(KL_Vault_Create() != "")
	return {first: First, second: {row: KL_Enc_Encrypt("typed in B"), id: KL_VAULT_FolderId}}
}

_KLVL_LostDeviceKey(Home) {
	Two := _KLVL_TwoVaults(Home)
	VaultHome_Put(KL_VAULT_FilePath, Two.first.file)
	FileDelete(KL_VAULT_DeviceKeyPath)
	AssertEqual("locked", VaultHome_Restart(Home, "other"))
	Reason := ""
	AssertTrue(KL_Vault_UnlockWithRecovery(Two.first.code, &Reason) == true, "a copy no key opens any more: " . Reason)
	AssertEqual(Two.first.id, KL_Vault_KnownIds())
	AssertEqual("unlocked", VaultHome_Restart(Home, "other"))
}
Test("Vault losses: a copy whose key is gone does not refuse the code of another vault (vault-losses)",
	VaultHome_Run.Bind(_KLVL_LostDeviceKey))

_KLVL_FormerOfAnother(Home) {
	KL_Vault_ResetForTest()
	for Folder in ["\away", "\away_local"]
		DirCreate(Home.Root . Folder)
	KL_Vault_Init(Home.Root . "\away", Home.Root . "\away_local")
	Code := KL_Vault_Create(), Away := {row: KL_Enc_Encrypt("typed away"), id: KL_VAULT_FolderId}
	Transfer := KL_Vault_OpenTransfer(KL_Vault_TransferText(), Code)
	VaultHome_Restart(Home)
	Two := _KLVL_TwoVaults(Home), Reason := ""
	AssertTrue(KL_Vault_Adopt(Transfer, &Reason) == true, Reason)
	VaultHome_Put(KL_VAULT_FilePath, Two.first.file)
	AssertEqual("locked", VaultHome_Restart(Home, "other"))
	AssertEqual("typed away", KL_Enc_Decrypt(Away.row), "the rows of both vaults read while the code is awaited")
	AssertTrue(KL_Vault_UnlockWithRecovery(Two.first.code, &Reason) == true, Reason)
	AssertEqual("unlocked", VaultHome_Restart(Home, "other"))
	AssertEqual("typed in B typed away", KL_Enc_Decrypt(Two.second.row) . " " . KL_Enc_Decrypt(Away.row),
		"the vault that is left brings its own key and the one it had taken in")
	Ids := KL_Vault_KnownIds()
	for Id in [Two.first.id, Two.second.id, Away.id]
		AssertContains(Ids, Id)
	AssertEqual(50, StrLen(Ids))
}
Test("Vault losses: a device that changes vault keeps every key it could read (vault-losses)",
	VaultHome_Run.Bind(_KLVL_FormerOfAnother))





; ================================
; ================================
; ======= 2/ Missing parts =======
; ================================
; ================================

_KLVL_NotStored(Home) {
	DirDelete(Home.Local, true)
	Reason := "stale"
	AssertEqual("", _KL_Vault_DeviceKey(true, &Reason), "a key that was not written is not used")
	AssertEqual("store-failed", Reason)
	AssertEqual("", KL_Vault_Create(&Reason))
	AssertEqual("store-failed", Reason)
	AssertFalse(FileExist(KL_VAULT_FilePath), "no vault is left that this device could not open")
	AssertEqual(1, JournalHome_Logged(Home, "[Keystats] This device's vault key could not be stored ("))
}
Test("Vault losses: a device key that cannot be stored makes no vault (vault-losses)", VaultHome_Run.Bind(_KLVL_NotStored))

_KLVL_Answers(Home) {
	Reason := "stale"
	AssertEqual("", _KL_Vault_OwnCopy(&Reason))
	AssertEqual("", _KL_Vault_CurrentFile(&Reason, &Lost))
	AssertEqual("absent 0", Reason . " " . Lost)
	AssertEqual("", KL_Vault_ParseRecoveryCode(5, &Reason))
	AssertEqual("malformed", Reason)
	VaultHome_Block(KL_VAULT_CopyPath)
	AssertEqual("", _KL_Vault_OwnCopy(&Reason))
	DirDelete(KL_VAULT_CopyPath)
	VaultHome_Block(KL_VAULT_FilePath)
	AssertEqual("", _KL_Vault_CurrentFile(&Reason, &Lost))
	DirDelete(KL_VAULT_FilePath)
	AssertTrue(KL_Vault_Create() != "")
	File := KL_Vault_ParseFile(VaultHome_Text(KL_VAULT_FilePath))
	AssertTrue(_KL_Vault_Publish(File, &Reason) == true)
	AssertEqual("", _KL_Vault_OpenLine(File, Buffer(32, 7), &Reason))
	AssertEqual("needs-recovery", Reason)
	AssertEqual("", _KL_Vault_KeysOf(File, Buffer(32, 7), &Reason))
	File["former_order"].Push("00000000000000ee")
	File["former"]["00000000000000ee"] := "x"
	AssertEqual("", _KL_Vault_KeysOf(File, _KL_Vault_DeviceKey(false, &Reason), &Reason), "all its keys, or none")
	AssertEqual("", KL_Vault_MacKeyFor("00000000000000ee") . KL_Vault_KeyFor("00000000000000ee"))
	KL_Vault_ResetForTest()
	AssertEqual("", KL_VAULT_State . KL_Vault_KnownIds() . KL_VAULT_FolderId . KL_VAULT_LockedReason, "a new process knows no key")
}
Test("Vault losses: a part that is missing answers nothing, with its reason (vault-losses)", VaultHome_Run.Bind(_KLVL_Answers))

_KLVL_StoredKey(Home) {
	AssertTrue(KL_Vault_Create() != "")
	VaultHome_Put(KL_VAULT_DeviceKeyPath, " `t" . VaultHome_Text(KL_VAULT_DeviceKeyPath) . "`r`n")
	AssertEqual("unlocked", VaultHome_Restart(Home), "a key file a person opened and saved")
	AssertEqual("ZZZG", _KL_Vault_Base32(Buffer(2, 0xFF)), "one bit left over is still written")
}
Test("Vault losses: a file left by a crash refuses no later write (vault-losses)",
	ChildCases_Run.Bind("private/vault_writes_body.ahk", 1))

Test("Vault losses: a new process knows nothing yet (vault-losses)", ChildCases_Run.Bind("private/vault_start_body.ahk", 5))

Test("Vault losses: the device key reads whatever surrounds it (vault-losses)", VaultHome_Run.Bind(_KLVL_StoredKey))





; ========================
; ========================
; ======= 3/ Words =======
; ========================
; ========================

; What Callback throws: "type number message, extra".
_KLVL_Said(Callback) {
	Failure := VaultHome_Thrown(Callback)
	return Type(Failure) . " " . (Failure is OSError ? Failure.Number . " " : "") . Failure.Message . ", " . Failure.Extra
}

_KLVL_Refusals(Home) {
	Short := Buffer(5, 1)
	AssertEqual("ValueError KL_Vault_MacKey: a data key is 32 bytes, ", _KLVL_Said(() => KL_Vault_MacKey(Short)))
	AssertEqual("ValueError KL_Vault_KeyId: a data key is 32 bytes, ", _KLVL_Said(() => KL_Vault_KeyId(Short)))
	AssertEqual("ValueError KL_Vault_Wrap: invalid field, ", _KLVL_Said(() => KL_Vault_Wrap("x", "", "", Short)))
	AssertEqual("ValueError KL_Vault_RecoveryCode: a secret is 20 bytes, ", _KLVL_Said(() => KL_Vault_RecoveryCode(Short)))
	for Row in [[() => KL_Vault_Pbkdf2(Short, Short, 0), "PBKDF2 refused"], [() => _KL_Vault_SealText(Short, "x"), "AES refused"]] {
		Said := _KLVL_Said(Row[1])
		AssertEqual("OSError 0 ", SubStr(Said, 1, 10))
		AssertContains(Said, Row[2])
	}
	KL_Vault_ResetForTest()
	AssertEqual("Error KL_Vault_Load: call KL_Vault_Init first, ", _KLVL_Said(() => KL_Vault_Load()))
}
Test("Vault losses: a refusal names what was wrong (vault-losses-words)", VaultHome_Run.Bind(_KLVL_Refusals))

_KLVL_Lines(Home) {
	Said(Text) => AssertEqual(1, JournalHome_Logged(Home, "[Keystats] " . Text), Text)
	Code := KL_Vault_Create()
	Said("Metrics vault: file " . KL_VAULT_FilePath . ".")
	Said("Metrics vault created.")
	AssertTrue(KL_Vault_RenewRecovery() != "")
	Said("Metrics vault: a new recovery code replaces the previous one.")
	AssertEqual("unlocked", VaultHome_Restart(Home))
	Said("Metrics vault unlocked.")
	File := KL_Vault_ParseFile(VaultHome_Text(KL_VAULT_FilePath))
	_KL_Vault_AddLine(File, "former", "former_order", "00000000000000ee", _KL_Vault_Seal(Buffer(32, 9), Buffer(32, 3)))
	_KL_Vault_Unlock(KL_VAULT_FolderKey, File)
	Said("The former folder key 00000000000000ee could not be opened (unknown-key).")
	Code := KL_Vault_RenewRecovery()
	VaultHome_Restart(Home, "other")
	AssertTrue(KL_Vault_UnlockWithRecovery(Code))
	Said("Metrics vault opened with the recovery code.")
	AssertTrue(KL_VaultKeeper_Note() == true)
	DirDelete(Home.Metrics, true)
	AssertFalse(_KL_Vault_Publish(File, &Reason))
	Said("The vault file could not be written (")
}
Test("Vault losses: each step of the vault leaves its line in the log (vault-losses-words)", VaultHome_Run.Bind(_KLVL_Lines))
