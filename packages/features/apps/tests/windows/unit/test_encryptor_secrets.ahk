; tests/unit/apps/test_encryptor_secrets.ahk

; ==============================================================================
; MODULE: Encryptor Secrets and Refusals (Windows)
; DESCRIPTION:
; What apps/encryptor_core.ahk leaves in memory once it has converted or failed,
; when it derives a key at all, and the words of each refusal. The cipher runs
; for real; a refusal of the system is given by the one call that refuses.
; ==============================================================================

#Requires AutoHotkey v2.0
#Include %A_ScriptDir%/support/long_temp.ahk

; The shared format at a cheap iteration count.
_ESC_Format() {
	global _SharedDir
	Envelope := Encryptor_LoadFormat(_SharedDir)
	Envelope["iterations"] := 1000
	return Envelope
}

_ESC_Bytes(Text) {
	Out := Buffer(StrLen(Text))
	loop parse Text
		NumPut("UChar", Ord(A_LoopField), Out, A_Index - 1)
	return Out
}

_ESC_Hex(Bytes) {
	Out := ""
	loop Bytes.Size
		Out .= Format("{:02x}", NumGet(Bytes, A_Index - 1, "UChar"))
	return Out
}

_ESC_Message(Body) {
	try Body.Call()
	catch as Err
		return Err.Message
	return "no error"
}

_ESC_Dir() {
	static Serial := 0
	Dir := TestLongTemp() . "\esc_" . A_TickCount . "_" . (++Serial)
	DirCreate(Dir)
	return Dir
}

; Runs Body(Seams, Wiped): Wiped receives what each wiped buffer held.
_ESC_Watch(Body) {
	Seams := _TXM_Seams(), Wiped := []
	Wipe(Bytes) {
		Wiped.Push(_ESC_Hex(Bytes))
		DllCall("Kernel32\RtlZeroMemory", "Ptr", Bytes.Ptr, "UPtr", Bytes.Size)
	}
	try {
		Seams.Stub(CryptoWipe, Wipe)
		Body.Call(Seams, Wiped)
	} finally Seams.Restore()
}

_ESC_Sorted(Values) {
	Text := ""
	for Value in Values
		Text .= Value . "`n"
	return Sort(Text)
}

; Everything a conversion with this password and salt must forget, as text.
_ESC_Secrets(Envelope, Password, Salt, Extra*) {
	Secret := _Encryptor_Derive(Envelope, Password, Salt.Ptr)
	Key := _ESC_Hex(Secret["key"]), Iv := _ESC_Hex(Secret["iv"])
	return _ESC_Sorted([_ESC_Hex(_ESC_Bytes(Password)), Key . Iv, Key, Iv, _ESC_Hex(Secret["mac_key"]), Extra*])
}





; ====================================
; ====================================
; ======= 1/ What is forgotten =======
; ====================================
; ====================================

TestEncryptorSecrets_Wiped() {
	Envelope := _ESC_Format()
	Salt := _ESC_Bytes("12345678")
	Expected := _ESC_Secrets(Envelope, "pw", Salt)
	Sealed := 0
	_ESC_Watch(Seal)
	Seal(Seams, Wiped) {
		Sealed := Encryptor_Seal(Envelope, _ESC_Bytes("secret text"), "pw", Salt)
		AssertEqual(Expected, _ESC_Sorted(Wiped), "sealing forgets the password and every key")
	}
	_ESC_Watch(Open)
	Open(Seams, Wiped) {
		Opened := Encryptor_Open(Envelope, Sealed, "pw")
		AssertEqual(_ESC_Hex(_ESC_Bytes("secret text")), _ESC_Hex(Opened))
		; The cipher answers whole blocks: the text, then its padding.
		Last := Wiped.RemoveAt(Wiped.Length - 3)
		AssertEqual(1, InStr(Last, _ESC_Hex(_ESC_Bytes("secret text"))), "the working copy of the text is wiped")
		AssertEqual(32, StrLen(Last))
		AssertEqual(Expected, _ESC_Sorted(Wiped), "opening forgets them too")
	}
	Wrong := _ESC_Secrets(Envelope, "no", Salt)
	_ESC_Watch(Refuse)
	Refuse(Seams, Wiped) {
		AssertEqual("", Encryptor_Open(Envelope, Sealed, "no"))
		AssertEqual(Wrong, _ESC_Sorted(Wiped), "so does a refused password")
	}
}
Test("encryptor secrets: the password and the keys are wiped, whatever the answer (bundled-apps)",
	TestEncryptorSecrets_Wiped)

TestEncryptorSecrets_Files() {
	Envelope := _ESC_Format()
	Dir := _ESC_Dir()
	try {
		FileAppend("four", Dir . "\doc", "UTF-8-RAW")
		_ESC_Watch(Encrypt)
		Encrypt(Seams, Wiped) {
			AssertEqual("converted", Encryptor_ConvertFile(Envelope, "encrypt", Dir . "\doc", Dir . "\doc.enc", "pw"))
			AssertEqual(5, Wiped.Length, "the sealed file is no secret")
		}
		_ESC_Watch(Decrypt)
		Decrypt(Seams, Wiped) {
			AssertEqual("converted", Encryptor_ConvertFile(Envelope, "decrypt", Dir . "\doc.enc", Dir . "\back", "pw"))
			AssertEqual(7, Wiped.Length)
			AssertEqual(_ESC_Hex(_ESC_Bytes("four")), Wiped[7], "the decrypted text is wiped once written")
		}
		AssertEqual("four", FileRead(Dir . "\back", "UTF-8"))
	} finally DirDelete(Dir, true)
}
Test("encryptor secrets: a decrypted file's text does not stay in memory (bundled-apps)", TestEncryptorSecrets_Files)





