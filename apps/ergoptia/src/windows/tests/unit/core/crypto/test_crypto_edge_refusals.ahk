; tests/unit/core/crypto/test_crypto_edge_refusals.ahk

; ==============================================================================
; MODULE: Crypto Edge Refusal Tests
; DESCRIPTION:
; The inputs the crypto adapter answers without asking Windows, or refuses with a
; reason: nothing to encode, an empty HMAC key, an empty or too wide range.
; ==============================================================================

#Requires AutoHotkey v2.0

_CryEdge_Message(Work) {
	try Work.Call()
	catch as Err
		return Type(Err) . ": " . Err.Message
	return "accepted"
}

_CryEdge_Ranges() {
	AssertEqual("ValueError: CryptoRandomInteger needs a range that is not empty", _CryEdge_Message(() => CryptoRandomInteger(3, 2)))
	AssertEqual("ValueError: CryptoRandomInteger needs a range no wider than its random bits",
		_CryEdge_Message(() => CryptoRandomInteger(0, 1 << 48)))
	AssertEqual(3, CryptoRandomInteger(3, 3), "one value is a range")
	AssertEqual("ValueError: CryptoRandomBytes needs a positive byte count", _CryEdge_Message(() => CryptoRandomBytes(0)))
	AssertEqual("ValueError: CryptoRandomBytes needs a positive byte count", _CryEdge_Message(() => CryptoRandomBytes("4")))
}
Test("crypto random: a refused range says what is wrong with it", _CryEdge_Ranges)

_CryEdge_Nothing() {
	AssertEqual("", CryptoBase64Encode(Buffer(0)))
	AssertEqual("", CryptoBase64EncodeUtf8(""))
	AssertEqual(0, CryptoBase64Decode("").Size)
	Message := _CryEdge_Message(() => CryptoBase64EncodeUtf8(5))
	AssertEqual("TypeError: CryptoBase64EncodeUtf8 requires a String", Message)
	AssertEqual("TypeError: Binary SHA-256 requires a Buffer", _CryEdge_Message(() => CryptoSha256Bytes("text")))
	AssertEqual(CryptoSha256("text"), ADAPTER_CRYPTO["sha256"].Call("text"), "the port answers with the same digest")
}
Test("crypto encoding: nothing is encoded as nothing", _CryEdge_Nothing)
