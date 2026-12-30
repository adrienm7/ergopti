; tests/fixtures/core/ui/small_windows_body.ahk

; ==============================================================================
; MODULE: Small Windows
; DESCRIPTION:
; Draws a picture window, shows a notice, asks a choice, goes to the next window
; and looks a font up, over stand-ins of Windows. Each call is refused or raises
; in turn. Argument: the report file.
; ==============================================================================

#Requires AutoHotkey v2.0
#SingleInstance Off
#NoTrayIcon
#Warn VarUnset, Off
#Include ..\stand_ins\references.ahk
#Include ..\stand_ins\stories.ahk

global Screens := [[0, 0, 800, 600], [800, 100, 1801, 701]], Timers := [], Real := Gui("", "real")
global UI_BG_HEX := "BG", UI_TEXT_HEX := "TEXT", UI_FONT_NAME := "Font", UI_FONT_SIZE_MAIN := 10, UI_PAD_X := 6, UI_PAD_Y := 4, UI_CORNER_RADIUS := 8, UI_SCREEN_MARGIN := 5
LoggerDebug(Owner, Text, Values*) => Story.Say("D<" . Format(Text, Values*) . ">")
SetTimer(Fn, Period := "") => (Timers.Push(Fn), Story.Ask("timer", 1, Period))
A11ySystem_ScreenReaderOn() => Story.Ask("reader", 1)
A11ySystem_Announce(Hwnd, Text) => Story.Say("announce(" . Hwnd . "," . Text . ")")
MonitorGetCount() => Screens.Length
MonitorGetPrimary() => 2
MonitorGet(Index, &L, &T, &R, &B) => (L := Screens[Index][1], T := Screens[Index][2], R := Screens[Index][3], B := Screens[Index][4])
MonitorGetWorkArea(Index, &L, &T, &R, &B) => (Story.Say("room " . Index), L := Screens[Index][1] + 1, T := Screens[Index][2] + 2, R := Screens[Index][3] - 3, B := Screens[Index][4] - 40)
; The windows of the machine: place, title, class.
class Desk {
	static Windows := Map(), Order := [], Front := 0
}
WinExist(Title) => Title == "A" ? Desk.Front : Desk.Windows.Has(Integer(StrReplace(Title, "ahk_id ")))
WinGetList() => Desk.Order
WinGetPos(&X?, &Y?, &W?, &H?, Title := "") {
	Found := Story.Ask("place", Title is Window ? [0, 0, 300, 61] : Desk.Windows[Integer(StrReplace(Title, "ahk_id "))], Title is Window ? "mine" : Title)
	if Found is Array
		X := Found[1], Y := Found[2], W := Found[3], H := Found[4]
}
WinGetTitle(Id) => Story.Ask("title", Desk.Windows[Id].Length > 4 ? Desk.Windows[Id][5] : "Title", Id)
WinGetClass(Id) => Story.Ask("class", Desk.Windows[Id].Length > 5 ? Desk.Windows[Id][6] : "Class", Id)
WinActivate(Id) => Story.Ask("activate", 1, Id)
WinSetRegion(Shape, Window) => Story.Ask("region", 1, Shape)
WMPresentWindow(Window) => Story.Ask("present", 1)
WindowTitle(Text) => "[" . Text . "]"
Gui_SetFont(Window, Style) => Story.Ask("font", 1, Style)
MouseGetPos(&X, &Y) => (Story.Say("mouse in " . A_CoordModeMouse), X := Pointer.X, Y := Pointer.Y)
class Pointer {
	static X := 0, Y := 0
}
class Window {
	__New(Options, Title) => (this.DefineProp("Hwnd", {value: "g"}), Story.Ask("new", 1, Options . "," . Title))
	__Set(Name, Params, Value) => Story.Say(Name . "=" . Value)
	SetFont(Style, Name) => Story.Ask("style", 1, Style . "," . Name)
	Add(Kind, Options, Text) => Story.Ask("add", 1, Kind . "," . Options . "," . Text)
	AddText(Options, Text) => Story.Ask("text", 1, Options . "," . Text)
	AddButton(Options, Text) => (Story.Ask("button", 1, Options . "," . Text), Pressed(Text))
	OnEvent(Name, Fn) => (Pressed.Doors[Name] := Fn, Story.Say("on " . Name))
	Show(Options := "") => Story.Ask("show", 1, Options)
	Destroy() => Story.Ask("destroy", 1)
}
class Pressed {
	static Doors := Map()
	__New(Name) => (this.Name := Name)
	OnEvent(Name, Fn) => (Pressed.Doors[this.Name] := Fn, Story.Say("on " . Name . " of " . this.Name))
}
Gui.DefineProp("Call", {call: (Self, Options := "", Title := "") => Window(Options, Title)})

