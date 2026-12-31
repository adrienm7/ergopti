; tests/fixtures/platform_child_window_manager.ahk

; ==============================================================================
; MODULE: WindowManager Native Call Fixture
; DESCRIPTION:
; Loads window_manager.ahk over recorders standing for the built-in window
; functions, the Windows calls, the GUI factory and the logger. A scenario sets
; which of them refuse, and reads what the adapter asked and answered.
; ==============================================================================

#Include %A_LineFile%\..\platform_child_common.ahk
#Include %A_LineFile%\..\..\..\platform\focus\window_manager.ahk

; Answers by call name; "throws" names the built-ins that raise.
global State := Map("throws", "")

; ---------- Recorders ----------

Log(Name, Args) {
	Line := ""
	for Index, Value in Args {
		Shown := Value
		if Value is VarRef
			Shown := "&"
		else if Value is Buffer
			Shown := "buffer" . Value.Size
		else if IsObject(Value)
			Shown := "object"
		Line .= (Index > 1 ? " " : "") . Shown
	}
	Out(Name . "(" . Line . ")")
}

Answer(Name, Default := 1) {
	global State
	return State.Has(Name) ? State[Name] : Default
}

Refusing(Name) {
	global State
	if InStr(" " . State["throws"] . " ", " " . Name . " ")
		throw TargetError("The window is gone.")
}

Builtin(Name, Args, Default := 1) {
	Log(Name, Args)
	Refusing(Name)
	return Answer(Name, Default)
}

WinActivate(A*) => Builtin("WinActivate", A, "")
WinExist(A*) => Builtin("WinExist", A, 600)
WinKill(A*) => Builtin("WinKill", A, "")
WinGetList(A*) => Builtin("WinGetList", A, [31, 32])
WinGetTitle(A*) => Builtin("WinGetTitle", A, "a title")
WinGetID(A*) => Builtin("WinGetID", A, 600)
WinGetProcessName(A*) => Builtin("WinGetProcessName", A, "app.exe")
ProcessExist(A*) => Builtin("ProcessExist", A, 4242)

WinWaitActive(Spec, Text := "", Timeout := 0) {
	return Builtin("WinWaitActive", [Spec, Timeout], 600)
}

DllCall(Name, A*) {
	Short := RegExReplace(Name, "^.*\\")
	Log(Short, A)
	Refusing(Short)
	A_LastError := 5
	switch Short {
		case "GetAncestor":
			return Answer(Short, 700)
		case "GetDesktopWindow":
			return 10
		case "GetClientRect":
			NumPut("Int", 0, "Int", 0, "Int", 640, "Int", 480, A[4])
			return Answer(Short)
		case "DwmGetWindowAttribute":
			if Answer("refused", 0)
				return 0x80070006
			%A[6]% := Answer("cloaked", 0)
			return 0
		case "GetWindowThreadProcessId":
			if A[4] is VarRef && !Answer("refused", 0)
				%A[4]% := Answer("owner", 4242)
			return Answer(Short, 21)
		case "GetForegroundWindow":
			return Answer(Short, 99)
		default:
			return Answer(Short)
	}
}

LoggerWarn(Owner, Text, A*) {
	Out("warn " . Owner . ": " . Format(Text, A*))
}

LoggerDebug(Owner, Text, A*) {
	Out("debug " . Owner . ": " . Format(Text, A*))
}

Gui_Create(Options) {
	Log("Gui_Create", [Options])
	return StandInGui()
}

class StandInGui {
	Add(A*) {
		Log("Add", A)
		return {Hwnd: 808}
	}
	Show(A*) {
		Log("Show", A)
	}
	Destroy() {
		Out("Destroy()")
	}
}

; ---------- Scenarios ----------

