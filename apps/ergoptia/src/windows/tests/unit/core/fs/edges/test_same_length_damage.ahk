; tests/unit/core/fs/edges/test_same_length_damage.ahk

; ==============================================================================
; MODULE: Damaged Texts As Long As Their Reading
; DESCRIPTION:
; A character cut in the middle is read as « � », whose three bytes may be as many
; as the damaged ones: the count alone would accept another text than the file's.
; ==============================================================================

#Requires AutoHotkey v2.0

_SLD_Damaged() {
	Path := A_Temp . "\ergopti_same_length_" . ProcessExist() . "_" . A_TickCount . ".txt"
	Read(Bytes) {
		Raw := Buffer(Bytes.Length)
		for Index, Byte in Bytes
			NumPut("UChar", Byte, Raw, Index - 1)
		File := FileOpen(Path, "w")
		File.RawWrite(Raw), File.Close()
		return FSReadUtf8Exact(Path)
	}
	try {
		AssertExact("😀x", Read([0xF0, 0x9F, 0x98, 0x80, 0x78]), "control: a whole character")
		AssertExact("�x", Read([0xEF, 0xBF, 0xBD, 0x78]), "control: the replacement character itself")
		AssertExact(0, Read([0xF0, 0x9F, 0x98, 0x78]), "a cut character that reads as many bytes long")
		AssertExact(0, Read([0xF0, 0x9F, 0x98]), "the same at the end of the file")
	} finally {
		if FileExist(Path)
			FileDelete(Path)
	}
}
Test("exact reader: a damaged text as long as its reading is refused (same-length-damage)", _SLD_Damaged)