; The calls of Windows, with what they write.
class Picture {
	static Width := 5, Height := 7, Fonts := 0, Stock := "Stock"
}
DllCall(Name, Parts*) {
	DllCallRefuseUnsetReferences(Parts)
	static Handled := Map("CreateWindowEx", "w", "GetDC", "screen", "CreateCompatibleDC", "memory", "CreateDIBSection", "picture", "SelectObject", "old", "GetStockObject", "stock", "GetObjectW", 92)
	Name := RegExReplace(Name, ".*\\"), Given := ""
	for Part in Parts
		Given .= (A_Index > 1 ? "," : "") . (Part is VarRef ? "&" : Part is Buffer ? Bytes(Part) : Part)
	Answer := Story.Ask(Name, Handled.Get(Name, 1), Name == "EnumFontFamiliesExW" ? Given := "families" : Given)
	switch Name {
		case "GetClientRect": NumPut("Int", 0, "Int", 0, "Int", Picture.Width, "Int", Picture.Height, Parts[4])
		case "GetWindowRect": NumPut("Int", 30, "Int", 40, "Int", 90, "Int", 91, Parts[4])
		case "GetObjectW": StrPut(Picture.Stock, Parts[6].Ptr + 28, 32, "UTF-16")
		case "EnumFontFamiliesExW":
			Story.Say("asked(" . Bytes(Parts[4]) . "," . Parts[8] . "," . Parts[10] . ")")
			Loop Picture.Fonts
				Story.Say("family " . NativeCall(Parts[6]))
	}
	return Answer
}
; The buffer in full, its zeros counted.
Bytes(Kept) {
	Text := "", Zeros := 0
	Loop Kept.Size {
		Byte := NumGet(Kept, A_Index - 1, "UChar")
		if Byte
			Text .= (Zeros ? "0x" . Zeros . " " : "") . Byte . " ", Zeros := 0
		else
			Zeros += 1
	}
	return "<" . Text . (Zeros ? "0x" . Zeros : "") . ">"
}
NativeCall(Address) => Family.Answer.Call()
class Family {
	static Answer := 0
}
CallbackCreate(Fn, Options, Count) => (Family.Answer := Fn, Story.Ask("callback", "address", Options . "," . Count))
CallbackFree(Address) => Story.Say("free " . Address)
#Include ..\..\..\..\core\ui\adapters\graphics_renderer.ahk
#Include ..\..\..\..\core\ui\adapters\notice_banner.ahk
#Include ..\..\..\..\core\ui\adapters\font_family.ahk
#Include ..\..\..\..\core\ui\adapters\choice_question.ahk
#Include ..\..\..\..\core\ui\engine\window_utils.ahk

Shown(Value) => IsObject(Value) ? Type(Value) : Value == "" ? "-" : Value
Fresh() {
	global Timers := [], _GRBitmapCleanupDebt := []
	Picture.Width := 5, Picture.Height := 7, Picture.Fonts := 0, Picture.Stock := "Stock", Pressed.Doors := Map(), Desk.Windows := Map(), Desk.Order := [], Desk.Front := 0
}
Owed() => _GRBitmapCleanupDebt.Length ? " owes " . _GRBitmapCleanupDebt.Length : ""
Run(Label, Work, Said := 0, Every := false, Except := "^$", Kinds := [0, "raise"]) {
	Before() => (Fresh(), Shown(Work()) . Owed())
	Every ? Story.Each(Label, Before, Said, Except, Kinds) : Story.One(Label, Before, Said)
}

