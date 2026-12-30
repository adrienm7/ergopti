; tests/unit/core/lifecycle/test_driver_control_exact_values.ahk

; ==============================================================================
; MODULE: Driver Control Exact Value Tests
; DESCRIPTION:
; Two small promises of the control files: a character of two code units is compared as
; itself, and an empty file costs no decoding.
; ==============================================================================

#Requires AutoHotkey v2.0

_DCE_AWideCharacterEqualsItself() {
	Wide := Chr(0x1F600)
	AssertEqual(1, DriverControl_SameToken(Wide, Wide))
	AssertEqual(1, DriverControl_SameToken("a" . Wide . "b", "a" . Wide . "b"))
	AssertEqual(0, DriverControl_SameToken(Wide, Chr(0x1F601)), "their first halves are the same")
}
Test("driver control: a character of two code units equals itself (driver-control-exact-values)",
	_DCE_AWideCharacterEqualsItself)

_DCE_AnEmptyFileIsNotDecoded() {
	Spec := _TDC_Spec(), Token := _TDC_Corpus()["token"]
	for Name, Read in Map("a request", () => DriverControl_ParseRequest(Spec, "", Token, &Reason, &Echoed),
			"a completion", () => DriverControl_Completion(Spec, "", 7),
			"a pending result", () => DriverControl_Resolve(Spec, "", 7, 100, &Kind)) {
		Before := JsonDecodeTally()["document_passes"]
		AssertEqual("", Read.Call(), Name)
		AssertEqual(Before, JsonDecodeTally()["document_passes"], Name . " without a text has nothing to decode")
	}
}
Test("driver control: an empty file is refused before it is decoded (driver-control-exact-values)",
	_DCE_AnEmptyFileIsNotDecoded)
