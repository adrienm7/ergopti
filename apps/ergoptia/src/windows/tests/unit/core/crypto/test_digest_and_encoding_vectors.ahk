; tests/unit/core/crypto/test_digest_and_encoding_vectors.ahk

; ==============================================================================
; MODULE: Digest, HMAC, PBKDF2 and Base64 Vectors
; DESCRIPTION:
; Pins the byte-level results of the crypto adapter to published vectors: FIPS
; 180-4 examples (SHA-256), RFC 4231 (HMAC), RFC 7914 section 11 (PBKDF2) and
; RFC 4648 section 10 (Base64). A key, a digest or an envelope another driver
; wrote is unreadable as soon as one of them moves by a bit.
; ==============================================================================

#Requires AutoHotkey v2.0
#Include %A_LineFile%\..\..\fs\captured_log.ahk

; Lower-case hexadecimal text of a Buffer, for readable failures.
_CryVec_Hex(Bytes) {
	Text := ""
	loop Bytes.Size
		Text .= Format("{:02x}", NumGet(Bytes, A_Index - 1, "UChar"))
	return Text
}

_CryVec_Bytes(Hex) {
	Bytes := Buffer(StrLen(Hex) // 2, 0)
	loop Bytes.Size
		NumPut("UChar", Integer("0x" . SubStr(Hex, 2 * A_Index - 1, 2)), Bytes, A_Index - 1)
	return Bytes
}

_CryVec_ThrownType(Body) {
	try Body.Call()
	catch as Err
		return Type(Err)
	return ""
}





; ==========================
; ==========================
; ======= 1/ SHA-256 =======
; ==========================
; ==========================

_CryVec_Sha256Texts() {
	AssertEqual("ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad", CryptoSha256("abc"),
		"the one-block FIPS example, in lower case")
	AssertEqual("248d6a61d20638b8e5c026930c3e6039a33ce45964ff2167f6ecedd419db06c1",
		CryptoSha256("abcdbcdecdefdefgefghfghighijhijkijkljklmklmnlmnomnopnopq"), "the two-block FIPS example")
	AssertEqual("655555db1c0cbefbc2b4a4569bcb7d646d07ecb2f5929681951d94dfdad35394",
		CryptoSha256("a" . Chr(0x20AC) . Chr(0x1F600)), "three- and four-byte UTF-8 characters")
}
Test("crypto vectors: SHA-256 texts match the published digests", _CryVec_Sha256Texts)

_CryVec_Sha256RawBytes() {
	All := Buffer(256)
	loop 256
		NumPut("UChar", A_Index - 1, All, A_Index - 1)
	AssertEqual("40aff2e9d2d8922e47afd4648e6967497158785fbd1da870e7110266bf944880", CryptoSha256Bytes(All),
		"every byte value counts, NUL included")
	AssertEqual("40aff2e9d2d8922e47afd4648e6967497158785fbd1da870e7110266bf944880",
		_CryVec_Hex(CryptoSha256Digest(All)), "the one-shot digest is the same")
	AssertEqual("ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad",
		_CryVec_Hex(CryptoSha256Digest(_CryVec_Bytes("616263"))), "the raw digest of abc")
	Nothing := "e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855"
	AssertEqual(Nothing, CryptoSha256Bytes(Buffer(0)), "no byte")
	AssertEqual(Nothing, _CryVec_Hex(CryptoSha256Digest(Buffer(0))), "no byte, in one call")
	AssertEqual("TypeError", _CryVec_ThrownType(() => CryptoSha256Bytes("abc")),
		"a text is refused instead of being converted")
}
Test("crypto vectors: SHA-256 of raw bytes keeps every byte", _CryVec_Sha256RawBytes)

_CryVec_Sha256Files() {
	Path := A_Temp . "\ergopti_cryvec_" . A_ScriptHwnd . "_" . A_TickCount . ".bin"
	try {
		File := FileOpen(Path, "w")
		File.RawWrite(_CryVec_Bytes("78797A616263"))
		File.Close()
		Abc := "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad"
		for SliceBytes in [1, 2, 3, 64]
			AssertEqual(Abc, _CryVec_Hex(CryptoSha256File(Path, 3, SliceBytes)),
				"the bytes after the start, in slices of " . SliceBytes)
		AssertEqual("e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855",
			_CryVec_Hex(CryptoSha256File(Path, 6, 4)), "a start at the end hashes no byte")

		; The handle is released: an exclusive open of the same file succeeds.
		Exclusive := FileOpen(Path, "rw-rwd")
		AssertTrue(IsObject(Exclusive), "the hashed file is closed again")
		Exclusive.Close()
	} finally
		try FileDelete(Path)
	AssertEqual("OSError", _CryVec_ThrownType(() => CryptoSha256File(Path, 0, 16)), "a missing file throws")
}
Test("crypto vectors: SHA-256 of a file hashes from the start position to the end", _CryVec_Sha256Files)





; ==================================
; ==================================
; ======= 2/ HMAC and PBKDF2 =======
; ==================================
; ==================================

_CryVec_Hmac(KeyHex, DataHex) {
	Data := _CryVec_Bytes(DataHex)
	return _CryVec_Hex(CryptoHmacSha256(_CryVec_Bytes(KeyHex), Data.Ptr, Data.Size))
}

_CryVec_HmacVectors() {
	AssertEqual("b0344c61d8db38535ca8afceaf0bf12b881dc200c9833da726e9376c2e32cff7",
		_CryVec_Hmac("0b0b0b0b0b0b0b0b0b0b0b0b0b0b0b0b0b0b0b0b", "4869205468657265"), "RFC 4231 case 1")
	AssertEqual("5bdcc146bf60754e6a042426089575c75a003f089d2739839dec58b964ec3843",
		_CryVec_Hmac("4a656665", "7768617420646f2079612077616e7420666f72206e6f7468696e673f"), "RFC 4231 case 2")
	LongKey := ""
	loop 131
		LongKey .= "aa"
	AssertEqual("60e431591ee0b67f0d8a26aacbf5b77f8e0bc6213728c5140546040f0ee37f54",
		_CryVec_Hmac(LongKey, "54657374205573696e67204c6172676572205468616e20426c6f636b2d53697a65204b6579202d2048617368204b6579204669727374"),
		"RFC 4231 case 6, a key longer than one block")
	AssertEqual("b613679a0814d9ec772f95d778c35fc5ff1697c493715653c6c712144292c5ad",
		_CryVec_Hmac("", ""), "an empty key over an empty message")
}
Test("crypto vectors: HMAC-SHA256 matches RFC 4231", _CryVec_HmacVectors)

_CryVec_Pbkdf2(PasswordHex, SaltHex, Iterations, KeyBytes) {
	Password := _CryVec_Bytes(PasswordHex), Salt := _CryVec_Bytes(SaltHex)
	return CryptoPbkdf2Sha256(Password.Ptr, Password.Size, Salt.Ptr, Salt.Size, Iterations, KeyBytes)
}

_CryVec_Pbkdf2Vectors() {
	; "passwd" and "salt"
	AssertEqual("55ac046e56e3089fec1691c22544b605f94185216dde0465e68b9d57c20dacbc"
		. "49ca9cccf179b645991664b39d77ef317c71b845b1e30bd509112041d3a19783",
		_CryVec_Hex(_CryVec_Pbkdf2("706173737764", "73616c74", 1, 64)), "RFC 7914, two output blocks")
	; "password" and "salt"
	AssertEqual("ae4d0c95af6b46d32d0adff928f06dd02a303f8ef3c251dfd6e2d85a95474c43",
		_CryVec_Hex(_CryVec_Pbkdf2("70617373776f7264", "73616c74", 2, 32)), "two iterations")
	AssertEqual("ae4d0c95af6b46d3", _CryVec_Hex(_CryVec_Pbkdf2("70617373776f7264", "73616c74", 2, 8)),
		"the asked size is the size derived")
}
Test("crypto vectors: PBKDF2-HMAC-SHA256 matches RFC 7914", _CryVec_Pbkdf2Vectors)

_CryVec_Pbkdf2Refusal() {
	Answer := 0
	Lines := CoreCapturedLog(() => Answer := _CryVec_Pbkdf2("706173737764", "73616c74", 0, 32))
	AssertEqual("", Answer, "no iteration is no key")
	AssertEqual(1, CoreCapturedLogCount(Lines, "[ERROR] [Crypto]", "CryptoPbkdf2Sha256 failed"),
		"the refusal is logged once")
}
Test("crypto vectors: PBKDF2 refuses zero iterations and says so", _CryVec_Pbkdf2Refusal)





; =========================
; =========================
; ======= 3/ Base64 =======
; =========================
; =========================

_CryVec_Base64Vectors() {
	Vectors := [["f", "Zg==", "66"], ["fo", "Zm8=", "666f"], ["foo", "Zm9v", "666f6f"],
		["foob", "Zm9vYg==", "666f6f62"], ["fooba", "Zm9vYmE=", "666f6f6261"],
		["foobar", "Zm9vYmFy", "666f6f626172"]]
	for Vector in Vectors {
		AssertEqual(Vector[2], CryptoBase64EncodeUtf8(Vector[1]), "the text " . Vector[1])
		AssertEqual(Vector[2], CryptoBase64Encode(_CryVec_Bytes(Vector[3])), "the bytes of " . Vector[1])
		AssertEqual(Vector[3], _CryVec_Hex(CryptoBase64Decode(Vector[2])), "back to the bytes of " . Vector[1])
	}
	AssertEqual("", CryptoBase64EncodeUtf8(""), "an empty text")
	AssertEqual("", CryptoBase64Encode(Buffer(0)), "no byte")
	AssertEqual("w6nigqw=", CryptoBase64EncodeUtf8(Chr(0xE9) . Chr(0x20AC)), "the UTF-8 bytes, without a NUL")
}
Test("crypto vectors: Base64 matches RFC 4648 both ways", _CryVec_Base64Vectors)

_CryVec_Base64OneLine() {
	Bytes := Buffer(60, 0)
	AssertEqual("AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA",
		CryptoBase64Encode(Bytes), "80 characters stay on one line")
}
Test("crypto vectors: Base64 output holds no line break", _CryVec_Base64OneLine)

_CryVec_Base64Refusals() {
	AssertEqual("TypeError", _CryVec_ThrownType(() => CryptoBase64EncodeUtf8(12)), "a number is not a text")
	for Text in ["", "Zm9v*mFy", "Zg=a"] {
		Decoded := CryptoBase64Decode(Text)
		AssertTrue(Decoded is Buffer, "a refused text still answers a Buffer: " . Text)
		AssertEqual(0, Decoded.Size, "a refused text holds no byte: " . Text)
	}
}
Test("crypto vectors: Base64 refuses what is not Base64", _CryVec_Base64Refusals)
