; tests/unit/metrics/engine/privacy/test_vault_codec.ahk

; ==============================================================================
; MODULE: Vault Codec Refusal Tests (Windows)
; DESCRIPTION:
; What the byte helpers, the envelope and the recovery code refuse, one field at a
; time: a value that is not exactly one of ours is never taken for one, and each
; refusal carries the reason the menu and the log show.
; ==============================================================================

#Include %A_ScriptDir%/support/metrics/vault_home.ahk





; ===============================
; ===============================
; ======= 1/ Byte helpers =======
; ===============================
; ===============================

_KLVC_Unhex() {
	for Refused in ["abc", "zz", "0g", "00 0", 1234, Map()]
		AssertEqual("", KL_Vault_Unhex(Refused), "no bytes come from item " . A_Index)
	Empty := KL_Vault_Unhex("")
	AssertTrue(Empty is Buffer, "no text is no byte, not a refusal")
	AssertEqual(0, Empty.Size)
	AssertEqual("00ff0a", KL_Vault_Hex(KL_Vault_Unhex("00FF0a")), "either case is read, lowercase is written")
}
Test("Vault codec: only whole hexadecimal text becomes bytes (vault-codec-bytes)", _KLVC_Unhex)

_KLVC_Bytes() {
	AssertEqual(0, _KL_Vault_Utf8("").Size)
	AssertEqual("c3a961", KL_Vault_Hex(_KL_Vault_Utf8("éa")), "no byte is added after the text")
	A := KL_Vault_Unhex("0102"), B := KL_Vault_Unhex("030405"), None := KL_Vault_Unhex("")
	AssertEqual("0102030405", KL_Vault_Hex(_KL_Vault_Concat(A, B)))
	AssertEqual("0102", KL_Vault_Hex(_KL_Vault_Concat(A, None)))
	AssertEqual("0102", KL_Vault_Hex(_KL_Vault_Concat(None, A)))
}
Test("Vault codec: texts and buffers join without a stray byte (vault-codec-bytes)", _KLVC_Bytes)

_KLVC_Same() {
	AssertTrue(_KL_Vault_Same("abc", "abc"))
	AssertTrue(_KL_Vault_Same("", ""))
	for Pair in [["ab", "abc"], ["abc", "ab"], ["xbc", "abc"], ["axc", "abc"], ["abx", "abc"], ["ABC", "abc"], ["", "a"]]
		AssertFalse(_KL_Vault_Same(Pair[1], Pair[2]), Pair[1] . " is not " . Pair[2])
}
Test("Vault codec: two texts are the same only when every character is (vault-codec-bytes)", _KLVC_Same)

_KLVC_KeySizes() {
	for Size in [0, 31, 33] {
		for Derive in [KL_Vault_MacKey, KL_Vault_KeyId]
			AssertTrue(VaultHome_Thrown(Derive.Bind(Buffer(Size, 1))) is ValueError, Size . " bytes are no data key")
	}
	AssertEqual(32, KL_Vault_MacKey(Buffer(32, 1)).Size)
	AssertEqual(16, StrLen(KL_Vault_KeyId(Buffer(32, 1))))
	AssertTrue(KL_Vault_KeyId(Buffer(32, 1)) != KL_Vault_KeyId(Buffer(32, 2)))
}
Test("Vault codec: only 32 bytes are a data key (vault-codec-keys)", _KLVC_KeySizes)

_KLVC_Refusals(Home) {
	Bytes := Buffer(16, 7)
	AssertTrue(VaultHome_Thrown(() => KL_Vault_Pbkdf2(Bytes, Bytes, 0)) is OSError, "no key comes from no derivation")
	AssertTrue(VaultHome_Thrown(() => _KL_Vault_SealText(Buffer(5, 1), "text")) is OSError, "no seal without AES")
	AssertEqual(32, KL_Vault_Pbkdf2(Bytes, Bytes, 1).Size)
}
Test("Vault codec: what CNG refuses stops the caller (vault-codec-keys)", VaultHome_Run.Bind(_KLVC_Refusals))





