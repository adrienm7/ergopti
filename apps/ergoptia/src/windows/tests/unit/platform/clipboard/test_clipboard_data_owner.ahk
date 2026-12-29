; tests/unit/platform/clipboard/test_clipboard_data_owner.ahk

; ==============================================================================
; MODULE: Clipboard Data Owner
; DESCRIPTION:
; The holder description of the Windows clipboard adapter (clipboard.ahk) also
; names whose data the clipboard holds: after this process writes, a failure log
; can tell the user's own copy from the driver's payload by that process name.
; ==============================================================================

#Requires AutoHotkey v2.0

_CBO_DataOwnerIsNamed() {
	_CBT_WithClipboard(_Body)
	_Body() {
		AssertTrue(CB_Write("owned by this process"), "setup: this process writes the clipboard")
		Own := ProcessGetName(DllCall("Kernel32\GetCurrentProcessId", "UInt"))
		Info := 0
		_CBT_Eventually(() => (Info := CB_DescribeClipboardHolder())["hwnd"] == 0)
		AssertEqual(Own, Info["owner_process"], "the data owner is this process")
		AssertContains(Info["summary"], "; data owner " . Own, "and the summary names it")
	}
}
Test("clipboard data owner: the process whose data the clipboard holds is named", _CBO_DataOwnerIsNamed)
