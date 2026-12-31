; tests/unit/core/crypto/test_crypto_over_failing_windows.ahk

; ==============================================================================
; MODULE: Crypto Over A Failing Windows
; DESCRIPTION:
; Every Windows call of the crypto adapter fails in turn, over a stand-in of
; Windows (crypto_fake_windows_body.ahk). A refusal answers what the function
; promises and names the step, each handle opened is closed once, and no call
; breaks what Windows documents of its arguments.
; ==============================================================================

#Requires AutoHotkey v2.0

; What the child wrote, by scenario. Each test runs its own: none answers for another.
_CFW_Report() {
	global _DriverDir, TEST_NATIVE_SETTLE_TIMEOUT_MS
	Path := A_Temp . "\crypto_fake_windows_" . ProcessExist() . "_" . A_TickCount . ".txt"
	Run('"' . A_AhkPath . '" /ErrorStdOut "' . _DriverDir . '\tests\fixtures\core\crypto_fake_windows_body.ahk" "' . Path . '"', , "Hide", &ChildPid)
	try {
		if ProcessWaitClose(ChildPid, TEST_NATIVE_SETTLE_TIMEOUT_MS / 1000)
			throw Error("The crypto child did not end within its bound.")
		Read := Map()
		for Line in StrSplit(FileExist(Path) ? FileRead(Path, "UTF-8") : "", "`n")
			if RegExMatch(Line, "^(.*?): (.*) open=(\d+) faults=(.*?) log=(.*)$", &Part)
				Read[Part[1]] := { Answer: Part[2], Open: Part[3], Faults: Part[4], Log: LTrim(Part[5]) }
		return Read
	} finally {
		if ProcessExist(ChildPid)
			ProcessClose(ChildPid)
		if FileExist(Path)
			FileDelete(Path)
	}
}

; Checks scenarios: the answer of each, and its log line when it writes one.
_CFW_Expect(Rows) {
	Report := _CFW_Report()
	for Row in Rows {
		AssertTrue(Report.Has(Row[1]), "the scenario ran: " . Row[1])
		Seen := Report[Row[1]]
		AssertEqual(Row[2], Seen.Answer, Row[1])
		AssertEqual(Row.Length > 2 ? "[Crypto] " . Row[3] : "", Seen.Log, "the log of " . Row[1])
	}
}

_CFW_Handles() {
	Report := _CFW_Report()
	AssertTrue(Report.Count > 50, "every scenario ran")
	for Label, Seen in Report {
		AssertEqual("0", Seen.Open, "every handle is given back, once: " . Label)
		AssertEqual("", Seen.Faults, "no argument Windows refuses: " . Label)
	}
}
Test("crypto refusals: whichever call fails, every handle is closed once (crypto-failing-windows)", _CFW_Handles)

_CFW_Digests() {
	Digest := "<0102030405060708090a0b0c0d0e0f101112131415161718191a1b1c1d1e1f20>", Unavailable := "CryptoSha256: CNG SHA-256 unavailable ("
	Steps := [["text digest whole", Digest], ["empty text digest", Digest],
		["text digest BCryptOpenAlgorithmProvider1", "<>", Unavailable . "BCryptOpenAlgorithmProvider(SHA256) failed)."],
		["text digest BCryptGetProperty1", "<>", Unavailable . "BCryptGetProperty failed)."],
		["text digest BCryptGetProperty2", "<>", Unavailable . "BCryptGetProperty failed)."],
		["text digest BCryptCreateHash1", "<>", Unavailable . "BCryptCreateHash failed)."],
		["text digest BCryptHashData1", "<>", Unavailable . "BCryptHashData failed)."],
		["text digest BCryptFinishHash1", "<>", Unavailable . "BCryptFinishHash failed)."],
		["text digest without an object size", "<>", Unavailable . "BCryptGetProperty returned invalid SHA-256 buffer sizes)."],
		["text digest of another size", "<>", Unavailable . "BCryptGetProperty returned invalid SHA-256 buffer sizes)."],
		["bytes digest whole", "bytes 32"], ["bytes digest BCryptOpenAlgorithmProvider1", "Error: no SHA-256 provider"],
		["bytes digest BCryptHash1", "Error: hash refused"], ["file digest whole", "bytes 32"]]
	for Step in ["BCryptOpenAlgorithmProvider1", "BCryptCreateHash1", "BCryptHashData1", "BCryptFinishHash1"]
		Steps.Push(["file digest " . Step, "Error: hash refused"])
	_CFW_Expect(Steps)
}
Test("crypto refusals: a digest Windows refuses is no digest (crypto-failing-windows)", _CFW_Digests)

