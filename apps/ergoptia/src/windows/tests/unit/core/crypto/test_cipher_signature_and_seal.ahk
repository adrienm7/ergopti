; tests/unit/core/crypto/test_cipher_signature_and_seal.ahk

; ==============================================================================
; MODULE: Cipher, Signature, Random and DPAPI Behaviour
; DESCRIPTION:
; Pins AES-256-CBC to NIST SP 800-38A (F.2.5 and F.2.6), ECDSA P-256 to RFC 6979
; A.2.5 and RSASSA-PKCS1-v1_5 to the RS256 example of RFC 7515 A.2, whose key is
; published for tests. The refusals are checked beside the results: a caller
; publishes statistics or installs an update on these answers.
; ==============================================================================

#Requires AutoHotkey v2.0
#Include %A_LineFile%\..\..\fs\captured_log.ahk

_CrySeal_Hex(Bytes, Size := -1) {
	Text := ""
	loop Size < 0 ? Bytes.Size : Size
		Text .= Format("{:02x}", NumGet(Bytes, A_Index - 1, "UChar"))
	return Text
}

_CrySeal_Bytes(Hex) {
	Bytes := Buffer(StrLen(Hex) // 2, 0)
	loop Bytes.Size
		NumPut("UChar", Integer("0x" . SubStr(Hex, 2 * A_Index - 1, 2)), Bytes, A_Index - 1)
	return Bytes
}





; ==============================
; ==============================
; ======= 1/ AES-256-CBC =======
; ==============================
; ==============================

; The NIST key and initialisation vector, the four plain blocks and their cipher.
_CrySeal_AesKey() => _CrySeal_Bytes("603deb1015ca71be2b73aef0857d77811f352c073b6108d72d9810a30914dff4")
_CrySeal_AesIv() => _CrySeal_Bytes("000102030405060708090a0b0c0d0e0f")
_CrySeal_AesPlain() => "6bc1bee22e409f96e93d7e117393172aae2d8a571e03ac9c9eb76fac45af8e51"
	. "30c81c46a35ce411e5fbc1191a0a52eff69f2445df4f9b17ad2b417be66c3710"
_CrySeal_AesCipher() => "f58c4c04d6e5f1ba779eabfb5f7bfbd69cfc4e967edb808d679f777bc6702c7d"
	. "39f23369a9d9bacfa530e26304231461b2eb05e2c39be9fcda6c19078c6a9d1b"

; The hexadecimal text of one run's used bytes.
_CrySeal_Aes(Hex, Encrypt, Padding*) {
	Data := _CrySeal_Bytes(Hex)
	Out := CryptoAesCbc(_CrySeal_AesKey(), _CrySeal_AesIv(), Data.Ptr, Data.Size, Encrypt, Padding*)
	return Out is Buffer ? _CrySeal_Hex(Out, Out.UsedSize) : "refused:" . Out
}

_CrySeal_AesVectors() {
	AssertEqual(_CrySeal_AesCipher(), _CrySeal_Aes(_CrySeal_AesPlain(), true, false), "F.2.5, whole blocks")
	AssertEqual(_CrySeal_AesPlain(), _CrySeal_Aes(_CrySeal_AesCipher(), false, false), "F.2.6, whole blocks")
	Padded := _CrySeal_AesCipher() . "3f461796d6b0d6b2e0c2a72b4d80e644"
	AssertEqual(Padded, _CrySeal_Aes(_CrySeal_AesPlain(), true), "padding adds one block to whole blocks")
	AssertEqual(_CrySeal_AesPlain(), _CrySeal_Aes(Padded, false), "and is removed again")
}
Test("crypto cipher: AES-256-CBC matches NIST SP 800-38A", _CrySeal_AesVectors)

_CrySeal_AesPartialBlocks() {
	; "fooba" and the empty message, sealed by openssl enc -aes-256-cbc under the same key
	AssertEqual("3867788495c9f6e7e33922084dd45468", _CrySeal_Aes("666f6f6261", true), "five bytes fill one block")
	AssertEqual("666f6f6261", _CrySeal_Aes("3867788495c9f6e7e33922084dd45468", false), "five bytes come back")
	AssertEqual("7e9248e5d829ca7593f0c549db2f5b8c", _CrySeal_Aes("", true), "an empty message seals one padding block")
	AssertEqual("", _CrySeal_Aes("7e9248e5d829ca7593f0c549db2f5b8c", false), "and opens to no byte")
}
Test("crypto cipher: a partial or empty message is padded as openssl pads it", _CrySeal_AesPartialBlocks)

_CrySeal_AesKeepsTheIv() {
	Iv := _CrySeal_AesIv(), Data := _CrySeal_Bytes(_CrySeal_AesPlain())
	CryptoAesCbc(_CrySeal_AesKey(), Iv, Data.Ptr, Data.Size, true)
	AssertEqual("000102030405060708090a0b0c0d0e0f", _CrySeal_Hex(Iv), "the caller's vector is only read")
	AssertEqual(_CrySeal_AesPlain(), _CrySeal_Hex(Data), "the caller's bytes are only read")
}
Test("crypto cipher: the caller's initialisation vector does not change", _CrySeal_AesKeepsTheIv)

_CrySeal_AesRefusals() {
	Answers := []
	Short := _CrySeal_Bytes("00"), Block := _CrySeal_Bytes("00000000000000000000000000000000")
	Lines := CoreCapturedLog(() => (
		Answers.Push(_CrySeal_Aes("f58c4c04d6e5f1ba779eabfb5f7bfbd6", false)),
		Answers.Push(_CrySeal_Aes("666f6f6261", true, false)),
		Answers.Push(CryptoAesCbc(Short, _CrySeal_AesIv(), Block.Ptr, Block.Size, true))))
	AssertEqual("refused:", Answers[1], "a block without valid padding is refused")
	AssertEqual("refused:", Answers[2], "a partial block without padding is refused")
	AssertEqual("", Answers[3], "a one-byte key is refused")
	AssertEqual(3, CoreCapturedLogCount(Lines, "[ERROR] [Crypto]", "CryptoAesCbc failed"), "each refusal is logged")
	AssertEqual(1, CoreCapturedLogCount(Lines, "BCryptGenerateSymmetricKey failed"), "the refused key names its stage")
	AssertEqual(1, CoreCapturedLogCount(Lines, "BCryptDecrypt"), "the refused opening names its stage")
	AssertEqual(1, CoreCapturedLogCount(Lines, "BCryptEncrypt"), "the refused sealing names its stage")
}
Test("crypto cipher: a wrong key, padding or length answers nothing and is logged", _CrySeal_AesRefusals)





; =============================
; =============================
; ======= 2/ Signatures =======
; =============================
; =============================

; RFC 6979 A.2.5: the public point, and the signature of "sample".
_CrySeal_EcPoint() => "60FED4BA255A9D31C961EB74C6356D68C049B8923B61FA6CE669622E60F29FB6"
	. "7903FE1008B8BC99A41AE9E95628BC64F2F1B20C2D7E9F5177A3C294D4462299"
_CrySeal_EcSignature() => "EFD48B2AACB6A8FD1140DD9CD45E81D69D2C877B56AAF991C34D0EA84EAF3716"
	. "F7CB1C942D657C41D436C7A1B6E29F65F3E900DBB9AFF4064DC4AB2F843ACDA8"

_CrySeal_EcVerify(PrefixHex, PointHex, Message, SignatureHex) {
	return CryptoEcdsaP256Verify(_CrySeal_Bytes(PrefixHex . PointHex), StrLen(PrefixHex) // 2, 32, Message,
		_CrySeal_Bytes(SignatureHex))
}

_CrySeal_EcdsaVector() {
	AssertEqual("", _CrySeal_EcVerify("", _CrySeal_EcPoint(), "sample", _CrySeal_EcSignature()), "the RFC signature")
	AssertEqual("", _CrySeal_EcVerify("30590004", _CrySeal_EcPoint(), "sample", _CrySeal_EcSignature()),
		"the point is read at its offset")
	AssertEqual("mismatch", _CrySeal_EcVerify("", _CrySeal_EcPoint(), "Sample", _CrySeal_EcSignature()),
		"another message")
	AssertEqual("mismatch", _CrySeal_EcVerify("", _CrySeal_EcPoint(), "sample",
		SubStr(_CrySeal_EcSignature(), 1, 126) . "A9"), "one bit of the signature")
}
Test("crypto signature: ECDSA P-256 accepts the RFC 6979 signature only", _CrySeal_EcdsaVector)

_CrySeal_EcdsaBadKey() {
	Reason := 0
	Lines := CoreCapturedLog(() => Reason := CryptoEcdsaP256Verify(_CrySeal_Bytes(_CrySeal_EcPoint()), 0, 16,
		"sample", _CrySeal_Bytes(_CrySeal_EcSignature())))
	AssertEqual("bad_key", Reason, "components of 16 bytes are no P-256 key")
	AssertEqual(1, CoreCapturedLogCount(Lines, "[ERROR] [Crypto]", "CryptoEcdsaP256Verify refused (bad_key)"),
		"the refusal names its stage")
	; Windows refuses a point outside the curve at import, Wine at verification.
	AssertTrue(_CrySeal_EcVerify("", SubStr(_CrySeal_EcPoint(), 1, 126) . "9A", "sample", _CrySeal_EcSignature()) != "",
		"a point outside the curve verifies nothing")
}
Test("crypto signature: a key that is not P-256 is a bad key", _CrySeal_EcdsaBadKey)

; BCRYPT_RSAKEY_BLOB (full private) of the RFC 7515 A.2 key.
_CrySeal_RsaBlob() {
	return CryptoBase64Decode("UlNBMwAIAAADAAAAAAEAAIAAAACAAAAAAQABofgWCuLjybRlzo0tZWJjNiuSfb4p4fAkd/wWJcyQoTbji9k0l8W26mPddxHm"
		. "fHQp+Vaw+4qPCJrcS2mJPMEzP1Pt0Bm4d4QlL+yRT+SFd2lZS+pCgNMsD1W/YpRPEwOWvG6b32690r2jZ47soMZo9wGzjb/7"
		. "OMg0LOL+bSf63kpaSHSXndS5z5rexMdbBYUsLA9e+KXBdQOS+UTo7WTBEMa2R2CapHg665xsmtdVMTBQY4uDZlxvb3qCo5Zw"
		. "Kh9kG4LT6/I5IhlJH7aGhyxXFvUK+DWNmoudF8NAco9/h9iaGNj8q2ethFkMLs91kzk2PAcDTW9gb54h4FRWyuXpoeAcxBDr"
		. "SKZlXVRGTQqku22guHK3dKap0R/+SAd48N23MRp+kC75xLX3VHYmK6gXbLNZefAUNyoaKCnkE2vQAdB8Pz8uTyXUyTT2PHEJ"
		. "+6Lmdiig3JpzxgWObe8i3NUJUOcR3cFtVYbyp/p16oSUwYCD4LZXQvig1ec/stlw8BlHuQPEfgmVtjL0Uyyx88GZFF1fOunH"
		. "3+7cepKmtH4pxhtCoHqpWmT8YAmZxaewHgHAjLYsp1ZSe7zFYHj7C6ul7TjeLQeZD/YwD66t62wDmpe/HlB+TnBA+njbglfI"
		. "sRLtXlnDzQkv5dTltRJ11BKBBypeeF6689rjcJIDEz9RWdcHAp9XcCSrn8wVkMVkKdb7DOX4IKjzdahm+ctDAJN4O/y7OW5F"
		. "KebvUjdAIt2GuoTZ71iTG+7F0F+lP88jtjP4U4qe7VHoewl4MKOfXZKTe+YCS1XbNvfgwJ3Ltyl1OH9hWvu2yza7q+d5PCsD"
		. "zqtm27kxuvULVeya+TEdAB1ijYf/evpitUf+4JYbLpvNXWcY052Mpz22aR84mY3nh3F2LF2mjMJDpTg7FmuyPcVw6EcGyoAe"
		. "9fa65iNqCq+jdw6PVNGo2hxfjSiZ8IIzHdsPXI89//pMjZcQK9r+CCoRjaZjOYiIDktVWZzmevJuv6WywUqd57LE3Zar3dLS"
		. "Ikx1IYd7DHOhrWvxkwPQsRM2tOgrjbcrfvtQJipd+DlcxyVuuM9sQLdgjVk2oy26F0EmpScGLq2MowX7fhd/QJQ3ydy5cY7Y"
		. "IBi87w93IKLEdfnbJtoOPLUW0ITrJReOgo1cq9SbsxYawBgfp/gh6A5603k2+ZQwVK0JKSHuLFkuQ3USrnGkac0KK8N+UmxF"
		. "AFcfHWF1HWTpSXB7YlkPnQulfJY8QB4/zy8s073siOUDv8ZDmwsoyC99N5dnH1IT7tjBWiXY1c6gAl7jqy6Lf3khb8Y76lYn"
		. "U7QGRMahUSfZspVFQKC74aMFVpgtTp/eX2Ql8U1LcTRBtV3HO5tK7cySrOOSfjf1fQz9XnWB+lEsj0lhqesLgPioB0ZyilX/"
		. "RkcfNCUGO51TZC9e3h6E1hMIGvpcItBRKFvWO5Q7Vl2JigVoVBPlPDxsZSX/H+NOPdxw8NVkUP2ki6EuEE6d65+4GIHhxL3y"
		. "XZJH9FDIZZJ5aOdzNPRBT3WnUOE5VG46inOd")
}

; SHA-256 of the RFC's signing input.
_CrySeal_RsaDigest() => _CrySeal_Bytes("c88a34847b4ffb12a9326e540f144b3dcc4d5515f18701e7d6e0ee7866c9c705")

_CrySeal_RsaVector() {
	Signature := CryptoRsaPkcs1SignSha256(_CrySeal_RsaBlob(), _CrySeal_RsaDigest(), 256)
	AssertTrue(Signature is Buffer, "the published key signs")
	AssertEqual("cC4hiUPoj9Eetdgtv3hF80EGrhuB//dzERat0XF9g2VtQgr9PJbu3XOiZj5RZmh7AAuHIm4Bh+0Qc/lF5YKt/O8W2Fp5jujG"
		. "bds9uJdbF9CUAr7t1dnZcAcQjbKBYNX4BAynRFdiuB++f/nZLgrnbyTyWzO75vRK5h6xBArLIARNPvkSjtQBMHlb1L07Qe7K"
		. "0GarZRmB/eSN9383LcOLn6/dO++xi12jzDwusC+eOkHWEsqtFZESc6BfI7noOPqvhJ1phCnvWh6IeYI2w9QOYEUipUTI8np6"
		. "LbgGY9Fs98rqVt5AXLIhWkWywlVmtVrBp0igcN/IoypGlUPQGe77Rw==",
		CryptoBase64Encode(Signature), "the signature the RFC publishes")
}
Test("crypto signature: RS256 gives the RFC 7515 signature", _CrySeal_RsaVector)

_CrySeal_RsaRefusals() {
	Damaged := _CrySeal_RsaBlob()
	NumPut("UInt", 0, Damaged, 0)
	AssertEqual("key_refused", CryptoRsaPkcs1SignSha256(Damaged, _CrySeal_RsaDigest(), 256), "a blob without its magic")
	AssertEqual("key_refused", CryptoRsaPkcs1SignSha256(_CrySeal_RsaBlob(), _CrySeal_RsaDigest(), 257),
		"a size above the modulus is not a full signature")
	AssertEqual("key_refused", CryptoRsaPkcs1SignSha256(_CrySeal_RsaBlob(), _CrySeal_RsaDigest(), 255),
		"a size below the modulus")
}
Test("crypto signature: RSA refuses a damaged key and a wrong modulus size", _CrySeal_RsaRefusals)





; =================================
; =================================
; ======= 3/ Random numbers =======
; =================================
; =================================

_CrySeal_RandomBytes() {
	AssertEqual(1, CryptoRandomBytes(1).Size, "one byte is the smallest draw")
	First := CryptoRandomBytes(32), Second := CryptoRandomBytes(32)
	AssertEqual(32, First.Size, "the asked count")
	AssertTrue(_CrySeal_Hex(First) != _CrySeal_Hex(Second), "two draws of 32 bytes differ")
	for Count in [0, -1, "3", 1.5] {
		Refused := ""
		try CryptoRandomBytes(Count)
		catch as Err
			Refused := Type(Err)
		AssertEqual("ValueError", Refused, "a count that is not a positive integer: " . Count)
	}
}
Test("crypto random: bytes come in the asked count, at least one", _CrySeal_RandomBytes)

_CrySeal_RandomIntegerRanges() {
	Seen := Map()
	loop 400 {
		Value := CryptoRandomInteger(-2, 1)
		AssertTrue(Value is Integer && Value >= -2 && Value <= 1, "a draw stays in its range")
		Seen[Value] := true
	}
	AssertEqual(4, Seen.Count, "both ends and everything between are drawn")
	; A range far above 2^32 proves that every random byte takes part.
	Above := 0
	loop 64
		Above += CryptoRandomInteger(0, 0xFFFFFFFFFFFF) > 0xFFFFFFFF ? 1 : 0
	AssertTrue(Above > 0, "a 48-bit range reaches above 32 bits")
	AssertThrows(() => CryptoRandomInteger(1, 0), "an empty range")
}
Test("crypto random: integers cover their whole range, both ends included", _CrySeal_RandomIntegerRanges)





; =================================
; =================================
; ======= 4/ DPAPI and wipe =======
; =================================
; =================================

_CrySeal_DpapiRoundTrip() {
	Plain := _CrySeal_Bytes("00ff10e9")
	Sealed := CryptoDpapiProtect(Plain, "purpose-" . Chr(0xE9))
	AssertTrue(Sealed is Buffer && Sealed.Size > Plain.Size, "the sealed blob holds more than its bytes")
	AssertFalse(InStr(_CrySeal_Hex(Sealed), "00ff10e9"), "the plain bytes do not show in the blob")
	AssertEqual("00ff10e9", _CrySeal_Hex(CryptoDpapiUnprotect(Sealed, "purpose-" . Chr(0xE9))), "the same purpose opens it")
	AssertEqual("00ff10e9", _CrySeal_Hex(Plain), "the caller's bytes stay")
}
Test("crypto seal: DPAPI gives the exact bytes back under the same purpose", _CrySeal_DpapiRoundTrip)

_CrySeal_DpapiRefusals() {
	Sealed := CryptoDpapiProtect(_CrySeal_Bytes("0102"), "one")
	Answers := []
	Lines := CoreCapturedLog(() => Answers.Push(CryptoDpapiUnprotect(Sealed, "two")))
	AssertEqual("", Answers[1], "another purpose opens nothing")
	AssertEqual(1, CoreCapturedLogCount(Lines, "[ERROR] [Crypto]", "DPAPI unprotection refused"), "the refusal is logged")
	Lines := CoreCapturedLog(() => (Answers.Push(CryptoDpapiProtect(Buffer(0), "one")),
		Answers.Push(CryptoDpapiUnprotect(Buffer(0), "one"))))
	AssertEqual("", Answers[2], "nothing to seal")
	AssertEqual("", Answers[3], "nothing to open")
	AssertEqual(0, Lines.Length, "an empty input is no DPAPI failure")
}
Test("crypto seal: DPAPI refuses another purpose and answers nothing for nothing", _CrySeal_DpapiRefusals)

; The purpose is its UTF-8 bytes without a NUL: a blob sealed by an earlier
; version, or by another program with that purpose, must keep opening.
_CrySeal_DpapiPurposeBytes() {
	Data := _CrySeal_Bytes("a1b2c3"), Purpose := _CrySeal_Bytes("6b6579")
	InBlob := Buffer(2 * A_PtrSize, 0), PurposeBlob := Buffer(2 * A_PtrSize, 0), OutBlob := Buffer(2 * A_PtrSize, 0)
	NumPut("UInt", Data.Size, InBlob), NumPut("Ptr", Data.Ptr, InBlob, A_PtrSize)
	NumPut("UInt", Purpose.Size, PurposeBlob), NumPut("Ptr", Purpose.Ptr, PurposeBlob, A_PtrSize)
	AssertTrue(DllCall("Crypt32\CryptProtectData", "Ptr", InBlob, "Ptr", 0, "Ptr", PurposeBlob, "Ptr", 0, "Ptr", 0,
		"UInt", 1, "Ptr", OutBlob, "Int"), "the reference blob is sealed")
	Sealed := Buffer(NumGet(OutBlob, 0, "UInt"), 0), Pointer := NumGet(OutBlob, A_PtrSize, "Ptr")
	DllCall("RtlMoveMemory", "Ptr", Sealed, "Ptr", Pointer, "UPtr", Sealed.Size)
	DllCall("Kernel32\LocalFree", "Ptr", Pointer)
	AssertEqual("a1b2c3", _CrySeal_Hex(CryptoDpapiUnprotect(Sealed, "key")), "the three bytes of the purpose open it")
}
Test("crypto seal: the DPAPI purpose is its UTF-8 bytes without a NUL", _CrySeal_DpapiPurposeBytes)

_CrySeal_Wipe() {
	Secret := _CrySeal_Bytes("0102030405")
	CryptoWipe(Secret)
	AssertEqual("0000000000", _CrySeal_Hex(Secret), "every byte is zero, the last one included")
	Empty := Buffer(0)
	CryptoWipe(Empty)
	AssertEqual(0, Empty.Size, "an empty buffer is left alone")
}
Test("crypto seal: wiping zeroes every byte of the key", _CrySeal_Wipe)
