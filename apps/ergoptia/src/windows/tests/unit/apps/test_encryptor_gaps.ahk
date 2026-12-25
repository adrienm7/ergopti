; tests/unit/apps/test_encryptor_gaps.ahk

; ==============================================================================
; MODULE: Encryptor Boundaries (Windows)
; DESCRIPTION:
; What apps/encryptor_core.ahk refuses (another format, a bad password, a
; damaged or empty container, a destination it must not replace) and what the
; Encryptor dialogs of apps/bundled_apps.ahk say for each outcome.
; ==============================================================================

#Requires AutoHotkey v2.0
#Include %A_LineFile%\..\..\..\support\long_temp.ahk

; The shared format at a cheap iteration count.
_ENG_Format() {
	global _SharedDir
	Envelope := Encryptor_LoadFormat(_SharedDir)
	Envelope["iterations"] := 1000
	return Envelope
}

_ENG_Dir() {
	static Serial := 0
	Dir := TestLongTemp() . "\eng_" . A_TickCount . "_" . (++Serial)
	DirCreate(Dir)
	return Dir
}

_ENG_Bytes(Text) {
	Out := Buffer(StrLen(Text))
	loop parse Text
		NumPut("UChar", Ord(A_LoopField), Out, A_Index - 1)
	return Out
}

_ENG_Files(Dir) {
	Count := 0
	loop files Dir . "\*", "F"
		Count += 1
	return Count
}

TestEncryptorGaps_Format() {
	global _SharedDir
	Text := FileRead(_SharedDir . "\apps\data\encryptor\format.json", "UTF-8")
	Dir := _ENG_Dir()
	try {
		DirCreate(Dir . "\apps\data\encryptor")
		Said(Old, New) {
			File := Dir . "\apps\data\encryptor\format.json"
			if FileExist(File)
				FileDelete(File)
			Assert(InStr(Text, Old, true), "the fixture edits " . Old)
			FileAppend(StrReplace(Text, Old, New, true), File, "UTF-8-RAW")
			try {
				Encryptor_LoadFormat(Dir)
				return ""
			} catch as Err
				return Err.Message
		}
		for Key in ["magic", "version", "kdf_id", "envelope_magic", "salt_bytes", "cipher", "kdf", "kdf_digest",
				"iterations", "key_bytes", "iv_bytes", "mac", "mac_bytes", "mac_key_info", "encrypted_extension",
				"decrypted_fallback_suffix"] {
			Name := Key
			AssertContains(Said('"' . Name . '":', '"gone":'), "lacks " . Name . ".")
		}
		for Pair in [['"aes-256-cbc"', '"aes-128-cbc"'], ['"kdf": "pbkdf2"', '"kdf": "scrypt"'],
				['"kdf_digest": "sha256"', '"kdf_digest": "sha1"'], ['"hmac-sha256"', '"hmac-sha1"'],
				['"mac_bytes": 32', '"mac_bytes": 16']]
			AssertContains(Said(Pair[1], Pair[2]), "does not implement", Pair[2])
	} finally DirDelete(Dir, true)
}
Test("encryptor gaps: another format than the implemented one is refused (bundled-apps)", TestEncryptorGaps_Format)