_CFW_Ciphers() {
	_CFW_Expect([["password key whole", "bytes 32"],
		["password key BCryptOpenAlgorithmProvider1", "<>", "CryptoPbkdf2Sha256 failed: BCryptOpenAlgorithmProvider(SHA256, HMAC) failed"],
		["password key BCryptDeriveKeyPBKDF21", "<>", "CryptoPbkdf2Sha256 failed: BCryptDeriveKeyPBKDF2 failed (3221225473)"],
		["seal whole", "bytes 32"], ["seal nothing", "bytes 32"], ["open whole", "bytes 32"],
		["seal BCryptOpenAlgorithmProvider1", "<>", "CryptoAesCbc failed: BCryptOpenAlgorithmProvider(AES) failed"],
		["seal BCryptSetProperty1", "<>", "CryptoAesCbc failed: BCryptSetProperty(CBC) failed"],
		["seal BCryptGetProperty1", "<>", "CryptoAesCbc failed: BCryptGetProperty(ObjectLength) failed"],
		["seal BCryptGenerateSymmetricKey1", "<>", "CryptoAesCbc failed: BCryptGenerateSymmetricKey failed"],
		["seal BCryptEncrypt1", "<>", "CryptoAesCbc failed: BCryptEncrypt sizing failed"],
		["seal BCryptEncrypt2", "<>", "CryptoAesCbc failed: BCryptEncrypt failed"],
		["open BCryptDecrypt1", "<>", "CryptoAesCbc failed: BCryptDecrypt sizing failed"],
		["open BCryptDecrypt2", "<>", "CryptoAesCbc failed: BCryptDecrypt failed"]])
}
Test("crypto refusals: a cipher step Windows refuses leaves no bytes and is named (crypto-failing-windows)", _CFW_Ciphers)

_CFW_Signatures() {
	Refused := "CryptoEcdsaP256Verify refused "
	_CFW_Expect([["signature check whole", "<>"], ["signature check BCryptVerifySignature1", "<mismatch>"],
		["signature check BCryptOpenAlgorithmProvider1", "<no_native>", Refused . "(no_native): no ECDSA provider"],
		["signature check BCryptOpenAlgorithmProvider2", "<no_native>", Refused . "(no_native): no SHA-256 provider"],
		["signature check BCryptImportKeyPair1", "<bad_key>", Refused . "(bad_key): key refused"],
		["signature check BCryptHash1", "<no_native>", Refused . "(no_native): hash refused"],
		["signature check of an accented text", "<>"], ["signature whole", "bytes 256"], ["signature BCryptOpenAlgorithmProvider1", "<no_provider>"],
		["signature BCryptImportKeyPair1", "<key_refused>"], ["signature BCryptSignHash1", "<key_refused>"],
		["signature BCryptVerifySignature1", "<key_refused>"], ["short signature", "<key_refused>"]])
}
Test("crypto refusals: a signature is accepted only when every step passed (crypto-failing-windows)", _CFW_Signatures)

_CFW_Named() {
	_CFW_Expect([["keyed digest whole", "bytes 32"], ["keyed digest of nothing with no key", "bytes 32"],
		["keyed digest BCryptOpenAlgorithmProvider1", "Error: no HMAC-SHA256 provider"],
		["keyed digest BCryptHash1", "Error: HMAC-SHA256 refused"],
		["random bytes whole", "bytes 4"], ["random bytes BCryptGenRandom1", "Error: BCryptGenRandom refused"]])
}
Test("crypto refusals: a refused key or draw says what was refused, never only a number (crypto-refusal-named)", _CFW_Named)

_CFW_Draws() {
	_CFW_Expect([["random number whole", "<1>"], ["random number BCryptGenRandom1", "<>"],
		["random number of 48 bits", "<6>"], ["draw thrown away", "12,2"], ["last draw kept", "12,1"]])
}
Test("crypto random: a draw that would favour a number is made again (crypto-failing-windows)", _CFW_Draws)

_CFW_AccountSeal() {
	_CFW_Expect([["account seal", "<bytes 16 CryptProtectData RtlMoveMemory LocalFree>"],
		["account open", "<bytes 16 CryptUnprotectData RtlMoveMemory RtlZeroMemory LocalFree>"],
		["account seal CryptProtectData1", "<>", "DPAPI protection refused (error N)."],
		["account open CryptUnprotectData1", "<>", "DPAPI unprotection refused (error N)."],
		["account seal of no size", "<>"], ["account seal of no address", "<>"],
		["account seal of an accented purpose", "bytes 16"], ["base64", "<1>"], ["wipe nothing", "<<>>"], ["wipe", "<<> RtlZeroMemory>"],
		["base64 of nothing", "<<> CryptBinaryToStringW>"], ["bytes of no base64", "<bytes 0>"]])
}
Test("crypto seal: opened bytes are wiped from Windows' copy before it is freed (crypto-failing-windows)", _CFW_AccountSeal)

_CFW_Decoding() {
	_CFW_Expect([["bytes of an empty base64", "<bytes 0 CryptStringToBinaryW>"],
		["bytes of a base64", "<bytes 1 CryptStringToBinaryW CryptStringToBinaryW>"],
		["bytes Windows refuses to write", "<bytes 0 CryptStringToBinaryW CryptStringToBinaryW>"],
		["signature check of its point only", "<64>"]])
}
Test("crypto encoding: bytes Windows did not write are never handed over (crypto-failing-windows)", _CFW_Decoding)
