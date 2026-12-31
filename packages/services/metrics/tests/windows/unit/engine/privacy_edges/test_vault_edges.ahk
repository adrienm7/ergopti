; tests/unit/metrics/engine/privacy_edges/test_vault_edges.ahk

; ==============================================================================
; MODULE: Vault Edge Tests
; DESCRIPTION:
; What a refusal of the vault names, a vault that lost this device's line everywhere,
; and the lines of one vault, which are carried over exactly as they are.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include %A_ScriptDir%/support/metrics/vault_home.ahk

_KLVE_Names(Home) {
	Short := Buffer(5, 1)
	for Name, Callback in Map("KL_Vault_Pbkdf2", () => KL_Vault_Pbkdf2(Short, Short, 0), "_KL_Vault_SealText", () => _KL_Vault_SealText(Short, "x"))
		AssertEqual(Name, VaultHome_Thrown(Callback).What, "a refusal names its function")
}
Test("Vault edges: a refusal of Windows names where it happened (vault-edges)", VaultHome_Run.Bind(_KLVE_Names))

; Both the synced file and this device's copy lost the line that opens the vault here.
_KLVE_LineLostTwice(Home) {
	KL_Vault_Load()
	AssertTrue(KL_Vault_Create() != "")
	Without := RegExReplace(VaultHome_Text(KL_VAULT_FilePath), "device:[^\n]+\n")
	VaultHome_Put(KL_VAULT_FilePath, Without), VaultHome_Put(KL_VAULT_CopyPath, Without)
	AssertEqual("locked", VaultHome_Restart(Home))
	AssertEqual("needs-recovery", KL_VAULT_LockedReason, "the code is asked for")
	AssertEqual(Without, VaultHome_Text(KL_VAULT_FilePath), "the file is left as it is")
}
Test("Vault edges: a line lost everywhere asks for the recovery code (vault-edges)", VaultHome_Run.Bind(_KLVE_LineLostTwice))

_KLVE_CarriedAsIs(Home) {
	KL_Vault_Load()
	AssertTrue(KL_Vault_Create() != "")
	Key := KL_VAULT_FolderKey, Reason := "", Changed := false
	VaultFile := _KL_Vault_NewFile(KL_VAULT_FolderId), Copy := _KL_Vault_NewFile(KL_VAULT_FolderId)
	Line := _KL_Vault_Seal(_KL_Vault_FormerKey(Key), Buffer(32, 3))
	_KL_Vault_AddLine(Copy, "former", "former_order", "00000000000000ee", Line)
	AssertTrue(_KL_Vault_KeepFormer(VaultFile, Key, Copy, _KL_Vault_DeviceKey(false, &Reason), &Changed, &Reason),
		"no line of this device is needed: it is the same vault")
	AssertTrue(Changed)
	AssertEqual(Line, VaultFile["former"]["00000000000000ee"])
}
Test("Vault edges: a former line of the same vault is carried as it is (vault-edges)", VaultHome_Run.Bind(_KLVE_CarriedAsIs))

_KLVE_NothingToSay(Home) {
	KL_Vault_Load()
	AssertTrue(KL_Vault_Create() != "")
	AssertEqual("unlocked", VaultHome_Restart(Home))
	AssertEqual(0, JournalHome_Logged(Home, "[WARNING]"), "an ordinary start warns of nothing")
}
Test("Vault edges: an ordinary start warns of nothing (vault-edges)", VaultHome_Run.Bind(_KLVE_NothingToSay))
