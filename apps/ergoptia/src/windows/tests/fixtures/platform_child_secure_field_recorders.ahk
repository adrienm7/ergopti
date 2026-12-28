; tests/fixtures/platform_child_secure_field_recorders.ahk

; ==============================================================================
; MODULE: Secure-Field Detector Recorders
; DESCRIPTION:
; Loads secure_field_detector.ahk over recorders standing for the windows it
; inspects, the focus event hook, the timers, the secure-application list and the
; logger. Each scenario starts from the state the adapter has at load time.
; ==============================================================================

#Include %A_LineFile%\..\platform_child_common.ahk
#Include %A_LineFile%\..\..\..\platform\focus\secure_field_detector.ahk

global _SharedDir := "shared"
; Answers by call name; "throws" names the calls that raise.
global State := Map("throws", "", "class", "Chrome_Widget", "style", 0, "process", "editor.exe",
	"focused", 600, "foreground", 500, "expired", false)

; ---------- Recorders ----------

Answer(Name, Default := 1) {
	global State
	return State.Has(Name) ? State[Name] : Default
}

Set(Changes*) {
	global State
	loop Changes.Length // 2
		State[Changes[A_Index * 2 - 1]] := Changes[A_Index * 2]
}

Refusing(Name) {
	global State
	if InStr(" " . State["throws"] . " ", " " . Name . " ")
		throw Error(Name . " failed")
}

DllCall(Name, A*) {
	Short := RegExReplace(Name, "^.*\\")
	Line := ""
	for Index, Value in A
		Line .= (Index > 1 ? " " : "") . (Value is VarRef ? "&" : Value)
	Out(Short . "(" . Line . ")")
	Refusing(Short)
	switch Short {
		case "OpenInputDesktop":
			return Answer(Short, 55)
		case "GetAncestor":
			return Answer(Short, 700)
		case "GetWindowThreadProcessId":
			Pid := Answer("pid", 42)
			if Pid != ""
				%A[4]% := Pid
			return 1
		case "SetWinEventHook":
			return Answer(Short, 88)
		default:
			return Answer(Short)
	}
}

CallbackCreate(Function, Options, Parameters) {
	Out("CallbackCreate(" . Function.Name . " " . Options . " " . Parameters . ")")
	Refusing("CallbackCreate")
	return 9000
}

CallbackFree(Address) {
	Out("CallbackFree(" . Address . ")")
	Refusing("CallbackFree")
}

SetTimer(Function, Period) {
	; A wait for quiet that no test can outlast is told apart from its value.
	Out("SetTimer(" . Function.Name . " " . (Period < -1000000 ? "far" : Period) . ")")
	Refusing("SetTimer")
}

WinGetClass(Spec) {
	Out("WinGetClass(" . Spec . ")")
	Refusing("WinGetClass")
	return Answer("class")
}

WinGetStyle(Spec) {
	Out("WinGetStyle(" . Spec . ")")
	Refusing("WinGetStyle")
	return Answer("style")
}

WinGetProcessName(Spec) {
	Out("WinGetProcessName(" . Spec . ")")
	Refusing("WinGetProcessName")
	return Answer("process")
}

FileRead(Path, Options) {
	Out("FileRead(" . Path . " " . Options . ")")
	Refusing("FileRead")
	return "the list"
}

JsonParse(Text) {
	Out("JsonParse(" . Text . ")")
	return Map("apps", [Map("windows", ["KeePass.exe", "1Password.exe"]), Map("windows", ["Bitwarden.exe"])])
}

WIGetFocusedControlToken() {
	return Answer("focused")
}

WIGetForegroundHwnd() {
	return Answer("foreground")
}

KS_GetPhysicalInputEpoch() {
	return 12
}

TickExpired64(Started, Duration, Now) {
	; A verdict or a silence just recorded started within the last few seconds.
	Out("expiry of " . Duration . " at " . (Now == "injected" ? Now : "now") . ", started "
		. (Started > 0 && A_TickCount - Started < 60000 ? "just now" : Started))
	; Another thread may renew a silence while its age is being read.
	if Answer("renewing", "") != ""
		_SFD_MarkUiaHostile(State["renewing"])
	return Answer("expired")
}

HotPath_NoteWinEvent() {
	Out("win event noted")
}

LoggerError(Owner, Text, A*) {
	Out("error " . Owner . ": " . Format(Text, A*))
}

LoggerWarn(Owner, Text, A*) {
	Out("warn " . Owner . ": " . Format(Text, A*))
}

LoggerDebug(Owner, Text, A*) {
	Out("debug " . Owner . ": " . Format(Text, A*))
}

; ---------- Scenario helpers ----------

Ask(Call) {
	try {
		Result := Call.Call()
		if Result is Map {
			Line := "->"
			for Key, Value in Result
				Line .= " " . Key . "=" . Value
			Out(Line)
		} else
			Out("-> <" . (IsObject(Result) ? Type(Result) : Result) . ">")
	} catch Error as Err {
		Out(Type(Err) . " " . Err.Message)
	}
}

; The verdict cache and what else a verdict moves.
Cache() {
	Line := "cache"
	for Name in ["hwnd", "secure", "element_id", "focus_generation", "verdict_generation", "current_element_id",
		"focus_hook", "focus_callback", "focus_tracking_active", "pending_hwnd", "pending_generation"]
		Line .= " " . SFD_FIELD_CACHE[Name]
	Line .= " at=" . (SFD_FIELD_CACHE["at"] ? (A_TickCount - SFD_FIELD_CACHE["at"] < 60000 ? "now" : "old") : 0)
	Out(Line . " latch=" . SFD_PASSWORD_LATCH . " critical=" . (A_IsCritical != 0))
}

Told(Verdict) {
	Out("told " . Verdict . ", critical " . (A_IsCritical != 0))
}
