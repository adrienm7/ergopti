; tests/unit/ai/api/test_rs256_signer_consistency.ahk

; ==============================================================================
; MODULE: RS256 Signer, Consistency Check and Wiping (Windows)
; DESCRIPTION:
; The limb arithmetic behind the signer's consistency check, on numbers small
; enough to be worked by hand or answered by an independent big-integer library;
; the check itself, one wrong value at a time; the layout of the key blob handed
; to CNG; and the memory of a key, all zero once a signature ends.
;
; ROOT CAUSE ENCODED:
; CNG recomputes the CRT values and signs whatever they are, so a wrong carry or
; a wrong comparison here never shows in a signature: it would only refuse a good
; key now and then, or take one the other drivers refuse.
; ==============================================================================

#Requires AutoHotkey v2.0





; ===============================
; ===============================
; ======= 1/ Fixtures ===========
; ===============================
; ===============================

global _LRCO_DISAGREE := "the private key values disagree: the signature does not verify"

_LRCO_Limbs(Text) {
	return _LLM_Rs256_LimbsOf(_LTE_Unhex(Text), 0, StrLen(Text) // 2)
}

; The values of a toy key: 7, 11 * 13 and their CRT values.
; @param {Map} Changes Name -> limbs that replace them.
_LRCO_ToyKey(Changes := Map()) {
	Values := Map("n", [143], "e", [7], "d", [103], "p", [11], "q", [13], "dp", [3], "dq", [7], "qinv", [6], "bits", 8)
	for Name, Limbs in Changes
		Values[Name] := Limbs
	return Values
}

; Keeps every Buffer and every Array whose size or length is read while it stands,
; so a test can look at the memory of a key after the signer let it go.
class _LRCO_Witness {
	__New() {
		this.Buffers := Map(), this.Arrays := Map()
		this.SizeOf := Buffer.Prototype.GetOwnPropDesc("Size")
		this.LengthOf := Array.Prototype.GetOwnPropDesc("Length")
		Sizes := this.SizeOf, Lengths := this.LengthOf, Buffers := this.Buffers, Arrays := this.Arrays
		Buffer.Prototype.DefineProp("Size", {
			Get: (Self) => (Buffers[ObjPtr(Self)] := Self, Sizes.Get.Call(Self)),
			Set: (Self, Value) => Sizes.Set.Call(Self, Value)
		})
		Array.Prototype.DefineProp("Length", {
			Get: (Self) => (Arrays[ObjPtr(Self)] := Self, Lengths.Get.Call(Self)),
			Set: (Self, Value) => Lengths.Set.Call(Self, Value)
		})
	}

	Stop() {
		Buffer.Prototype.DefineProp("Size", this.SizeOf)
		Array.Prototype.DefineProp("Length", this.LengthOf)
	}

	; How many seen buffers have this size; each must hold zeros only.
	AssertBuffersWiped(Size, Message) {
		Count := 0
		for , Bytes in this.Buffers {
			if (Bytes.Size != Size)
				continue
			Count += 1
			loop Size
				AssertEqual(0, NumGet(Bytes, A_Index - 1, "UChar"), Message . ": byte " . A_Index)
		}
		return Count
	}

	; How many limb arrays were seen; each must hold zeros only.
	AssertLimbsWiped(Message) {
		Count := 0
		for , Limbs in this.Arrays {
			if (Limbs.Length == 0 || !(Limbs[1] is Integer))
				continue
			Count += 1
			for Limb in Limbs
				AssertEqual(0, Limb, Message . ": limb " . A_Index . " of " . Limbs.Length)
		}
		return Count
	}
}





; ===============================
; ===============================
; ======= 2/ Big integers =======
; ===============================
; ===============================

_LRCO_Reading() {
	for Row in [["", ""], ["00", ""], ["000000", ""], ["07", "7"], ["0100", "256"], ["010203", "515,1"],
			["00000102", "258"], ["FFFE0000", "0,65534"], ["80000000FF", "255,0,128"]]
		AssertEqual(Row[2], _LRKR_Text(_LRCO_Limbs(Row[1])), "limbs of " . Row[1])
	Bytes := _LTE_Unhex("AA0102BB")
	AssertEqual("258", _LRKR_Text(_LLM_Rs256_LimbsOf(Bytes, 1, 2)), "only the bytes asked for")
	AssertEqual("1", _LRKR_Text(_LLM_Rs256_LimbsOf(Bytes, 1, 1)), "a lone byte does not take its neighbour")
	; An array that grows leaves an unwiped copy of its limbs behind: it is reserved whole
	Limbs := _LLM_Rs256_LimbsOf(Buffer(256, 0x11), 0, 256)
	AssertEqual(128, Limbs.Length)
	AssertEqual(129, Limbs.Capacity, "the limbs of 256 bytes are reserved at once, with one to spare")
}
Test("RS256: a big integer from its bytes", _LRCO_Reading)

_LRCO_Sizes() {
	for Row in [["", 0, 0], ["01", 1, 1], ["7F", 1, 7], ["FF", 1, 8], ["0100", 2, 9], ["FFFF", 2, 16], ["010000", 3, 17],
			["FF0000", 3, 24], ["01000000", 4, 25], ["80000000", 4, 32], ["0100000000", 5, 33]] {
		Limbs := _LRCO_Limbs(Row[1])
		AssertEqual(Row[2], _LLM_Rs256_ByteLength(Limbs), "bytes of " . Row[1])
		AssertEqual(Row[3], _LLM_Rs256_BitLength(Limbs), "bits of " . Row[1])
	}
}
Test("RS256: the bytes and bits a big integer needs", _LRCO_Sizes)

_LRCO_Comparisons() {
	for Row in [["", "", 0], ["", "01", -1], ["05", "05", 0], ["04", "05", -1], ["010000", "FFFF", 1],
			["01000000", "00FF0000", 1], ["00020001", "00010002", 1], ["00020001", "00020002", -1],
			["000100020003", "000100020003", 0], ["000100030003", "000100020004", 1]] {
		A := _LRCO_Limbs(Row[1]), B := _LRCO_Limbs(Row[2])
		AssertEqual(Row[3], _LLM_Rs256_Compare(A, B), Row[1] . " against " . Row[2])
		AssertEqual(-Row[3], _LLM_Rs256_Compare(B, A), Row[2] . " against " . Row[1])
	}
}
Test("RS256: the order of two big integers", _LRCO_Comparisons)

; A value against a divisor moved up by whole limbs.
_LRCO_ShiftedComparisons() {
	for Row in [[[5], [5], 0, 0], [[4], [5], 0, -1], [[6], [5], 0, 1], [[5], [5], 1, -1], [[0, 5], [5], 1, 0],
			[[1, 5], [5], 1, 1], [[0, 4], [5], 1, -1], [[9, 4], [5], 1, -1], [[0, 6], [5], 1, 1], [[0, 5], [5], 0, 1],
			[[1, 0, 5], [5], 2, 1], [[0, 1, 5], [5], 2, 1], [[0, 0, 5], [5], 2, 0], [[0, 0, 2, 5], [3, 5], 2, -1],
			[[0, 0, 4, 5], [3, 5], 2, 1], [[0, 0, 3, 5], [3, 5], 2, 0], [[0, 0, 9, 4], [3, 5], 2, -1]]
		AssertEqual(Row[4], _LLM_Rs256_CompareShifted(Row[1], Row[2], Row[3]),
			_LRKR_Text(Row[1]) . " against " . _LRKR_Text(Row[2]) . " moved by " . Row[3])
}
Test("RS256: the order of a value and a shifted divisor", _LRCO_ShiftedComparisons)

_LRCO_Products() {
	for Row in [["", "05", ""], ["05", "", ""], ["03", "05", "15"], ["FFFF", "FFFF", "1,65534"], ["010000", "010000", "0,0,1"],
			["FFFFFFFF", "FFFF", "1,65535,65534"], ["FFFFFFFFFFFF", "FFFFFFFF", "1,0,65535,65534,65535"],
			["000100020003", "00040005", "15,22,13,4"]]
		AssertEqual(Row[3], _LRKR_Text(_LLM_Rs256_Multiply(_LRCO_Limbs(Row[1]), _LRCO_Limbs(Row[2]))), Row[1] . " by " . Row[2])
}
Test("RS256: a product carries from limb to limb", _LRCO_Products)

; Value - Divisor * Factor * 65536^Shift, in place.
_LRCO_Subtractions() {
	for Row in [[[9], [4], 2, 0, "1"], [[8], [4], 2, 0, ""], [[0, 1], [1], 1, 0, "65535"], [[0, 0, 1], [1], 1, 0, "65535,65535"],
			[[0, 0, 0, 1], [1], 1, 1, "0,65535,65535"], [[7, 9], [4], 2, 1, "7,1"], [[5, 0, 3], [6, 0], 1, 0, "65535,65535,2"],
			[[1, 65534], [65535], 65535, 0, ""], [[2, 65534], [65535], 65535, 0, "1"], [[0, 65534, 7], [65535], 65535, 0, "65535,65535,6"],
			[[0, 0, 5], [0, 1], 2, 0, "0,65534,4"],
			[[0, 0, 2], [65535], 0x20000, 0, "0,2"]] {
		Value := Row[1], Before := _LRKR_Text(Value)
		_LLM_Rs256_SubtractScaled(Value, Row[2], Row[3], Row[4])
		AssertEqual(Row[5], _LRKR_Text(Value),
			Before . " less " . _LRKR_Text(Row[2]) . " by " . Row[3] . " moved by " . Row[4])
	}
}
Test("RS256: a scaled subtraction borrows from limb to limb", _LRCO_Subtractions)

_LRCO_TopLimbs() {
	Limbs := [2, 3, 4]
	for Row in [[0, 0], [1, 0x20000], [2, 0x30002], [3, 0x40003], [4, 4], [5, 0]]
		AssertEqual(Row[2], _LLM_Rs256_Top(Limbs, Row[1]), "from limb " . Row[1])
}
Test("RS256: the two limbs a quotient is read from", _LRCO_TopLimbs)

; Value, divisor and remainder, the remainders from an independent implementation.
_LRCO_Remainders() {
	Rows := [
		["", "05", ""], ["04", "05", "04"], ["05", "05", ""], ["06", "05", "01"], ["FFFF", "01", ""],
		; One less than a multiple of a divisor that ends in ones: a quotient read one too high would overshoot
		["60000000BFFF3FFF", "80000000FFFF", "80000000FFFE"],
		["010000", "FFFF", "01"], ["FFFFFFFF", "010000", "FFFF"], ["0100000000", "FFFFFFFF", "01"],
		["F029FFFF0001", "EE660ED9B791", "01C3F1254870"],
		["01FFFE7FFF", "80008000", "7FFCFFFF"],
		["FFFE7FFF", "8000FFFF", "7FFD8000"],
		["01FFFEFFFF00008000", "FFFFFFFF0001", "FFFD8001"],
		["80007FFFFFFE8000FFFF8000", "B71D000000007FFF", "7DA92687D5A6BA99"],
		["BC0E0000807580008000", "7DFF3CF0", "5092C8C0"],
		["7FFFFFFE7FFF7FFF5ADEFFFFFFFF", "FFFF000180000001", "FFFD7AE48001C003"],
		["10C07FFF0001FFFEB00A7FFF0000", "8000", ""],
		["FFFF0000FFFF", "7FFF0001AB1A", "FFFDA9CB"],
		["C1060000FFFEFFFFFFFE7FFF", "80008000", "4101FFFF"],
		["FFFEFFFFFFFE8000FFFF879B", "8FCBFFFF1192", "3BF81C09A163"],
		["0180008000FFFF584EB339", "7FFF7FFFFFFF", "055852B33F"],
		["7FFF00018000800000017FFFFFFF", "017FFFFFFF", "1C7297B4"],
		["FFFEFFFF0001", "01", ""]
	]
	for Row in Rows
		AssertEqual(_LRKR_Text(_LRCO_Limbs(Row[3])), _LRKR_Text(_LLM_Rs256_Reduce(_LRCO_Limbs(Row[1]), _LRCO_Limbs(Row[2]))),
			Row[1] . " mod " . Row[2])
}
Test("RS256: the remainder of a long division", _LRCO_Remainders)

_LRCO_SmallSteps() {
	for Row in [[[1], ""], [[2], "1"], [[1, 5], "0,5"], [[0xFFFF, 1], "65534,1"]] {
		Before := _LRKR_Text(Row[1])
		AssertEqual(Row[2], _LRKR_Text(_LLM_Rs256_MinusOne(Row[1])), Before . " less one")
		AssertEqual(Before, _LRKR_Text(Row[1]), Before . " itself is unchanged")
	}
	for Row in [[[3], [5], [14], true], [[3], [5], [15], false], [[3], [5], [13], false], [[1], [1], [2], true],
			[[1, 1], [1], [0, 0, 1], false], [[1], [1, 5], [0, 0, 1], false], [[0, 1], [0, 1], [65535, 65535], true]]
		AssertEqual(Row[4], _LLM_Rs256_ProductIsOne(Row[1], Row[2], Row[3]),
			_LRKR_Text(Row[1]) . " by " . _LRKR_Text(Row[2]) . " mod " . _LRKR_Text(Row[3]))
}
Test("RS256: a prime less one, and an inverse", _LRCO_SmallSteps)





; ===============================
; ===============================
; ======= 3/ The check ==========
; ===============================
; ===============================

_LRCO_ValuesTaken() {
	AssertEqual("", _LLM_Rs256_CheckValues(_LRCO_ToyKey()), "the toy key")
	AssertEqual("", _LLM_Rs256_CheckValues(_LRCO_ToyKey(Map("d", [142]))), "an exponent just below the modulus")
	; 61 is 1 modulo 10 and modulo 12, so both CRT exponents are 1
	AssertEqual("", _LLM_Rs256_CheckValues(_LRCO_ToyKey(Map("e", [61], "dp", [1], "dq", [1]))), "exponents of one")
	AssertEqual("", _LLM_Rs256_CheckValues(_LRCO_ToyKey(Map("p", [3], "e", [7], "dp", [1], "qinv", [1], "n", [39], "d", [7]))),
		"a small first prime")
}
Test("RS256: key values that agree are taken", _LRCO_ValuesTaken)

_LRCO_ValuesRefused() {
	global _LRCO_DISAGREE
	Rows := [
		[Map("e", []), "no public exponent"],
		[Map("p", [1], "dp", [], "qinv", []), "a first prime of one"],
		[Map("q", [1], "dq", [], "qinv", [1]), "a second prime of one"],
		[Map("dp", [4]), "a wrong dp"],
		[Map("dq", [8]), "a wrong dq"],
		[Map("qinv", [5]), "a wrong qinv"],
		[Map("dp", [13]), "a dp above p, right modulo p - 1"],
		[Map("e", [61], "dq", [1], "dp", [11]), "a dp equal to p, right modulo p - 1"],
		[Map("dq", [19]), "a dq above q, right modulo q - 1"],
		[Map("e", [61], "dp", [1], "dq", [13]), "a dq equal to q, right modulo q - 1"],
		[Map("qinv", [17]), "a qinv above p, right modulo p"],
		[Map("d", [143]), "a private exponent equal to the modulus"],
		[Map("d", [144]), "a private exponent above the modulus"]
	]
	for Row in Rows
		AssertEqual(_LRCO_DISAGREE, _LLM_Rs256_CheckValues(_LRCO_ToyKey(Row[1])), Row[2])
}
Test("RS256: one key value that disagrees refuses the key", _LRCO_ValuesRefused)





; ===============================
; ===============================
; ======= 4/ The key blob =======
; ===============================
; ===============================

; BCRYPT_RSAKEY_BLOB: six little-endian integers, then big-endian fields of fixed width.
_LRCO_Blob() {
	Values := Map("bits", 0x0123, "e", _LRCO_Limbs("010001"), "n", _LRCO_Limbs("A1A2A3A4A5"), "p", _LRCO_Limbs("B1B2B3"),
		"q", _LRCO_Limbs("C1C2"), "dp", _LRCO_Limbs("0100"), "dq", _LRCO_Limbs("FF"), "qinv", _LRCO_Limbs("D1D2D3"),
		"d", _LRCO_Limbs("E1E2E3E4"))
	AssertEqual("5253413323010000" . "0300000005000000" . "0300000002000000"
		. "010001" . "a1a2a3a4a5" . "b1b2b3" . "c1c2" . "000100" . "00ff" . "d1d2d3" . "00e1e2e3e4",
		_LTE_Hex(_LLM_Rs256_FullBlob(Values)))
}
Test("RS256: the key blob handed to CNG, field by field", _LRCO_Blob)

_LRCO_Refusals() {
	global CRYPTO_RSA_KEY_REFUSED, CRYPTO_RSA_NO_PROVIDER, _LRCO_DISAGREE
	Refusal := ""
	AssertEqual("", _LLM_Rs256_SignNative(_LRCO_ToyKey(), "abc", &Refusal), "a key CNG refuses signs nothing")
	AssertEqual(_LRCO_DISAGREE, Refusal)
	; The adapter's other answer, that of a system without the RSA provider
	Saved := CRYPTO_RSA_KEY_REFUSED
	try {
		CRYPTO_RSA_KEY_REFUSED := CRYPTO_RSA_NO_PROVIDER
		AssertEqual("", _LLM_Rs256_SignNative(_LRCO_ToyKey(), "abc", &Refusal))
	} finally
		CRYPTO_RSA_KEY_REFUSED := Saved
	AssertEqual("the system has no RSA provider", Refusal)
}
Test("RS256: a refusing CNG and a missing provider are told apart", _LRCO_Refusals)





; ===============================
; ===============================
; ======= 5/ Wiping =============
; ===============================
; ===============================

_LRCO_WipeHelpers() {
	Bytes := Buffer(5, 0xAB)
	_LLM_Rs256_Zero(Bytes)
	AssertEqual("0000000000", _LTE_Hex(Bytes))
	Limbs := [1, 2, 3]
	_LLM_Rs256_WipeLimbs(Limbs)
	AssertEqual("0,0,0", _LRKR_Text(Limbs))
	Values := _LRCO_ToyKey()
	_LLM_Rs256_WipeValues(Values)
	for Name in ["n", "e", "d", "p", "q", "dp", "dq", "qinv"]
		AssertEqual("0", _LRKR_Text(Values[Name]), Name)
	AssertEqual(8, Values["bits"], "the size of the modulus is no secret")
}
Test("RS256: wiping leaves zeros", _LRCO_WipeHelpers)

_LRCO_SignedKeyIsWiped() {
	Spec := _LTE_Rs256Corpus()["keys"]["rsa2048_pkcs1"]
	Pem := _LTE_Pem(Spec["label"], Spec["body"])
	DerSize := CryptoBase64Decode(Spec["body"]).Size
	Witness := _LRCO_Witness()
	try
		Signature := LLM_Rs256_Sign(Pem, "abc", &Refusal)
	finally
		Witness.Stop()
	AssertEqual("", Refusal)
	AssertEqual(256, Signature.Size)
	AssertEqual(1, Witness.AssertBuffersWiped(DerSize, "the DER of the key"))
	; header, exponent of 3 bytes, two moduli, five halves
	AssertEqual(1, Witness.AssertBuffersWiped(24 + 3 + 2 * 256 + 5 * 128, "the blob handed to CNG"))
	AssertTrue(Witness.AssertLimbsWiped("a signed key") >= 10, "the eight values and both primes less one were seen")
}
Test("RS256: no byte of a key stays in memory after a signature", _LRCO_SignedKeyIsWiped)

; A key refused half-way is wiped too, whatever the step that refuses it.
_LRCO_RefusedKeyIsWiped() {
	Modulus := _LRKR_Modulus2048()
	Rows := [
		[Map(9, "80"), "the private key holds a negative integer", 7],
		[Map(2, _LRKR_Modulus("40", 254)), "the private key modulus is not between 2048 and 4096 bits", 8],
		[Map(5, "02"), "the private key primes are invalid", 8],
		[Map(6, "03"), "the private key primes do not multiply to its modulus", 9],
		[Map(), "the private key values disagree: the signature does not verify", 8]
	]
	for Row in Rows {
		Bytes := _LTE_Unhex(_LRKR_Sequence(_LRKR_Integers(Modulus, Row[1])))
		Pem := _LTE_Pem("RSA PRIVATE KEY", CryptoBase64Encode(Bytes))
		Witness := _LRCO_Witness()
		try
			Signature := LLM_Rs256_Sign(Pem, "abc", &Refusal)
		finally
			Witness.Stop()
		AssertEqual("", Signature, Row[2])
		AssertEqual(Row[2], Refusal)
		AssertTrue(Witness.AssertBuffersWiped(Bytes.Size, Row[2]) >= 1, Row[2] . ": the DER was seen")
		AssertTrue(Witness.AssertLimbsWiped(Row[2]) >= Row[3], Row[2] . ": the limbs were seen")
	}
}
Test("RS256: no byte of a refused key stays in memory", _LRCO_RefusedKeyIsWiped)
