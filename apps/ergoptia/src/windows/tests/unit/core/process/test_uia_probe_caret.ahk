; tests/unit/core/process/test_uia_probe_caret.ahk

; ==============================================================================
; MODULE: UIA Probe Caret Tests
; DESCRIPTION:
; Where the probe process finds the caret, the text around it and the address of
; a browser. A tooltip drawn at a stale or impossible place, a password read as
; text and an address guessed from what a bar hides are what these tests refuse.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include %A_LineFile%\..\..\..\..\support\core\native_calls.ahk
#Include %A_LineFile%\..\..\..\..\support\core\uia_element.ahk

_UPC_Box(Rect) => IsObject(Rect) ? Rect.X . "," . Rect.Y . "," . Rect.W . "," . Rect.H : Rect

; Runs Body with a hidden window at 100,100 of 600 by 400. The budget of the sources is
; a case of its own: elsewhere a slow host must not end the search between two of them.
_UPC_WithWindow(Body) {
	global UIASW_CARET_LAYER_BUDGET_MS
	SavedDetection := A_DetectHiddenWindows, SavedBudget := UIASW_CARET_LAYER_BUDGET_MS
	Window := Gui("-Caption +ToolWindow", "Owned probe window")
	try {
		UIASW_CARET_LAYER_BUDGET_MS := TEST_NATIVE_SETTLE_TIMEOUT_MS
		DetectHiddenWindows(true)
		Window.Show("Hide x100 y100 w600 h400")
		return Body.Call(Window.Hwnd)
	} finally {
		UIASW_CARET_LAYER_BUDGET_MS := SavedBudget
		DetectHiddenWindows(SavedDetection)
		Window.Destroy()
	}
}





; ==============================
; ==============================
; ======= 1/ The cascade =======
; ==============================
; ==============================

_UPC_Cascade(Hwnd) {
	Rects := Map(), Asked := ""
	Read(Layer, Element, Top) {
		AssertEqual(Hwnd, Top)
		Asked .= Layer . " "
		if !Rects.Has(Layer)
			throw Error("refused")
		return Rects[Layer]
	}
	Ask(Hint := "") {
		Asked := ""
		return StrReplace(UIASW_WorkerCaretBounds(ScriptedUiaField(), Hwnd, Hint, Read), "`n", ",")
	}
	AssertEqual("10,20,1010,820,element", Ask(), "every source refused: the field's own place, said as such")
	AssertEqual("msaa_caret uia_caret uia_selection ", Asked)
	Ask("uia_selection")
	AssertEqual("uia_selection msaa_caret uia_caret ", Asked, "the source that answered last is asked first")
	Rects["uia_caret"] := {X: 300, Y: 200, W: 0, H: 18}
	AssertEqual("300,200,301,218,uia_caret", Ask(), "a caret is at least one pixel wide")
	AssertEqual("msaa_caret uia_caret ", Asked, "and ends the search")
	Rects["msaa_caret"] := {X: 310, Y: 210, W: 3, H: 20}
	AssertEqual("310,210,313,230,msaa_caret", Ask())
	Rects["msaa_caret"] := {X: 310, Y: 210, W: 3, H: 400}
	AssertEqual("310,210,313,610,msaa_caret", Ask(), "as tall as the window is still possible")
	Rects["msaa_caret"].H := 401
	AssertEqual("300,200,301,218,uia_caret", Ask(), "taller than its window is no caret")
	Rects["msaa_caret"] := {X: 9000, Y: 210, W: 3, H: 20}
	AssertEqual("300,200,301,218,uia_caret", Ask(), "nor is one outside of it")
	Rects["msaa_caret"] := 0
	AssertEqual("300,200,301,218,uia_caret", Ask())
}
Test("UIA probe: the first source with a possible place gives the caret", () => _UPC_WithWindow(_UPC_Cascade))

