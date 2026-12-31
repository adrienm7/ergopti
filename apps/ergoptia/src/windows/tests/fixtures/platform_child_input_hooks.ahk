; tests/fixtures/platform_child_input_hooks.ahk

; ==============================================================================
; MODULE: Probe And Keyboard Hook Port Fixture
; DESCRIPTION:
; Loads probe_native.ahk and keyboard_hook.ahk over recorders for the native
; hook calls, the hotkey binding, the hook dispatcher and the physical key
; state, so no hook or hotkey is installed.
; ==============================================================================

#Include %A_LineFile%\..\platform_child_common.ahk
#Include %A_LineFile%\..\..\..\platform\input\probe_native.ahk
#Include %A_LineFile%\..\..\..\platform\input\keyboard_hook.ahk

global State := Map("foreground", 10, "focus", 20, "hook", 900, "unhook", 1, "window", "Title", "process", "app.exe",
	"refresh", true, "throwhotkey", false)
global Down := Map(), Subscribed := Map(), Criteria := []

class HookDispatcherConst {
	static EVT_KB_CHAR := "char"
	static EVT_KB_DOWN := "down"
	static EVT_KB_UP := "up"
}
class HookDispatcher {
	static _started := true
	static Names := Map(), Fails := ""
	static Register(Type, Callback, Name) {
		global Subscribed
		if !HookDispatcher.Names.Has(ObjPtr(Callback))
			HookDispatcher.Names[ObjPtr(Callback)] := HookDispatcher.Names.Count + 1
		Subscribed[Type . "#" . HookDispatcher.Names[ObjPtr(Callback)]] := Callback
		Out("register " . Type . " #" . HookDispatcher.Names[ObjPtr(Callback)] . " " . Name)
		if HookDispatcher.Fails == Type {
			HookDispatcher.Fails := ""
			throw Error("no log")
		}
	}
	static Unregister(Type, Callback) {
		Out("unregister " . Type . " #" . HookDispatcher.Names.Get(ObjPtr(Callback), "unknown"))
	}
}
KS_IsDown(Name) => Down.Get(Name, 0)
LoggerWarn(Source, Text, *) => Out("warn " . Source . " " . (InStr(Text, "intercept=true") ? "intercept" : InStr(Text, "both") ? "no-callback" : Text))
LoggerError(Source, Text, Args*) => Out("error " . Source . " " . Text . " | " . Args[1])
WinGetTitle(Target) {
	if !State["refresh"]
		throw TargetError("none")
	return State["window"] . Target
}
WinGetProcessName(Target) => State["process"] . Target
DllCall(Name, A*) {
	switch Name {
		case "Kernel32\GetSystemTimeAsFileTime":
			NumPut("Int64", 116444736000000000 + 12345 * 10000 + 9999, A[2])
			return 0
		case "GetForegroundWindow":
			return State["foreground"]
		case "GetFocus":
			return State["focus"]
		case "CallNextHookEx":
			Out("next " . A[2] . " " . A[4] . " " . A[6] . " " . A[8])
			return 77
		case "GetModuleHandleW":
			return A[2] == 0 ? 4000 : 0
		case "SetWindowsHookExW":
			Out("hook " . A[2] . " " . A[4] . " " . A[6] . " " . A[8])
			A_LastError := 87
			return State["hook"]
		case "UnhookWindowsHookEx":
			Out("unhook " . A[2])
			A_LastError := 6
			return State["unhook"]
	}
	throw Error("Unexpected native call " . Name)
}
WinWaitActive(Title, Text?, Seconds?) {
	Out("wait " . Title . " <" . (IsSet(Text) ? Text : "") . "> " . Seconds)
	return 55
}
HotIf(Criterion := "") {
	global Criteria
	if Criterion == "" {
		Out("hotif global")
		return
	}
	Criteria.Push(Criterion)
	Out("hotif " . (Criterion == Criteria[1] ? "own" : "other") . " " . Criterion.Call("F20"))
}
Hotkey(Key, Action, Options := "") {
	Out("hotkey " . Key . " " . (IsObject(Action) ? "callback" : Action) . " " . Options)
	if State["throwhotkey"]
		throw ValueError("refused")
}

