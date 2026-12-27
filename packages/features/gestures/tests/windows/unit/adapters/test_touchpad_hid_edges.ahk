; tests/unit/gestures/adapters/test_touchpad_hid_edges.ahk

; ==============================================================================
; MODULE: Precision Touchpad HID Contacts Edge Tests
; DESCRIPTION:
; The edges of gestures/adapters/touchpad_hid.ahk: the HIDP_VALUE_CAPS layout
; written at its documented offsets, the descriptors and units a touchpad may
; not give, reports that miss a value, and the finger count and handoff window
; at their limits. No touchpad is needed.
; ==============================================================================

#Requires AutoHotkey v2.0





; ============================================
; ============================================
; ======= 1/ Fixtures ========================
; ============================================
; ============================================

; A value seam whose reports carry only what they are given: Values maps
; "page/usage/link" to a number, TipsDown lists the links touching.
class _THE_Reader {
	__New(Values, TipsDown := []) {
		this.values := Values
		this.tips := TipsDown
		this.asked := []
	}

	Value(Page, Usage, Link) {
		this.asked.Push(Link)
		return this.values.Get(Page . "/" . Usage . "/" . Link, "")
	}

	Tip(Link) {
		for Down in this.tips {
			if (Down = Link)
				return true
		}
		return false
	}
}

; One decoded capability of one usage, as the layout builder reads it.
_THE_Cap(Page, Usage, Link, LogicalMax := 0, PhysicalMax := 0) {
	return Map("usage_page", Page, "usage_min", Usage, "usage_max", Usage, "link_collection", Link,
		"logical_min", 0, "logical_max", LogicalMax, "physical_min", 0, "physical_max", PhysicalMax,
		"units", 0x11, "units_exp", 0x0E)
}

; A finger collection: X at 32 units per mm and Y at 20, over 10 cm.
_THE_Finger(Link, XMax := 3200, YMax := 2000) {
	return [_THE_Cap(0x01, 0x30, Link, XMax, 1000), _THE_Cap(0x01, 0x31, Link, YMax, 1000)]
}

; The contact count of one collection.
_THE_Count(Link := 0) => _THE_Cap(0x0D, 0x54, Link)

; Joins capability lists and single capabilities.
_THE_Caps(Parts*) {
	Caps := []
	for Part in Parts {
		if (Part is Array)
			Caps.Push(Part*)
		else
			Caps.Push(Part)
	}
	return Caps
}

; The message of the error a call raises, with its class; "" when it raises none.
_THE_Refusal(Callback) {
	try Callback.Call()
	catch Error as Err
		return Type(Err) . ": " . Err.Message
	return ""
}





; =============================================
; =============================================
; ======= 2/ The HIDP_VALUE_CAPS layout =======
; =============================================
; =============================================

; Writes one HIDP_VALUE_CAPS (72 bytes, hidpi.h) at its documented offsets.
_THE_PutCap(Buf, At, IsRange) {
	NumPut("UShort", 0x0D, Buf, At)
	NumPut("UChar", 3, Buf, At + 2)
	NumPut("UShort", 4, Buf, At + 6)
	NumPut("UChar", IsRange, Buf, At + 12)
	NumPut("UShort", 12, Buf, At + 18)
	NumPut("UShort", 2, Buf, At + 20)
	NumPut("UInt", 0x0E, Buf, At + 32)
	NumPut("UInt", 0x11, Buf, At + 36)
	NumPut("Int", -5, Buf, At + 40)
	NumPut("Int", 4000, Buf, At + 44)
	NumPut("Int", -6, Buf, At + 48)
	NumPut("Int", 900, Buf, At + 52)
	NumPut("UShort", 0x30, Buf, At + 56)
	NumPut("UShort", 0x35, Buf, At + 58)
}

_THE_EveryFieldDecodesFromItsOffset() {
	AssertEqual(72, TouchpadHidValueCapsStride(), "HIDP_VALUE_CAPS is 72 bytes")
	Buf := Buffer(144, 0)
	_THE_PutCap(Buf, 0, 0)
	_THE_PutCap(Buf, 72, 1)
	Decoded := TouchpadHidDecodeValueCaps(Buf, 2)
	AssertEqual(2, Decoded.Length, "two structures fit their buffer exactly")
	Expected := Map("usage_page", 0x0D, "report_id", 3, "link_collection", 4, "is_range", false,
		"bit_size", 12, "report_count", 2, "units_exp", 0x0E, "units", 0x11, "logical_min", -5,
		"logical_max", 4000, "physical_min", -6, "physical_max", 900, "usage_min", 0x30, "usage_max", 0x30)
	for Name, Value in Expected
		AssertEqual(Value, Decoded[1][Name], "the first capability's " . Name)
	AssertEqual(Expected.Count, Decoded[1].Count, "and no other field")
	AssertTrue(Decoded[2]["is_range"], "the second is a range")
	AssertEqual(0x30, Decoded[2]["usage_min"], "from its first usage")
	AssertEqual(0x35, Decoded[2]["usage_max"], "to its last")
	AssertEqual(0, TouchpadHidDecodeValueCaps(Buffer(0), 0).Length, "no capability is an empty list")
}
Test("touchpad hid: every capability field decodes from its offset (raw-touchpad)", _THE_EveryFieldDecodesFromItsOffset)