_UPC_Budget() {
	global UIASW_CARET_LAYER_BUDGET_MS
	AssertEqual(35, UIASW_CARET_LAYER_BUDGET_MS)
	Asked := 0
	Slow(*) {
		Asked += 1
		Started := A_TickCount
		while A_TickCount - Started < UIASW_CARET_LAYER_BUDGET_MS
			continue
		return 0
	}
	AssertTrue(InStr(UIASW_WorkerCaretBounds(ScriptedUiaField(), 0, "", Slow), "element") > 0)
	AssertEqual(1, Asked, "a source that took the whole budget is the last one asked")
	; Without a window, the caret's own height is the only bound.
	Far := (*) => {X: 9000, Y: 9000, W: 0, H: 900}
	AssertEqual("9000`n9000`n9001`n9900`nmsaa_caret", UIASW_WorkerCaretBounds(ScriptedUiaField(), 0, "", Far))
}
Test("UIA probe: a slow caret source does not use up the answer's time", _UPC_Budget)

_UPC_Frame(Hwnd) {
	; Where the answer comes from, for a caret of this height at this place.
	Source(Window, X, Height) {
		Text := UIASW_WorkerCaretBounds(ScriptedUiaField(), Window, "", (*) => {X: X, Y: 110, W: 0, H: Height})
		return StrSplit(Text, "`n")[5]
	}
	AssertEqual("msaa_caret", Source(Hwnd, 650, 400), "a caret as high as its window")
	AssertEqual("element", Source(Hwnd, 650, 401))
	AssertEqual("element", Source(Hwnd, 9000, 20), "a caret outside its window")
	AssertEqual("msaa_caret", Source(0x7FFFFFF1, 9000, 900), "a window that is gone bounds nothing")
	for Size in ["w0 h50", "w50 h0"] {
		WinMove(100, 100, InStr(Size, "w0") ? 0 : 50, InStr(Size, "h0") ? 0 : 50, "ahk_id " . Hwnd)
		AssertEqual("msaa_caret", Source(Hwnd, 9000, 900), "nor does one without a surface")
	}
}
Test("UIA probe: a window's frame, or none", () => _UPC_WithWindow(_UPC_Frame))





; ==============================
; ==============================
; ======= 2/ The sources =======
; ==============================
; ==============================

_UPC_Sources() {
	; "ab", a line feed, "cd": the second line starts at 400,320.
	Field := ScriptedUiaField("ab`ncd", 1, 4)
	Ask(Layer) => _UPC_Box(ScriptedUia_With(Field, () => UIASW_WorkerCaretFrom(Layer, Field, 0)))
	AssertEqual("409,320,0,18", Ask("uia_selection"), "the caret is at the end of the selection")
	Field.HasSelection := false
	AssertEqual(0, Ask("uia_selection"))
	Field.Caret := 1
	AssertEqual("409,300,0,18", Ask("uia_caret"), "after the character before it")
	Field.Caret := 0
	AssertEqual("400,300,0,18", Ask("uia_caret"), "at the start, before the next one")
	Field.Caret := 4
	AssertEqual("409,320,0,18", Ask("uia_caret"), "a line above does not count once a character precedes")
	Field.Caret := 3
	AssertEqual("400,320,0,18", Ask("uia_caret"), "at a line's start, never on the line above")
	Field.CaretBoxes := [{x: 555, y: 333, w: 2, h: 20}, {x: 1, y: 1, w: 1, h: 1}]
	AssertEqual("555,333,0,20", Ask("uia_caret"), "its own box when the field gives one")
	AssertEqual("7", ScriptedUia_With(Field, () => UpdaterDoubles_With([[UIASW_WorkerMsaaCaret, (Hwnd) => Hwnd]],
		() => UIASW_WorkerCaretFrom("msaa_caret", Field, 7))), "the window's own caret object")
	AssertContains(ScriptedUia_With(Field, () => _PLCH_Refusal(() => UIASW_WorkerCaretFrom("cursor", Field, 0))), "Unknown caret source.")
}
Test("UIA probe: each source reads the caret, not the field", _UPC_Sources)

_UPC_RangeBox() {
	Field := ScriptedUiaField("abc")
	AssertEqual("400,300,9,18", _UPC_Box(UIASW_WorkerRangeBox(ScriptedUiaRange(Field, 0, 3), false)))
	AssertEqual("420,300,9,18", _UPC_Box(UIASW_WorkerRangeBox(ScriptedUiaRange(Field, 0, 3), true)))
	AssertEqual(0, UIASW_WorkerRangeBox(ScriptedUiaRange(Field, 1, 1), false), "no box")
	AssertEqual(0, UIASW_WorkerRangeBox({}, false), "a provider that refuses")
}
Test("UIA probe: a range is placed by its first or its last box", _UPC_RangeBox)