Probe() {
	Out(InputProbeNativeOwnsKeyboard(10, 20) . InputProbeNativeOwnsKeyboard(11, 20)
		. InputProbeNativeOwnsKeyboard(10, 21) . InputProbeNativeOwnsKeyboard(11, 21))
	Out(InputProbeNativeWaitActive(10, 1.5))
	Out(InputProbeNativeCallNext(1, 2, 3))
	Out(InputProbeNativeHookInstall(1234))
	InputProbeNativeHookRemove(900)
	State["hook"] := 0, State["unhook"] := 0
	for Attempt in [() => InputProbeNativeHookInstall(1234), () => InputProbeNativeHookRemove(901)] {
		try Attempt.Call()
		catch OSError as Err
			Out("OSError " . Err.Number)
	}
	InputProbeNativeHotkeyOn("F20", (*) => 0)
	InputProbeNativeHotkeyOff("F20")
	State["throwhotkey"] := true
	for Attempt in [() => InputProbeNativeHotkeyOn("F21", (*) => 0), () => InputProbeNativeHotkeyOff("F21")] {
		try Attempt.Call()
		catch ValueError
			Out("raised")
	}
}

Lifecycle() {
	Out(KHIsRunning())
	KHStop()
	KHStart(0)
	KHStart(0)
	Out(KHIsRunning())
	KHStop()
	Out(KHIsRunning())
	KHStop()
	KHStart(Map("onChar", 0, "onKey", 0, "intercept", false))
	KHStop()
	KHStart(Map("intercept", true, "onKey", (*) => 0))
	Out(_KH_INTERCEPT)
	KHStop()
	KHStart(Map("onChar", (*) => 0, "intercept", false))
	Out(_KH_INTERCEPT)
	Out(ADAPTER_KEYBOARD_HOOK.Count . " " . (ADAPTER_KEYBOARD_HOOK["start"] == KHStart)
		. (ADAPTER_KEYBOARD_HOOK["stop"] == KHStop) . (ADAPTER_KEYBOARD_HOOK["isRunning"] == KHIsRunning)
		. (ADAPTER_KEYBOARD_HOOK["getContext"] == KHGetContext)
		. (ADAPTER_KEYBOARD_HOOK["refreshContext"] == KHRefreshContext))
}
ShowContext() {
	Context := KHGetContext()
	Out(Context.Count . " <" . Context["appId"] . "> <" . Context["windowTitle"] . ">")
}
Context() {
	ShowContext()
	KHRefreshContext()
	ShowContext()
	Copy := KHGetContext()
	Copy["appId"] := "changed", Copy["windowTitle"] := "changed"
	ShowContext()
	State["refresh"] := false
	KHRefreshContext()
	ShowContext()
}
Event(Evt) {
	Line := "event"
	for Key, Value in Evt
		Line .= " " . Key . "=" . Value
	Out(Line)
}
Dispatch() {
	KHStart(Map("onChar", Event, "onKey", Event))
	Char := Subscribed["char#1"], KeyDown := Subscribed["down#2"], KeyUp := Subscribed["up#3"]
	Out("---")
	Char.Call(0, "é")
	for VK in [0x08, 0x2E, 0x0D, 0x09, 0x1B, 0x25, 0x27, 0x26, 0x28, 0x24, 0x23, 0x21, 0x22, 0x6F, 0x70, 0x75,
			0x7B, 0x7C, 0x41]
		KeyDown.Call(0, VK, 1)
	KeyUp.Call(0, 0x0D, 28)
	global _KH_ON_CHAR := 0, _KH_ON_KEY := 0
	Out("---")
	Char.Call(0, "a")
	KeyDown.Call(0, 0x0D, 28)
}