_THE_CapsThatDoNotFitAreRefused() {
	Refused := "ValueError: The value capabilities do not fit their buffer."
	AssertEqual(Refused, _THE_Refusal(() => TouchpadHidDecodeValueCaps("caps", 1)), "not a buffer")
	AssertEqual(Refused, _THE_Refusal(() => TouchpadHidDecodeValueCaps(Buffer(144, 0), 1.0)), "a fractional count")
	AssertEqual(Refused, _THE_Refusal(() => TouchpadHidDecodeValueCaps(Buffer(144, 0), -1)), "a negative count")
	AssertEqual(Refused, _THE_Refusal(() => TouchpadHidDecodeValueCaps(Buffer(72, 0), 2)), "one structure short")
}
Test("touchpad hid: capabilities that do not fit their buffer are refused (raw-touchpad)", _THE_CapsThatDoNotFitAreRefused)





; ============================================
; ============================================
; ======= 3/ Millimeters and layout ==========
; ============================================
; ============================================

; A decoded axis: centimeters with exponent -2 unless told otherwise.
_THE_Axis(LogicalMin, LogicalMax, PhysicalMin, PhysicalMax, Units := 0x11, Exponent := 0x0E) {
	return Map("logical_min", LogicalMin, "logical_max", LogicalMax, "physical_min", PhysicalMin,
		"physical_max", PhysicalMax, "units", Units, "units_exp", Exponent)
}

_THE_NearlyEqual(Expected, Actual, Message) {
	AssertTrue(Abs(Actual - Expected) < 1e-9, Message . " (" . Expected . " vs " . Actual . ")")
}

_THE_ScaleUsesBothEndsOfTheRanges() {
	; 100..3300 logical over 50..1050 (10.00 cm): 3200 units over 100 mm.
	_THE_NearlyEqual(32, TouchpadHidUnitsPerMm(_THE_Axis(100, 3300, 50, 1050)), "offset ranges")
	_THE_NearlyEqual(0.01, TouchpadHidUnitsPerMm(_THE_Axis(0, 1, 0, 1000)), "a one-unit logical range")
	_THE_NearlyEqual(20000, TouchpadHidUnitsPerMm(_THE_Axis(0, 2000, 0, 1)), "a one-unit physical range")
	AssertEqual(0, TouchpadHidUnitsPerMm(_THE_Axis(0, 0, 0, 1000)), "no logical range")
	AssertEqual(0, TouchpadHidUnitsPerMm(_THE_Axis(0, 3200, 50, 50)), "no physical range")
}
Test("touchpad hid: the scale comes from the width of each range (raw-touchpad)", _THE_ScaleUsesBothEndsOfTheRanges)

_THE_OnlyLengthsGiveMillimeters() {
	AssertEqual(0, TouchpadHidUnitsPerMm(_THE_Axis(0, 3200, 0, 1000, 0x21)), "an area")
	AssertEqual(0, TouchpadHidUnitsPerMm(_THE_Axis(0, 3200, 0, 1000, 0x111)), "a length with a mass term")
	AssertEqual(0, TouchpadHidUnitsPerMm(_THE_Axis(0, 3200, 0, 1000, 0x12)), "another unit system")
	; Exponent 2 is centimeters times 100; code 8 is -8, the smallest.
	_THE_NearlyEqual(3200 / (10 * 100 * 10), TouchpadHidUnitsPerMm(_THE_Axis(0, 3200, 0, 10, 0x11, 2)),
		"a positive exponent")
	_THE_NearlyEqual(32, TouchpadHidUnitsPerMm(_THE_Axis(0, 3200, 0, 1000000000, 0x11, 8)),
		"the most negative exponent")
}
Test("touchpad hid: only a length unit and its exponent give millimeters (raw-touchpad)", _THE_OnlyLengthsGiveMillimeters)

