; tests/unit/metrics/engine/privacy/test_transfer_folder_name.ahk

; ==============================================================================
; MODULE: Statistics Transfer Folder Name Tests
; DESCRIPTION:
; A destination whose name is a folder's: the export and the daily copy are refused
; and leave nothing behind.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include %A_ScriptDir%/support/metrics/child_cases.ahk

Test("Transfer folder name: a name that is a folder's is refused, and nothing goes inside (transfer-folder-name)",
	ChildCases_Run.Bind("transfer/folder_name_body.ahk", 4))
