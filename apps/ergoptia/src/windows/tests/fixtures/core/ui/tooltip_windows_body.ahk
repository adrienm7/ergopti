; tests/fixtures/core/ui/tooltip_windows_body.ahk

; ==============================================================================
; MODULE: Tooltip Windows Over A Fake Windows
; DESCRIPTION:
; Shows, moves, rounds and redraws the two windows of a tooltip and draws its
; border, over stand-ins of the native calls, with each call refused or raising
; in turn. Argument: the report file.
; ==============================================================================

#Requires AutoHotkey v2.0
#SingleInstance Off
#NoTrayIcon
#Warn VarUnset, Off
#Include ..\stand_ins\fake_windows.ahk

HotPath_Now() => 0
HotPath_BreakdownBegin() => []
HotPath_BreakdownMark(Name, Start, Breakdown) => FakeWindows.Say(" <" . Name . ">")
HotPath_LogIfSlow(Name, Start, Text) => FakeWindows.Say(" slow<" . Name . "," . Text . ">")
GR_Hide(Hwnd) => FakeWindows.Say(" hide(" . Hwnd . ")")
LoggerError(Owner, Text, Values*) => FakeWindows.Say(" E<" . Text . ">")
#Include ..\..\..\..\core\ui\adapters\tooltip_renderer.ahk
#Include ..\..\..\..\core\ui\ui\tooltip\border_gdi_ownership.ahk
#Include ..\..\..\..\core\ui\ui\tooltip\helpers.ahk
_TOOLTIP_CORNER_RADIUS := 6, _TOOLTIP_BORDER_ALPHA := 0.25
; One pixel per unit, whatever the scale of this screen.
_TooltipDpiScale.DefineProp("Call", {call: (*) => 1})

class DrawingCalls {
	static Pixels := 0
	static SetWindowPos(Items, Refused) => !Refused
	static UpdateWindow(Items, Refused) => !Refused
	static ShowWindow(Items, Refused) => !Refused
	static IsWindow(Items, Refused) => !Refused
	static IsWindowVisible(Items, Refused) => FakeWindows.Answers.Get("visible", 0)
	static SendMessageW(Items, Refused) => 0
	static RedrawWindow(Items, Refused) => !Refused
	static DwmSetWindowAttribute(Items, Refused) => (FakeWindows.Say("{" . NumGet(Items[3], "UInt") . "}"), 0)
	static GetDC(Items, Refused) => Refused ? 0 : FakeWindows.Give()
	static ReleaseDC(Items, Refused) => Refused ? 0 : (FakeWindows.Take(Items[2]), 1)
	static CreateCompatibleDC(Items, Refused) => Refused ? 0 : FakeWindows.Give()
	static DeleteDC(Items, Refused) => Refused ? 0 : (FakeWindows.Take(Items[1]), 1)
	static SelectObject(Items, Refused) => Refused ? 0 : 0x99
	static DeleteObject(Items, Refused) => Refused ? 0 : (FakeWindows.Take(Items[1]), 1)
	static PatBlt(Items, Refused) => !Refused
	static CreateRoundRectRgn(Items, Refused) => Refused ? 0 : FakeWindows.Give()
	; The window owns the region from here on.
	static SetWindowRgn(Items, Refused) => Refused ? 0 : (FakeWindows.Take(Items[2]), 1)
	static GetStockObject(Items, Refused) => Refused ? 0 : 0x88
	; Draws two pixels of the ring, at the first one and at the last one.
	static FrameRgn(Items, Refused) {
		NumPut("UInt", 0xFFFFFF, this.Pixels), NumPut("UInt", 0xFFFFFF, this.Pixels, this.Pixels.Size - 4)
		return !Refused
	}
	; BITMAPINFOHEADER, whose ten fields say the size, the depth and no compression.
	static CreateDIBSection(Items, Refused) {
		Info := Items[2], Text := ""
		for Field in [[0, "UInt"], [4, "Int"], [8, "Int"], [12, "UShort"], [14, "UShort"], [16, "UInt"], [20, "UInt"], [24, "Int"], [28, "Int"], [32, "UInt"], [36, "UInt"]]
			Text .= NumGet(Info, Field[1], Field[2]) . " "
		FakeWindows.Say("{" . Trim(Text) . "}")
		if Refused
			return 0
		Address := Items[4], this.Pixels := Buffer(NumGet(Info, 4, "Int") * -NumGet(Info, 8, "Int") * 4, 0), %Address% := this.Pixels.Ptr
		return FakeWindows.Give()
	}
	static UpdateLayeredWindow(Items, Refused) {
		Pair(Room) => NumGet(Room, 0, "Int") . "," . NumGet(Room, 4, "Int")
		FakeWindows.Say("{at " . Pair(Items[3]) . " size " . Pair(Items[4]) . " from " . Pair(Items[6]) . Format(" blend {:X}", NumGet(Items[8], "UInt")) . Format(" ring {:X}..{:X}", NumGet(this.Pixels, "UInt"), NumGet(this.Pixels, this.Pixels.Size - 4, "UInt")) . "}")
		return !Refused
	}
}
FakeWindowsLearn(DrawingCalls)
FakeWindowsCalls.DefineProp("Pixels", {value: 0})