Ask(Call) {
	try {
		Result := Call.Call()
		if Result is Map {
			Out("-> hwnd=" . Result["hwnd"] . " title=" . Result["title"] . " process=" . Result["process"])
		} else if Result is Array {
			Line := "-> list"
			for Value in Result
				Line .= " " . Value
			Out(Line)
		} else
			Out("-> <" . Result . ">")
	} catch OSError as Err {
		Out("OSError " . Err.Number . " in " . Err.What . " " . Err.Extra)
	} catch Error as Err {
		Out(Type(Err) . " " . Err.Message)
	}
}

Set(Name, Value) {
	global State
	State[Name] := Value
}

Clear(Name) {
	global State
	State.Delete(Name)
}

Lookups() {
	Ask(() => WMActivate(600))
	Ask(() => WMActivate("ahk_exe app.exe"))
	Ask(() => WMExists("ahk_exe app.exe"))
	Ask(() => WMKill("ahk_exe app.exe"))
	Ask(() => WMGetList())
	Ask(() => WMGetTitle(600))
	Ask(() => WMGetFocused())
	Ask(() => WMWaitActive(600, 3))
	Set("WinWaitActive", 0)
	Ask(() => WMWaitActive(600, 3))
	Set("WinExist", 0)
	Ask(() => WMExists("ahk_exe app.exe"))
	Set("throws", "WinActivate WinExist WinKill WinGetList WinGetTitle")
	Ask(() => WMActivate(600))
	Ask(() => WMExists("x"))
	Ask(() => WMKill("x"))
	Ask(() => WMGetList())
	Ask(() => WMGetTitle(600))
	; A window that closes between the reads keeps what was already read.
	Set("throws", "WinGetTitle")
	Ask(() => WMGetFocused())
	Set("throws", "WinGetProcessName")
	Ask(() => WMGetFocused())
	Set("throws", "WinGetID")
	Ask(() => WMGetFocused())
}

; Windows gives a list with an entry that is already gone.
ClosedInList() {
	Set("WinGetList", [31, , 32])
	Ask(() => WMGetList())
}

Handles() {
	for Exists in [1, 0] {
		Set("IsWindow", Exists), Set("IsWindowVisible", Exists)
		Ask(() => WMHandleExists(600))
		Ask(() => WMHandleVisible(600))
		Ask(() => WMHandleOwnedByThisProcess(600))
		Ask(() => WMRequestClose(600))
	}
	Set("IsWindow", 1), Set("owner", 7)
	Ask(() => WMHandleOwnedByThisProcess(600))
	Ask(() => WMRequestClose(600))
	Ask(() => WMRequestClose(0))
	Set("owner", 4242), Set("PostMessageW", 0)
	Ask(() => WMRequestClose(600))
	Ask(() => WMUnhookWinEvent(0))
	Ask(() => WMUnhookWinEvent(55))
	Set("UnhookWinEvent", 0)
	Ask(() => WMUnhookWinEvent(55))
	Set("throws", "UnhookWinEvent")
	Ask(() => WMUnhookWinEvent(55))
}

Fit() {
	Ask(() => WMFitChildToParentClient(600))
	for Parent in [0, 10] {
		Set("GetAncestor", Parent)
		Ask(() => WMFitChildToParentClient(600))
	}
	Set("GetAncestor", 700), Set("MoveWindow", 0)
	Ask(() => WMFitChildToParentClient(600))
	Set("GetClientRect", 0)
	Ask(() => WMFitChildToParentClient(600))
	Host := WMBrowserWarmHost()
	Out("host " . Host.Hwnd)
	Host.Destroy.Call()
}

Cloaked() {
	for Value in [0, 1, 2] {
		Set("cloaked", Value)
		Ask(() => WMIsCloaked(600))
	}
	; A refused call writes nothing: the window is not reported as cloaked.
	Set("refused", 1)
	Ask(() => WMIsCloaked(600))
	Set("throws", "DwmGetWindowAttribute")
	Ask(() => WMIsCloaked(600))
}

