; tests/fixtures/metrics/transfer/identity_body.ahk

; ==============================================================================
; MODULE: Statistics Copy Identity Child
; DESCRIPTION:
; Whether the chosen folder is the live one: two files are one only when all three
; numbers Windows gives them agree. Those numbers are a double here.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include ../child_harness.ahk
#Include ../../../../metrics/adapters/transfer_files.ahk

FSHandleSnapshot(Handle) => Child.answers["files"].RemoveAt(1)

Case_Identity() {
	Known(Volume, High, Low) => Map("ok", true, "volume", Volume, "index_high", High, "index_low", Low)
	Compare(First, Second) {
		Child.answers["files"] := [First, Second]
		return KL_TransferFiles_Same(A_ScriptFullPath, A_ScriptFullPath)
	}
	Same(true, Compare(Known(1, 2, 3), Known(1, 2, 3)))
	for Other in [Known(2, 2, 3), Known(1, 3, 3), Known(1, 2, 4)]
		Same(false, Compare(Known(1, 2, 3), Other), "number " . A_Index)
	Same(false, Compare(Known(1, 11, 1), Known(1, 1, 11)))
	Same(false, Compare(Known(11, 1, 1), Known(1, 11, 1)), "digits that only read alike")
	try Said := "" . Compare(Known(1, 2, 3), Map("ok", false))
	catch Error as Failure
		Said := Failure.Message
	Same("the identity of '" . A_ScriptFullPath . "' cannot be read", Said, "an unknown file is never taken for another")
}

Child_RunCases(() => 0, Case_Identity)
