; tests/unit/ai/api/test_rs256_signer_key_reading.ahk

; ==============================================================================
; MODULE: RS256 Signer, Reading a Key (Windows)
; DESCRIPTION:
; What the signer takes from a PEM private key and what it refuses, each limit
; checked just below, at and just above: the PEM armour, the DER lengths, the
; PKCS#8 wrapper, the PKCS#1 fields and the size of the modulus. The keys are
; built here from hexadecimal, with a first prime of 1, so that each value the
; reader must return is a literal.
;
; ROOT CAUSE ENCODED:
; The user reads the refusal beside the key they pasted: a wrong one sends them
; after a fault their key does not have.
; ==============================================================================

#Requires AutoHotkey v2.0





; ===============================
; ===============================
; ======= 1/ Fixtures ===========
; ===============================
; ===============================

global _LRKR_NO_DER := "the private key is no DER sequence"
global _LRKR_NO_PKCS8 := "the private key is no PKCS#8 key"
global _LRKR_NO_RSA := "the private key is no RSA key"
global _LRKR_NO_TWO_PRIMES := "the private key is no two-prime RSA key"
global _LRKR_BAD_SIZE := "the private key modulus is not between 2048 and 4096 bits"
global _LRKR_BAD_PRIMES := "the private key primes are invalid"
global _LRKR_BAD_PRODUCT := "the private key primes do not multiply to its modulus"
global _LRKR_NEGATIVE := "the private key holds a negative integer"
; AlgorithmIdentifier rsaEncryption with its NULL parameters
global _LRKR_RSA_ALGORITHM := "300D06092A864886F70D0101010500"

; One DER element, its length in the shortest form.
_LRKR_Tlv(Tag, Content) {
	Size := StrLen(Content) // 2
	Length := (Size < 128) ? Format("{:02X}", Size) : (Size < 256) ? Format("81{:02X}", Size) : Format("82{:04X}", Size)
	return Tag . Length . Content
}

_LRKR_Zeros(Bytes) {
	return StrReplace(Format("{:0" . Bytes . "}", 0), "0", "00")
}

; An odd modulus of exactly Bits bits (a multiple of 8, or one more or less): one
; at both ends.
_LRKR_Modulus(Top, ZeroBytes, Last := "01") {
	return Top . _LRKR_Zeros(ZeroBytes) . Last
}

; The 2048-bit modulus of these tests, 2^2047 + 1, with its sign byte.
_LRKR_Modulus2048() {
	return _LRKR_Modulus("0080", 254)
}

; The nine integers of a PKCS#1 key; the first prime is 1, the second the modulus.
_LRKR_Integers(Modulus, Changes := Map()) {
	Integers := ["00", Modulus, "010001", "05", "01", Modulus, "06", "0123", "7F"]
	for Index, Content in Changes
		Integers[Index] := Content
	return Integers
}

_LRKR_Sequence(Integers) {
	Content := ""
	for Integer in Integers
		Content .= _LRKR_Tlv("02", Integer)
	return _LRKR_Tlv("30", Content)
}

; A PKCS#8 wrapper around some PrivateKeyInfo elements.
_LRKR_Pkcs8(Pkcs1, Version := "020100", Algorithm := unset, KeyTag := "04", Attributes := "") {
	global _LRKR_RSA_ALGORITHM
	return _LRKR_Tlv("30", Version . (Algorithm ?? _LRKR_RSA_ALGORITHM) . _LRKR_Tlv(KeyTag, Pkcs1) . Attributes)
}

_LRKR_Read(Hex, Label, &Refusal) {
	Refusal := ""
	return _LLM_Rs256_ReadValues(_LTE_Unhex(Hex), Label, &Refusal)
}

_LRKR_AssertRefused(Expected, Hex, Label, Message) {
	AssertEqual("", _LRKR_Read(Hex, Label, &Refusal), Message . ": no values")
	AssertEqual(Expected, Refusal, Message)
}

; A big integer's limbs as text, least significant first.
_LRKR_Text(Limbs) {
	Text := ""
	for Limb in Limbs
		Text .= (A_Index == 1 ? "" : ",") . Limb
	return Text
}

_LRKR_Armoured(Body, Label := "PRIVATE KEY", EndLabel := "") {
	Armour := "-----"
	return Armour . "BEGIN " . Label . Armour . Body . Armour . "END " . (EndLabel == "" ? Label : EndLabel) . Armour
}