_UPC_Text() {
	Read(First, Last := First, Change := (Field) => 0) {
		Field := ScriptedUiaField("abcdefgh", First, Last)
		Change(Field)
		return StrReplace(ScriptedUia_With(Field, () => UIASW_WorkerCaretText(Field, 3)), "`n", ",")
	}
	AssertEqual("caret,1,1,3,bcdefg", Read(4), "three characters on each side, and more beyond")
	AssertEqual("caret,1,1,3,abcdef", Read(3), "a text that ends exactly there may go on")
	AssertEqual("caret,0,1,2,abcde", Read(2))
	AssertEqual("caret,1,0,3,efgh", Read(7))
	AssertEqual("selected", Read(2, 4), "a selection is said, its text is not sent")
	AssertEqual("", Read(4, 4, (Field) => Field.IsSecret := true), "a password is never read")
	AssertEqual("", Read(4, 4, (Field) => Field.HasText := false))
	AssertEqual("", Read(4, 4, (Field) => Field.HasSelection := false))
	Field := ScriptedUiaField("abc", 1, 3)
	ScriptedUia_With(Field, () => UIASW_WorkerCaretText(Field, 3))
	AssertEqual("1", Field.Limits[1] . (Field.Limits.Length > 1 ? "+" : ""), "one character is enough to know")
}
Test("UIA probe: the text around the caret, never a password", _UPC_Text)





; =========================================
; =========================================
; ======= 3/ The window's own caret =======
; =========================================
; =========================================

; Asks the caret objects of window 70 whose focused control is 71.
; @param Objects {Map} "window object" to {Hidden, Place}; a missing one refuses.
; @param ClassName {String} The class of both windows.
; @param Focus {Integer} The focused control.
; @returns {String} The place, then what was asked.
_UPC_Msaa(Objects, ClassName := "Edit", Focus := 71, Top := 70) {
	Asked := ""
	Read(Hwnd, ObjectId) {
		Key := Hwnd . (ObjectId == 0xFFFFFFF8 ? " caret" : ObjectId == 0xFFFFFFFC ? " client" : " ?")
		Asked .= " / " . Key
		if !Objects.Has(Key)
			throw Error("refused")
		return Objects[Key]
	}
	Name(Title) {
		AssertTrue(RegExMatch(Title, "^ahk_id (" . Top . "|" . Focus . ")$") > 0, Title)
		if ClassName == ""
			throw TargetError("no such window")
		return ClassName
	}
	Result := UpdaterDoubles_With([[UIASW_WorkerFocusHwnd, (Hwnd) => (AssertEqual(Top, Hwnd), Focus)], [WinGetClass, Name],
		[UIASW_WorkerAccInvisible, (Caret) => Caret.Hidden], [UIASW_WorkerAccLocation, (Caret) => Caret.Place],
		[ComCall, (Slot, Client, Args*) => Asked .= " (" . Slot . " " . Client . ")"]],
		() => UIASW_WorkerMsaaCaret(Top, Read))
	return _UPC_Box(Result) . Asked
}

_UPC_MsaaCaret() {
	Shown := {Hidden: false, Place: {X: 5, Y: 6, W: 1, H: 18}}
	Hidden := {Hidden: true, Place: {X: 7, Y: 6, W: 1, H: 18}}
	Nowhere := {Hidden: false, Place: {X: 0, Y: 0, W: 0, H: 0}}
	AssertEqual("5,6,1,18 / 71 caret", _UPC_Msaa(Map("71 caret", Shown)), "the focused control's caret first")
	for Name, First in Map("hidden", Hidden, "nowhere", Nowhere, "absent", 0)
		AssertEqual("5,6,1,18 / 71 caret / 70 caret", _UPC_Msaa(Map("71 caret", First, "70 caret", Shown)), Name)
	AssertEqual("5,6,1,18 / 71 caret / 70 caret", _UPC_Msaa(Map("70 caret", Shown)), "a refusal is followed by the window's")
	AssertEqual("0 / 71 caret / 70 caret", _UPC_Msaa(Map("71 caret", Hidden, "70 caret", Nowhere)), "a caret left behind places nothing")
	AssertEqual("0 / 70 caret", _UPC_Msaa(Map(), , 70), "the window itself is asked once")
	AssertEqual("0 / 70 caret", _UPC_Msaa(Map(), , 0))
	AssertEqual("0 / 70 caret", _UPC_Msaa(Map(), "", 0), "a window without a class is asked all the same")
}
Test("UIA probe: the caret of the focused control, then of its window, never a hidden one", _UPC_MsaaCaret)