; A window that only tells what it was asked.
class Pane {
	__New(Hwnd) => (this.Hwnd := Hwnd, this.Color := "", this.Texts := [])
	Show(Options) => FakeWindows.Say(" show(" . Options . ")")
	BackColor {
		get => this.Color
		set => (FakeWindows.Say(" color(" . Value . ")"), this.Color := Value)
	}
	Destroy() => FakeWindows.Say(" destroy(" . this.Hwnd . ")")
}
class Label {
	__New(Text) => this.Said := Text
	Text {
		get => this.Said
		set => (FakeWindows.Say(" text(" . Value . ")"), this.Said := Value)
	}
	Move(X, Y, W, H) => FakeWindows.Say(" place(" . X . "," . Y . "," . W . "," . H . ")")
}
Row(W := 20, H := 10) => {Gui: Pane(71), W: W, H: H, IsSep: false}
Reveal(Border := {Hwnd: 72}, Rows := 1) => (_TooltipRevealPreparedSurfaces({Rows: Rows ? [Row()] : [], Border: Border}), "shown")
FakeWindowsTellEach("reveal", () => Reveal())
FakeWindows.Reset(), FakeWindowsTell("reveal without a border", () => Reveal(0)), FakeWindows.Reset(), FakeWindowsTell("reveal of a border alone", () => Reveal(, 0))
FakeWindowsTellEach("hide", () => (_TooltipHideSurfaceObjects({Border: {Hwnd: 72}, Rows: [Row(), Row()]}), "hidden"))
Prepared(R) => (_TooltipPrepareContent(R), (R.HasOwnProp("ContentPrepared") ? R.ContentPrepared : "no") . (R.HasOwnProp("CornersApplied") ? R.CornersApplied : "no"))
FakeWindowsTellEach("prepare", () => Prepared(Row()))
FakeWindows.Reset(), FakeWindowsTell("prepare twice", () => (R := Row(), Prepared(R), FakeWindows.Reset(), Prepared(R))), FakeWindows.Reset(), FakeWindowsTell("prepare an empty one", () => Prepared(Row(0, 10))), FakeWindows.Reset(), FakeWindowsTell("prepare a flat one", () => Prepared(Row(10, 0)))
FakeWindows.Reset(), FakeWindowsTell("prepare no row", () => _TooltipPrepareContent(0)), FakeWindows.Reset(), FakeWindowsTell("round no row", () => (_TooltipApplyStackedCorners(0), "none"))
FakeWindowsTellEach("position", () => _TooltipPositionPreparedContent(Row(), 5, 6), , "^(Dwm|Create|SetWindowRgn|Delete)")