TestEncryptorGaps_DestinationAndHeader() {
	Envelope := _ENG_Format()
	Check(Source, Mode, Destination) {
		Target := Encryptor_Destination(Envelope, Source)
		AssertEqual(Mode, Target["mode"], Source)
		AssertEqual(Destination, Target["destination"], Source)
	}
	Check("en", "encrypt", "en.enc")
	Check("C:\a.ENC", "decrypt", "C:\a")
	Check(".enc", "decrypt", ".enc_decrypted")
	Check("C:\d\.enc", "decrypt", "C:\d\.enc_decrypted")
	Check("d/.enc", "decrypt", "d/.enc_decrypted")
	Check("x.enc", "decrypt", "x")
	Envelope["iterations"] := 0x01020304
	Header := _Encryptor_Header(Envelope)
	AssertEqual(16, Header.Size)
	Out := ""
	loop 6
		Out .= NumGet(Header, 9 + A_Index, "UChar") . " "
	AssertEqual("2 1 1 2 3 4 ", Out, "version, KDF, then the count big-endian")
	AssertEqual("current", Encryptor_Kind(Envelope, Header))
	AssertEqual("legacy", Encryptor_Kind(Envelope, _ENG_Bytes("Salted__")))
	AssertEqual("foreign", Encryptor_Kind(Envelope, _ENG_Bytes("Salted_")), "too short to be either")
	AssertEqual("foreign", Encryptor_Kind(Envelope, _ENG_Bytes("ErgoptiEnc")))
}
Test("encryptor gaps: destinations, header bytes and container kinds (bundled-apps)",
	TestEncryptorGaps_DestinationAndHeader)

TestEncryptorGaps_SealAndOpen() {
	Envelope := _ENG_Format()
	Plain := _ENG_Bytes("secret text")
	for Password in ["", "a`nb", "a`rb", 1234] {
		Value := Password
		AssertThrows(() => Encryptor_Seal(Envelope, Plain, Value), "a password is one non-empty line")
	}
	AssertThrows(() => Encryptor_Seal(Envelope, Plain, "pw", Buffer(7, 0)), "the salt has its size")
	One := Encryptor_Seal(Envelope, Plain, "pw")
	Two := Encryptor_Seal(Envelope, Plain, "pw")
	AssertEqual(16 + 8 + 8 + 16 + 32, One.Size)
	AssertFalse(_Encryptor_Matches(One.Ptr, One.Size, Two), "each file has its own salt")
	Opened := Encryptor_Open(Envelope, One, "pw")
	AssertTrue(Opened.Size == 11 && _Encryptor_Matches(Opened.Ptr, Opened.Size, "secret text"))
	AssertEqual("", Encryptor_Open(Envelope, _ENG_Bytes("plain file"), "pw"), "a foreign file")
	AssertEqual("", Encryptor_Open(Envelope, _ENG_Bytes("Salted__12345678"), "pw"), "no ciphertext")
	AssertEqual("", Encryptor_Open(Envelope, _ENG_Bytes("Salted__123456781234567"), "pw"), "a partial block")
	Broken := Encryptor_Seal(Envelope, Plain, "pw")
	NumPut("UChar", 0x58, Broken, 16)
	AssertEqual("", Encryptor_Open(Envelope, Broken, "pw"), "no envelope after the header")
	AssertEqual("", Encryptor_Open(Envelope, _Encryptor_Header(Envelope), "pw"), "a bare header")
	Secret := _Encryptor_Derive(Envelope, "pw", _ENG_Bytes("12345678").Ptr)
	AssertEqual("", _Encryptor_Decrypt(Envelope, Secret, Plain.Ptr, 0))
	AssertEqual("", _Encryptor_Decrypt(Envelope, Secret, Plain.Ptr, 11))
	_Encryptor_Forget(Secret)
	Zero := 0
	loop Secret["key"].Size
		Zero += NumGet(Secret["key"], A_Index - 1, "UChar")
	AssertEqual(0, Zero, "the key is wiped once done")
}
Test("encryptor gaps: bad passwords and damaged containers are refused (bundled-apps)", TestEncryptorGaps_SealAndOpen)

; A container of the former, untagged format holding Text.
_ENG_Legacy(Envelope, Text, Password) {
	Sealed := Encryptor_Seal(Envelope, _ENG_Bytes(Text), Password)
	Legacy := Buffer(Sealed.Size - 16 - Envelope["mac_bytes"])
	BundledAppsNative_Copy(Legacy.Ptr, Sealed.Ptr + 16, Legacy.Size)
	return Legacy
}

_ENG_Put(Path, Bytes) {
	Handle := FileOpen(Path, "w")
	Handle.RawWrite(Bytes, Bytes.Size)
	Handle.Close()
}

