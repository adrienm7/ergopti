; tests/unit/ai/api/test_token_crypto_envelopes.ahk

; ==============================================================================
; MODULE: API Token Crypto, Envelopes
; DESCRIPTION:
; What becomes of an API token on its way to the disk and back, through the
; account's real DPAPI: the sealed form, each refusal of the writer, what the
; reader does with an envelope it cannot open, and the memory a sealing costs.
; The envelopes these tests need sealed otherwise come from the crypto adapter,
; which binds DPAPI on its own.
;
; ROOT CAUSE ENCODED:
; A token written in clear is a leak, and an envelope the reader empties is a key
; the user has to find again: neither side may guess.
; ==============================================================================

#Requires AutoHotkey v2.0





; ===============================
; ===============================
; ======= 1/ Fixtures ===========
; ===============================
; ===============================

global _LTCE_PURPOSE := "ergopti.llm.token"

_LTCE_Bytes(Text) {
	Bytes := Buffer(StrPut(Text, "UTF-8") - 1)
	StrPut(Text, Bytes, Bytes.Size, "UTF-8")
	return Bytes
}

; An envelope holding these bytes, sealed for this purpose by the adapter.
_LTCE_Envelope(Bytes, Purpose) {
	Sealed := CryptoDpapiProtect(Bytes, Purpose)
	AssertTrue(Sealed is Buffer, "the adapter seals")
	return "dpapi:" . CryptoBase64Encode(Sealed)
}

; Runs Body(Lines), Lines receiving what is logged meanwhile.
_LTCE_WithLog(Body) {
	global _LOGGER_TEST_SINK, _LOGGER_DEDUP_KEY, _LOGGER_DEDUP_COUNT
	Saved := _LOGGER_TEST_SINK, Lines := []
	try {
		; The logger folds a line repeated within seconds: each run starts afresh
		_LOGGER_DEDUP_KEY := "", _LOGGER_DEDUP_COUNT := 0
		; The logger may add a line of its own, such as a full queue late in a long run
		LoggerSetTestSink((Line) => InStr(Line, "[ApiTokenCrypto]", true) ? Lines.Push(Line) : 0)
		Body(Lines)
	} finally
		_LOGGER_TEST_SINK := Saved
}

; The bytes this process alone has committed.
_LTCE_PrivateBytes() {
	; PROCESS_MEMORY_COUNTERS_EX: PrivateUsage is its last pointer-sized field
	Size := 8 + 9 * A_PtrSize
	Counters := Buffer(Size, 0)
	NumPut("UInt", Size, Counters, 0)
	AssertTrue(DllCall("Kernel32\K32GetProcessMemoryInfo", "Ptr", DllCall("Kernel32\GetCurrentProcess", "Ptr"), "Ptr", Counters,
		"UInt", Size, "Int"), "the process reports its memory")
	return NumGet(Counters, Size - A_PtrSize, "UPtr")
}





; ===============================
; ===============================
; ======= 2/ Sealing ============
; ===============================
; ===============================

_LTCE_Sealed() {
	global _LTCE_PURPOSE
	for Token in ["k", "sk-fixture-0123456789", "sk-é漢😀"] {
		Envelope := LLM_ApiToken_Encrypt(Token)
		AssertEqual("dpapi:", SubStr(Envelope, 1, 6), Token . ": the marker")
		AssertTrue(RegExMatch(Envelope, "^dpapi:[A-Za-z0-9+/]+={0,2}$"), Token . ": one line of Base64")
		; One letter turns up in any Base64 text by chance; the longer tokens hold a dash, which Base64 never does.
		if (StrLen(Token) > 1)
			AssertEqual(0, InStr(Envelope, Token, true), Token . " is not in it")
		Opened := CryptoDpapiUnprotect(CryptoBase64Decode(SubStr(Envelope, 7)), _LTCE_PURPOSE)
		AssertTrue(Opened is Buffer, Token . ": the adapter opens it under the same purpose")
		AssertEqual(_LTE_Hex(_LTCE_Bytes(Token)), _LTE_Hex(Opened), Token . ": the token's bytes and nothing more")
		AssertEqual(Token, LLM_ApiToken_Decrypt(Envelope), Token . " comes back")
		AssertEqual(Envelope, LLM_ApiToken_Encrypt(Envelope), Token . ": an envelope is not sealed twice")
		AssertTrue(LLM_ApiToken_IsValidEnvelope(Envelope), Token . ": it is valid")
	}
}
Test("api token crypto: a token is sealed for its purpose and comes back exactly", _LTCE_Sealed)