Border(W := 4, H := 3, Target := 0) {
	global _TooltipBorderPool := Map(), _TooltipBorderPoolOrder := [], _TooltipBorderGdiCleanupDebt := 0, _TooltipRegionCleanupDebt := [], Made := ""
	try Found := _TooltipBuildBorder(50, 60, W, H, Target)
	catch as Err
		Found := 0, Failure := Err
	if Found is Gui
		Made := Found._TooltipPoolKey, Found.Destroy()
	Debt := (_TooltipBorderGdiCleanupDebt is Map ? " debt" : "") . (_TooltipRegionCleanupDebt.Length ? " region debt" : "") . (_TooltipBorderGdiBusy ? " busy" : "")
	if IsSet(Failure)
		return "raised " . RegExReplace(Failure.Message, "\(5\)[^;]*$", "(5)") . Debt
	return (Found is Gui ? "border " . Made : IsObject(Found) ? (Found == Target ? "target " . Target._TooltipPoolKey : "pooled") : "none<" . Found . ">") . Debt
}
Old(Key := "9x9:6:64") => {Hwnd: 72, _TooltipPoolKey: Key, Destroy: (*) => 0}
; A new border is a real window, whose number is of this run alone.
Unnamed(Text) => RegExReplace(Text, "(DwmSetWindowAttribute|UpdateLayeredWindow)\(p[^,]+", "$1(pborder")
class Drawn {
	static Tell(Label, Work, Refused := "", Raised := "", From := "") {
		FakeWindows.Reset(Refused, Raised), Answer := Work(), Held := ""
		for , Name in FakeWindows.Handles
			Held .= " " . Name
		Trace := SubStr(FakeWindows.Trace, FakeWindows.Mark || 1)
		FileAppend(Label . ": " . Answer . (Held == "" ? "" : " held" . Held) . (FakeWindows.Faults == "" ? "" : " fault" . FakeWindows.Faults) . " |" . (InStr(Label, "target") ? Trace : Unnamed(Trace)) . "`n", A_Args[1], "UTF-8-RAW")
	}
	static Each(Label, Work) {
		this.Tell(Label, Work), Steps := FakeWindows.Order
		for Step in Steps
			this.Tell(Label . " refused " . Step, Work, Step)
		for Step in Steps
			this.Tell(Label . " raised " . Step, Work, , Step)
	}
}
Drawn.Each("border", () => Border()), Drawn.Each("border of a target", () => Border(, , Old()))
Drawn.Tell("target only moved", () => Border(, , Old("4x3:3:64"))), Drawn.Tell("target not moved", () => Border(, , Old("4x3:3:64")), "SetWindowPos1")
Drawn.Tell("border of nothing", () => Border(0, 3)), Drawn.Tell("border without height", () => Border(4, 0)), Drawn.Tell("border of one pixel", () => Border(1, 1))
_TooltipBorderGdiBusy := true, Drawn.Tell("border while another is drawn", () => Border()), Drawn.Tell("target while another is drawn", () => Border(, , Old())), _TooltipBorderGdiBusy := false