; ===========================
; ===========================
; ======= 2/ Refusals =======
; ===========================
; ===========================

TestEncryptorSecrets_SystemRefusals() {
	Envelope := _ESC_Format()
	Salt := _ESC_Bytes("12345678")
	Seal := () => Encryptor_Seal(Envelope, _ESC_Bytes("x"), "pw", Salt)
	Password := _ESC_Hex(_ESC_Bytes("pw"))
	_ESC_Watch(NoKey)
	NoKey(Seams, Wiped) {
		Seams.Stub(CryptoPbkdf2Sha256, (*) => "")
		AssertEqual("The Encryptor key could not be derived.", _ESC_Message(Seal))
		AssertEqual(Password . "`n", _ESC_Sorted(Wiped), "the password is wiped first")
	}
	Expected := _ESC_Secrets(Envelope, "pw", Salt)
	_ESC_Watch(NoCipher)
	NoCipher(Seams, Wiped) {
		Seams.Stub(CryptoAesCbc, (*) => "")
		AssertEqual("The Encryptor could not encrypt.", _ESC_Message(Seal))
		AssertEqual(Expected, _ESC_Sorted(Wiped), "a failed encryption forgets the keys")
	}
	AssertEqual("The Encryptor salt has the wrong size.",
		_ESC_Message(() => Encryptor_Seal(Envelope, _ESC_Bytes("x"), "pw", Buffer(9, 0))))
	AssertEqual("An Encryptor password is one non-empty line.",
		_ESC_Message(() => Encryptor_Seal(Envelope, _ESC_Bytes("x"), "")))
}
Test("encryptor secrets: a refusal of the system is named and leaves no key (bundled-apps)",
	TestEncryptorSecrets_SystemRefusals)

; A file too short to hold a text has no salt to read either.
TestEncryptorSecrets_TooShort() {
	Envelope := _ESC_Format()
	Header := _ESC_Hex(_Encryptor_Header(Envelope))
	Read(Hex) {
		Out := Buffer(StrLen(Hex) // 2)
		loop Out.Size
			NumPut("UChar", Integer("0x" . SubStr(Hex, 2 * A_Index - 1, 2)), Out, A_Index - 1)
		return Out
	}
	Magic := _ESC_Hex(_ESC_Bytes("Salted__")), Salt := "3132333435363738", Tag := Format("{:064}", 0)
	_ESC_Watch(Check)
	Check(Seams, Wiped) {
		Derived := []
		Seams.Stub(CryptoPbkdf2Sha256, (Bytes, Length, SaltPtr, *) => (Derived.Push(SaltPtr), ""))
		for Hex in [Magic, Magic . "3132", Magic . Salt, Header . Tag, Header . Magic . Tag, Header . Magic . Salt . Tag]
			AssertEqual("", Encryptor_Open(Envelope, Read(Hex), "pw"), "container " . A_Index)
		AssertEqual(0, Derived.Length, "no key is derived from bytes that are not there")
		Whole := Read(Magic . Salt . Salt . Salt)
		AssertEqual("The Encryptor key could not be derived.", _ESC_Message(() => Encryptor_Open(Envelope, Whole, "pw")))
		AssertEqual(1, Derived.Length)
		AssertEqual(Whole.Ptr + 8, Derived[1], "the salt follows the mark")
		AssertEqual("An Encryptor password is one non-empty line.",
			_ESC_Message(() => Encryptor_Open(Envelope, Read(Magic . Salt . "00"), "")),
			"the password is judged from the first byte of text on")
	}
}
Test("encryptor secrets: a container without a text is refused before any key (bundled-apps)",
	TestEncryptorSecrets_TooShort)

TestEncryptorSecrets_Format() {
	global _SharedDir
	Text := FileRead(_SharedDir . "\apps\data\encryptor\format.json", "UTF-8")
	Dir := _ESC_Dir()
	try {
		DirCreate(Dir . "\apps\data\encryptor")
		File := Dir . "\apps\data\encryptor\format.json"
		Load(Old, New) {
			if FileExist(File)
				FileDelete(File)
			FileAppend(StrReplace(Text, Old, New, true), File, "UTF-8-RAW")
			return Encryptor_LoadFormat(Dir)
		}
		AssertEqual("_déchiffré ★", Load('"_decrypted"', '"_déchiffré ★"')["decrypted_fallback_suffix"],
			"the format is read as UTF-8")
		AssertEqual("The shared Encryptor format lacks magic.", _ESC_Message(() => Load('"magic":', '"gone":')))
		AssertEqual("The shared Encryptor format names a cipher this driver does not implement.",
			_ESC_Message(() => Load('"aes-256-cbc"', '"aes-128-cbc"')))
	} finally DirDelete(Dir, true)
}
Test("encryptor secrets: the shared format is read as written, and refused by name (bundled-apps)",
	TestEncryptorSecrets_Format)
