; tests/unit/core/fs/edges/test_write_receipt_size.ahk

; ==============================================================================
; MODULE: What a Writer Receives
; DESCRIPTION:
; The writer of a file is handed the bytes of the text and its end, and tells how
; many it wrote: a buffer of another size would make a full write look partial.
; ==============================================================================

#Requires AutoHotkey v2.0
#Include %A_LineFile%\..\..\scratch_folder.ahk

_TWRS_Received(Folder) {
	Seen := []
	Whole(Handle, Bytes, ByteCount, &Written) {
		Seen.Push(Bytes.Size . " " . ByteCount . " " . NumGet(Bytes, Bytes.Size - 1, "UChar"))
		; A writer that trusts the buffer: all of it but the end.
		Written := Bytes.Size - 1
		return true
	}
	for Text, Expected in Map("abc", "4 3 0", "é", "3 2 0") {
		AssertEqual(true, FSWrite(Folder . "\a", Text, 0, 0, Whole), "the write is whole")
		AssertEqual(Expected, Seen.Pop())
	}
}
Test("file system: a writer receives the text and its end, nothing more (write-receipt-size)",
	() => CoreScratchFolder(_TWRS_Received))