TestEncryptorGaps_Publishing() {
	Envelope := _ENG_Format()
	Dir := _ENG_Dir()
	try {
		_ENG_Put(Dir . "\old.enc", _ENG_Legacy(Envelope, "hello", "pw"))
		AssertThrows(() => Encryptor_ConvertFile(Envelope, "other", Dir . "\old.enc", Dir . "\x", "pw"))
		Appears(Handle, Bytes) {
			FileAppend("newer", Dir . "\out")
			return Handle.RawWrite(Bytes, Bytes.Size)
		}
		AssertEqual("legacy_keeps_destination",
			Encryptor_ConvertFile(Envelope, "decrypt", Dir . "\old.enc", Dir . "\out", "pw", Appears))
		AssertEqual("newer", FileRead(Dir . "\out"), "a file created meanwhile is kept")
		AssertEqual(2, _ENG_Files(Dir), "no stage is left")
		DirCreate(Dir . "\folder.enc")
		AssertThrows(() => Encryptor_ConvertFile(Envelope, "encrypt", Dir . "\out", Dir . "\folder.enc", "pw"),
			"a folder is never replaced")
		AssertEqual(2, _ENG_Files(Dir), "the stage of a failed publication is removed")
	} finally DirDelete(Dir, true)
}
Test("encryptor gaps: a result is published only over what it may replace (bundled-apps)", TestEncryptorGaps_Publishing)

; Ports answering Entries and Choices, recording what the user is shown.
_ENG_Ports(Entries, Choices, Seen) {
	_CFG_Strings()
	Entry(Title, Prompt, Initial := "", Hidden := false) {
		Seen.Push("entry:" . Title . "|" . Prompt . "|" . Hidden)
		return Entries.RemoveAt(1)
	}
	Choice(Title, Text, Ok, Cancel) {
		Seen.Push("choice:" . Title . "|" . Text . "|" . Ok . "|" . Cancel)
		return Choices.RemoveAt(1)
	}
	return Map("format", _ENG_Format(), "entry", Entry, "choice", Choice,
		"message", (Kind, Title, Text) => Seen.Push(Kind . ":" . Title . "|" . Text),
		"reveal", (Path) => Seen.Push("reveal:" . Path))
}

TestEncryptorGaps_MissingAndCancelled() {
	Dir := _ENG_Dir()
	try {
		FileAppend("data", Dir . "\doc")
		for Path in [Dir . "\absent", Dir] {
			Seen := []
			Ports := _ENG_Ports([], [], Seen)
			AssertEqual("failed", Encryptor_ProcessFile(Path, Ports))
			AssertEqual("error:" . AppText("apps.encryptor.title_encrypt") . "|"
				. AppText("apps.encryptor.err_file_missing") . "`n`n" . Path, Seen[1])
		}
		Title := AppText("apps.encryptor.title_encrypt")
		for Answers in [[false], ["pw", false]] {
			Seen := []
			AssertEqual("cancelled", Encryptor_ProcessFile(Dir . "\doc", _ENG_Ports(Answers, [], Seen)))
			AssertFalse(FileExist(Dir . "\doc.enc") != "")
		}
		AssertEqual("entry:" . Title . "|" . AppText("apps.encryptor.prompt_password") . "|1", Seen[1],
			"the password field is hidden")
		AssertEqual("entry:" . Title . "|" . AppText("apps.encryptor.prompt_confirm") . "|1", Seen[2])
		FileAppend("there", Dir . "\doc.enc")
		Seen := []
		AssertEqual("cancelled", Encryptor_ProcessFile(Dir . "\doc", _ENG_Ports([], [false], Seen)))
		AssertEqual("choice:" . Title . "|" . AppText("apps.encryptor.warn_overwrite") . "`n`n" . Dir . "\doc.enc|"
			. AppText("apps.encryptor.btn_overwrite") . "|" . AppText("button.cancel"), Seen[1])
		AssertEqual("there", FileRead(Dir . "\doc.enc"))
	} finally DirDelete(Dir, true)
}
Test("encryptor gaps: a missing file, a folder and a cancel convert nothing (bundled-apps)",
	TestEncryptorGaps_MissingAndCancelled)

