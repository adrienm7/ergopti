; tests/unit/core/text/test_source_text_decoding.ahk

; ==============================================================================
; MODULE: Exact Source Text Decoding Tests
; DESCRIPTION:
; Literal byte images through SourceTextDecodeExact: the two byte-order marks,
; the bytes that only look like one, and every refused image with its reason.
; ==============================================================================

#Requires AutoHotkey v2.0

_StDe_Bytes(Hex) {
	Parts := StrSplit(Hex, " ")
	Bytes := Buffer(Hex == "" ? 0 : Parts.Length)
	loop Bytes.Size
		NumPut("UChar", Integer("0x" . Parts[A_Index]), Bytes, A_Index - 1)
	return Bytes
}

; The decoded text, or the type and message of the refusal.
_StDe_Read(Source) {
	try return "text " . SourceTextDecodeExact(Source)
	catch as Err
		return Type(Err) . ": " . Err.Message
}

_StDe_Decodes() {
	for Row in [["", ""], ["41", "A"], ["41 C3 A9", "Aé"], ["F0 9F 98 80", Chr(0x1F600)],
		["EF BB BF", ""], ["EF BB BF 41", "A"], ["EF BB BF EF BB BF", Chr(0xFEFF)],
		["EF BB BE", Chr(0xFEFE)], ["EF BA BF", Chr(0xFEBF)], ["EE BB BF", Chr(0xEEFF)],
		["FF FE", ""], ["FF FE 41 00", "A"], ["FF FE 41 00 E9 00 3D D8 00 DE", "Aé" . Chr(0x1F600)]]
		AssertEqual("text " . Row[2], _StDe_Read(_StDe_Bytes(Row[1])), "the bytes " . Row[1])
}
Test("source text: UTF-8 and UTF-16LE images decode exactly, without their mark", _StDe_Decodes)

_StDe_Refuses() {
	Malformed := "ValueError: The text UTF-8 source is malformed."
	Pair := "ValueError: The text source contains an unpaired UTF-16 surrogate."
	Nul := "ValueError: The text source contains an unsupported Unicode scalar."
	for Row in [["FF", Malformed], ["FF 41", Malformed], ["41 FE", Malformed], ["FE FF 00 41", Malformed],
		["EF BB", Malformed], ["C3", Malformed], ["C0 80", Malformed], ["ED A0 80", Malformed],
		["41 00 42", Nul], ["00", Nul], ["FF FE 00 00", Nul], ["FF FE 41 00 00 00", Nul],
		["FF FE 41", "ValueError: The text UTF-16 source has an incomplete code unit."],
		["FF FE 41 00 42", "ValueError: The text UTF-16 source has an incomplete code unit."],
		["FF FE 00 D8", Pair], ["FF FE 00 D8 41 00", Pair], ["FF FE 00 DC", Pair], ["FF FE 00 DC 00 D8", Pair]]
		AssertEqual(Row[2], _StDe_Read(_StDe_Bytes(Row[1])), "the bytes " . Row[1])
	AssertEqual("TypeError: A text source must be raw bytes.", _StDe_Read("A"), "decoded text is no byte image")
}
Test("source text: a malformed, truncated or NUL-bearing image is refused with its reason", _StDe_Refuses)

; The decoder answers one unit less for its second pass than for its first. It is known by
; its code page: AutoHotkey hands over the address of a system function, not its name.
_StDe_ShortSecondPass(Calls, Self, Name, Args*) {
	Units := Func.Prototype.Call.Call(Self, Name, Args*)
	if Args.Length > 1 && Args[2] == 65001
		Calls.Push(Name)
	return Calls.Length == 2 ? Units - 1 : Units
}

_StDe_RefusesTheDecoder() {
	Huge := Buffer(4, 0x41), Huge.DefineProp("Size", { Value: 0x80000004 })
	AssertEqual("ValueError: The text UTF-8 source exceeds the native decoder domain.", _StDe_Read(Huge))
	Calls := []
	try {
		DllCall.DefineProp("Call", { Call: _StDe_ShortSecondPass.Bind(Calls) })
		Answer := _StDe_Read(_StDe_Bytes("41 42"))
	} finally DllCall.DeleteProp("Call")
	AssertEqual("ValueError: The text UTF-8 source could not be decoded completely.", Answer)
	AssertEqual(2, Calls.Length)
}
Test("source text: an image the native decoder cannot take whole is refused", _StDe_RefusesTheDecoder)
