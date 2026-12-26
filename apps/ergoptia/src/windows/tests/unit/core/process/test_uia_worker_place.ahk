; tests/unit/core/process/test_uia_worker_place.ahk

; ==============================================================================
; MODULE: UIA Worker Place Tests
; DESCRIPTION:
; The edges of the caret's place: windows one pixel wide, characters drawn over
; two lines, accessible objects that answer nothing. A tooltip then stays by the
; field rather than follow a place nobody gave.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include %A_LineFile%\..\..\..\..\support\core\native_calls.ahk
#Include %A_LineFile%\..\..\..\..\support\core\uia_element.ahk
#Include %A_LineFile%\..\test_uia_probe_caret.ahk
#Include %A_LineFile%\..\test_uia_probe_follow.ahk

; The start of the identifier of IAccessible, and its last eight bytes.
global UWP_ACCESSIBLE_ID := "618736E0 11CF3C3D AA000C81 719B3800"

; Gives a window its place at 100,100 and this size.
_UWP_Size(Hwnd, Width, Height) {
	WinMove(100, 100, Width, Height, "ahk_id " . Hwnd)
	WinGetPos(, , &ActualWidth, &ActualHeight, "ahk_id " . Hwnd)
	AssertEqual(Width . "x" . Height, ActualWidth . "x" . ActualHeight, "the window has the size the case needs")
}





; ==============================
; ==============================
; ======= 1/ The cascade =======
; ==============================
; ==============================

_UWP_Narrow(Hwnd) {
	Source(Width, Height, Rect) {
		_UWP_Size(Hwnd, Width, Height)
		return StrSplit(UIASW_WorkerCaretBounds(ScriptedUiaField(), Hwnd, "", (*) => Rect), "`n")[5]
	}
	AssertEqual("element", Source(1, 50, {X: 9000, Y: 110, W: 0, H: 18}), "a window one pixel wide still bounds its caret")
	AssertEqual("element", Source(50, 1, {X: 9000, Y: 100, W: 0, H: 1}), "as does one a pixel high")
	AssertEqual("element", Source(50, 1, {X: 110, Y: 92, W: 0, H: 18}), "whose caret is no higher")
	AssertEqual("msaa_caret", Source(50, 1, {X: 110, Y: 100, W: 0, H: 1}))
}
Test("UIA worker: a caret stays in the smallest window", () => _UPC_WithWindow(_UWP_Narrow))

_UWP_Spent() {
	global UIASW_CARET_LAYER_BUDGET_MS
	Saved := UIASW_CARET_LAYER_BUDGET_MS, Asked := 0
	try {
		UIASW_CARET_LAYER_BUDGET_MS := 0
		; Several times: a clock that ticks meanwhile would hide a source asked too late.
		Loop 20
			AssertContains(UIASW_WorkerCaretBounds(ScriptedUiaField(), 0, "", (*) => (Asked += 1, 0)), "element")
	} finally
		UIASW_CARET_LAYER_BUDGET_MS := Saved
	AssertEqual(0, Asked, "the budget is spent as soon as it is reached")
}
Test("UIA worker: no source is asked once the time is spent", _UWP_Spent)

_UWP_Caller() {
	try
		UIASW_WorkerCaretFrom("cursor", ScriptedUiaField(), 0)
	catch ValueError as Refusal {
		SplitPath(Refusal.File, &Name)
		AssertEqual("test_uia_worker_place.ahk UIASW_WorkerCaretFrom", Name . " " . Refusal.What, "the error points at the caller")
		return
	}
	throw Error("nothing was refused")
}
Test("UIA worker: an unknown caret source points at its caller", _UWP_Caller)





; =============================
; =============================
; ======= 2/ The ranges =======
; =============================
; =============================

; A range whose characters are each drawn in the boxes the field lists for them.
class _UWP_Range extends ScriptedUiaRange {
	Clone() => _UWP_Range(this.Field, this.First, this.Last)

	GetBoundingRectangles() {
		Boxes := []
		Loop this.Last - this.First
			Boxes.Push(this.Field.Drawn[this.First + A_Index]*)
		return Boxes
	}
}

; The caret before character Position + 1 of a text drawn as listed, with the
; names given by the caller: the library itself is not loaded.
_UWP_Caret(Field, Position, Drawn) {
	Field.Drawn := Drawn
	return _UPC_Box(UIASW_WorkerRangeCaret(_UWP_Range(Field, Position, Position), ScriptedUia))
}

_UWP_Wrapped() {
	; A character drawn at the end of a line and at the start of the next one.
	Split := [{x: 400, y: 300, w: 9, h: 18}, {x: 100, y: 320, w: 4, h: 18}]
	Next := [{x: 104, y: 320, w: 9, h: 18}]
	Field := ScriptedUiaField("ab")
	AssertEqual("104,320,0,18", _UWP_Caret(Field, 1, [Split, Next]), "after a wrapped character, where it ends")
	AssertEqual("1", _UPF_Joined(Field.Limits), "one character is enough to know a line break")
	AssertEqual("400,300,0,18", _UWP_Caret(Field, 0, [Split, Next]), "before it, where it starts")
	AssertEqual(0, _UWP_Caret(ScriptedUiaField("`nb"), 0, [[], Next]), "an empty line is not the line below")
}
Test("UIA worker: the caret beside a character drawn over two lines", _UWP_Wrapped)

