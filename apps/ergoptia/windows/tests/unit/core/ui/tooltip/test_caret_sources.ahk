; tests/unit/core/ui/tooltip/test_caret_sources.ahk

; ==============================================================================
; MODULE: Tooltip Caret Sources Tests
; DESCRIPTION:
; The UIA bounds probe used to return the focused element's rectangle, which in
; Electron and Chromium is the whole editor: the tooltip sat under the middle of
; the field instead of at the caret. The probe now asks the caret itself (MSAA
; OBJID_CARET, TextPattern2's caret range, TextPattern's selection) and tags its
; answer with the source. These tests pin the transport, the parent's reading
; of the tag, the per-process source memory and the worker's cascade, driven over
; a scripted UI Automation element and a scripted native IAccessible.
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
; ======= 3/ Worker cascade =====================
; ===============================================
; ===============================================

; A text range over a scripted line of characters, with the UI Automation
; methods the worker calls. A collapsed range answers no box, as in Chromium.
class _TCSRange {
	__New(Document, First, Last) {
		this.Document := Document, this.First := First, this.Last := Last
	}
	Clone() => _TCSRange(this.Document, this.First, this.Last)
	MoveEndpointByUnit(Endpoint, Unit, Count) {
		Field := Endpoint = 0 ? "First" : "Last"
		Target := Min(Max(0, this.%Field% + Count), this.Document.Characters.Length)
		Moved := Target - this.%Field%
		this.%Field% := Target
		return Moved
	}
	MoveEndpointByRange(Endpoint, Other, OtherEndpoint) {
		this.%Endpoint = 0 ? "First" : "Last"% := OtherEndpoint = 0 ? Other.First : Other.Last
	}
	GetText(MaxLength) {
		Text := ""
		loop this.Last - this.First
			Text .= this.Document.Characters[this.First + A_Index].Text
		return SubStr(Text, 1, MaxLength)
	}
	GetBoundingRectangles() {
		Boxes := []
		loop this.Last - this.First
			Boxes.Push(this.Document.Characters[this.First + A_Index].Box)
		return Boxes
	}
}

_TCS_Character(Text, X, Y) {
	return { Text: Text, Box: { x: X, y: Y, w: 9, h: 18 } }
}

; A focused element: "ab" at 400,300, its caret between the two characters
; unless a scenario moves it. Asked records what the worker reads, in order.
_TCS_Element(Characters, Caret, SelectionFirst, SelectionLast) {
	Element := { Asked: [], Document: { Characters: Characters }, Caret: Caret }
	TextPattern := {}
	TextPattern.DefineProp("GetSelection",
		{ Call: (*) => [_TCSRange(Element.Document, SelectionFirst, SelectionLast)] })
	CaretPattern := {}
	CaretPattern.DefineProp("GetCaretRange",
		{ Call: (*) => _TCSRange(Element.Document, Element.Caret, Element.Caret) })
	GetPattern(This, Id) {
		This.Asked.Push(Id = 10024 ? "uia_caret" : "uia_selection")
		return Id = 10024 ? CaretPattern : TextPattern
	}
	Element.DefineProp("GetPattern", { Call: GetPattern })
	ReadBox(This) {
		This.Asked.Push("element")
		return { l: 0, t: 100, r: 1200, b: 900 }
	}
	Element.DefineProp("BoundingRectangle", { Get: ReadBox })
	return Element
}

; Runs a scenario with a scripted UIA library, which the headless runner has not.
_TCS_WithUia(Element, Body) {
	global UIA
	HadUia := IsSet(UIA)
	if HadUia
		SavedUia := UIA
	Library := { Pattern: { Text: 10014, Text2: 10024 }, TextUnit: { Character: 0 },
		TextPatternRangeEndpoint: { Start: 0, End: 1 } }
	Library.DefineProp("GetFocusedElement", { Call: (*) => Element })
	UIA := Library
	try Body.Call(Element)
	finally UIA := HadUia ? SavedUia : unset
}

_TCS_Joined(Values) {
	Out := ""
	for Value in Values
		Out .= (Out = "" ? "" : ",") . Value
	return Out
}

_TCS_CascadeCase(Element) {
	global UIASW_CARET_LAYER_BUDGET_MS
	; Without a window no MSAA object exists, so the UIA sources decide.
	AssertEqual("409`n300`n410`n318`nuia_caret", UIASW_WorkerCaretBounds(Element, 0, ""),
		"TextPattern2's caret range is a source, and its answer names it")
	AssertEqual("uia_caret", _TCS_Joined(Element.Asked), "no later source is asked once one answered")
	Element.Asked := []
	AssertEqual("418`n300`n419`n318`nuia_selection", UIASW_WorkerCaretBounds(Element, 0, "uia_selection"),
		"a selection made forward ends at the caret")
	AssertEqual("uia_selection", _TCS_Joined(Element.Asked), "the remembered source is asked first")
	Element.Asked := []
	SavedBudget := UIASW_CARET_LAYER_BUDGET_MS
	try {
		UIASW_CARET_LAYER_BUDGET_MS := 0
		AssertEqual("0`n100`n1200`n900`nelement", UIASW_WorkerCaretBounds(Element, 0, ""),
			"the element fallback is tagged as such")
		AssertEqual("element", _TCS_Joined(Element.Asked), "a spent budget asks no caret source")
	} finally UIASW_CARET_LAYER_BUDGET_MS := SavedBudget
}
Test("tooltip caret: the UIA worker asks the caret sources in order, inside its budget (caret-tooltip)",
	() => _TCS_WithUia(_TCS_Element([_TCS_Character("a", 400, 300), _TCS_Character("b", 409, 300)], 1, 0, 2),
		_TCS_CascadeCase))

