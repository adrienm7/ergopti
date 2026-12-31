; tests/unit/core/fs/test_empty_byte_write.ahk

; ==============================================================================
; MODULE: Empty Byte Write
; DESCRIPTION:
; FSWriteBytesStrict writes the bytes it is given, none included. The native write
; refuses a length of zero, so an empty buffer emptied the file and then threw.
; FSRequireLength tells a write that a full disk lost when the file closed.
; ==============================================================================

#Requires AutoHotkey v2.0

_TEBW_EmptyBuffer() {
	Dir := A_Temp . "\test_empty_byte_write_" . A_ScriptHwnd . "_" . A_TickCount
	DirCreate(Dir)
	try {
		Existing := Dir . "\existing.bin", Fresh := Dir . "\fresh.bin"
		FileAppend("old", Existing, "UTF-8-RAW")
		FSWriteBytesStrict(Existing, Buffer(0))
		AssertEqual(0, FileGetSize(Existing), "an empty buffer leaves an empty file")
		FSWriteBytesStrict(Fresh, Buffer(0))
		AssertEqual(0, FileGetSize(Fresh), "a new file is created empty")
		Bytes := Buffer(2, 0)
		NumPut("UChar", 0xEF, "UChar", 0x00, Bytes)
		FSWriteBytesStrict(Existing, Bytes)
		Written := FileRead(Existing, "RAW")
		AssertEqual(2, Written.Size, "bytes are still written whole")
		AssertEqual(0xEF, NumGet(Written, 0, "UChar"))
		AssertEqual(0x00, NumGet(Written, 1, "UChar"))
	} finally DirDelete(Dir, true)
}
Test("file system: an empty byte write empties the file without failing (empty-byte-write)", _TEBW_EmptyBuffer)

_TEBW_LostBytes() {
	Path := A_Temp . "\test_lost_bytes_" . A_ScriptHwnd . "_" . A_TickCount
	Handle := FileOpen(Path, "w")
	try {
		; Fewer bytes than AutoHotkey keeps in memory before it writes to the disk
		Handle.RawWrite(Buffer(3, 0x41))
		FSRequireLength(Handle, 3, Path)
		AssertEqual(3, FileGetSize(Path), "the bytes in memory reached the disk")
		Handle.RawWrite(Buffer(3, 0x42))
		AssertThrows(() => FSRequireLength(Handle, 7, Path), "a byte the disk did not take")
	} finally {
		Handle.Close()
		FileDelete(Path)
	}
}
Test("file system: bytes a full disk lost are no finished write (full-disk-write)", _TEBW_LostBytes)
