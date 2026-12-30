; tests/unit/core/text/test_scan_bounds.ahk

; ==============================================================================
; MODULE: Text Scan Bound Tests
; DESCRIPTION:
; The end a caller gives a scan: a surrogate pair that crosses it is not read as
; one, and a count of no unit asks nothing of the source.
; ==============================================================================

#Requires AutoHotkey v2.0

_SCNB_APairAcrossTheBound() {
	Face := Chr(0x1F600)
	AssertEqual(1, _TextCodepointWidth(Face, 1, 1), "the low half lies past the bound")
	AssertEqual(2, _TextCodepointWidth(Face, 1, 2), "control: both halves are within it")
}
Test("text: a surrogate pair crossing the given end counts one unit (scan-bounds)", _SCNB_APairAcrossTheBound)

; "accepted" when walking Units of Source raised nothing, else what it raised.
_SCNB_Walk(Source, Units) {
	try SourceTextRequireUnicodeScalars(Source, 0, Units)
	catch as Err
		return Type(Err) . ": " . Err.Message
	return "accepted"
}

_SCNB_NoUnit() {
	; Neither source can be read: one has no size, the other is no address.
	AssertEqual("accepted", _SCNB_Walk({}, 0), "no unit asks nothing of the source")
	AssertEqual("accepted", _SCNB_Walk(0, -1), "a count below none reads no memory")
}
Test("source text: a count of no unit reads nothing from any source (scan-bounds)", _SCNB_NoUnit)