; The other direction: what another program of the account sealed for this purpose.
_LTCE_Opened() {
	global _LTCE_PURPOSE
	Envelope := _LTCE_Envelope(_LTCE_Bytes("sk-é漢"), _LTCE_PURPOSE)
	AssertEqual("sk-é漢", LLM_ApiToken_Decrypt(Envelope))
	AssertEqual(Envelope, LLM_ApiToken_Encrypt(Envelope))
}
Test("api token crypto: an envelope sealed elsewhere for the same purpose opens", _LTCE_Opened)

_LTCE_Written() {
	Never := (*) => Assert(false, "nothing is to be sealed")
	AssertEqual("", LLM_ApiToken_Encrypt("", Never), "no token stays no token")
	for Value in [12, 1.5, [], Map()]
		AssertEqual(false, LLM_ApiToken_Encrypt(Value, Never), "a " . Type(Value) . " is no token")
	AssertEqual(false, LLM_ApiToken_Encrypt("dpapi:not base64!", Never), "a marker with no envelope behind it")
	AssertEqual(false, LLM_ApiToken_Encrypt(_LTCE_Envelope(_LTCE_Bytes("x"), "another.purpose"), Never),
		"an envelope this driver cannot open")
	Given := []
	Good := CryptoBase64Encode(CryptoDpapiProtect(_LTCE_Bytes("sk-clear"), _LTCE_PURPOSE))
	AssertEqual("dpapi:" . Good, LLM_ApiToken_Encrypt("sk-clear", (Text) => (Given.Push(Text), Good)), "what the sealer answers")
	AssertEqual(1, Given.Length, "asked once")
	AssertEqual("sk-clear", Given[1], "for the token itself")
	; Another letter case is no marker: the token is sealed like any other
	Given := []
	AssertEqual("dpapi:" . Good, LLM_ApiToken_Encrypt("DPAPI:QQ==", (Text) => (Given.Push(Text), Good)))
	AssertEqual("DPAPI:QQ==", Given[1])
}
Test("api token crypto: what the writer seals, keeps or refuses", _LTCE_Written)

_LTCE_SealerFaults() {
	for Row in [["", "an empty answer"], [0, "a number"], [12, "another number"], ["QQ==", "Base64 that DPAPI did not make"],
			["not base64!", "no Base64"]]
		AssertEqual(false, LLM_ApiToken_Encrypt("sk-clear", _LTCE_Answer.Bind(Row[1])), Row[2] . " seals nothing")
	_LTCE_WithLog(_Body)
	_Body(Lines) {
		AssertEqual(false, LLM_ApiToken_Encrypt("sk-clear", _LTCE_Throw), "a sealer that throws seals nothing")
		AssertEqual(1, Lines.Length, "the failure is logged once")
		AssertContains(Lines[1], "sealer down")
		AssertFalse(InStr(Lines[1], "sk-clear"), "without the token")
	}
}
_LTCE_Answer(Value, *) {
	return Value
}
_LTCE_Throw(*) {
	throw Error("sealer down")
}
Test("api token crypto: a sealer that fails never leaves the token in clear", _LTCE_SealerFaults)





; ===============================
; ===============================
; ======= 3/ Reading ============
; ===============================
; ===============================