; ===============================
; ===============================
; ======= 2/ PEM armour =========
; ===============================
; ===============================

_LRKR_PemAccepted() {
	Rows := [
		[_LRKR_Armoured("AQID"), "010203", "PRIVATE KEY", "one line"],
		[_LRKR_Armoured("`r`nAQ`r`nID`r`n"), "010203", "PRIVATE KEY", "lines of any length"],
		["`n  " . _LRKR_Armoured("`nAQI=`n") . "`n`n", "0102", "PRIVATE KEY", "one padding sign, blank lines around"],
		[_LRKR_Armoured("AQ==", "RSA PRIVATE KEY"), "01", "RSA PRIVATE KEY", "two padding signs, a single byte"],
		[_LRKR_Armoured("+/+/"), "fbffbf", "PRIVATE KEY", "the two last signs of the alphabet"]
	]
	for Row in Rows {
		Refusal := ""
		Der := _LLM_Rs256_PemToDer(Row[1], &Refusal, &Label)
		AssertTrue(Der is Buffer, Row[4] . " is read")
		AssertEqual(Row[2], _LTE_Hex(Der), Row[4])
		AssertEqual(Row[3], Label, Row[4] . ": the label")
		AssertEqual("", Refusal, Row[4] . ": no refusal")
	}
}
Test("RS256: the bytes and the label of a PEM block", _LRKR_PemAccepted)

_LRKR_PemRefused() {
	NoBase64 := "the private key is no Base64"
	NoBlock := "the private key is no PEM block"
	Rows := [
		["", "the private key is empty", "", "an empty text"],
		[12, "the private key is empty", "", "a value that is no text"],
		["AQID", NoBlock, "", "a body alone"],
		["x" . _LRKR_Armoured("AQID"), NoBlock, "", "text before the block"],
		[_LRKR_Armoured("AQID") . "x", NoBlock, "", "text after the block"],
		[_LRKR_Armoured("AQID", "EC PRIVATE KEY"), "the private key is a EC PRIVATE KEY, not an unencrypted RSA key",
			"EC PRIVATE KEY", "another kind of key"],
		[_LRKR_Armoured("AQID", "PRIVATE KEY", "RSA PRIVATE KEY"), "the private key PEM labels differ", "PRIVATE KEY",
			"two labels"],
		[_LRKR_Armoured("`n"), NoBase64, "PRIVATE KEY", "an empty body"],
		[_LRKR_Armoured("AQI"), NoBase64, "PRIVATE KEY", "three characters"],
		[_LRKR_Armoured("AQIDA"), NoBase64, "PRIVATE KEY", "five characters"],
		[_LRKR_Armoured("A==="), NoBase64, "PRIVATE KEY", "three padding signs"],
		[_LRKR_Armoured("AQ*D"), NoBase64, "PRIVATE KEY", "a sign outside the alphabet"]
	]
	for Row in Rows {
		Refusal := "", Label := "left over"
		AssertEqual("", _LLM_Rs256_PemToDer(Row[1], &Refusal, &Label), Row[4] . ": no bytes")
		AssertEqual(Row[2], Refusal, Row[4])
		AssertEqual(Row[3], Label, Row[4] . ": the label")
	}
}
Test("RS256: each fault of a PEM block has its own refusal", _LRKR_PemRefused)





; ===============================
; ===============================
; ======= 3/ DER elements =======
; ===============================
; ===============================

; Hex, start, end, then the tag, content offset, size and next offset, or "" when refused.
_LRKR_Elements() {
	Rows := [
		["0500", 0, 2, "5,2,0,2", "an empty element that ends the content"],
		["0500", 0, 1, "", "a tag without its length"],
		["AA0500", 1, 3, "5,3,0,3", "an element read from an offset"],
		["020107", 0, 3, "2,2,1,3", "a content that ends the enclosing one"],
		["020107", 0, 2, "", "a content one byte too long"],
		["02010799", 0, 4, "2,2,1,3", "a following element"],
		["0280", 0, 2, "", "the indefinite length"],
		["028000", 0, 3, "", "the indefinite length, with bytes after it"],
		["02810107", 0, 4, "2,3,1,4", "a length in one byte"],
		["0281", 0, 2, "", "a length byte cut off"],
		["028100", 0, 3, "2,3,0,3", "a length byte that ends the content"],
		["0282000207FF", 0, 6, "2,4,2,6", "a length in two bytes"],
		["028200", 0, 3, "", "a second length byte cut off"],
		["02830000010A", 0, 6, "2,5,1,6", "a length in three bytes"],
		["0284000000010A", 0, 7, "", "a length in four bytes"],
		["0283010000", 0, 5, "", "a length of 65536 in a short content"],
		["027F", 0, 2, "", "a length of 127 in a short content"]
	]
	for Row in Rows {
		Element := _LLM_Rs256_DerElement(_LTE_Unhex(Row[1]), Row[2], Row[3])
		Actual := (Element is Map)
			? Element["tag"] . "," . Element["at"] . "," . Element["size"] . "," . Element["next"] : Element
		AssertEqual(Row[4], Actual, Row[5])
	}
}
Test("RS256: a DER element, its length forms and its limits", _LRKR_Elements)

