; tests/fixtures/platform_child_region_select.ahk

; ==============================================================================
; MODULE: Screen Region Selection Fixture
; DESCRIPTION:
; Loads platform/system/vision/region_select.ahk over a scripted pointer and
; recorders for the timers, the messages and the windows' showing, so no
; overlay appears.
; ==============================================================================

#Include %A_LineFile%\..\platform_child_common.ahk
#Include %A_LineFile%\..\..\..\platform\system\vision\region_select.ahk

global State := Map("x", 0, "y", 0, "button", true)
global Handlers := Map(), Events := Map(), Timers := Map()

_Name(Window) {
	if Window.BackColor = "000000"
		return "overlay"
	return Window.BackColor = "3A7BD5" ? "frame" : "other " . Window.BackColor
}
Gui.Prototype.DefineProp("Show", {Call: (This, Options) => Out("show " . _Name(This) . " " . Options)})
Gui.Prototype.DefineProp("Destroy", {Call: (This) => Out("destroy " . _Name(This))})
Gui.Prototype.DefineProp("OnEvent", {Call: _OnEvent})
_OnEvent(This, Event, Callback) {
	global Events
	Events[Event] := Callback
}
CoordMode(Target, Relative) => Out("coords " . Target . " " . Relative)
SysGet(Index) => Index * 10
MouseGetPos(&X, &Y) {
	X := State["x"], Y := State["y"]
}
GetKeyState(Key, Mode) {
	Out("key " . Key . " " . Mode)
	return State["button"]
}
SetTimer(Callback, Period) {
	global Timers
	Name := Callback == _RegionSelectTrack ? "track" : "timeout"
	Timers[Name] := Callback
	Out("timer " . Name . " " . Period)
}
OnMessage(Msg, Handler, Count := 1) {
	global Handlers
	Handlers[Msg] := Handler
	Out(Format("listen 0x{:X} {}", Msg, Count))
}
TimingsGet(Section, Key) => Section != "screen_vision" ? 0
	: Key == "region_select_timeout_ms" ? 5000 : Key == "region_select_track_ms" ? 16 : 0
WinSetTransparent(Level, Window) => Out("alpha " . _Name(Window) . " " . Level)
; Windows may hand over an Escape while the overlay comes to the front.
global WhileActivating := 0
WinActivate(Window) {
	Out("activate " . _Name(Window))
	if IsObject(WhileActivating)
		WhileActivating.Call()
}

Answer(Rect, Reason) {
	if IsObject(Rect)
		Out("answer " . Rect.Count . " " . Rect["x"] . " " . Rect["y"] . " " . Rect["width"] . " " . Rect["height"]
			. " <" . Reason . ">")
	else
		Out("answer " . Rect . " <" . Reason . ">")
}
Send(Msg, Hwnd) {
	global Handlers
	Result := Handlers[Msg].Call(0, 0, Msg, Hwnd)
	Out("returned <" . Result . ">")
}
Overlay() => RegionSelectOwner.overlay.Hwnd
Open() {
	Out(RegionSelect(Answer))
}
; A drag from one point to another, released there.
Drag(FromX, FromY, ToX, ToY) {
	global State
	Open()
	State["x"] := FromX, State["y"] := FromY
	Send(0x201, Overlay())
	State["x"] := ToX, State["y"] := ToY, State["button"] := false
	Out("release")
	_RegionSelectTrack()
	State["button"] := true
}

; What the owner holds when no selection is open.
Held() {
	Out("held " . RegionSelectOwner.overlay . RegionSelectOwner.frame . RegionSelectOwner.callback
		. RegionSelectOwner.start . RegionSelectOwner.timer)
}

Opening() {
	Held()
	Open()
	Out("start " . RegionSelectOwner.start)
	Open()
	Out(REGION_SELECT_MIN_PX())
	Styles("overlay", RegionSelectOwner.overlay)
	Styles("frame", RegionSelectOwner.frame)
	Out("owned " . (DllCall("GetWindow", "Ptr", RegionSelectOwner.frame.Hwnd, "UInt", 4, "Ptr") == Overlay()))
}
; Topmost, no taskbar button, click-through and no caption.
Styles(Name, Window) {
	Ex := DllCall("GetWindowLongW", "Ptr", Window.Hwnd, "Int", -20, "Int")
	Style := DllCall("GetWindowLongW", "Ptr", Window.Hwnd, "Int", -16, "Int")
	Out(Name . " top " . !!(Ex & 0x8) . " tool " . !!(Ex & 0x80) . " through " . !!(Ex & 0x20)
		. " caption " . ((Style & 0xC00000) == 0xC00000) . " " . _Name(Window))
}
Messages() {
	global State
	Open()
	Send(0x201, 1)
	Send(0x204, 1)
	State["x"] := 30, State["y"] := 40
	Send(0x201, Overlay())
	Out("start " . RegionSelectOwner.start[1] . " " . RegionSelectOwner.start[2])
	Send(0x204, Overlay())
	Held()
	Send(0x201, 0)
	Send(0x204, 0)
	_RegionSelectEnd(0, "late")
}
Tracking() {
	global State
	_RegionSelectTrack()
	Open()
	_RegionSelectTrack()
	State["x"] := 100, State["y"] := 200
	Send(0x201, Overlay())
	State["x"] := 110, State["y"] := 190
	_RegionSelectTrack()
	State["x"] := 100, State["y"] := 200
	_RegionSelectTrack()
	State["button"] := false, State["x"] := 80, State["y"] := 230
	_RegionSelectTrack()
	_RegionSelectTrack()
}
Sizes() {
	Drag(10, 10, 14, 14)
	Drag(10, 10, 13, 14)
	Drag(10, 10, 14, 13)
}
; Escape while the overlay opens: what the canceled selection leaves behind.
DismissedWhileOpening() {
	global WhileActivating
	WhileActivating := () => Events["Escape"].Call()
	Open()
	WhileActivating := 0
	Held()
}
Dismissals() {
	global Timers, Events
	Open()
	Timers["timeout"].Call()
	Open()
	Events["Escape"].Call()
	Open()
	Events["Close"].Call()
}

ChildMain(Map("opening", Opening, "messages", Messages, "tracking", Tracking, "sizes", Sizes,
	"dismissals", Dismissals, "early", DismissedWhileOpening))