; A window for a picture.
Run("picture window", () => GR_CreateWindow(Map()), , true), Run("picture window placed", () => GR_CreateWindow(Map("x", 1, "y", 2, "w", 3, "h", 4, "clickThrough", true, "alwaysOnTop", true))), Run("picture window to click", () => GR_CreateWindow(Map("clickThrough", false))), Run("picture window below", () => GR_CreateWindow(Map("alwaysOnTop", false)))
for Name, Work in Map("destroy", GR_DestroyWindow, "show", GR_Show, "hide", GR_Hide)
	Run(Name, ((Call) => Shown(Call("w"))).Bind(Work), , true), Run(Name . " nothing", ((Call) => Shown(Call(0))).Bind(Work))
Draw(Given*) => (Story.Say("draw(" . Given[1] . "," . Given[2] . "," . Given[3] . ")"), 0)
Drawn(Fn := Draw) => GR_DrawBitmap("w", Fn)
Sized(W, H) => (Picture.Width := W, Picture.Height := H, Drawn())
Run("picture", Drawn, , true), Run("picture nobody draws", () => Drawn(0)), Run("picture of nothing", () => GR_DrawBitmap(0, Draw)), Run("picture that fails", () => Drawn((*) => Draw(1))), Run("picture without width", () => Sized(0, 7)), Run("picture without height", () => Sized(5, 0)), Run("picture of one point", () => Sized(1, 1)), Run("picture never held", Drawn, Map("SelectObject1", -1)), Run("picture never let go", Drawn, Map("SelectObject2", -1))
Owing(Work, Receipts*) {
	global _GRBitmapCleanupDebt := Receipts
	return Work()
}
Receipt(Name) => Map("screen_dc", 0, "memory_dc", "m" . Name, "bitmap", 0, "old_bitmap", 0, "bitmap_selected", false)
Run("picture after debts", () => Owing(Drawn, Receipt(1), Receipt(2))), Run("picture after a debt that stays", () => Owing(Drawn, Receipt(1), Receipt(2)), Map("DeleteDC1", 0)), Run("release nothing", () => _GRBitmapRelease(0)), Run("release an empty receipt", () => _GRBitmapRelease(Map()))

; A notice.
Notice := NoticeBanner()
Noticed(Rest*) {
	global Notice := NoticeBanner()
	Notice.Show(Rest*)
	return Notice.IsVisible() . " " . Notice.Text
}
Near(Where*) => (Desk.Windows[5] := Where, Noticed("hello", 5))
Run("notice", () => Noticed("hello"), , true), Run("notice of nothing", () => Noticed("")), Run("notice twice", () => (Noticed("hello"), Notice.Show("hello"), Notice.Text)), Run("notice changed", () => (Noticed("hello"), Notice.Show("other"), Notice.Text)), Run("notice closed", () => (Noticed("hello"), Notice.Close(), Notice.IsVisible() . Notice.Text)), Run("notice closed twice", () => (Noticed("hello"), Notice.Close(), Notice.Close(), Notice.IsVisible())), Run("notice that stays", () => (Noticed("hello"), Shown(Notice.Close())), Map("destroy1", Error("no"))), Run("notice told", () => (Noticed("hello"), (Timers[1].Call(), "told"))), Run("notice without a reader", () => Noticed("hello"), Map("reader1", 0)), Run("notice nobody made", () => NoticeBanner().IsVisible()), Run("notice for a window gone", () => Noticed("hello", 9))
for Name, Where in Map("the first screen", [100, 100, 101, 101], "the edge", [700, 100, 199, 101], "the next screen", [700, 100, 200, 101], "the end of the next screen", [1700, 650, 200, 101], "past the end", [1701, 650, 200, 101], "the bottom", [0, 599, 1, 1], "below", [0, 600, 1, 1], "above the next screen", [900, 0, 1, 1], "the corner", [0, 0, 1, 1])
	Run("notice near " . Name, Near.Bind(Where*))
Placed(Where*) => (At := NoticeBanner_Place(Where*), At.X . "," . At.Y)
Run("notice in the middle", () => Placed(100, 20, 0, 0, 500, 400, 7)), Run("notice too wide", () => Placed(600, 20, 10, 0, 500, 400, 7)), Run("notice too high", () => Placed(100, 397, 0, 0, 500, 400, 7)), Run("notice higher than the screen", () => Placed(100, 500, 0, 30, 500, 400, 7)), Run("notice as high as it may", () => Placed(100, 393, 0, 0, 500, 400, 7))

