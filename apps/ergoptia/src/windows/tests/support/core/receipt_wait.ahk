; tests/support/core/receipt_wait.ahk

; ==============================================================================
; MODULE: Wait For A Receipt
; DESCRIPTION:
; What a fixture that runs without the test framework reads from another process.
; A receipt's name appears before its publisher, or a scanner, lets go of the file: a
; read at that instant is refused (sharing violation), and is asked again here.
; ==============================================================================

#Requires AutoHotkey v2.0

; Waits for a receipt that can be read, and reads it.
; @param {String} Path The receipt, published under its name once complete.
; @param {String} Missing What the test says when it never comes.
; @param {Integer} BoundMs How long a hang lasts; the suite's settle bound by default.
; @returns {String} Its text.
TestAwaitReceipt(Path, Missing, BoundMs := EnvGet("ERGOPTI_TEST_SETTLE_MS")) {
	Started := A_TickCount
	loop {
		Refusal := "no file"
		if FileExist(Path) {
			try return FileRead(Path, "UTF-8")
			catch OSError as Err
				Refusal := Err.Message
		}
		if A_TickCount - Started >= BoundMs
			throw Error(Missing . " (" . Refusal . ")")
		Sleep(10)
	}
}
