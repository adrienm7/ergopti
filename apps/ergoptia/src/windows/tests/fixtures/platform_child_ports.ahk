; tests/fixtures/platform_child_ports.ahk

; ==============================================================================
; MODULE: Game Chat Ports And Session End Fixture
; DESCRIPTION:
; Loads game_chat_ports.ahk and session_end_watch.ahk over recorders standing
; for the Win32 and AutoHotkey boundary they call.
; ==============================================================================

#Include %A_LineFile%\..\platform_child_common.ahk
#Include %A_LineFile%\..\..\..\platform\system\session_end_watch.ahk

global Handlers := Map()
global Native := Map("register", 1, "monitor", 9, "info", 1, "left", 0, "top", 0, "right", 800, "bottom", 600)
global Windows := Map(5, Map("minmax", 0, "x", 0, "y", 0, "w", 800, "h", 600))

DllCall(Name, Args*) {
	global Native
	switch Name {
		case "Wtsapi32\WTSRegisterSessionNotification":
			Out("register " . Args[1] . (Args[2] == A_ScriptHwnd ? " own " : " other ") . Args[3] . " " . Args[4] . " " . Args[5])
			if !Native["register"]
				A_LastError := 5
			return Native["register"]
		case "MapVirtualKeyExW":
			Out("map " . Args[1] . " " . Args[2] . " " . Args[3] . " " . Args[4] . " " . Args[5] . " " . Args[6] . " " . Args[7])
			return 81
		case "MonitorFromWindow":
			Out("monitor " . Args[1] . " " . Args[2] . " " . Args[3] . " " . Args[4] . " " . Args[5])
			return Native["monitor"]
		case "GetMonitorInfoW":
			Out("info " . Args[1] . " " . Args[2] . " " . Args[3] . " " . NumGet(Args[4], 0, "UInt") . " " . Args[4].Size)
			NumPut("Int", Native["left"], "Int", Native["top"], "Int", Native["right"], "Int", Native["bottom"], Args[4], 4)
			return Native["info"]
	}
	throw Error("Unexpected native call " . Name)
}
OnMessage(Msg, Handler, *) {
	global Handlers
	Out(Format("listen 0x{:X}", Msg))
	Handlers[Msg] := Handler
}
LoggerError(Source, Text, Args*) => Out("error " . Source . " " . Text . " " . (Args.Length ? "with-reason" : ""))
SetTimer(Fn, Ms) => Out("timer " . Fn . " " . Ms)
HotIf(Criterion := "") => Out("hotif " . (Criterion == "" ? "global" : Criterion))
Hotkey(Name, Callback, Options) {
	Out("hotkey " . Name . " " . Callback . " " . Options)
	if (Callback == "refused")
		throw ValueError("refused")
}
; A window is named by its handle: a bare number would be looked up as a title.
_Window(Title) {
	if (SubStr(Title, 1, 7) != "ahk_id ")
		throw TargetError("no window is titled " . Title)
	return Integer(SubStr(Title, 8))
}
WinExist(Title) => Windows.Has(_Window(Title)) ? _Window(Title) : 0
WinGetMinMax(Title) => Windows[_Window(Title)]["minmax"]
WinGetPos(&X?, &Y?, &W?, &H?, Title?) {
	Win := Windows[_Window(Title)]
	X := Win["x"], Y := Win["y"], W := Win["w"], H := Win["h"]
}
WinActivate(Title) => Out("activate " . Title)

Fire(Msg, WParam) {
	global Handlers
	Result := Handlers[Msg].Call(WParam, 0, Msg, A_ScriptHwnd)
	Out(Format("fired 0x{:X} {} returned <{}>", Msg, WParam, Result))
}