_THE_FingersNeedBothAxes() {
	; Collection 2 reports X alone, collection 3 Y alone: neither is a finger.
	Layout := TouchpadHidBuildLayout(_THE_Caps(_THE_Count(), _THE_Finger(1), _THE_Cap(0x01, 0x30, 2, 3200, 1000),
		_THE_Cap(0x01, 0x31, 3, 2000, 1000), _THE_Cap(0x0D, 0x51, 1, 15)))
	AssertEqual(1, Layout["fingers"].Length, "one finger")
	AssertEqual(1, Layout["fingers"][1], "the collection with both axes")
	_THE_NearlyEqual(32, Layout["units_x"], "x scale")
	_THE_NearlyEqual(20, Layout["units_y"], "y scale, not the contact identifier's")
	Two := TouchpadHidBuildLayout(_THE_Caps(_THE_Count(), _THE_Finger(1), _THE_Finger(2, 6400, 4000)))
	_THE_NearlyEqual(32, Two["units_x"], "the first finger gives the x scale")
	_THE_NearlyEqual(20, Two["units_y"], "and the y scale")
}
Test("touchpad hid: a finger is a collection with X and Y, the first gives the scale (raw-touchpad)",
	_THE_FingersNeedBothAxes)

_THE_TheContactCountKeepsItsCollection() {
	Layout := TouchpadHidBuildLayout(_THE_Caps(_THE_Finger(1), _THE_Count(7), _THE_Count(9)))
	AssertEqual(7, Layout["count_link"], "the first contact count of the descriptor")
	AssertEqual("ValueError: The touchpad descriptor reports no contact count.",
		_THE_Refusal(() => TouchpadHidBuildLayout(_THE_Finger(1))), "fingers without a count")
	AssertEqual("ValueError: The touchpad descriptor reports no finger with X and Y.",
		_THE_Refusal(() => TouchpadHidBuildLayout([_THE_Count()])), "a count without a finger")
	AssertEqual("TypeError: The layout needs the decoded value capabilities.",
		_THE_Refusal(() => TouchpadHidBuildLayout("caps")), "not a list")
}
Test("touchpad hid: a descriptor without a count or a finger is refused (raw-touchpad)",
	_THE_TheContactCountKeepsItsCollection)

_THE_UsagesAreTheHidTables() {
	; HID Usage Tables: Generic Desktop X/Y, Digitizer touch pad and contact fields.
	Expected := Map("page_desktop", 0x01, "page_digitizer", 0x0D, "touch_pad", 0x05, "x", 0x30, "y", 0x31,
		"tip_switch", 0x42, "confidence", 0x47, "contact_id", 0x51, "contact_count", 0x54)
	for Name, Value in Expected
		AssertEqual(Value, TOUCHPAD_HID.%Name%, Name)
}
Test("touchpad hid: the usages asked of a device are the HID tables' (raw-touchpad)", _THE_UsagesAreTheHidTables)





; ============================================
; ============================================
; ======= 4/ Partial reports =================
; ============================================
; ============================================

_THE_AReportSkipsWhatItCannotRead() {
	Layout := Map("fingers", [1, 2, 3], "count_link", 0)
	; No contact count at all; finger 1 lacks Y, finger 2 lacks X, finger 3 has
	; no identifier and is lifted.
	Reader := _THE_Reader(Map("1/48/1", 10, "1/49/2", 20, "1/48/3", 30, "1/49/3", 40))
	Report := TouchpadHidReadReport(Layout, Reader)
	AssertEqual(0, Report.count, "no count reads as zero")
	AssertEqual(1, Report.contacts.Length, "a contact needs both coordinates")
	Contact := Report.contacts[1]
	AssertEqual(3, Contact.id, "without an identifier the collection names it")
	AssertEqual(3, Contact.link, "its collection")
	AssertEqual(30, Contact.x, "x")
	AssertEqual(40, Contact.y, "y")
	AssertFalse(Contact.tip, "lifted")
}
Test("touchpad hid: a report gives only the contacts it carries (raw-touchpad)", _THE_AReportSkipsWhatItCannotRead)

_THE_AFreshAssemblerWaitsForACount() {
	Assembler := TouchpadHidFrameAssembler()
	Contact := {id: 1, x: 0, y: 0, tip: true}
	AssertEqual(0, Assembler.Wanted(), "nothing wanted before the first report")
	AssertEqual("", Assembler.Feed({count: 0, contacts: [Contact]}), "a continuation of nothing")
	AssertEqual("", Assembler.Feed({count: 4, contacts: [Contact, Contact]}), "half a frame")
	AssertEqual(2, Assembler.Wanted(), "two contacts still to come")
	Frame := Assembler.Feed({count: 0, contacts: [Contact, Contact]})
	AssertEqual(4, Frame.Length, "the frame is complete")
	AssertEqual(0, Assembler.Wanted(), "and nothing is wanted any more")
	AssertEqual("", Assembler.Feed({count: 0, contacts: [Contact, Contact, Contact, Contact]}),
		"a late continuation makes no second frame")
}
Test("touchpad hid: only a counted report starts a frame (raw-touchpad)", _THE_AFreshAssemblerWaitsForACount)