_UPC_Chromium() {
	Top := A_TickCount
	Caret := {Hidden: false, Place: {X: 5, Y: 6, W: 1, H: 18}}
	AssertEqual("5,6,1,18 / " . Top . " caret", _UPC_Msaa(Map(Top . " caret", Caret), "My Chrome_Window", 0, Top))
	Objects := Map(Top . " caret", Caret, Top . " client", 31)
	AssertEqual("5,6,1,18 / " . Top . " client (8 31) / " . Top . " caret", _UPC_Msaa(Objects, "Chrome_WidgetWin_1", 0, Top),
		"a Chromium window is first told that an assistive tool reads it")
	AssertEqual("5,6,1,18 / " . Top . " caret", _UPC_Msaa(Objects, "Chrome_WidgetWin_1", 0, Top), "once")
	Top += 1
	AssertEqual("5,6,1,18 / " . Top . " client / " . Top . " caret",
		_UPC_Msaa(Map(Top . " caret", Caret), "Chrome_WidgetWin_1", 0, Top), "a window that refuses is still asked for its caret")
}
Test("UIA probe: Chromium's own caret is switched on once per window", _UPC_Chromium)

_UPC_Accessible(Hwnd) {
	Object := UIASW_WorkerAccessible(Hwnd, 0xFFFFFFFC)
	AssertTrue(Object is ComValue, "a real window has a client object")
	AssertEqual(true, UIASW_WorkerAccInvisible(Object), "this one was never shown")
	Place := UIASW_WorkerAccLocation(Object)
	AssertEqual("600,400", Place.W . "," . Place.H)
	Object := 0
	Refuse(Result, Pointer) => NativeCalls_With([["Oleacc\AccessibleObjectFromWindow",
		(Args*) => (%Args[8]% := Pointer, Result)]], () => UIASW_WorkerAccessible(Hwnd, 0xFFFFFFFC))
	AssertEqual(0, Refuse(0x80004005, 0))
	AssertEqual(0, Refuse(0, 0), "an accepted question without an object")
}
Test("UIA probe: a real window's accessible object is read", () => _UPC_WithWindow(_UPC_Accessible))

_UPC_ObjectState() {
	Ask(Kind, State) {
		Read(Slot, Accessible, Child, Out, Arguments*) {
			AssertEqual("14 31 3 0", Slot . " " . Accessible . " " . NumGet(Child, "UShort") . " " . NumGet(Child, 8, "Int"),
				"the object itself is asked, not one of its children")
			NumPut("UShort", Kind, Out, 0), NumPut("Int", State, Out, 8)
		}
		return UpdaterDoubles_With([[ComCall, (Slot, Accessible, FirstType, Child, SecondType, Out) => Read(Slot, Accessible, Child, Out)]],
			() => UIASW_WorkerAccInvisible(31))
	}
	AssertEqual(true, Ask(3, 0x8000))
	AssertEqual(true, Ask(3, 0x8004), "whatever else it is")
	AssertEqual(false, Ask(3, 0x4007) ? true : false)
	AssertEqual(false, Ask(0, 0x8000) ? true : false, "an answer that is no state")
}
Test("UIA probe: an object says whether it is hidden", _UPC_ObjectState)

_UPC_FocusedControl(Hwnd) {
	Thread := DllCall("GetCurrentThreadId", "UInt")
	Asked := []
	Focus(Answer) => NativeCalls_With([["User32\GetGUIThreadInfo", (Kind, Id, BufferKind, Info, *) => (
		Asked.Push(Id . " " . NumGet(Info, "UInt")), NumPut("Ptr", 55, "Ptr", 71, "Ptr", 56, Info, 8), Answer)]],
		() => UIASW_WorkerFocusHwnd(Hwnd))
	AssertEqual(71, Focus(1))
	AssertEqual(Thread . " " . (A_PtrSize == 8 ? 72 : 48), Asked[1], "the window's own thread is asked")
	AssertEqual(0, Focus(0), "Windows refuses")
	Hwnd := 0x7FFFFFF1
	AssertEqual(0, Focus(1), "a window that is gone")
	AssertEqual(2, Asked.Length, "is never replaced by the window in front")
}
Test("UIA probe: the focused control of a window's own thread", () => _UPC_WithWindow(_UPC_FocusedControl))