Lock() {
	GameChatPorts_WatchSessionLock(() => (Out("callback"), 1))
	for WParam in [6, 7, 8, 9]
		Fire(0x2B1, WParam)
}
LockRefused() {
	Native["register"] := 0
	try GameChatPorts_WatchSessionLock(() => Out("callback"))
	catch OSError as Err
		Out("OSError " . Err.Number . " in " . Err.What . " " . Err.Extra)
}
SessionEnd() {
	SessionEnd_Watch(() => (Out("callback"), 1))
	for WParam in [3, 4, 5, 7]
		Fire(0x218, WParam)
	Fire(0x2B1, 7)
}
SessionEndWithoutLock() {
	Native["register"] := 0
	SessionEnd_Watch(() => Out("callback"))
	Fire(0x218, 4)
}
Keys() {
	Out(GameChatPorts_ScanToVk(1234, 57))
}
Chord() {
	GameChatPorts_BindAltGrChord("SC029", "criterion", "callback")
	try GameChatPorts_BindAltGrChord("SC002", "criterion", "refused")
	catch ValueError
		Out("raised")
}
Frame() {
	Out(GameChatPorts_WindowFrame(0))
	Out(GameChatPorts_WindowFrame(6))
	Windows[5] := Map("minmax", -1, "x", 1, "y", 2, "w", 3, "h", 4)
	Out(GameChatPorts_WindowFrame(5))
	for MinMax in [0, 1] {
		Windows[5]["minmax"] := MinMax
		F := GameChatPorts_WindowFrame(5)
		Out(F.Count . " " . F["x"] . " " . F["y"] . " " . F["width"] . " " . F["height"])
	}
}
Covers() {
	global Native
	Native["left"] := 100, Native["top"] := 50, Native["right"] := 900, Native["bottom"] := 650
	for Box in [[100, 50, 800, 600], [99, 49, 802, 602], [101, 50, 800, 600], [100, 51, 800, 600],
			[100, 50, 799, 600], [100, 50, 800, 599]] {
		Windows[5] := Map("minmax", 0, "x", Box[1], "y", Box[2], "w", Box[3], "h", Box[4])
		Out("covers " . GameChatPorts_CoversMonitor(5))
	}
}
CoversFailures() {
	global Native
	Out("covers " . GameChatPorts_CoversMonitor(0))
	Native["monitor"] := 0
	Out("covers " . GameChatPorts_CoversMonitor(5))
	Native["monitor"] := 9, Native["info"] := 0
	Out("covers " . GameChatPorts_CoversMonitor(5))
}
Timers() {
	GameChatPorts_Arm(250, "fn")
	GameChatPorts_Arm(1, "fn")
	GameChatPorts_Arm(0, "fn")
	GameChatPorts_Arm(-40, "fn")
	GameChatPorts_Disarm("fn")
	GameChatPorts_Activate(42)
}
Badge() {
	NoticeBanner.Prototype.DefineProp("__New", {Call: (This) => Out("banner new")})
	NoticeBanner.Prototype.DefineProp("Show", {Call: (This, Text, Hwnd) => Out("show " . Text . " " . Hwnd)})
	NoticeBanner.Prototype.DefineProp("Close", {Call: (This) => Out("close")})
	GameChatPorts_Badge(false)
	Out("nothing up")
	GameChatPorts_Badge(true, "chat", 7)
	GameChatPorts_Badge(true)
	GameChatPorts_Badge(false, "ignored", 9)
	GameChatPorts_Badge(true, "again")
}
Save() {
	Root := CHILD_OUT . ".refs"
	try {
		FileAppend("new", CHILD_OUT . ".png")
		Out(GameChatPorts_SaveReference(CHILD_OUT . ".png", Root . "\deep\ref.png"))
		Out(FileRead(Root . "\deep\ref.png"))
		FileDelete(CHILD_OUT . ".png")
		FileAppend("newer", CHILD_OUT . ".png")
		Out(GameChatPorts_SaveReference(CHILD_OUT . ".png", Root . "\deep\ref.png"))
		Out(FileRead(Root . "\deep\ref.png"))
	} finally {
		try FileDelete(CHILD_OUT . ".png")
		try DirDelete(Root, true)
	}
}

ChildMain(Map("lock", Lock, "lockrefused", LockRefused, "sessionend", SessionEnd,
	"sessionendnolock", SessionEndWithoutLock, "keys", Keys, "chord", Chord, "frame", Frame, "covers", Covers,
	"coversfail", CoversFailures, "timers", Timers, "badge", Badge, "save", Save))