TestEncryptorGaps_EmptyPasswordAndSuccess() {
	Dir := _ENG_Dir()
	try {
		FileAppend("data", Dir . "\doc")
		Seen := []
		Ports := _ENG_Ports(["", "pw", "pw", "pw"], [false, false], Seen)
		Outcomes := Encryptor_ProcessFiles([Dir . "\doc", Dir . "\doc.enc", Dir . "\absent"],
			_ENG_Ports(["", "pw", "pw", "pw"], [false, true, false], Seen))
		AssertTrue(Outcomes.Length == 3 && Outcomes[1] == "done" && Outcomes[2] == "done" && Outcomes[3] == "failed")
		Title := AppText("apps.encryptor.title_encrypt")
		AssertEqual("warning:" . Title . "|" . AppText("apps.encryptor.err_empty_password"), Seen[2])
		AssertEqual("choice:" . Title . "|" . AppText("apps.encryptor.success_encrypted") . "`n" . Dir . "\doc.enc|"
			. AppText("apps.encryptor.btn_reveal_folder") . "|" . AppText("common.close"), Seen[5])
		Decrypt := AppText("apps.encryptor.title_decrypt")
		AssertContains(Seen[6], "choice:" . Decrypt . "|" . AppText("apps.encryptor.warn_overwrite"))
		AssertContains(Seen[7], "entry:" . Decrypt)
		AssertContains(Seen[8], "choice:" . Decrypt . "|" . AppText("apps.encryptor.success_decrypted") . "`n" . Dir . "\doc|",
			"a decryption asks for the password once")
		for Line in Seen
			AssertFalse(InStr(Line, "reveal:") == 1, "nothing is revealed unless asked")
	} finally DirDelete(Dir, true)
}
Test("encryptor gaps: several files are converted in order (bundled-apps)", TestEncryptorGaps_EmptyPasswordAndSuccess)

TestEncryptorGaps_Failures() {
	Dir := _ENG_Dir()
	try {
		Envelope := _ENG_Format()
		Title := () => AppText("apps.encryptor.title_decrypt")
		_ENG_Put(Dir . "\a.enc", Encryptor_Seal(Envelope, _ENG_Bytes("x"), "right"))
		Seen := []
		AssertEqual("failed", Encryptor_ProcessFile(Dir . "\a.enc", _ENG_Ports(["wrong"], [], Seen)))
		AssertEqual("error:" . Title.Call() . "|" . AppText("apps.encryptor.err_decrypt_failed"), Seen[2])
		_ENG_Put(Dir . "\b.enc", _ENG_Legacy(Envelope, "x", "pw"))
		FileAppend("kept", Dir . "\b")
		Seen := []
		AssertEqual("failed", Encryptor_ProcessFile(Dir . "\b.enc", _ENG_Ports(["pw"], [true], Seen)))
		AssertEqual("error:" . Title.Call() . "|" . AppText("apps.encryptor.err_legacy_keeps_destination")
			. "`n`n" . Dir . "\b", Seen[3])
		FileAppend("data", Dir . "\c")
		DirCreate(Dir . "\c.enc")
		Seen := []
		AssertEqual("failed", Encryptor_ProcessFile(Dir . "\c", _ENG_Ports(["pw", "pw"], [true], Seen)))
		Last := Seen[Seen.Length]
		Head := "error:" . AppText("apps.encryptor.title_encrypt") . "|" . AppText("apps.encryptor.err_encrypt_failed")
		AssertEqual(Head . "`n`n", SubStr(Last, 1, StrLen(Head) + 2), "the system's reason follows")
		AssertContains(Last, "Cannot publish the converted file", "the reason says which step failed")
	} finally DirDelete(Dir, true)
}
Test("encryptor gaps: each failure says what happened (bundled-apps)", TestEncryptorGaps_Failures)