_LTCE_ReadBack() {
	_LTCE_WithLog(_Body)
	_Body(Lines) {
		AssertEqual("", LLM_ApiToken_Decrypt(""))
		for Clear in ["sk-legacy", "dpapi", "DPAPI:QQ==", " dpapi:QQ=="]
			AssertEqual(Clear, LLM_ApiToken_Decrypt(Clear), "a token written before the sealing: " . Clear)
		AssertEqual(0, Lines.Length, "none of them is a fault")
	}
	for Broken in ["dpapi:", "dpapi:not base64!", "dpapi:QR==", "dpapi:QQ", "dpapi:QUJD`n"]
		_LTCE_WithLog(_LTCE_BrokenIsLogged.Bind(Broken))
	_LTCE_WithLog(_Lost)
	_Lost(Lines) {
		Foreign := _LTCE_Envelope(_LTCE_Bytes("x"), "another.purpose")
		AssertEqual(Foreign, LLM_ApiToken_Decrypt(Foreign), "an envelope of another purpose is kept, not emptied")
		AssertEqual(1, Lines.Length, "and the failure is logged")
		AssertEqual("dpapi:QQ==", LLM_ApiToken_Decrypt("dpapi:QQ=="), "so is one DPAPI did not make")
	}
}
_LTCE_BrokenIsLogged(Broken, Lines) {
	AssertEqual(false, LLM_ApiToken_Decrypt(Broken), "a broken envelope: " . Broken)
	AssertEqual(1, Lines.Length, "is logged: " . Broken)
}
Test("api token crypto: the reader never empties what it cannot open", _LTCE_ReadBack)

_LTCE_Predicates() {
	global _LTCE_PURPOSE
	Good := _LTCE_Envelope(_LTCE_Bytes("x"), _LTCE_PURPOSE)
	; One NUL byte is sealed content that reads as no text at all
	Empty := _LTCE_Envelope(Buffer(1, 0), _LTCE_PURPOSE)
	; value, whether it is an envelope, whether this account opens it to a token
	Rows := [[Good, true, true], [Empty, true, false], ["dpapi:QQ==", true, false],
		[_LTCE_Envelope(_LTCE_Bytes("x"), "another.purpose"), true, false], ["dpapi:QR==", false, false], ["dpapi:", false, false],
		["dpapi:not base64!", false, false], ["sk-clear", false, false], ["DPAPI:QQ==", false, false], ["", false, false],
		[12, false, false], [Map(), false, false]]
	for Row in Rows {
		AssertEqual(Row[2], LLM_ApiToken_IsEncrypted(Row[1]), "row " . A_Index . ": an envelope")
		AssertEqual(Row[3], LLM_ApiToken_IsValidEnvelope(Row[1]), "row " . A_Index . ": one that opens")
		AssertEqual(Row[2], LLM_ApiToken_Unusable(Row[1]), "row " . A_Index . ": a loaded token still sealed is unusable")
	}
}
Test("api token crypto: an envelope, one that opens and an unusable token are told apart", _LTCE_Predicates)

_LTCE_Codec() {
	AssertEqual("QUI=", _LLM_Base64Encode(_LTCE_Bytes("AB")))
	AssertEqual("4142", _LTE_Hex(_LLM_Base64Decode("QUI=")))
	AssertEqual("41", _LTE_Hex(_LLM_Base64Decode("QQ==")), "a single byte")
	AssertEqual("", _LLM_Base64Decode("not base64!"))
	AssertEqual("", _LLM_Base64Decode(""))
	AssertEqual("", _LLM_DPAPI_Unprotect(""), "nothing to open")
	AssertEqual("", _LLM_DPAPI_Unprotect("not base64!"))
}
Test("api token crypto: the Base64 of an envelope", _LTCE_Codec)

; DPAPI allocates each answer: one the driver keeps is a copy of a secret, or of its
; envelope, that stays in memory until it quits.
_LTCE_Memory() {
	Megabyte := 1 << 20, Rounds := 16
	Token := Format("{:0" . Megabyte . "}", 0)
	Envelope := _LLM_DPAPI_Protect(Token)
	AssertTrue(_LLM_DPAPI_Unprotect(Envelope) == Token, "a token of a megabyte comes back")
	for Name, Work in Map("sealing", () => _LLM_DPAPI_Protect(Token), "opening", () => _LLM_DPAPI_Unprotect(Envelope)) {
		Work()
		Before := _LTCE_PrivateBytes()
		loop Rounds
			Work()
		Grown := _LTCE_PrivateBytes() - Before
		AssertTrue(Grown < Rounds * Megabyte // 2, Name . " " . Rounds . " times keeps nothing (kept " . Grown . " bytes)")
	}
}
Test("api token crypto: sealing and opening free what DPAPI allocated", _LTCE_Memory)