; ===========================
; ===========================
; ======= 2/ Envelope =======
; ===========================
; ===========================

; The four fields of an envelope that opens, and its MAC key.
_KLVC_Fields() {
	Key := Buffer(32, 9)
	return {Id: KL_Vault_KeyId(Key), Iv: "000102030405060708090a0b0c0d0e0f", Cipher: "AAECAwQFBgcICQoLDA0ODw==",
		Mac: KL_Vault_MacKey(Key)}
}

_KLVC_Marker() {
	AssertTrue(KL_Vault_IsEnvelope(KL_VAULT_MARKER . ":"))
	for Other in [KL_VAULT_MARKER, " " . KL_VAULT_MARKER . ":", StrUpper(KL_VAULT_MARKER) . ":", "ergopti-enc-v1:", "", 2, Map()]
		AssertFalse(KL_Vault_IsEnvelope(Other), "item " . A_Index . " has no marker")
}
Test("Vault envelope: a value is one by its exact marker (vault-codec-envelope)", _KLVC_Marker)

_KLVC_Whole() {
	F := _KLVC_Fields()
	Whole := KL_Vault_Wrap(F.Id, F.Iv, F.Cipher, F.Mac)
	AssertEqual(true, KL_Vault_IsWholeEnvelope(Whole))
	for Other in [SubStr(Whole, 1, -1), Whole . "0", " " . Whole, Whole . "`n", KL_VAULT_MARKER . ":", "", 2, Map()]
		AssertEqual(false, KL_Vault_IsWholeEnvelope(Other), "item " . A_Index . " is not whole")
}
Test("Vault envelope: a cut or longer one is not whole (vault-codec-envelope)", _KLVC_Whole)

_KLVC_WrapRefuses() {
	F := _KLVC_Fields()
	for Row in [[SubStr(F.Id, 2), F.Iv, F.Cipher], [F.Id . "0", F.Iv, F.Cipher], [F.Id, SubStr(F.Iv, 2), F.Cipher],
		[F.Id, F.Iv . "0", F.Cipher], [F.Id, F.Iv, ""], [F.Id, F.Iv, "AA:A"], [F.Id, F.Iv, "==AA"]]
		AssertTrue(VaultHome_Thrown(KL_Vault_Wrap.Bind(Row[1], Row[2], Row[3], F.Mac)) is ValueError,
			"field set " . A_Index . " is not sealed")
}
Test("Vault envelope: one invalid field alone is never sealed (vault-codec-envelope)", _KLVC_WrapRefuses)