; A choice.
Chosen(Label) => Story.Ask("chosen", 1, Label)
Two(Owner := 0) => (ChoiceQuestion_Ask("Title", "Text", "Yes", "No", Chosen, Owner), "asked")
Press(Names*) {
	Two()
	for Name in Names
		Pressed.Doors[Name].Call()
	return "pressed"
}
Run("choice", Two, , true), Run("choice among", () => ChoiceQuestion_AskAmong("Title", "Text", ["a", "b", "c"], Chosen)), Run("choice among one", () => ChoiceQuestion_AskAmong("Title", "Text", ["a"], Chosen)), Run("choice among none", () => ChoiceQuestion_AskAmong("Title", "Text", "ab", Chosen)), Run("choice owned", () => Owned()), Run("choice owned by nothing", () => Two(5))
Owned() {
	Two(Real), Story.Trace := StrReplace(Story.Trace, Real.Hwnd, "REAL")
	return "asked"
}
for Name in ["Yes", "No", "Close", "Escape"]
	Run("choice, " . Name, Press.Bind(Name)), Run("choice, " . Name . " twice", Press.Bind(Name, Name))

; The next window.
Desks(Front, Windows*) {
	Desk.Front := Front
	for Row in Windows
		Desk.Windows[A_Index] := Row, Desk.Order.Push(A_Index)
}
At := [10, 10, 100, 100]
Cycle(Row, Rest*) => (Desks(1, [0, 0, 300, 300], Row, Rest*), Shown(AltTabAll()))
Here(X, Y, Rows*) => (Desks(9, Rows*), Pointer.X := X, Pointer.Y := Y, Shown(AltTabMonitor()))
Run("next window", () => Cycle([10, 10, 100, 100], [20, 20, 100, 100]), , true), Run("next window, front alone", () => (Desks(1, [0, 0, 300, 300]), _AltTabCycle(0, "me"))), Run("next window, one", () => (Desks(1, [0, 0, 300, 300], [0, 0, 300, 300]), _AltTabCycle(0, "me"))), Run("next window, none", () => _AltTabCycle(0, "me"))
for Name, Row in Map("too narrow", [10, 10, 99, 100], "too low", [10, 10, 100, 99], "untitled", [10, 10, 100, 100, ""], "dragged", [10, 10, 100, 100, "Drag"], "a copy", [10, 10, 100, 100, "T", "OperationStatusWindow"], "the taskbar", [10, 10, 100, 100, "T", "Shell_TrayWnd"], "the desk", [10, 10, 100, 100, "T", "Progman"], "the wallpaper", [10, 10, 100, 100, "T", "WorkerW"])
	Run("next window, " . Name, Cycle.Bind(Row)), Run("next window after " . Name, Cycle.Bind(Row, [20, 20, 100, 100]))
Run("next window here", () => Here(100, 100, [800, 100, 200, 200], [0, 0, 200, 200]), , true), Run("next window there", () => Here(900, 200, [0, 0, 200, 200], [700, 50, 200, 200], [699, 50, 200, 200])), Run("next window nowhere", () => Here(5000, 5000, [0, 0, 200, 200])), Run("next window at the edge", () => Here(799, 599, [699, 499, 200, 200], [698, 498, 200, 200])), Run("next window in the corner", () => Here(0, 0, [-100, -100, 201, 201], [-101, -101, 200, 200], [-100, -100, 200, 200]))
for Name, Where in Map("the corner", [0, 0], "the edge", [799, 599], "past the edge", [800, 99], "the next one", [800, 100], "the end", [1800, 700], "past the end", [1801, 700], "below", [1800, 701], "above", [10, -1], "left", [-1, 10])
	Run("screen of " . Name, GetMonitorFromPoint.Bind(Where*))

; A font.
Painted(Name := "Wanted", Families := 0, Stock := "Stock") => (Picture.Fonts := Families, Picture.Stock := Stock, FontFamily_Painted(Name))
Run("font", Painted, , true), Run("font there", () => Painted(, 1), , true), Run("font with a long name", () => Painted("abcdefghijklmnopqrstuvwxyz0123456789")), Run("font of 31 letters", () => Painted("abcdefghijklmnopqrstuvwxyz01234")), Run("font read badly", Painted, Map("GetObjectW1", 91)), Run("font by a long name", () => Painted(, , "abcdefghijklmnopqrstuvwxyz01234"))
ExitApp(0)
