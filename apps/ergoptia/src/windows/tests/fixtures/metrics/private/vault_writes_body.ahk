; tests/fixtures/metrics/private/vault_writes_body.ahk

; ==============================================================================
; MODULE: Vault Writes Child
; DESCRIPTION:
; The temporary name the vault gives each file it writes: this process's own, and
; another one each time, so that a file left by a crash refuses no later write. The
; file system is a recorded double.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include ../child_harness.ahk
#Include ../../../../metrics/engine/privacy/vault.ahk

FSWriteReplaceOwned(Path, Text, Suffix, &Detail) => (Detail := "why", Called("write", Path, Text, StrReplace(Suffix, A_ScriptHwnd, "HWND")))

Case_Names() {
	Detail := ""
	Same(1, _KL_Vault_Replace("a", "text", &Detail))
	Same("why", Detail)
	Child.answers["write"] := 0
	Same(0, _KL_Vault_Replace("a", "text", &Detail))
	_KL_Vault_Replace("b", "other", &Detail)
	Same("write a text .HWND-1.tmp, write a text .HWND-2.tmp, write b other .HWND-3.tmp", Calls())
}

Child_RunCases(() => 0, Case_Names)
