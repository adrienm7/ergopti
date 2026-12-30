; tests/unit/core/text/test_source_text_bounds.ahk

; ==============================================================================
; MODULE: Source Text Bound Tests
; DESCRIPTION:
; The largest image the native decoder is asked for, the flags it accepts, and
; a range that runs past its declared bytes. The decoding itself is in
; test_source_text_decoding.ahk.
; ==============================================================================

#Requires AutoHotkey v2.0

; The native decoder as Windows answers for UTF-8: any flag but none and
; « refuse invalid characters » fails the call (ERROR_INVALID_FLAGS). Images
; named too large for their memory are answered without being read.
_STXB_Decoder(Self, Name, Args*) {
	if Args.Length > 7 && Args[2] == 65001 {
		if Args[4] != 0 && Args[4] != 8
			return 0
		if Args[8] > 0x100000
			return 0
	}
	return Func.Prototype.Call.Call(Self, Name, Args*)
}

; The decoded text or the refusal of an image that names Size bytes.
_STXB_Read(Size := 0) {
	Image := Buffer(4, 0x41)
	if Size
		Image.DefineProp("Size", { Value: Size })
	try {
		DllCall.DefineProp("Call", { Call: _STXB_Decoder })
		try return "text " . SourceTextDecodeExact(Image)
		catch ValueError as Err
			return Err.Message
	} finally DllCall.DeleteProp("Call")
}

_STXB_TheDecoderLimit() {
	AssertEqual("text AAAA", _STXB_Read(), "both passes ask only for flags Windows accepts")
	AssertEqual("The text UTF-8 source is malformed.", _STXB_Read(0x7FFFFFFF),
		"the largest length the decoder takes is handed to it")
	AssertEqual("The text UTF-8 source exceeds the native decoder domain.", _STXB_Read(0x80000000))
}
Test("source text: the native decoder is given up to two gigabytes, with its own flags (source-text-bounds)",
	_STXB_TheDecoderLimit)

; What walking Units of Image raised: a fault it names in the text, or another
; refusal; "accepted" when it did not raise.
_STXB_Walk(Image, Units) {
	try SourceTextRequireUnicodeScalars(Image, 0, Units)
	catch as Err
		return InStr(Err.Message, "text source") ? "a fault of the text" : "a fault of the range"
	return "accepted"
}

_STXB_ARangeEndsWithItsBytes() {
	; The memory goes on with valid text past the bytes each image declares.
	Memory := Buffer(8, 0)
	NumPut("UShort", 0x41, "UShort", 0x41, "UShort", 0x41, Memory)
	AssertEqual("a fault of the range", _STXB_Walk({ Ptr: Memory.Ptr, Size: 4 }, 3))
	AssertEqual("accepted", _STXB_Walk({ Ptr: Memory.Ptr, Size: 6 }, 3))
	NumPut("UShort", 0xD83D, "UShort", 0xDE00, Memory)
	AssertEqual("a fault of the range", _STXB_Walk({ Ptr: Memory.Ptr, Size: 2 }, 2),
		"a pair cut by the end of the bytes is no unpaired surrogate")
}
Test("source text: a range past its declared bytes is refused, whatever the memory holds (source-text-bounds)",
	_STXB_ARangeEndsWithItsBytes)
