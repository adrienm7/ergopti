; tests/unit/core/fs/refusals/test_new_file_publication_steps.ahk

; ==============================================================================
; MODULE: New File Publication Steps
; DESCRIPTION:
; Each step of the publication of a new file fails in turn, over a stand-in of
; Windows (new_file_publication_body.ahk): nothing is published, the private copy
; is deleted through its own handle, and every handle is closed once.
; ==============================================================================

#Requires AutoHotkey v2.0
#Include %A_LineFile%\..\..\..\..\..\support\core\report_child.ahk

; What a publication tells: its receipt, the bytes copied, the handles left open and its calls.
_NfpStep_Line(Receipt, Copied, Calls, Open := 0) {
	return Receipt . " copied=" . Copied . " open=" . Open . " faults= calls= open:C:\in\stage.bin" . Calls
}

_NfpStep_Steps() {
	Named := " create rename:<C:\out>\new.bin/32", Reopened := Named . " close open:<C:\out>\new.bin"
	Expected := ["whole", _NfpStep_Line("1,100000", 100000, Reopened), "empty", _NfpStep_Line("1,0", 0, Reopened),
		"here", _NfpStep_Line("1,10", 10, " create rename:HERE\new.bin/24 close open:HERE\new.bin"),
		"siblings", "1 <C:\out>\new.bin.STAGE 1", "no name", _NfpStep_Line("0,0", 0, ""),
		; A file of a drive's root: "D:" alone would name the folder last current on it.
		"root", _NfpStep_Line("1,100000", 100000, " create rename:D:\new.bin/20 close open:D:\new.bin"),
		"open1", _NfpStep_Line("0,0", 0, ""), "raise open1", _NfpStep_Line("0,0", 0, ""), "create", _NfpStep_Line("0,0", 0, " create"),
		"write", _NfpStep_Line("0,0", 65536, " create delete close"), "short write", _NfpStep_Line("0,0", 65535, " create delete close"),
		"read", _NfpStep_Line("0,0", 0, " create delete close"),
		; Nothing is left to delete once the copy has its final name.
		"raise delete", _NfpStep_Line("1,100000", 100000, Reopened),
		"close", _NfpStep_Line("0,0", 100000, Named . " close", 1), "raise close", _NfpStep_Line("0,0", 100000, Named . " close", 1),
		"deleted", "1", "not deleted", "0", "delete raised", "0"]
	for Step in ["flush", "no answer writer", "snapshot writer", "size"]
		Expected.Push(Step, _NfpStep_Line("0,0", 100000, " create delete close"))
	for Step in ["rename", "raise rename"]
		Expected.Push(Step, _NfpStep_Line("0,0", 100000, Named . " delete close"))
	; The published file is reopened: another one in its place is no success.
	for Step in ["open2", "raise open2", "no answer reader", "snapshot reader", "another volume", "another index_high", "another index_low", "another size"]
		Expected.Push(Step, _NfpStep_Line("0,0", 100000, Reopened))
	AssertChildReport(Expected, TestReportOfChild("fixtures\core\fs\new_file_publication_body.ahk"))
}
Test("new file publication: a step Windows refuses publishes nothing and leaves nothing (new-file-refusals)", _NfpStep_Steps)
