; tests/unit/core/fs/test_stream_read_byte_order_mark.ahk

; ==============================================================================
; MODULE: Streamed Read Byte Order Mark
; DESCRIPTION:
; FSOpenRead hands over every byte of the file, a leading byte order mark
; included, so a streamed rewrite is byte exact and a position read from the
; handle is the byte count of what was read. AutoHotkey opens a marked file after
; its mark: the at-rest migration dropped it and resumed three bytes too early.
; ==============================================================================

#Requires AutoHotkey v2.0

; Writes raw bytes, then runs a body with the path.
_TSBM_WithFile(Text, Body) {
	Path := A_Temp . "\test_stream_bom_" . A_ScriptHwnd . "_" . A_TickCount . ".sql"
	try {
		FileAppend(Text, Path, "UTF-8-RAW")
		Body.Call(Path)
	} finally {
		if FileExist(Path)
			FileDelete(Path)
	}
}

_TSBM_ReadMarked(Path) {
	Reader := FSOpenRead(Path)
	try {
		AssertEqual(0, Reader.Pos, "the stream starts at the first byte")
		First := Reader.Read(1)
		AssertEqual(0xFEFF, Ord(First), "the mark is content")
		AssertEqual(3, Reader.Pos, "a position counts the mark's three bytes")
		AssertEqual("SELECT 1;", Reader.Read())
	} finally Reader.Close()
}

_TSBM_CopyMarked(Path) {
	Copy := Path . ".copy"
	try {
		Reader := FSOpenRead(Path), Writer := FSOpenWrite(Copy)
		try Writer.Write(Reader.Read())
		finally Reader.Close(), Writer.Close()
		AssertEqual(12, FileGetSize(Path), "the fixture holds the mark and nine bytes")
		AssertEqual(12, FileGetSize(Copy), "a streamed copy keeps every byte")
		AssertEqual(0xEF, NumGet(FileRead(Copy, "RAW"), 0, "UChar"))
	} finally {
		if FileExist(Copy)
			FileDelete(Copy)
	}
}

_TSBM_ReadPlain(Path) {
	Reader := FSOpenRead(Path)
	try {
		AssertEqual(0, Reader.Pos)
		AssertEqual("SELECT 1;", Reader.Read(), "a file without a mark gains none")
	} finally Reader.Close()
}

Test("file system: a streamed read starts on the byte order mark (stream-read-bom)",
	() => _TSBM_WithFile(Chr(0xFEFF) . "SELECT 1;", _TSBM_ReadMarked))
Test("file system: a streamed copy keeps the byte order mark (stream-read-bom)",
	() => _TSBM_WithFile(Chr(0xFEFF) . "SELECT 1;", _TSBM_CopyMarked))
Test("file system: a streamed read of a plain file is unchanged (stream-read-bom)",
	() => _TSBM_WithFile("SELECT 1;", _TSBM_ReadPlain))
