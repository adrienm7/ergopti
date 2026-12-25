; tests/unit/apps/test_encryptor_empty_file.ahk

; ==============================================================================
; MODULE: Encryptor Empty File
; DESCRIPTION:
; An empty file is encrypted and comes back empty. The native write refuses a
; length of zero, so the decryption of an empty file failed once its password was
; accepted, and the user could never get the file back.
; ==============================================================================

#Requires AutoHotkey v2.0

_TEEF_RoundTrip() {
	global _SharedDir
	Envelope := Encryptor_LoadFormat(_SharedDir)
	Dir := A_Temp . "\test_encryptor_empty_" . A_ScriptHwnd . "_" . A_TickCount
	DirCreate(Dir)
	try {
		FileAppend("", Dir . "\empty.bin", "UTF-8-RAW")
		AssertEqual(0, FileGetSize(Dir . "\empty.bin"), "the fixture is empty")
		AssertEqual("converted", Encryptor_ConvertFile(Envelope, "encrypt", Dir . "\empty.bin", Dir . "\empty.bin.enc", "pw"))
		AssertTrue(FileGetSize(Dir . "\empty.bin.enc") > 0, "the container holds its header and tag")
		AssertEqual("converted", Encryptor_ConvertFile(Envelope, "decrypt", Dir . "\empty.bin.enc", Dir . "\back.bin", "pw"))
		AssertEqual(0, FileGetSize(Dir . "\back.bin"), "the file comes back empty")
	} finally DirDelete(Dir, true)
}
Test("(encryptor-empty-file) an empty file is encrypted and comes back empty", _TEEF_RoundTrip)
