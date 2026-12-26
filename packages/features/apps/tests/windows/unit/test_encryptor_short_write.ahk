; tests/unit/apps/test_encryptor_short_write.ahk

; ==============================================================================
; MODULE: Encryptor Short Write
; DESCRIPTION:
; A full disk can write only part of the converted bytes without raising. The
; byte count was ignored, so the truncated stage replaced the output and the
; conversion reported success: the earlier container of that name was lost.
; ==============================================================================

#Requires AutoHotkey v2.0

_ESW_Put(Path, Text) {
	FileAppend(Text, Path, "UTF-8-RAW")
}

; Runs one encryption over an existing output with the given stage write.
_ESW_Refuses(Write, Label) {
	global _SharedDir
	Dir := A_Temp . "\ergopti_test_encryptor_short_" . A_TickCount . "_" . Random(1, 999999)
	DirCreate(Dir)
	try {
		_ESW_Put(Dir . "\note.txt", "the user's plain text")
		_ESW_Put(Dir . "\note.txt.enc", "an earlier container")
		Envelope := Encryptor_LoadFormat(_SharedDir)
		AssertThrows(() => Encryptor_ConvertFile(Envelope, "encrypt", Dir . "\note.txt", Dir . "\note.txt.enc",
			"pass word", Write), Label . " must not report a conversion")
		AssertEqual("an earlier container", FileRead(Dir . "\note.txt.enc", "UTF-8"), Label . " keeps the output")
		AssertEqual("the user's plain text", FileRead(Dir . "\note.txt", "UTF-8"), Label . " keeps the input")
		Count := 0
		loop files Dir . "\*", "F"
			Count += 1
		AssertEqual(2, Count, Label . " leaves no stage behind")
	} finally DirDelete(Dir, true)
}

_ESW_ShortWrite() {
	_ESW_Refuses((Handle, Bytes) => Handle.RawWrite(Bytes, Bytes.Size - 1), "a short write")
}
Test("encryptor: a short write never replaces the output (encryptor-short-write)", _ESW_ShortWrite)

_ESW_FailedWrite() {
	Fail(Handle, Bytes) {
		throw OSError(112, -1, "No space left, by the test")
	}
	_ESW_Refuses(Fail, "a failed write")
}
Test("encryptor: a failed write never replaces the output (encryptor-short-write)", _ESW_FailedWrite)
