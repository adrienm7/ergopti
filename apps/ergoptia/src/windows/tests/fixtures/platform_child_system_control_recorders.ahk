; tests/fixtures/platform_child_system_control_recorders.ahk

; ==============================================================================
; MODULE: SystemControl Recorders
; DESCRIPTION:
; Loads control.ahk over recorders standing for the Windows calls, the built-in
; functions and the owners it delegates to. Each call writes its arguments and
; answers what the scenario set, so a scenario states the refusals, the empty
; answers and the edge values a real machine cannot be asked for.
; ==============================================================================

#Include %A_LineFile%\..\platform_child_common.ahk
#Include %A_LineFile%\..\..\..\platform\system\control.ahk

; Answers by call name; "error" is the code the next refusal leaves behind.
global State := Map("error", 5)

; ---------- Recorders ----------

Show(Value) {
	if Value is VarRef
		return "&"
	if Value is Buffer
		return "buffer" . Value.Size
	if IsObject(Value)
		return "object"
	; An address differs from one run to the next.
	if Value is Integer && Value > 0x100000000
		return "address"
	return Value
}

Log(Name, Args) {
	Line := "", Type := ""
	for Index, Value in Args {
		Shown := Show(Value)
		; A pointer to a local structure is elsewhere in each run.
		if Type == "Ptr" && Value is Integer && Value > 100000 && Value < 0x80000000
			Shown := "address"
		Line .= (Index > 1 ? " " : "") . Shown
		Type := (Value is String) ? Value : ""
	}
	Out(Name . "(" . Line . ")")
}

Answer(Name, Default := 1) {
	global State
	return State.Has(Name) ? State[Name] : Default
}

DllCall(Name, A*) {
	global State
	Short := RegExReplace(Name, "^.*\\")
	; A walk reads thousands of entries: the types of the first one are enough.
	static Walked := false
	if Short != "FindNextFileW" || !Walked
		Log(Short, A)
	Walked := Walked || Short == "FindNextFileW"
	Result := Native(Short, A)
	A_LastError := State["error"]
	return Result
}

Native(Short, A) {
	global State
	switch Short {
		case "OpenProcess":
			return Answer(Short, 900)
		case "WaitForSingleObject":
			return Answer(Short, 258)
		case "GetCurrentProcessId":
			return 77
		case "ProcessIdToSessionId":
			%A[4]% := 3
			return Answer(Short)
		case "RegOpenKeyExW":
			%A[10]% := 640
			return Answer(Short, 0)
		case "GetFileAttributesW":
			return Attributes(A[2])
		case "CreateFileW":
			return Answer(Short, 44)
		case "FindFirstFileW":
			return FindFirst(A[2], A[4])
		case "FindNextFileW":
			return FindNext(A[4])
		case "FindClose":
			return Answer(Short)
		case "GetShellWindow":
			return Answer(Short, 500)
		case "IsWindow":
			return State.Has("windows") && State["windows"].Length ? State["windows"].RemoveAt(1) : Answer(Short)
		case "GetWindowThreadProcessId":
			Pid := Answer("pids", Map()).Get(A[2], 4242)
			; A window that is gone leaves the output untouched.
			if Pid == ""
				return 0
			%A[4]% := Pid
			return 1
		case "IsHungAppWindow":
			return Answer(Short, 0)
		case "GetWindowRect":
			Edges(A[4], 0, Answer("outer", [100, 200, 900, 800]))
			return Answer(Short)
		case "DwmGetWindowAttribute":
			if !Answer(Short, 0)
				Edges(A[6], 0, [107, 201, 893, 790])
			return Answer(Short, 0)
		case "MonitorFromWindow":
			return Answer(Short, 33)
		case "GetMonitorInfoW":
			Out("monitor info size " . NumGet(A[4], 0, "UInt"))
			Edges(A[4], 4, [0, 0, 1920, 1080])
			Edges(A[4], 20, [10, 40, 1910, 1060])
			return Answer(Short)
		case "SetThreadDpiAwarenessContext":
			; Absent before Windows 10 1607.
			if Answer("no dpi", 0)
				throw Error("Call to nonexistent function.")
			return Answer(Short, 5)
		case "GetPwrCapabilities":
			for Offset in Answer("sleep", [])
				NumPut("UChar", 1, A[2], Offset)
			return Answer(Short)
		case "GetWindowLongW":
			return Answer(Short, 0)
		default:
			return Answer(Short)
	}
}

Edges(Target, Offset, Values) {
	loop 4
		NumPut("Int", Values[A_Index], Target, Offset + (A_Index - 1) * 4)
}

; ---------- A directory tree the walk reads ----------

Attributes(Path) {
	return Answer("attributes", Map()).Get(Path, Answer("attribute", 0x10))
}

FindFirst(Pattern, Data) {
	global State
	Folder := SubStr(Pattern, 1, -2)
	Tree := Answer("tree", Map())
	if !Tree.Has(Folder)
		return -1
	State["cursor"] := Tree[Folder], State["index"] := 1
	Entry(Data)
	return 70
}

