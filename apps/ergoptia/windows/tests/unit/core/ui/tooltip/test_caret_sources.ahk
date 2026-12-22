; tests/unit/core/ui/tooltip/test_caret_sources.ahk

; ==============================================================================
; MODULE: Tooltip Caret Sources Tests
; DESCRIPTION:
; The UIA bounds probe used to return the focused element's rectangle, which in
; Electron and Chromium is the whole editor: the tooltip sat under the middle of
; the field instead of at the caret. The probe now asks the caret itself (MSAA
; OBJID_CARET, TextPattern2's caret range, TextPattern's selection) and tags its
; answer with the source. These tests pin the transport, the parent's reading
; of the tag, the per-process source memory and the worker's cascade.
; ==============================================================================

#Requires AutoHotkey v2.0




; ===============================================
; ===============================================
; ======= 1/ Transport ==========================
; ===============================================
; ===============================================

_TCS_HintCodesRoundTrip() {
	global UIASW_BOUNDS_REQUEST_CODE, UIASW_CARET_LAYERS, UIASW_MAX_TEXT_CHARS
	global UIASW_PASSWORD_REQUEST_CODE, UIASW_URL_REQUEST_CODE
	AssertEqual(UIASW_BOUNDS_REQUEST_CODE, UIASW_BoundsRequestCode(""),
		"a request without a remembered source keeps the plain bounds code")
	AssertEqual(UIASW_BOUNDS_REQUEST_CODE, UIASW_BoundsRequestCode("element"),
		"the element fallback is never a hint")
	AssertEqual("", UIASW_CaretHintFromCode(UIASW_BOUNDS_REQUEST_CODE))
	Seen := Map()
	for Layer in UIASW_CARET_LAYERS {
		Code := UIASW_BoundsRequestCode(Layer)
		Assert(Code > UIASW_MAX_TEXT_CHARS, Layer . ": a hint code lies outside the selection-length domain")
		Assert(Code != UIASW_PASSWORD_REQUEST_CODE && Code != UIASW_URL_REQUEST_CODE,
			Layer . ": a hint code collides with no other typed request")
		Assert(!Seen.Has(Code), Layer . ": each source has its own code")
		Seen[Code] := true
		AssertEqual(Layer, UIASW_CaretHintFromCode(Code), "the worker reads back the hinted source")
	}
	for Code in [1, UIASW_MAX_TEXT_CHARS, UIASW_PASSWORD_REQUEST_CODE, UIASW_URL_REQUEST_CODE]
		AssertEqual(-1, UIASW_CaretHintFromCode(Code), Code . " is not a bounds request")
}
Test("tooltip caret: bounds request codes carry the remembered caret source (caret-tooltip)",
	_TCS_HintCodesRoundTrip)




; ===============================================
; ===============================================
; ======= 2/ Payload ============================
; ===============================================
; ===============================================

_TCS_PayloadSourceIsParsed() {
	Rect := _TooltipParseUiaBounds("ok", Map("Text", "400`n300`n401`n320`nuia_caret"))
	Assert(IsObject(Rect) && Rect.Source = "uia_caret" && Rect.l = 400 && Rect.b = 320,
		"a tagged caret rectangle keeps its source")
	Rect := _TooltipParseUiaBounds("ok", Map("Text", "10`n20`n110`n40"))
	Assert(IsObject(Rect) && Rect.Source = "element", "an untagged rectangle is the element's")
	Assert(!IsObject(_TooltipParseUiaBounds("ok", Map("Text", "10`n20`n110`n40`ncursor"))),
		"an unknown source fails closed")
}
Test("tooltip caret: the worker payload names the caret source that answered (caret-tooltip)",
	_TCS_PayloadSourceIsParsed)

_TCS_CaretSourcesAnchorAtTheCaret() {
	global _TooltipResolveExits, _TOOLTIP_MAX_CARET_HEIGHT_PX
	Saved := _TooltipResolveExits.Clone()
	SavedHeight := _TOOLTIP_MAX_CARET_HEIGHT_PX
	try {
		_TOOLTIP_MAX_CARET_HEIGHT_PX := 80
		for Pair in [["msaa_caret", "msaa_caret"], ["uia_caret", "uia_caret_range"],
				["uia_selection", "uia_selection"]] {
			Before := _TooltipResolveExits.Get(Pair[2], 0)
			Anchor := _TooltipPositionFromUiaBounds({ l: 400, t: 300, r: 401, b: 318, Source: Pair[1] })
			AssertEqual("caret", Anchor.Type, Pair[1] . " anchors at the caret")
			AssertEqual(400, Anchor.X, Pair[1] . " x is the caret's left edge")
			AssertEqual(18, Anchor.H, Pair[1] . " keeps the caret height")
			AssertEqual(Before + 1, _TooltipResolveExits.Get(Pair[2], 0),
				Pair[1] . " is counted under its own exit")
		}
		; The whole Electron editor: the coarse box, counted apart from every caret.
		Anchor := _TooltipPositionFromUiaBounds({ l: 0, t: 100, r: 1200, b: 900, Source: "element" })
		AssertEqual("input_box", Anchor.Type, "an element rectangle stays the coarse box")
	} finally {
		_TooltipResolveExits := Saved
		_TOOLTIP_MAX_CARET_HEIGHT_PX := SavedHeight
	}
}
Test("tooltip caret: a caret source places the tooltip at the caret, each under its own exit (caret-tooltip)",
	_TCS_CaretSourcesAnchorAtTheCaret)