_KLVC_Unwrap() {
	F := _KLVC_Fields(), Asked := []
	Known(Id) => (Asked.Push(Id), Id == F.Id ? F.Mac : "")
	Whole := KL_Vault_Wrap(F.Id, F.Iv, F.Cipher, F.Mac), Mac := SubStr(Whole, -64), Reason := "stale"
	Opened := KL_Vault_Unwrap(Whole, Known, &Reason)
	AssertEqual(F.Id . " " . F.Iv . " " . F.Cipher, Opened["key_id"] . " " . Opened["iv_hex"] . " " . Opened["ciphertext_b64"])
	AssertEqual("", Reason, "an opened envelope has no refusal")
	AssertTrue(KL_Vault_Unwrap(SubStr(Whole, 1, -64) . StrUpper(Mac), Known) is Map, "a MAC reads in either case")
	Asked := [], Head := KL_VAULT_MARKER . ":"
	for Broken in [Head . SubStr(F.Id, 3) . ":" . F.Iv . ":" . F.Cipher . ":" . Mac,
		Head . F.Id . ":" . SubStr(F.Iv, 3) . ":" . F.Cipher . ":" . Mac,
		Head . F.Id . ":" . F.Iv . ":" . F.Cipher . ":" . SubStr(Mac, 3),
		Head . F.Id . ":" . F.Iv . ":" . F.Cipher, Head, Whole . "`n"] {
		AssertEqual("", KL_Vault_Unwrap(Broken, Known, &Reason))
		AssertEqual("malformed", Reason, "item " . A_Index)
	}
	AssertEqual(0, Asked.Length, "no key is looked for on behalf of a broken value")
	for Changed in [Head . F.Id . ":" . F.Iv . ":BAECAwQFBgcICQoLDA0ODw==:" . Mac,
		Head . F.Id . ":1" . SubStr(F.Iv, 2) . ":" . F.Cipher . ":" . Mac] {
		AssertEqual("", KL_Vault_Unwrap(Changed, Known, &Reason))
		AssertEqual("mac-mismatch", Reason, "changed field " . A_Index)
	}
	AssertEqual("", KL_Vault_Unwrap(Whole, (Id) => "", &Reason))
	AssertEqual("unknown-key", Reason)
	AssertEqual("", KL_Vault_Unwrap("typed text", Known, &Reason))
	AssertEqual("not-envelope", Reason)
}
Test("Vault envelope: each field is checked, and each refusal says why (vault-codec-envelope)", _KLVC_Unwrap)





; =================================
; =================================
; ======= 3/ Sealed secrets =======
; =================================
; =================================

; An authentic envelope of any ciphertext, as a damaged writer would leave one.
_KLVC_Authentic(Key, CipherB64) {
	return KL_Vault_Wrap(KL_Vault_KeyId(Key), "000102030405060708090a0b0c0d0e0f", CipherB64, KL_Vault_MacKey(Key))
}

_KLVC_OpenText(Home) {
	Key := Buffer(32, 3), Reason := "stale"
	AssertEqual("secret é", _KL_Vault_OpenText(Key, _KL_Vault_SealText(Key, "secret é"), &Reason))
	AssertEqual("", Reason)
	for Row in [[_KL_Vault_SealText(Buffer(32, 4), "secret"), "unknown-key"], ["typed", "not-envelope"],
		[_KL_Vault_SealText(Key, ""), "decrypt-failed"], [_KLVC_Authentic(Key, "AAEC"), "decrypt-failed"],
		[_KLVC_Authentic(Key, "A="), "decrypt-failed"]] {
		Reason := ""
		AssertEqual("", _KL_Vault_OpenText(Key, Row[1], &Reason))
		AssertEqual(Row[2], Reason, "case " . A_Index)
	}
	Before := Home.Lines.Length
	_KL_Vault_OpenText(Key, _KLVC_Authentic(Key, "A="), &Reason)
	AssertEqual(Before, Home.Lines.Length, "nothing is handed to AES, so nothing is refused by it")
}
Test("Vault secrets: a text opens under its own key only (vault-codec-secret)", VaultHome_Run.Bind(_KLVC_OpenText))

_KLVC_OpenKey(Home) {
	Wrap := Buffer(32, 3), Folder := Buffer(32, 5), Id := KL_Vault_KeyId(Folder), Reason := ""
	Opened := _KL_Vault_Open(Wrap, _KL_Vault_Seal(Wrap, Folder), Id, &Reason)
	AssertEqual(KL_Vault_Hex(Folder), KL_Vault_Hex(Opened))
	AssertEqual("", Reason)
	NotHex := StrReplace(Format("{:064}", 0), "0", "z")
	for Row in [[_KL_Vault_Seal(Buffer(32, 4), Folder), "unknown-key"], [_KL_Vault_SealText(Wrap, "abcd"), "decrypt-failed"],
		[_KL_Vault_SealText(Wrap, NotHex), "decrypt-failed"], [_KL_Vault_Seal(Wrap, Buffer(33, 5)), "decrypt-failed"],
		[_KL_Vault_Seal(Wrap, Buffer(32, 6)), "key-mismatch"]] {
		AssertEqual("", _KL_Vault_Open(Wrap, Row[1], Id, &Reason))
		AssertEqual(Row[2], Reason, "case " . A_Index)
	}
}
Test("Vault secrets: only the folder key that a file names is taken (vault-codec-secret)", VaultHome_Run.Bind(_KLVC_OpenKey))





