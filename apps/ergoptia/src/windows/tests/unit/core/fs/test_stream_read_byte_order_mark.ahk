; tests/unit/core/fs/test_stream_read_byte_order_mark.ahk

; ==============================================================================
; MODULE: Streamed Read Byte Order Mark
; DESCRIPTION:
; FSOpenRead stands after a leading byte order mark, and its position says so: the
; at-rest migration counts its bytes from there. The writer adds no mark, so a
; streamed copy holds the content alone, and a plain file is copied byte for byte.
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
		AssertEqual(3, Reader.Pos, "the position counts the mark's three bytes")
		AssertEqual("S", Reader.Read(1), "the mark is no content")
		AssertEqual(4, Reader.Pos)
		AssertEqual("ELECT 1;", Reader.Read())
	} finally Reader.Close()
}

_TSBM_CopyMarked(Path) {
	Copy := Path . ".copy"
	try {
		Reader := FSOpenRead(Path), Writer := FSOpenWrite(Copy)
		try Writer.Write(Reader.Read())
		finally Reader.Close(), Writer.Close()
		AssertEqual(12, FileGetSize(Path), "the fixture holds the mark and nine bytes")
		AssertEqual(9, FileGetSize(Copy), "a streamed copy holds the content alone")
		AssertEqual(Ord("S"), NumGet(FileRead(Copy, "RAW"), 0, "UChar"))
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

Test("file system: a streamed read stands after the byte order mark (stream-read-bom)",
	() => _TSBM_WithFile(Chr(0xFEFF) . "SELECT 1;", _TSBM_ReadMarked))
Test("file system: a streamed copy holds the content without the mark (stream-read-bom)",
	() => _TSBM_WithFile(Chr(0xFEFF) . "SELECT 1;", _TSBM_CopyMarked))
Test("file system: a streamed read of a plain file is unchanged (stream-read-bom)",
	() => _TSBM_WithFile("SELECT 1;", _TSBM_ReadPlain))