; A visible tooltip drawn again for another preview: only what changed is drawn.
Redrawn(Visible, W := 20, H := 10, Color := "101010", Text := "new", Key := "20x10:6:64", Controls := 1) {
	FakeWindows.Answers["visible"] := Visible
	Shown := Row(), Shown.Gui.Color := "101010", Shown.BackColor := "101010", Shown.Controls := [Label("old")], Frame := Old(Key), Placed := []
	loop Controls
		Placed.Push({X: 1, Y: 2, W: 3, H: 4, Text: Text})
	Again := {Gui: Shown.Gui, Controls: Shown.Controls, ReuseFrom: {Rows: [Shown]}, Plan: {W: W, H: H, BackColor: Color, Controls: Placed}}
	return _TooltipApplyPlanInPlace(Again, Frame, 5, 6) . " " . Frame._TooltipPoolKey
}
FakeWindowsTellEach("redrawn hidden", () => Redrawn(0), , "^(Get|Create|Release|Select|Delete|PatBlt|FrameRgn|Update)")
FakeWindowsTellEach("redrawn smaller", () => Redrawn(1, 12), , "^(IsWindowVisible|SendMessageW|RedrawWindow|GetDC|GetStock|CreateCompatibleDC|CreateDIBSection|Release|Select|Delete|PatBlt|FrameRgn|Update|CreateRoundRectRgn2)")
FakeWindowsTellEach("only moved", () => Redrawn(1, , , , "old")), FakeWindowsTellEach("redrawn with another text", () => Redrawn(1), , "^(IsWindowVisible|SendMessageW|RedrawWindow)")
for Name, Work in Map("lower", () => Redrawn(1, , 8, , "old"), "in another colour", () => Redrawn(1, , , "202020", "old"), "with a border of another size", () => Redrawn(1, , , , "old", "9x9:6:64"))
	FakeWindows.Reset(, , Map("visible", 1)), FakeWindowsTell("redrawn " . Name, Work)
FakeWindows.Reset(), FakeWindowsTell("redrawn over other controls", () => Redrawn(1, , , , , , 2))

; Hidden borders wait for the next tooltip of their size, eight at most.
Pool(Keys*) {
	global _TooltipBorderPool := Map(), _TooltipBorderPoolOrder := []
	TooltipBorderPoolStats.pooled := 0, Text := ""
	for Key in Keys
		Text .= _TooltipRecycleBorder(Pooled(A_Index, Key))
	return Text
}
Pooled(Hwnd, Key) => (Kept := Pane(Hwnd), Kept._TooltipPoolKey := Key, Kept)
Left() {
	Text := " left"
	for Key, Bucket in _TooltipBorderPool
		for Border in Bucket
			Text .= " " . Key . "#" . Border.Hwnd
	return Text . " order " . _TooltipBorderPoolOrder.Length . " count " . TooltipBorderPoolStats.pooled
}
Taken(Key) => (Found := _TooltipTakePooledBorder(Key, 5, 6), (IsObject(Found) ? "took " . Found.Hwnd : "none") . Left())
for Refused in ["", "IsWindow1", "SetWindowPos1", "IsWindow1 IsWindow2"]
	FakeWindows.Reset(Refused), FakeWindowsTell("taken but " . Refused, () => (Pool("a", "b", "a"), Taken("a")))
FakeWindows.Reset(), FakeWindowsTell("taken of another size", () => (Pool("a"), Taken("b"))), FakeWindows.Reset(), FakeWindowsTell("taken last", () => (Pool("a"), Taken("a")))
FakeWindows.Reset(), FakeWindowsTell("nine kept", () => Pool("a", "b", "c", "d", "e", "f", "g", "h", "i") . Left()), FakeWindows.Reset(), FakeWindowsTell("kept without a size", () => Pool("") . Left())
FakeWindows.Reset(), FakeWindowsTell("nothing kept", () => _TooltipRecycleBorder(0)), TOOLTIP_BORDER_POOL_MAX := 0, FakeWindows.Reset(), FakeWindowsTell("no room", () => Pool("a") . Left())
FakeWindows.Reset(), FakeWindowsTell("forgotten", () => _TooltipBorderPoolForgetOrder(Pane(1)) . _TooltipBorderPoolRemoveObject(Pane(1)) . _TooltipBorderPoolRemoveObject(Pooled(1, "z")) . _TooltipDestroyBorder(0))
FileAppend("drawn: " . TooltipBorderPoolStats.created . " again: " . TooltipBorderPoolStats.reused . " destroyed: " . TooltipBorderPoolStats.destroyed . "`n", A_Args[1], "UTF-8-RAW")
ExitApp(0)