FindNext(Data) {
	global State
	State["index"] += 1
	if State["index"] > State["cursor"].Count
		return 0
	Entry(Data)
	return 1
}

Entry(Data) {
	global State
	Row := State["cursor"].Row.Call(State["index"])
	NumPut("UInt", Row[2], Data, 0)
	StrPut(Row[1], Data.Ptr + 44, "UTF-16")
}

Rows(Items*) {
	return {Count: Items.Length, Row: (Index) => Items[Index]}
}

; ---------- Built-in functions and owners ----------

ComCall(Index, Object, A*) {
	Log("ComCall " . Index, A)
	for Position, Value in A {
		if Value is VarRef
			%Value% := A[Position - 1] == "Int*" ? Answer("muted", 1) : (Index == 3 && A[Position - 1] == "Ptr*" && A.Length == 2 ? 321 : 0)
	}
	return 0
}

ComObjQuery(Object, A*) {
	Log("ComObjQuery", A)
	return "browser"
}

Run(A*) {
	Log("Run", A)
	%A[4]% := 1234
}

RegRead(A*) {
	Log("RegRead", A)
	return 7
}

RegWrite(A*) {
	Log("RegWrite", A)
}

ProcessClose(Pid) {
	Log("ProcessClose", [Pid])
	return Answer("ProcessClose", Pid)
}

WinExist(A*) {
	Log("WinExist", A)
	return Answer("WinExist", 600)
}

WinGetPID(A*) {
	Log("WinGetPID", A)
	Vanish("WinGetPID")
	return 4242
}

WinGetClass(A*) {
	Log("WinGetClass", A)
	Vanish("WinGetClass")
	return "Fixture"
}

Vanish(Name) {
	if Answer("vanished", "") == Name
		throw TargetError("The window is gone.")
}

DetectHiddenWindows(Mode) {
	Log("DetectHiddenWindows", [Mode])
	return false
}

WinGetControlsHwnd(A*) {
	Log("WinGetControlsHwnd", A)
	return Answer("children", [])
}

WinGetList(A*) {
	Log("WinGetList", A)
	return [1, 2]
}

WinActivate(A*) {
	Log("WinActivate", A)
}

WinWaitActive(A*) {
	Log("WinWaitActive", [A[1], A[3]])
	return Answer("WinWaitActive", 600)
}

ControlGetHwnd(A*) {
	Log("ControlGetHwnd", A)
	Vanish("ControlGetHwnd")
	return 808
}

DriveGetList(A*) {
	Log("DriveGetList", A)
	return "EF"
}

FileOpen(A*) {
	Log("FileOpen", A)
	if Answer("open", 0)
		throw OSError(Answer("open", 0))
	return ZoneStream()
}

class ZoneStream {
	Read(A*) {
		Log("Read", A)
		return Answer("text", "")
	}
	Close() {
		Out("Close()")
	}
}

FileExist(A*) {
	Log("FileExist", A)
	return Answer("FileExist", "A")
}

EnvGet(A*) {
	Log("EnvGet", A)
	return "C:\Local"
}

CoordMode(A*) {
	Log("CoordMode", A)
}

MouseGetPos(&X, &Y) {
	Out("MouseGetPos()")
	X := 15, Y := 25
}

MouseMove(A*) {
	Log("MouseMove", A)
}

SetTimer(Fn, Period) {
	Out("SetTimer(" . Period . ")")
}

WinGetMinMax(A*) {
	Log("WinGetMinMax", A)
	Vanish("WinGetMinMax")
	return Answer("WinGetMinMax", 0)
}

WinRestore(A*) {
	Log("WinRestore", A)
}

ShellRunner_Spawn(Executable, Args, OnDone) {
	Log("ShellRunner_Spawn", [Executable, Args.Length, OnDone])
	return {start: (*) => Answer("started")}
}

CB_Write(Text) {
	Log("CB_Write", ["<" . Text . ">"])
	return Answer("CB_Write")
}

NotifierSend(Text, Duration) {
	Log("NotifierSend", [Text, Duration])
}

Ui_MsgBox(Text, Title, Options) {
	Log("Ui_MsgBox", [Text, Title, Options])
	return "Cancel"
}

; ---------- Scenario helpers ----------

; Runs one call and writes what it answered or raised.
Ask(Call) {
	try {
		Result := Call.Call()
		if !IsObject(Result)
			Out("-> <" . Result . ">")
		else if Result is Array
			Out("-> array " . Result.Length)
		else {
			Line := ""
			for Key, Value in Result.OwnProps()
				Line .= " " . Key . "=" . (IsObject(Value) ? "object" : Value)
			Out("->" . Line)
		}
	} catch OSError as Err {
		Out("OSError " . Err.Number . " in " . Err.What . " " . Err.Extra)
	} catch Error as Err {
		Out(Type(Err) . " in " . Err.What . " " . Err.Message)
	}
}

Set(Name, Value) {
	global State
	State[Name] := Value
}

Clear(Name) {
	global State
	if State.Has(Name)
		State.Delete(Name)
}