; ============================================
; ============================================
; ======= 5/ Live travel limits ==============
; ============================================
; ============================================

; One frame of touching contacts {id, x, y}.
_THE_Frame(Contacts*) {
	Frame := []
	for Contact in Contacts
		Frame.Push({id: Contact[1], x: Contact[2], y: Contact[3], tip: true})
	return Frame
}

_THE_Three(Dx) => _THE_Frame([1, 100 + Dx, 500], [2, 300 + Dx, 510], [3, 500 + Dx, 520])

_THE_OneFrameIsEnoughWhenAskedFor() {
	Travel := TouchpadLiveTravel(1)
	AssertFalse(Travel.Feed(_THE_Frame([1, 100, 500])), "a frame with a finger down ends nothing")
	AssertEqual("", Travel.Live(), "one finger is no swipe")
	Travel.Feed(_THE_Three(0))
	AssertEqual(3, Travel.Live().fingers, "held after a single frame")
	for Count in [1.5, 0, -1]
		AssertEqual("ValueError: A finger count needs at least one frame to hold.",
			_THE_Refusal(((N) => () => TouchpadLiveTravel(N))(Count)), "a count of " . Count . " frame(s)")
}
Test("touchpad hid: a finger count holds for the asked frames (raw-touchpad)", _THE_OneFrameIsEnoughWhenAskedFor)

_THE_FewerFingersNeverTravel() {
	Travel := TouchpadLiveTravel(1)
	Travel.Feed(_THE_Three(0))
	Travel.Feed(_THE_Three(30))
	AssertEqual(30, Travel.Live().dx, "three fingers travel")
	; One finger lifts, the two left slide on, then the third comes back where
	; the hand now is: neither the slide nor the jump is the swipe's travel.
	Travel.Feed(_THE_Frame([1, 130, 500], [2, 330, 510]))
	Travel.Feed(_THE_Frame([1, 530, 500], [2, 730, 510]))
	AssertEqual("", Travel.Live(), "fewer fingers than the swipe's give no travel")
	Travel.Feed(_THE_Three(400))
	AssertEqual(30, Travel.Live().dx, "nothing was added while a finger was up")
	Travel.Feed(_THE_Three(410))
	AssertEqual(40, Travel.Live().dx, "and the travel goes on")
}
Test("touchpad hid: a lifted finger adds no travel (raw-touchpad)", _THE_FewerFingersNeverTravel)

_THE_ContactSetsAreToldApart() {
	Travel := TouchpadLiveTravel(1)
	Travel.Feed(_THE_Frame([1, 100, 500], [23, 300, 500], [4, 500, 500]))
	; Other fingers whose identifiers read alike side by side.
	Travel.Feed(_THE_Frame([12, 400, 500], [3, 600, 500], [4, 800, 500]))
	AssertEqual(0, Travel.Live().dx, "a new contact set travels nothing")
}
Test("touchpad hid: contact sets are told apart by each identifier (raw-touchpad)", _THE_ContactSetsAreToldApart)





; ============================================
; ============================================
; ======= 6/ Handoff window limits ===========
; ============================================
; ============================================

_THE_TheWindowEndsWithItsLastMillisecond() {
	Handoff := GestureSwipeHandoff(300)
	Handoff.TouchBegan()
	Handoff.StepFired()
	Handoff.TouchEnded(1000)
	AssertEqual("swallow", Handoff.Claim("swipe_3_left", false, 1300), "on the window's last millisecond")
	; A second end without a touch (a pause) does not stretch the window.
	AssertEqual("", Handoff.TouchEnded(1290), "no touch to end")
	AssertEqual("dispatch", Handoff.Claim("swipe_3_left", false, 1400), "the window started at the lift")
	; An untouched-by-steps swipe leaves the shortcut to act.
	Handoff.TouchBegan()
	Handoff.TouchEnded(2000)
	AssertEqual("dispatch", Handoff.Claim("swipe_3_left", true, 2100), "a touch that did not step")
	AssertTrue(GestureSwipeHandoff(1) is GestureSwipeHandoff, "one millisecond is a window")
	for Window in [0, -5, 1.5]
		AssertEqual("ValueError: The swipe handoff needs a positive window.",
			_THE_Refusal(((N) => () => GestureSwipeHandoff(N))(Window)), "a window of " . Window)
}
Test("touchpad hid: the handoff window is measured from the lift (raw-touchpad)", _THE_TheWindowEndsWithItsLastMillisecond)