_UWP_Around() {
	Field := ScriptedUiaField("abcdefgh", 4)
	AssertEqual("caret`n1`n1`n3`nbcdefg", UIASW_WorkerCaretText(Field, 3, ScriptedUia), "the names the caller gives are used")
	; UI Automation gives a whole text for -1 and refuses every other negative length.
	AssertEqual("1|-1|-1", _UPF_Joined(Field.Limits))
}
Test("UIA worker: both sides of the caret are read whole", _UWP_Around)





; ==============================
; ==============================
; ======= 3/ The objects =======
; ==============================
; ==============================

_UWP_Activation() {
	Asked := []
	Ask(Slot, Client, Kind, Children) => Asked.Push(Slot . " " . Client . " " . Kind . " " . %Children%)
	; A window no other test has shown to the worker.
	Top := 0x50000000 + A_TickCount
	UpdaterDoubles_With([[UIASW_WorkerFocusHwnd, (*) => 0], [WinGetClass, (*) => "Chrome_WidgetWin_1"], [ComCall, Ask]],
		() => UIASW_WorkerMsaaCaret(Top, (Hwnd, ObjectId) => ObjectId == 0xFFFFFFFC ? 31 : 0))
	AssertEqual("8 31 Int* 0", _UPF_Joined(Asked), "its children are counted, as an assistive tool does")
}
Test("UIA worker: Chromium's page is woken by counting its children", _UWP_Activation)

_UWP_NoFocus() {
	Asked := ""
	Tell(Arguments*) {
		Info := Arguments[4]
		Asked := Arguments[1] . " " . Arguments[3] . " " . Arguments[5] . " " . (Info.Size == NumGet(Info, "UInt"))
		return 1
	}
	AssertEqual(0, NativeCalls_With([["User32\GetGUIThreadInfo", Tell]], () => UIASW_WorkerFocusHwnd(A_ScriptHwnd)),
		"a focus Windows did not write is no focus")
	AssertEqual("UInt Ptr Int 1", Asked)
}
Test("UIA worker: a thread without a focused control has none", _UWP_NoFocus)

_UWP_Identifier() {
	Read := 0, Asked := ""
	Parse(Arguments*) => (Read += 1, NativeCalls_Real("Ole32\CLSIDFromString", Arguments*))
	Tell(Arguments*) {
		Id := Arguments[6]
		Asked := Format("{} {:08X} {:08X} {:08X} {:08X} {}", Id.Size, NumGet(Id, 0, "UInt"), NumGet(Id, 4, "UInt"),
			NumGet(Id, 8, "UInt"), NumGet(Id, 12, "UInt"), %Arguments[8]%)
		return 0
	}
	Ask() => NativeCalls_With([["Ole32\CLSIDFromString", Parse], ["Oleacc\AccessibleObjectFromWindow", Tell]],
		() => UIASW_WorkerAccessible(900, 0xFFFFFFF8))
	AssertEqual(0, Ask(), "an object Windows did not give is none")
	AssertEqual("16 " . UWP_ACCESSIBLE_ID . " 0", Asked)
	Read := 0
	AssertEqual(0, Ask())
	AssertEqual(0, Read, "its identifier is read once for the worker's life")
}
Test("UIA worker: an accessible object is asked by its own identifier", _UWP_Identifier)

_UWP_Silent() {
	; Each value Windows is given to fill is 24 bytes long and empty.
	Empty(Value) => Value.Size . " " . NumGet(Value, 0, "Int64") . " " . NumGet(Value, 8, "Int64") . " " . NumGet(Value, 16, "Int64")
	Asked := ""
	State(Slot, Accessible, ChildKind, Child, StateKind, Out) => Asked := ChildKind . " " . Child.Size . " " . StateKind . " " . Empty(Out)
	AssertEqual(false, UpdaterDoubles_With([[ComCall, State]], () => UIASW_WorkerAccInvisible(31)), "an object that says nothing is not hidden")
	AssertEqual("Ptr 24 Ptr 24 0 0 0", Asked)
	Place(Slot, Accessible, LeftKind, Left, TopKind, Top, WidthKind, Width, HeightKind, Height, ChildKind, Child) =>
		Asked := ChildKind . " " . Child.Size
	AssertEqual("0,0,0,0", _UPC_Box(UpdaterDoubles_With([[ComCall, Place]], () => UIASW_WorkerAccLocation(31))),
		"an object without a place is nowhere")
	AssertEqual("Ptr 24", Asked)
}
Test("UIA worker: an object that answers nothing has no state and no place", _UWP_Silent)