_TCS_ImplausibleCase(Element) {
	Owner := Gui("-Caption", "Owned caret frame")
	SavedDetection := A_DetectHiddenWindows
	try {
		DetectHiddenWindows(true)
		Owner.Show("Hide x380 y280 w400 h300")
		AssertEqual("418`n300`n419`n318`nuia_selection", UIASW_WorkerCaretBounds(Element, Owner.Hwnd, ""),
			"a caret outside the window falls through to the next source")
		AssertEqual("uia_caret,uia_selection", _TCS_Joined(Element.Asked))
	} finally {
		DetectHiddenWindows(SavedDetection)
		Owner.Destroy()
	}
}
Test("tooltip caret: the UIA worker refuses a caret outside the window (caret-tooltip)",
	() => _TCS_WithUia(_TCS_Element([_TCS_Character("a", 9000, 300), _TCS_Character("b", 409, 300)], 1, 1, 2),
		_TCS_ImplausibleCase))

; The caret opens the second line: the line break before it has its box on the
; line above, so the next character's left edge stands in.
_TCS_NeighbourCase(Element) {
	Rect := UIASW_WorkerCaretFrom("uia_caret", Element, 0)
	AssertEqual("next", Rect.From, "a line break above never places the caret")
	AssertEqual("100,320", Rect.X . "," . Rect.Y)
	Element.Caret := 3
	Rect := UIASW_WorkerCaretFrom("uia_caret", Element, 0)
	AssertEqual("previous", Rect.From, "a collapsed range without bounds uses its neighbour")
	AssertEqual("109,320", Rect.X . "," . Rect.Y)
}
Test("tooltip caret: a caret range without bounds uses its neighbours (caret-tooltip)",
	() => _TCS_WithUia(_TCS_Element([_TCS_Character("a", 400, 300), _TCS_Character("`n", 409, 300),
		_TCS_Character("b", 100, 320)], 2, 2, 2), _TCS_NeighbourCase))

; Whatever window has the focus while the suite runs, the request itself must
; locate the caret and not only read the focused element's rectangle.
_TCS_RequestCase(Element) {
	global UIASW_BOUNDS_REQUEST_CODE
	AssertEqual(0, UIASW_WorkerHandleRequest(0, 1, UIASW_BoundsRequestCode("uia_selection"), 0, 0))
	AssertEqual("uia_selection", Element.Asked[1], "a hinted bounds request asks its remembered source first")
	Element.Asked := []
	AssertEqual(0, UIASW_WorkerHandleRequest(0, 2, UIASW_BOUNDS_REQUEST_CODE, 0, 0))
	AssertTrue(Element.Asked.Length > 0 && Element.Asked[1] != "element",
		"the bounds request must locate the caret, not return the focused element's rectangle")
}
Test("tooltip caret: a bounds request locates the caret before the element (caret-tooltip)",
	() => _TCS_WithUia(_TCS_Element([_TCS_Character("a", 400, 300), _TCS_Character("b", 409, 300)], 1, 0, 2),
		_TCS_RequestCase))

; A native IAccessible whose location, state and child count are scripted: the
; worker calls slots 8, 14 and 22 of its table through ComCall.
class _TCSAccessible {
	; Index of the last argument, the one after a VARIANT passed by value on x86.
	static AFTER_VARIANT := A_PtrSize = 8 ? 2 : 5
	__New(State, Location := "") {
		this.State := State, this.Location := Location, this.Children := 0, this.Callbacks := []
		this.Table := Buffer(28 * A_PtrSize, 0)
		this.Slot(8, (Args) => this.CountChildren(Args), 2)
		this.Slot(14, (Args) => this.WriteState(Args), A_PtrSize = 8 ? 3 : 6)
		this.Slot(22, (Args) => this.WriteLocation(Args), A_PtrSize = 8 ? 6 : 9)
		this.Memory := Buffer(A_PtrSize)
		NumPut("Ptr", this.Table.Ptr, this.Memory)
	}
	Ptr => this.Memory.Ptr
	Slot(Index, Method, Parameters) {
		Callback := CallbackCreate(Method, "&", Parameters)
		this.Callbacks.Push(Callback)
		NumPut("Ptr", Callback, this.Table, Index * A_PtrSize)
	}
	CountChildren(Args) {
		this.Children += 1
		return 0
	}
	WriteState(Args) {
		State := NumGet(Args, _TCSAccessible.AFTER_VARIANT * A_PtrSize, "Ptr")
		NumPut("UShort", 3, State, 0), NumPut("Int", this.State, State, 8)
		return 0
	}
	WriteLocation(Args) {
		for Index, Value in this.Location
			NumPut("Int", Value, NumGet(Args, Index * A_PtrSize, "Ptr"))
		return 0
	}
	Release() {
		for Callback in this.Callbacks
			CallbackFree(Callback)
		this.Callbacks := []
	}
}

