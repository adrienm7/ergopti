; tests/unit/metrics/engine/privacy_edges/test_stale_answers.ahk

; ==============================================================================
; MODULE: Answers Over a Used Variable Tests
; DESCRIPTION:
; A caller may hand over a variable that still holds the answer of an earlier call.
; What a function says there is about this call alone: a reason that stayed would
; name a refusal that never was, and a verdict that stayed would open a field.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include %A_ScriptDir%/support/metrics/vault_home.ahk

_STAN_Vault(Home) {
	; Its last byte is odd: the last bit of the code counts too
	Secret := Buffer(KL_VAULT_RECOVERY_BYTES, 1), Reason := "stale"
	Read := KL_Vault_ParseRecoveryCode(KL_Vault_RecoveryCode(Secret), &Reason)
	AssertEqual("", Reason, "a code that is right")
	AssertEqual(KL_Vault_Hex(Secret), KL_Vault_Hex(Read))
	Reason := "stale"
	AssertEqual("", _KL_Vault_OwnCopy(&Reason))
	AssertEqual("", Reason, "a device without a copy")
	Reason := "stale"
	AssertTrue(_KL_Vault_DeviceKey(true, &Reason) is Buffer)
	AssertEqual("", Reason, "a key that was just made")
	AssertTrue(KL_Vault_Create(&Reason) != "", Reason)
	Reason := "stale"
	AssertTrue(KL_Vault_ParseFile(FileRead(KL_VAULT_FilePath, "UTF-8"), &Reason) is Map)
	AssertEqual("", Reason, "a file that is whole")
	Reason := "stale"
	AssertTrue(KL_Vault_Unwrap(KL_Enc_Encrypt("words"), KL_Vault_MacKeyFor, &Reason) is Map)
	AssertEqual("", Reason, "an envelope that opens")
	Reason := "stale"
	AssertEqual("done", _KL_Transfer_WithWork((Work) => "done", &Reason))
	AssertEqual("", Reason, "a transfer that went well")
}
Test("Stale answers: a vault that opens gives no reason (stale-answers)", VaultHome_Run.Bind(_STAN_Vault))

_STAN_Password() {
	Conclusive := true
	AssertEqual(false, KL_PwClassStyleVerdict("Chrome_RenderWidgetHostHWND", 0, &Conclusive))
	AssertEqual(false, Conclusive, "a control Windows alone cannot tell")
	Conclusive := true
	AssertEqual(false, KL_DetectPasswordCheap(0x7FFFFFF0, &Conclusive))
	AssertEqual(false, Conclusive, "a window that is gone")
	Secure := false
	AssertEqual(false, KL_TryGetPwCachedVerdict(0x7FFFFFF0, -1, "", &Secure))
	AssertEqual(true, Secure, "a field nobody judged is held secure")
}
Test("Stale answers: a field that cannot be judged is never open (stale-answers)", _STAN_Password)

_STAN_Categories() {
	Categories := Map("stale.exe", 1)
	AssertEqual(true, KL_AppCat_Load("C:\nowhere\app_categories.json", &Categories, (*) => "", (*) => false, (*) => 1, &Model))
	AssertEqual(false, Categories.Has("stale.exe"), "only what the store holds")
	AssertTrue(Categories.Count > 0)
}
Test("Stale answers: the categories are those of the file alone (stale-answers)", _STAN_Categories)

; The marker's place is held: its text does not stay beside it.
_STAN_Marker(Home) {
	Path := Home.Local . "\marker.txt", Paused := KLMigration.paused
	FileAppend("before", Path)
	Held := FileOpen(Path, "r-d")
	KLMigration.paused := false
	try AssertEqual(false, _KL_Mig_CommitMarker(Path, "after"))
	finally Held.Close(), KLMigration.paused := Paused
	Left := ""
	loop files Home.Local . "\marker*"
		Left .= A_LoopFileName . "=" . FileRead(A_LoopFileFullPath) . " "
	AssertEqual("marker.txt=before ", Left)
}
Test("Stale answers: a marker that is refused leaves nothing beside it (stale-answers)", VaultHome_Run.Bind(_STAN_Marker))
