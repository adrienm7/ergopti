; tests/unit/metrics/engine/privacy/test_vault_steps.ahk

; ==============================================================================
; MODULE: Vault Step Tests
; DESCRIPTION:
; What each step of the vault answers when it did its work, when it had none to do
; and when Windows refuses its part.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include %A_ScriptDir%/support/metrics/vault_home.ahk
#Include %A_ScriptDir%/support/metrics/child_cases.ahk

Test("Vault steps: a device key Windows does not protect is never written (vault-steps)",
	ChildCases_Run.Bind("private/vault_store_body.ahk", 1))

_KLVP_Twice(Home) {
	Path := KL_VAULT_FilePath
	AssertEqual("KL_Vault_Init: the metrics vault is already initialized",
		VaultHome_Thrown(() => KL_Vault_Init(Home.Root . "\second", Home.Root . "\second")).Message)
	AssertEqual(Path, KL_VAULT_FilePath, "the vault in use keeps its files")
}
Test("Vault steps: one process opens one metrics folder (vault-steps)", VaultHome_Run.Bind(_KLVP_Twice))

_KLVP_Adopted(Home) {
	Code := KL_Vault_Create(), Reason := "stale"
	Text := KL_Vault_TransferText()
	AssertTrue(VaultHome_Restart(Home) == "unlocked")
	; The statistics of this very vault come back: there is no key to take in
	Written := VaultHome_Text(KL_VAULT_FilePath)
	AssertTrue(KL_Vault_Adopt(KL_Vault_OpenTransfer(Text, Code), &Reason) == true)
	AssertEqual("", Reason, "a success has no reason")
	AssertEqual(Written, VaultHome_Text(KL_VAULT_FilePath))
	AssertTrue(_KL_Vault_Recover(KL_Vault_ParseFile(Text), "ABCD", &Reason) == "")
	AssertEqual("malformed", Reason)
}
Test("Vault steps: statistics of this vault bring no key (vault-steps)", VaultHome_Run.Bind(_KLVP_Adopted))

_KLVP_Kept(Home) {
	KLVaultKeeper.ports := Map("opened", () => 0, "remind", () => 0)
	AssertTrue(KL_VaultKeeper_Create() == true)
	AssertTrue(KL_VaultKeeper_Note() == true)
	AssertTrue(KL_VaultKeeper_IsNoted() == true)
}
Test("Vault steps: a vault that is made and noted says so (vault-steps)", VaultHome_Run.Bind(_KLVP_Kept))