; A long length is big-endian, each byte weighing 256 times the next.
_LRKR_LongLengths() {
	for Row in [["040203", 262659], ["010000", 65536], ["0100", 256], ["80", 128]] {
		Header := "04" . Format("{:02X}", 128 + StrLen(Row[1]) // 2) . Row[1]
		Bytes := _LTE_Unhex(Header)
		After := Bytes.Size + Row[2]
		Element := _LLM_Rs256_DerElement(Bytes, 0, After)
		AssertTrue(Element is Map, Row[1] . " fits exactly")
		AssertEqual(Row[2], Element["size"], Row[1])
		AssertEqual("", _LLM_Rs256_DerElement(Bytes, 0, After - 1), Row[1] . " is one byte too long")
	}
}
; 0x80 is the indefinite length, never a length of 128 bytes
_LRKR_IndefiniteLength() {
	AssertEqual("", _LLM_Rs256_DerElement(_LTE_Unhex("0280" . _LRKR_Zeros(200)), 0, 202))
	AssertEqual(127, _LLM_Rs256_DerElement(_LTE_Unhex("027F" . _LRKR_Zeros(127)), 0, 129)["size"], "the longest short form")
}
Test("RS256: the indefinite DER length is refused whatever follows it", _LRKR_IndefiniteLength)
Test("RS256: a DER length of several bytes is big-endian", _LRKR_LongLengths)

_LRKR_Children() {
	Bytes := _LTE_Unhex("FF02010705000401AA")
	Children := _LLM_Rs256_DerChildren(Bytes, 1, 9)
	AssertEqual(3, Children.Length, "three elements")
	AssertEqual("07", _LLM_Rs256_DerHex(Bytes, Children[1]))
	AssertEqual("", _LLM_Rs256_DerHex(Bytes, Children[2]), "an empty content")
	AssertEqual("AA", _LLM_Rs256_DerHex(Bytes, Children[3]))
	AssertEqual(0, _LLM_Rs256_DerChildren(Bytes, 4, 4).Length, "an empty content has no element")
	AssertEqual("", _LLM_Rs256_DerChildren(Bytes, 1, 8), "a last element cut short refuses them all")
	AssertEqual("0A00FF", _LLM_Rs256_DerHex(_LTE_Unhex("0A00FF"), Map("at", 0, "size", 3)), "two digits a byte")
}
Test("RS256: the elements of a DER content", _LRKR_Children)





; ===============================
; ===============================
; ======= 4/ PKCS#8 =============
; ===============================
; ===============================

_LRKR_Pkcs8Accepted() {
	Pkcs1 := _LRKR_Sequence(_LRKR_Integers(_LRKR_Modulus2048()))
	Rows := [
		[_LRKR_Pkcs8(Pkcs1), "PRIVATE KEY", "a PKCS#8 key"],
		[_LRKR_Pkcs8(Pkcs1, , , , "A000"), "PRIVATE KEY", "a PKCS#8 key with attributes"],
		[_LRKR_Pkcs8(Pkcs1, , "300B06092A864886F70D010101"), "PRIVATE KEY", "an algorithm without parameters"],
		[Pkcs1, "RSA PRIVATE KEY", "a PKCS#1 key"]
	]
	for Row in Rows {
		Values := _LRKR_Read(Row[1], Row[2], &Refusal)
		AssertEqual("", Refusal, Row[3])
		AssertTrue(Values is Map, Row[3] . " is read")
		AssertEqual("1,1", _LRKR_Text(Values["e"]), Row[3] . ": its exponent")
	}
}
Test("RS256: the forms of a PKCS#8 or PKCS#1 key that are read", _LRKR_Pkcs8Accepted)

_LRKR_Pkcs8Refused() {
	global _LRKR_NO_DER, _LRKR_NO_PKCS8, _LRKR_NO_RSA, _LRKR_RSA_ALGORITHM
	Pkcs1 := _LRKR_Sequence(_LRKR_Integers(_LRKR_Modulus2048()))
	Whole := _LRKR_Pkcs8(Pkcs1)
	Rows := [
		["30", _LRKR_NO_DER, "a lone tag"],
		["31" . SubStr(Whole, 3), _LRKR_NO_DER, "a SET"],
		[Whole . "00", _LRKR_NO_DER, "a byte after the sequence"],
		["30020201", _LRKR_NO_PKCS8, "an element cut short"],
		[_LRKR_Tlv("30", "020100" . _LRKR_RSA_ALGORITHM), _LRKR_NO_PKCS8, "two elements"],
		[_LRKR_Pkcs8(Pkcs1, "020101"), _LRKR_NO_PKCS8, "version 1"],
		[_LRKR_Pkcs8(Pkcs1, "0A0100"), _LRKR_NO_PKCS8, "a version that is no integer"],
		[_LRKR_Pkcs8(Pkcs1, , "310D06092A864886F70D0101010500"), _LRKR_NO_RSA, "an algorithm that is no sequence"],
		[_LRKR_Pkcs8(Pkcs1, , "30020601"), _LRKR_NO_RSA, "an algorithm cut short"],
		[_LRKR_Pkcs8(Pkcs1, , "3000"), _LRKR_NO_RSA, "an empty algorithm"],
		[_LRKR_Tlv("30", "020100" . "3000" . "06092A864886F70D010101"), _LRKR_NO_RSA, "an algorithm whose identifier stands after it"],
		[_LRKR_Pkcs8(Pkcs1, , "300B04092A864886F70D010101"), _LRKR_NO_RSA, "an identifier that is no OID"],
		[_LRKR_Pkcs8(Pkcs1, , "300B06092A864886F70D01010A"), _LRKR_NO_RSA, "the OID of RSASSA-PSS"],
		[_LRKR_Pkcs8(Pkcs1, , , "03"), _LRKR_NO_PKCS8, "a key that is no octet string"],
		[_LRKR_Pkcs8(Pkcs1 . "00"), _LRKR_NO_DER, "a byte after the inner sequence"],
		[_LRKR_Pkcs8("31" . SubStr(Pkcs1, 3)), _LRKR_NO_DER, "an inner SET"],
		[_LRKR_Pkcs8("30"), _LRKR_NO_DER, "an inner lone tag"]
	]
	for Row in Rows
		_LRKR_AssertRefused(Row[2], Row[1], "PRIVATE KEY", Row[3])
}
Test("RS256: each fault of a PKCS#8 wrapper has its own refusal", _LRKR_Pkcs8Refused)





; ===============================
; ===============================
; ======= 5/ PKCS#1 =============
; ===============================
; ===============================

_LRKR_Fields() {
	Values := _LRKR_Read(_LRKR_Sequence(_LRKR_Integers(_LRKR_Modulus2048())), "RSA PRIVATE KEY", &Refusal)
	AssertEqual("", Refusal)
	AssertEqual(2048, Values["bits"], "the size of the modulus")
	AssertEqual(128, Values["n"].Length, "the sign byte is dropped")
	AssertEqual(1, Values["n"][1], "the lowest limb")
	AssertEqual(0x8000, Values["n"][128], "the highest limb")
	AssertEqual(128, Values["q"].Length)
	for Name, Expected in Map("e", "1,1", "d", "5", "p", "1", "dp", "6", "dq", "291", "qinv", "127")
		AssertEqual(Expected, _LRKR_Text(Values[Name]), Name)
	; An integer without content is zero, wherever it stands
	Values := _LRKR_Read(_LRKR_Sequence(_LRKR_Integers(_LRKR_Modulus2048(), Map(9, ""))), "RSA PRIVATE KEY", &Refusal)
	AssertEqual("", Refusal)
	AssertEqual(0, Values["qinv"].Length, "an empty last integer")
}
Test("RS256: each field of a PKCS#1 key under its own name", _LRKR_Fields)

_LRKR_Pkcs1Refused() {
	global _LRKR_NO_TWO_PRIMES, _LRKR_NEGATIVE, _LRKR_BAD_PRIMES, _LRKR_BAD_PRODUCT
	Modulus := _LRKR_Modulus2048()
	NoInteger := "the private key holds a field that is no integer"
	Nine := _LRKR_Integers(Modulus)
	Eight := Nine.Clone(), Eight.Pop()
	Ten := Nine.Clone(), Ten.Push("01")
	Body := SubStr(_LRKR_Sequence(Nine), 9)
	Rows := [
		["30020201", _LRKR_NO_TWO_PRIMES, "an element cut short"],
		[_LRKR_Sequence(Eight), _LRKR_NO_TWO_PRIMES, "eight integers"],
		[_LRKR_Sequence(Ten), _LRKR_NO_TWO_PRIMES, "ten integers"],
		[_LRKR_Tlv("30", "04" . SubStr(Body, 3)), NoInteger, "a first field that is no integer"],
		[_LRKR_Tlv("30", SubStr(Body, 1, -6) . "04017F"), NoInteger, "a last field that is no integer"],
		[_LRKR_Sequence(_LRKR_Integers(Modulus, Map(1, "01"))), "the private key has an unknown version", "version 1"],
		[_LRKR_Sequence(_LRKR_Integers(Modulus, Map(9, "80"))), _LRKR_NEGATIVE, "a last field of one byte, negative"],
		[_LRKR_Sequence(_LRKR_Integers(Modulus, Map(2, SubStr(Modulus, 3)))), _LRKR_NEGATIVE, "a modulus without its sign byte"],
		[_LRKR_Sequence(_LRKR_Integers(Modulus, Map(5, "00"))), _LRKR_BAD_PRIMES, "a first prime of 0"],
		[_LRKR_Sequence(_LRKR_Integers(Modulus, Map(6, "00"))), _LRKR_BAD_PRIMES, "a second prime of 0"],
		[_LRKR_Sequence(_LRKR_Integers(Modulus, Map(5, "02"))), _LRKR_BAD_PRIMES, "an even first prime"],
		[_LRKR_Sequence(_LRKR_Integers(Modulus, Map(6, _LRKR_Modulus("0080", 254, "02")))), _LRKR_BAD_PRIMES,
			"an even second prime"],
		[_LRKR_Sequence(_LRKR_Integers(Modulus, Map(2, _LRKR_Modulus("0080", 254, "02")))), _LRKR_BAD_PRIMES,
			"an even modulus"],
		[_LRKR_Sequence(_LRKR_Integers(Modulus, Map(6, _LRKR_Modulus("0080", 254, "03")))), _LRKR_BAD_PRODUCT,
			"a product two above the modulus"],
		[_LRKR_Sequence(_LRKR_Integers(Modulus, Map(6, "03"))), _LRKR_BAD_PRODUCT, "a product below the modulus"]
	]
	for Row in Rows
		_LRKR_AssertRefused(Row[2], Row[1], "RSA PRIVATE KEY", Row[3])
}
Test("RS256: each fault of a PKCS#1 key has its own refusal", _LRKR_Pkcs1Refused)

_LRKR_ModulusSizes() {
	global _LRKR_BAD_SIZE
	for Row in [["40", 254, 2047, false], ["0080", 254, 2048, true], ["01", 255, 2049, true], ["0080", 510, 4096, true],
			["01", 511, 4097, false]] {
		Key := _LRKR_Sequence(_LRKR_Integers(_LRKR_Modulus(Row[1], Row[2])))
		if Row[4] {
			Values := _LRKR_Read(Key, "RSA PRIVATE KEY", &Refusal)
			AssertEqual("", Refusal, Row[3] . " bits are taken")
			AssertEqual(Row[3], Values["bits"])
		} else
			_LRKR_AssertRefused(_LRKR_BAD_SIZE, Key, "RSA PRIVATE KEY", Row[3] . " bits are refused")
	}
}
Test("RS256: a modulus of 2048 to 4096 bits is taken, one bit outside is not", _LRKR_ModulusSizes)

; The system may refuse a body whose letters all look right.
_LRKR_UndecodedBody() {
	Refusal := ""
	CryptoBase64Decode.DefineProp("Call", { Call: (Self, Text) => Buffer(0) })
	try Signature := LLM_Rs256_Sign(_LRKR_Armoured("AAAA"), "text", &Refusal)
	finally CryptoBase64Decode.DeleteProp("Call")
	AssertEqual("", Signature, "nothing is signed")
	AssertEqual("the private key is no Base64", Refusal)
}
Test("RS256: a body the system cannot decode is named as such", _LRKR_UndecodedBody)
