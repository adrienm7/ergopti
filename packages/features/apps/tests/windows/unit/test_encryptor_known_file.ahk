; tests/unit/apps/test_encryptor_known_file.ahk

; ==============================================================================
; MODULE: Encryptor Known File (Windows)
; DESCRIPTION:
; What apps/encryptor_core.ahk makes of one file whose bytes another program
; computed: the same text, password and salt sealed by OpenSSL's primitives at a
; cheap iteration count. The shared vectors prove the same at the full count,
; which costs seconds for each key.
; ==============================================================================

#Requires AutoHotkey v2.0
#Include %A_ScriptDir%/support/long_temp.ahk

; A password whose UTF-8 bytes are not its characters, and « secret text ».
global _EKF_PASSWORD := "pässwörd ★"
global _EKF_TEXT := "secret text"
global _EKF_SALT := "0011223344556677"
global _EKF_LEGACY := "53616c7465645f5f0011223344556677ed8dcaa6cfbfb4fe11f9fbe5ba5eb0a4"
global _EKF_CURRENT := "4572676f707469456e630201000003e8" . _EKF_LEGACY
	. "c08a302e932a02ca9f8d8b76fb714b7dcf4b3290b7f276a98e28772775c16355"

_EKF_Format() {
	global _SharedDir
	Envelope := Encryptor_LoadFormat(_SharedDir)
	Envelope["iterations"] := 1000
	return Envelope
}

_EKF_Bytes(Hex) {
	Out := Buffer(StrLen(Hex) // 2)
	loop Out.Size
		NumPut("UChar", Integer("0x" . SubStr(Hex, A_Index * 2 - 1, 2)), Out, A_Index - 1)
	return Out
}

_EKF_Hex(Bytes) {
	Out := ""
	loop Bytes.Size
		Out .= Format("{:02x}", NumGet(Bytes, A_Index - 1, "UChar"))
	return Out
}

_EKF_Read(Bytes) {
	AssertTrue(Bytes is Buffer, "the file opens")
	return StrGet(Bytes, Bytes.Size, "UTF-8")
}

TestEncryptorKnown_Bytes() {
	Envelope := _EKF_Format()
	Plain := Buffer(StrLen(_EKF_TEXT))
	StrPut(_EKF_TEXT, Plain, Plain.Size, "UTF-8")
	AssertEqual(_EKF_CURRENT, _EKF_Hex(Encryptor_Seal(Envelope, Plain, _EKF_PASSWORD, _EKF_Bytes(_EKF_SALT))),
		"the same text, password and salt make the same file")
	AssertEqual(_EKF_TEXT, _EKF_Read(Encryptor_Open(Envelope, _EKF_Bytes(_EKF_CURRENT), _EKF_PASSWORD)))
	AssertEqual(_EKF_TEXT, _EKF_Read(Encryptor_Open(Envelope, _EKF_Bytes(_EKF_LEGACY), _EKF_PASSWORD)),
		"a file of the former container opens too")
}
Test("encryptor known file: another program's bytes are written and read (bundled-apps)", TestEncryptorKnown_Bytes)

; Every byte is under the tag, the right password included: a file someone
; altered is refused whole, never opened in part.
TestEncryptorKnown_Altered() {
	Envelope := _EKF_Format()
	Size := StrLen(_EKF_CURRENT) // 2
	for Place, Offset in Map("the first byte of the text", 32, "the tag's first byte", Size - 32, "the last byte", Size - 1) {
		Altered := _EKF_Bytes(_EKF_CURRENT)
		NumPut("UChar", NumGet(Altered, Offset, "UChar") ^ 1, Altered, Offset)
		AssertEqual("", Encryptor_Open(Envelope, Altered, _EKF_PASSWORD), Place)
	}
	; The former container has its padding only, which this password breaks.
	AssertEqual("", Encryptor_Open(Envelope, _EKF_Bytes(_EKF_LEGACY), "wrong"))
}
Test("encryptor known file: an altered file or a wrong password opens nothing (bundled-apps)",
	TestEncryptorKnown_Altered)

_EKF_Put(Path, Hex) {
	Bytes := _EKF_Bytes(Hex)
	Handle := FileOpen(Path, "w")
	Handle.RawWrite(Bytes, Bytes.Size)
	Handle.Close()
}

TestEncryptorKnown_Answers() {
	Envelope := _EKF_Format()
	Dir := TestLongTemp() . "\ekf_" . A_TickCount
	DirCreate(Dir)
	try {
		_EKF_Put(Dir . "\new.enc", _EKF_CURRENT)
		_EKF_Put(Dir . "\old.enc", _EKF_LEGACY)
		FileAppend("earlier", Dir . "\there", "UTF-8-RAW")
		Answer(Source, Output) => Encryptor_ConvertFile(Envelope, "decrypt", Dir . Source, Dir . Output, "wrong")
		AssertEqual("refused", Answer("\new.enc", "\out"))
		AssertEqual("refused", Answer("\new.enc", "\there"))
		AssertEqual("refused", Answer("\old.enc", "\out"))
		; The user learns that the file is in the way before any password is
		; judged: another password would not help.
		AssertEqual("legacy_keeps_destination", Answer("\old.enc", "\there"))
		AssertEqual("earlier", FileRead(Dir . "\there", "UTF-8"))
		AssertEqual("", FileExist(Dir . "\out"))
	} finally DirDelete(Dir, true)
}
Test("encryptor known file: a wrong password is refused by name and writes nothing (bundled-apps)",
	TestEncryptorKnown_Answers)

; A format file someone damaged is no reason to open a file, nor to fail on one
; that is not ours: the sizes it states are used on our own containers only.
TestEncryptorKnown_DamagedSizes() {
	Envelope := _EKF_Format()
	Envelope["salt_bytes"] := "eight"
	AssertEqual("", Encryptor_Open(Envelope, _EKF_Bytes("706c61696e2066696c65"), "pw"),
		"a foreign file is refused before any size is read")
	; Such a salt puts the text before its own container, which holds no magic.
	Envelope["salt_bytes"] := -16
	AssertEqual("", Encryptor_Open(Envelope, _EKF_Bytes(SubStr(_EKF_CURRENT, 1, 96)), _EKF_PASSWORD),
		"no room is left for the inner magic")
	; The whole tag is in memory, but the file as stated ends one byte before.
	Envelope := _EKF_Format()
	Envelope["mac_bytes"] := 31
	Whole := _EKF_Bytes(_EKF_CURRENT)
	AssertEqual("", Encryptor_Open(Envelope, { Ptr: Whole.Ptr, Size: Whole.Size - 1 }, _EKF_PASSWORD),
		"a tag cut short proves nothing")
}
Test("encryptor known file: sizes a damaged format states open nothing (bundled-apps)",
	TestEncryptorKnown_DamagedSizes)
