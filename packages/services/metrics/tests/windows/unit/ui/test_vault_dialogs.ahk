; tests/unit/metrics/ui/test_vault_dialogs.ahk

; ==============================================================================
; MODULE: Vault Dialogs Tests
; DESCRIPTION:
; The windows of the system the vault rows open when no test stands in for them,
; in a process of their own.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include %A_ScriptDir%/support/metrics/child_cases.ahk

Test("Vault dialogs: each row opens its own window and hands back the answer (vault-dialogs)",
	ChildCases_Run.Bind("private\vault_dialogs_body.ahk", 4))