Delivered(Position) {
	Mods := Position["mods"]
	Out("position " . Position.Count . " " . Position["native_code"] . " ctrl=" . Mods["ctrl"] . " alt=" . Mods["alt"]
		. " shift=" . Mods["shift"] . " super=" . Mods["super"] . " available=" . KHPositionCaptureAvailable())
}
Yes() => true
Press(VK, SC) {
	global _KH_POSITION_CB
	_KH_POSITION_CB.Call(0, VK, SC)
}
Capture() {
	global Down, _KH_POSITION_PENDING
	Out(KHPositionCaptureAvailable())
	HookDispatcher._started := false
	Out(KHPositionCaptureAvailable())
	Out(KHCapturePosition(Yes, Delivered))
	HookDispatcher._started := true
	Suspend(true)
	Out(KHPositionCaptureAvailable())
	Suspend(false)
	Out(KHCapturePosition("no", Delivered) . KHCapturePosition(Yes, "no"))
	Out(KHCapturePosition(() => false, Delivered))
	Guard() {
		Out("guard available=" . KHPositionCaptureAvailable())
		return 1
	}
	Token := KHCapturePosition(Guard, Delivered)
	Out(IsObject(Token) . " " . KHPositionCaptureAvailable())
	Out(KHCapturePosition(Yes, Delivered))
	Down["SC01E"] := 1
	for VK in [0x10, 0x11, 0x12, 0x14, 0xA0, 0xA1, 0xA2, 0xA3, 0xA4, 0xA5, 0x5B, 0x5C]
		Press(VK, 0x1E)
	Press(0x41, 0)
	Out("waiting")
	Press(0x41, 0x1E)
	Out(KHPositionCaptureAvailable())
	Press(0x41, 0x1E)
	Out(KHCancelPosition(Token) . KHCancelPosition(Token))
}
Modifiers() {
	global Down
	Down["SC002"] := 1
	for Keys in [["LCtrl"], ["RCtrl"], ["LAlt"], ["LShift"], ["RShift"], ["LWin"], ["RWin"], ["RAlt"]] {
		for Name in Keys
			Down[Name] := 1
		KHCapturePosition(Yes, Delivered)
		Press(0x31, 2)
		for Name in Keys
			Down.Delete(Name)
	}
	Down.Delete("SC002")
	KHCapturePosition(Yes, Delivered)
	Press(0x31, 2)
	Out(KHPositionCaptureAvailable())
}
Cancel() {
	global Down
	Out(KHCancelPosition(0) . KHCancelPosition({}))
	First := KHCapturePosition(Yes, Delivered)
	Out(KHCancelPosition(First) . KHCancelPosition(First))
	Out(KHPositionCaptureAvailable())
	Old := KHCapturePosition(Yes, Delivered)
	Down["SC002"] := 1
	Press(0x31, 2)
	New := KHCapturePosition(Yes, Delivered)
	Out("cancel old " . KHCancelPosition(Old))
	Out(KHPositionCaptureAvailable())
	Press(0x31, 2)
}
Failing() {
	global Down
	Down["SC002"] := 1
	Broken(*) {
		throw Error("page gone")
	}
	Out(KHCapturePosition(Broken, Delivered))
	Out(KHPositionCaptureAvailable())
	Current := 1
	KHCapturePosition(() => Current, Delivered)
	Current := 0
	Press(0x31, 2)
	Out(KHPositionCaptureAvailable())
	KHCapturePosition(Yes, Broken)
	Press(0x31, 2)
	Out(KHPositionCaptureAvailable())
}
; A key captured by the first scan code there is, and what a start without a
; callback does to the one it had.
Edges() {
	global Down
	Down["SC001"] := 1
	KHCapturePosition(Yes, Delivered)
	Press(0x1B, 1)
	KHStart(Map("onChar", Event, "onKey", Event))
	KHStop()
	KHStart(Map("onChar", 0, "onKey", 0))
	_KH_DispatchChar(0, "a")
	_KH_DispatchKey(true, 0, 0x0D, 28)
}

; A start that failed on its last subscription is tried again.
Retried() {
	HookDispatcher.Fails := HookDispatcherConst.EVT_KB_UP
	try KHStart(Map("onChar", Event, "onKey", Event))
	catch Error as Err
		Out(Err.Message)
	KHStart(Map("onChar", Event, "onKey", Event))
	KHStop()
}

ChildMain(Map("retried", Retried, "edges", Edges, "probe", Probe, "lifecycle", Lifecycle, "context", Context, "dispatch", Dispatch, "capture", Capture,
	"modifiers", Modifiers, "cancel", Cancel, "failing", Failing))
