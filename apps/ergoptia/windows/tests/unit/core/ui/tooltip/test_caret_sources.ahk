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
	global _TooltipResolveExits, _TOOLTIP_MAX_CARET_HEIGHT_PX, _SharedDir
	Saved := _TooltipResolveExits.Clone()
	SavedMaxHeight := _TOOLTIP_MAX_CARET_HEIGHT_PX
	; This headless harness does not run UiStyle_LoadSharedConst: at its boot
	; sentinel 0 the threshold refuses every caret, so the shipped value is read
	; from the constants.toml the driver reads.
	_TOOLTIP_MAX_CARET_HEIGHT_PX := Integer(IniCacheGet(
		ParseTomlFile(_SharedDir . "\core\ui\data\tooltip\constants.toml"), "positioning", "max_caret_height"))
	try {
		Assert(_TOOLTIP_MAX_CARET_HEIGHT_PX > 18, "constants.toml declares the caret height threshold")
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
		_TOOLTIP_MAX_CARET_HEIGHT_PX := SavedMaxHeight
		_TooltipResolveExits := Saved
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
; ======= 3/ Worker cascade (source) ============
; ===============================================
; ===============================================

_TCS_WorkerAsksTheCaretItself() {
	Handler := _DriverFuncBody("UIASW_WorkerHandleRequest")
	Assert(InStr(Handler, "UIASW_WorkerCaretBounds(") > 0,
		"the bounds request must locate the caret, not return the focused element's rectangle")
	Bounds := _DriverFuncBody("UIASW_WorkerCaretBounds")
	Assert(InStr(Bounds, "CaretGeomOrderLayers(") > 0, "the cascade asks the remembered source first")
	Assert(InStr(Bounds, "CaretGeomIsPlausible(") > 0, "an implausible rectangle falls through")
	Assert(InStr(Bounds, "UIASW_CARET_LAYER_BUDGET_MS") > 0, "the cascade stops inside the request deadline")
	Assert(InStr(Bounds, "element") > 0, "the element fallback is tagged as such")
	From := _DriverFuncBody("UIASW_WorkerCaretFrom")
	Assert(InStr(From, "UIA.Pattern.Text2") && InStr(From, "GetCaretRange("),
		"TextPattern2's caret range is a source")
	Msaa := _DriverFuncBody("UIASW_WorkerMsaaCaret")
	Assert(InStr(Msaa, "OBJID_CARET") && InStr(Msaa, "OBJID_CLIENT") && InStr(Msaa, "Chrome_"),
		"MSAA's caret is a source, and a Chromium window's accessibility is switched on first")
	Assert(InStr(Msaa, "UIASW_WorkerAccInvisible("), "a hidden caret's stale location is refused")
	Range := _DriverFuncBody("UIASW_WorkerRangeCaret")
	Assert(InStr(Range, "CaretGeomRectFromBoxes(") && InStr(Range, "[\r\n]"),
		"a collapsed range without bounds uses its neighbours, never a line break above")
}
Test("tooltip caret: the UIA worker asks MSAA and UIA for the caret before the element (caret-tooltip)",
	_TCS_WorkerAsksTheCaretItself)