Boundary() {
	Native := _WMForegroundNative
	for Accepted in [1, 0] {
		for Name in ["IsWindow", "AttachThreadInput", "BringWindowToTop", "SetForegroundWindow", "IsIconic", "IsWindowVisible"]
			Set(Name, Accepted)
		Ask(() => Native.IsWindow(600))
		Ask(() => Native.AttachThreadInput(10, 20, true))
		Ask(() => Native.AttachThreadInput(10, 20, false))
		Ask(() => Native.BringWindowToTop(600))
		Ask(() => Native.SetForegroundWindow(600))
		Ask(() => Native.IsIconic(600))
		Ask(() => Native.IsWindowVisible(600))
	}
	Ask(() => Native.GetForegroundWindow())
	Ask(() => Native.GetWindowThreadProcessId(600))
	Ask(() => Native.GetWindowProcessId(600))
	Set("throws", "GetWindowThreadProcessId")
	Set("throws", "")
	Ask(() => Native.Activate(600))
	Native.Restore(600)
	Native.Show(600)
	; A window Windows no longer knows belongs to no process.
	Set("refused", 1)
	Ask(() => Native.GetWindowProcessId(600))
}

; A foreground request whose every step a scenario can refuse.
class Chosen {
	static Reset(Changes*) {
		this.answers := Map("IsWindow", true, "fore", 99, "foreThread", 10, "thread", 20, "attach", true,
			"detach", true, "bring", true, "set", true, "activate", true, "after", 42,
			"iconic", false, "visible", true)
		loop Changes.Length // 2
			this.answers[Changes[A_Index * 2 - 1]] := Changes[A_Index * 2]
		this.reads := 0
	}
	static Get(Name) {
		Value := this.answers[Name]
		if Value == "throw"
			throw Error(Name . " failed")
		return Value
	}
	static IsWindow(HWnd) => this.Get("IsWindow")
	static GetForegroundWindow() => (++this.reads == 1) ? this.Get("fore") : this.Get("after")
	static GetWindowThreadProcessId(HWnd) => HWnd == 42 ? this.Get("thread") : this.Get("foreThread")
	static AttachThreadInput(Fore, Targ, Attach) {
		Out((Attach ? "attach " : "detach ") . Fore . " " . Targ)
		return this.Get(Attach ? "attach" : "detach")
	}
	static BringWindowToTop(HWnd) => this.Get("bring")
	static SetForegroundWindow(HWnd) => this.Get("set")
	static Activate(HWnd) => this.Get("activate")
	static IsIconic(HWnd) => this.Get("iconic")
	static IsWindowVisible(HWnd) => this.Get("visible")
	static Restore(HWnd) => Out("restore " . HWnd)
	static Show(HWnd) => Out("show " . HWnd)
}

Force(Changes*) {
	Chosen.Reset(Changes*)
	Ask(() => WMForceForeground(42, Chosen))
}

Foreground() {
	Force()
	Force("IsWindow", false)
	; No window in front, or the target's own thread: nothing to attach to.
	Force("fore", 0)
	Force("foreThread", 20)
	Force("foreThread", 0)
	Force("thread", 0)
	for Step in ["attach", "detach", "bring", "set", "activate"]
		Force(Step, false)
	Force("after", 41)
	Force("bring", "throw")
	Force("detach", "throw")
}

Present() {
	for Changes in [[], ["iconic", true], ["visible", false], ["IsWindow", false], ["iconic", "throw"],
		["set", false]] {
		Chosen.Reset(Changes*)
		Ask(() => WMPresentWindow(42, Chosen))
	}
	Chosen.Reset()
	Ask(() => WMPresentWindow({Hwnd: 42}, Chosen))
	Ask(() => WMPresentWindow(0, Chosen))
	Ask(() => WMPresentWindow({}, Chosen))
}

; The port names each domain module calls, with the function behind each.
Ports() {
	for Name, Method in ADAPTER_WINDOW_MANAGER
		Out(Name . " " . Method.Name)
}

ChildMain(Map("ports", Ports, "lookups", Lookups, "closedinlist", ClosedInList,
	"handles", Handles, "fit", Fit, "cloaked", Cloaked, "boundary", Boundary,
	"foreground", Foreground, "present", Present))