; ================================
; ================================
; ======= 4/ Recovery code =======
; ================================
; ================================

_KLVC_Base32() {
	for Row in [["ff", "ZW"], ["00", "00"], ["0102030405", "04106105"], ["fffefdfcfb", "ZZZFVZ7V"], ["", ""]] {
		Bytes := KL_Vault_Unhex(Row[1])
		AssertEqual(Row[2], _KL_Vault_Base32(Bytes))
		AssertEqual(Row[1], KL_Vault_Hex(_KL_Vault_Unbase32(Row[2], Bytes.Size)), "it reads back")
	}
	for Row in [["zw", 1, "lowercase"], ["ZU", 1, "a letter outside the alphabet"], ["Z", 1, "too short"],
		["ZW", 2, "a byte short"], ["ZW00", 1, "a byte too many"], ["ZZ", 1, "bits left over"]]
		AssertEqual("", _KL_Vault_Unbase32(Row[1], Row[2]), Row[3] . " is refused")
}
Test("Vault recovery code: its alphabet reads exactly the bytes it wrote (vault-codec-code)", _KLVC_Base32)

_KLVC_CodeSize() {
	for Size in [19, 21]
		AssertTrue(VaultHome_Thrown(KL_Vault_RecoveryCode.Bind(Buffer(Size, 1))) is ValueError, Size . " bytes are no secret")
	AssertTrue(RegExMatch(KL_Vault_RecoveryCode(Buffer(20, 1)), "\A[0-9A-Z]{4}(-[0-9A-Z]{4}){8}\z") > 0, "nine groups of four")
}
Test("Vault recovery code: nine groups of a 20-byte secret (vault-codec-code)", _KLVC_CodeSize)

_KLVC_ParseCode() {
	Secret := Buffer(20, 0x5A), Code := KL_Vault_RecoveryCode(Secret), Reason := "stale"
	AssertEqual(KL_Vault_Hex(Secret), KL_Vault_Hex(KL_Vault_ParseRecoveryCode(" " . StrLower(Code) . "`n", &Reason)))
	AssertEqual("", Reason)
	Zero := StrReplace(KL_Vault_RecoveryCode(Buffer(20, 0)), "0", "o")
	AssertTrue(KL_Vault_ParseRecoveryCode(Zero) is Buffer, "a letter O is read as a zero")
	Ones := KL_Vault_RecoveryCode(KL_Vault_Unhex("0842108421084210842108421084210842108421"))
	for Letter in ["i", "L"]
		AssertTrue(KL_Vault_ParseRecoveryCode(StrReplace(Ones, "1", Letter)) is Buffer, "a letter " . Letter . " is read as a one")
	Last := SubStr(Code, -1)
	for Row in [["", "malformed"], [Map(), "malformed"], [SubStr(Code, 1, -1), "malformed"], [Code . "0", "malformed"],
		["U" . SubStr(Code, 2), "malformed"], [SubStr(Code, 1, -1) . (Last == "0" ? "1" : "0"), "check-mismatch"],
		[(SubStr(Code, 1, 1) == "0" ? "1" : "0") . SubStr(Code, 2), "check-mismatch"]] {
		Reason := ""
		AssertEqual("", KL_Vault_ParseRecoveryCode(Row[1], &Reason))
		AssertEqual(Row[2], Reason, "case " . A_Index)
	}
}
Test("Vault recovery code: a typing mistake is told from another text (vault-codec-code)", _KLVC_ParseCode)