_TCS_SourceMemoryLearnsAndForgets() {
	Memory := _TooltipCaretSourceMemory()
	Proc := "caret-source-test.exe"
	Memory.Forget(Proc)
	Context := Map("ProcName", Proc)
	_TooltipNoteCaretSource(Context, { Source: "uia_caret" })
	AssertEqual("uia_caret", Memory.Learned(Proc), "the source that answered is asked first next time")
	_TooltipNoteCaretSource(Context, { Source: "element" })
	AssertEqual("", Memory.Learned(Proc), "a process that fell back to its element is asked in the default order")
	Memory.Forget(Proc)
}
Test("tooltip caret: the per-process caret source memory follows the worker's answers (caret-tooltip)",
	_TCS_SourceMemoryLearnsAndForgets)




; ===============================================
; ===============================================
; ======= 3/ Worker cascade =====================
; ===============================================
; ===============================================

; The cascade over a scripted source reader, inside the script window's frame.
; @param Answers {Map} Source name to its rectangle; a missing one throws.
; @param Hint {String} The source that last answered.
; @returns {Object} { Payload, Asked }.
_TCS_Cascade(Answers, Hint := "") {
	Window := Gui("-Caption +ToolWindow")
	Asked := []
	try {
		Window.Show("Hide x100 y100 w600 h400")
		DetectHiddenWindows(true)
		Element := { BoundingRectangle: { l: 100, t: 100, r: 700, b: 500 } }
		Read(Layer, *) {
			Asked.Push(Layer)
			if !Answers.Has(Layer)
				throw Error("The provider refused " . Layer)
			return Answers[Layer]
		}
		return { Payload: UIASW_WorkerCaretBounds(Element, Window.Hwnd, Hint, Read), Asked: Asked }
	} finally Window.Destroy()
}

_TCS_WorkerAsksTheCaretItself() {
	Caret := { X: 300, Y: 200, W: 0, H: 18 }
	Got := _TCS_Cascade(Map("msaa_caret", Caret))
	AssertEqual("300`n200`n301`n218`nmsaa_caret", Got.Payload, "the caret's own rectangle, tagged with its source")
	AssertEqual(1, Got.Asked.Length, "the first source that answers ends the cascade")
	Got := _TCS_Cascade(Map("uia_caret", Caret, "msaa_caret", Caret), "uia_caret")
	AssertEqual("uia_caret", Got.Asked[1], "the remembered source is asked first")
	Got := _TCS_Cascade(Map("msaa_caret", { X: 9000, Y: 200, W: 0, H: 18 }, "uia_caret", 0,
		"uia_selection", Caret))
	AssertEqual(3, Got.Asked.Length, "an implausible or absent rectangle falls through")
	Assert(InStr(Got.Payload, "uia_selection") > 0)
	Got := _TCS_Cascade(Map())
	AssertEqual("100`n100`n700`n500`nelement", Got.Payload,
		"a provider that refuses every source leaves the element, tagged as such")
}
Test("tooltip caret: the UIA worker asks MSAA and UIA for the caret before the element (caret-tooltip)",
	_TCS_WorkerAsksTheCaretItself)

; A text range over fixed character boxes: a caret at Start = End.
class _TCS_Range {
	__New(Text, Boxes, Start, End) {
		this.Text := Text, this.Boxes := Boxes, this.Start := Start, this.End := End
	}
	Clone() => _TCS_Range(this.Text, this.Boxes, this.Start, this.End)
	GetText(Max) => SubStr(this.Text, this.Start + 1, Min(Max, this.End - this.Start))
	MoveEndpointByUnit(Endpoint, Unit, Count) {
		Moved := Max(0, Min(StrLen(this.Text), this.%Endpoint% + Count)) - this.%Endpoint%
		this.%Endpoint% += Moved
		return Moved
	}
	GetBoundingRectangles() => this.Start == this.End ? [] : [this.Boxes[this.Start + 1]]
}

_TCS_CollapsedRangeUsesItsNeighbours() {
	Names := { TextPatternRangeEndpoint: { Start: "Start", End: "End" }, TextUnit: { Character: 0 } }
	Boxes := [{ x: 10, y: 50, w: 8, h: 18 }, { x: 0, y: 0, w: 0, h: 0 }, { x: 10, y: 70, w: 9, h: 18 }]
	Caret := UIASW_WorkerRangeCaret(_TCS_Range("ab", [Boxes[1], { x: 18, y: 50, w: 7, h: 18 }], 2, 2), Names)
	AssertEqual(25, Caret.X, "at the end of the text, the previous character's right edge")
	Caret := UIASW_WorkerRangeCaret(_TCS_Range("a`nb", Boxes, 2, 2), Names)
	AssertEqual(10, Caret.X, "after a line break, the next character's left edge")
	AssertEqual(70, Caret.Y, "never the box of the line above")
}
Test("tooltip caret: a collapsed range without bounds uses its neighbours, never a line break (caret-tooltip)",
	_TCS_CollapsedRangeUsesItsNeighbours)