; ==============================
; ==============================
; ======= 4/ The address =======
; ==============================
; ==============================

; A browser window made of elements, each a map of its properties. An element
; whose value is an Error refuses to be read.
; @returns {String} What the worker answers, then what it asked the window for.
_UPC_Browser(Elements*) {
	Opened := ""
	Matches(Element, Condition) {
		for Part in StrSplit(Condition, "|") {
			Pair := StrSplit(Part, "=")
			if Element.Get(Integer(Pair[1]), "") . "" == Pair[2]
				return true
		}
		return false
	}
	Wrap(Element) {
		Read(Kind, Property) {
			if Element[Property] is Error
				throw Element[Property]
			return Element[Property]
		}
		return {GetPropertyValue: Read}
	}
	All(Condition) {
		Found := []
		for Element in Elements
			if Matches(Element, Condition)
				Found.Push(Wrap(Element))
		return Found
	}
	First(Condition) {
		Found := All(Condition)
		if !Found.Length
			throw TargetError("An element matching the condition was not found")
		return Found[1]
	}
	Open(Kind, Hwnd, Request := 0, Activate := 500) {
		Opened .= " " . Hwnd . (Activate ? "+" : "")
		return {FindFirst: (Root, Condition) => First(Condition), FindAll: (Root, Condition) => All(Condition)}
	}
	ScriptedUia.DefineProp("ElementFromHandle", {Call: Open})
	try
		return ScriptedUia_With(0, () => UIASW_WorkerBrowserAddress(70)) . Opened
	finally
		ScriptedUia.DeleteProp("ElementFromHandle")
}

_UPC_Address() {
	Bar(Text) => Map(30012, "OmniboxViewViews", 30045, Text)
	Page(Text) => Map(30003, 50030, 30045, Text)
	Other := Map(30012, "Button", 30045, "https://other.example/")
	AssertEqual("https://a.example/x 70", _UPC_Browser(Other, Bar("https://a.example/x")), "the bar shows it whole")
	AssertEqual("about:config 70", _UPC_Browser(Map(30011, "urlbar-input", 30045, "about:config")), "Firefox names its bar otherwise")
	AssertEqual("http://a.example/x?q 70 70+", _UPC_Browser(Bar("a.example/x"), Page(Error("gone")), Page(3),
		Page("https://dialog.example/"), Page("a.example/x"), Page("http://a.example/x?q"), Page("https://a.example/x")),
		"what the bar hides is read from the page that holds what it shows")
	AssertEqual(" 70 70+", _UPC_Browser(Bar("a.example/X"), Page("https://a.example/x")), "another page is not taken for it")
	AssertEqual(" 70 70+", _UPC_Browser(Bar("a.example/x")), "and no scheme is guessed")
	for Text in ["", 5]
		AssertEqual(" 70", _UPC_Browser(Bar(Text), Page("https://a.example/x")))
	AssertEqual(" 70", _UPC_Browser(Other), "a window without an address bar")
	AssertEqual("denied 70", _UPC_Browser(Bar(Error("(0x80070005) Access is denied."))))
	AssertEqual(" 70", _UPC_Browser(Bar(Error("(0x80004005) Unspecified error"))))
}
Test("UIA probe: a browser's address is whole or not given", _UPC_Address)

; The digits after a host name are a port: Chrome hides the scheme there too.
_UPC_Port() {
	Bar(Text) => Map(30012, "OmniboxViewViews", 30045, Text)
	Page(Text) => Map(30003, 50030, 30045, Text)
	AssertEqual("http://localhost:8080/x 70 70+", _UPC_Browser(Bar("localhost:8080/x"), Page("http://localhost:8080/x")))
	AssertEqual("https://a.example:8443/ 70 70+", _UPC_Browser(Bar("a.example:8443"), Page("https://a.example:8443/")))
	AssertEqual(" 70 70+", _UPC_Browser(Bar("localhost:8080/x")), "a host and its port are no whole address")
	AssertEqual("view-source:https://a.example/ 70", _UPC_Browser(Bar("view-source:https://a.example/")))
}
Test("UIA probe: a port is not taken for the end of a scheme", _UPC_Port)