_TCS_MsaaCaret() {
	static OBJID_CLIENT := 0xFFFFFFFC, OBJID_CARET := 0xFFFFFFF8, STATE_SYSTEM_INVISIBLE := 0x8000
	ClassName := "Chrome_CaretFixture"
	ClassInfo := Buffer(A_PtrSize = 8 ? 72 : 40, 0)
	NumPut("Ptr", DllCall("Kernel32\GetProcAddress", "Ptr", DllCall("Kernel32\GetModuleHandleW", "Str", "User32", "Ptr"),
		"AStr", "DefWindowProcW", "Ptr"), ClassInfo, 8)
	NumPut("Ptr", StrPtr(ClassName), ClassInfo, A_PtrSize = 8 ? 64 : 36)
	AssertTrue(DllCall("User32\RegisterClassW", "Ptr", ClassInfo, "UShort") != 0, "the Chromium window class is registered")
	Hwnd := DllCall("User32\CreateWindowExW", "UInt", 0, "Str", ClassName, "Str", "Owned caret source", "UInt", 0,
		"Int", 0, "Int", 0, "Int", 10, "Int", 10, "Ptr", 0, "Ptr", 0, "Ptr", 0, "Ptr", 0, "Ptr")
	Client := _TCSAccessible(0), Hidden := _TCSAccessible(STATE_SYSTEM_INVISIBLE, [400, 300, 1, 18])
	Shown := _TCSAccessible(0, [400, 300, 1, 18])
	Asked := [], Caret := Hidden
	Read(Window, ObjectId) {
		Asked.Push(Window = Hwnd ? ObjectId : "foreign window")
		return ObjectId = OBJID_CLIENT ? Client : Caret
	}
	SavedDetection := A_DetectHiddenWindows
	try {
		AssertTrue(Hwnd != 0, "the owned window exists")
		DetectHiddenWindows(true)
		AssertEqual(0, UIASW_WorkerMsaaCaret(Hwnd, Read), "a hidden caret's stale location is refused")
		AssertEqual(OBJID_CLIENT . "," . OBJID_CARET, _TCS_Joined(Asked),
			"a Chromium window's accessibility is switched on before its caret is read")
		AssertEqual(1, Client.Children, "the client object is asked, as an assistive technology does")
		Asked := [], Caret := Shown
		Rect := UIASW_WorkerMsaaCaret(Hwnd, Read)
		AssertTrue(IsObject(Rect), "MSAA's caret is a source")
		AssertEqual("400,300,1,18", _TCS_Joined([Rect.X, Rect.Y, Rect.W, Rect.H]))
		AssertEqual(OBJID_CARET, _TCS_Joined(Asked), "the switch is asked once per window")
	} finally {
		DetectHiddenWindows(SavedDetection)
		if Hwnd
			DllCall("User32\DestroyWindow", "Ptr", Hwnd)
		DllCall("User32\UnregisterClassW", "Str", ClassName, "Ptr", 0)
		for Accessible in [Client, Hidden, Shown]
			Accessible.Release()
	}
}
Test("tooltip caret: MSAA's caret is read once Chromium's accessibility is on, never a hidden one (caret-tooltip)",
	_TCS_MsaaCaret)

; The object Oleacc hands out runs Oleacc's code, and DllCall unloads a library
; it had to load: the library must outlive the call that returned the object.
_TCS_OleaccOutlivesItsObject() {
	static OBJID_CLIENT := 0xFFFFFFFC
	Owner := Gui("-Caption", "Owned accessible window")
	try {
		Accessible := UIASW_WorkerAccessible(Owner.Hwnd, OBJID_CLIENT)
		AssertTrue(IsObject(Accessible), "an owned window exposes its client object")
		AssertTrue(DllCall("Kernel32\GetModuleHandleW", "Str", "Oleacc.dll", "Ptr") != 0,
			"Oleacc stays loaded while its object is used")
		AssertTrue(UIASW_WorkerAccInvisible(Accessible), "the object answers a call: this window was never shown")
	} finally {
		Accessible := 0
		Owner.Destroy()
	}
}
Test("tooltip caret: Oleacc stays loaded while its accessible object is used (caret-tooltip)",
	_TCS_OleaccOutlivesItsObject)

_TCS_MsaaComesFirst() {
	global UIASW_CARET_LAYERS
	AssertEqual("msaa_caret,uia_caret,uia_selection", _TCS_Joined(UIASW_CARET_LAYERS),
		"without a remembered source MSAA is asked, then UIA's caret, then its selection")
}
Test("tooltip caret: MSAA is asked before UIA (caret-tooltip)", _TCS_MsaaComesFirst)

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
