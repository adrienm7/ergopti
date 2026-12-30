; tests/fixtures/platform_child_second_launch.ahk

; ==============================================================================
; MODULE: Second Launch Fixture
; DESCRIPTION:
; Loads platform/system/second_launch.ahk over recorders for the Win32 calls,
; the process adapter and the decision engine it asks.
; ==============================================================================

#Include %A_LineFile%\..\platform_child_common.ahk
#Include %A_LineFile%\..\..\..\platform\system\second_launch.ahk

global State := Map("post", 1, "error", 5, "pidfail", 0, "attrs", 1, "times", 1, "image", 1,
	"versize", 100, "verread", 1, "translation", 1, "translation_length", 4, "product", 1, "product_length", 9,
	"handles", Map(), "windows", [], "refusal", "", "throw", "", "box", "Retry", "logfails", 0)
global Keep := []

DllCall(Name, A*) {
	global State, Keep
	switch Name {
		case "User32\PostMessageW":
			Out("post " . A[2] . " " . A[4] . " " . A[6] . " " . A[8])
			A_LastError := State["error"]
			return State["post"]
		case "User32\FindWindowExW":
			Out("find " . A[6])
			After := A[4]
			for Index, Window in State["windows"] {
				if (After == 0 || (Index > 1 && State["windows"][Index - 1][1] == After))
					return Window[1]
			}
			return 0
		case "User32\GetWindowThreadProcessId":
			for Window in State["windows"]
				; A window that is gone leaves the output untouched.
				if Window[1] == A[2] && Window[2] != ""
					%A[4]% := Window[2]
			return 1
		case "User32\InternalGetWindowText":
			Out("title " . A[2] . " " . A[4].Size . " " . A[6])
			for Window in State["windows"]
				; A title that cannot be read leaves the buffer untouched.
				if Window[1] == A[2] && Window[3] != ""
					StrPut(Window[3], A[4], "UTF-16")
			return 1
		case "Kernel32\ProcessIdToSessionId":
			if State["pidfail"] {
				A_LastError := 87
				return 0
			}
			%A[4]% := A[2] + 1000
			return 1
		case "Kernel32\GetProcessTimes":
			Out("times " . A[2] . " " . A[4].Size . " " . (A[6] - A[4].Ptr) . " " . (A[8] - A[4].Ptr) . " " . (A[10] - A[4].Ptr))
			NumPut("Int64", 111, A[4]), NumPut("Int64", 222, A[6]), NumPut("Int64", 333, A[8]), NumPut("Int64", 444, A[10])
			A_LastError := 6
			return State["times"]
		case "Kernel32\GetFileAttributesExW":
			Out("attributes " . A[4] . " " . A[6].Size)
			NumPut("Int64", 555, A[6], 4), NumPut("Int64", 666, A[6], 12), NumPut("Int64", 777, A[6], 20)
			A_LastError := 2
			return State["attrs"]
		case "Kernel32\QueryFullProcessImageNameW":
			Out("image " . A[2] . " " . A[4] . " " . A[6].Size . " " . %A[8]%)
			StrPut("C:\x\driver.exe" . "tail", A[6], "UTF-16")
			%A[8]% := StrLen("C:\x\driver.exe")
			A_LastError := 31
			return State["image"]
		case "Version\GetFileVersionInfoSizeW":
			Out("versize " . A[2])
			return State["versize"]
		case "Version\GetFileVersionInfoW":
			Out("verread " . A[2] . " " . A[4] . " " . A[6] . " " . A[8].Size)
			return State["verread"]
		case "Version\VerQueryValueW":
			Out("query " . A[4])
			IsTranslation := A[4] == "\VarFileInfo\Translation"
			if IsTranslation {
				Data := Buffer(4, 0)
				NumPut("UShort", 0x040C, "UShort", 0x04B0, Data)
			} else {
				Data := Buffer(64, 0)
				StrPut("My Product", Data, "UTF-16")
			}
			Keep.Push(Data)
			%A[6]% := Data.Ptr
			%A[8]% := IsTranslation ? State["translation_length"] : State["product_length"]
			return IsTranslation ? State["translation"] : State["product"]
	}
	throw Error("Unexpected native call " . Name)
}

AppDirsFolderName() => "Current"
AppDirsMigrationFormerFolderNames() => ["Old", "Older"]
RegistryEarlyGet(Section, Key) => (Section == "ui" && Key == "session_file_max_bytes") ? 16 : 0
SecondLaunch_SessionPid(Text) => RegExMatch(Text, "^pid:(\d+)", &M) ? Integer(M[1]) : 0
PLC_OpenProcessHandle(Pid, Access) {
	Out("open " . Pid . " " . Access)
	return State["handles"].Get(Pid, 0)
}
PLC_CloseNativeHandle(Handle) => Out("close " . Handle)
PLC_CurrentProcessIdStrict() => 42
PLC_WaitServing(Handles, Ms) {
	Out("wait " . Handles.Length . " " . Handles[1] . " " . Ms)
	return 258
}
SecondLaunch_OwnerRefusal(Facts) {
	Line := ""
	for Key, Value in Facts
		Line .= Key . "=" . Value . ";"
	Out("facts " . Line)
	if State["throw"] != ""
		throw Error(State["throw"])
	return State["refusal"]
}
LoggerAppendBootstrapLine(Severity, Source, Text) {
	Out("bootstrap " . Severity . " " . Source . " " . Text)
	if State["logfails"]
		throw Error("disk full")
}
NativeSystemUiLanguageCode() => "xx"
SecondLaunchMessage(Language, Reason) => Language . "/" . Reason
Ui_MsgBox(Text, Title, Options) {
	Out("box " . Text . " <" . Title . "> " . Options)
	return State["box"]
}
Run(Command, Folder, *) => Out("run " . Command . " | " . (Folder == A_InitialWorkingDir ? "initial" : Folder))

Session(Name, Text) {
	Path := CHILD_OUT . "." . Name
	if FileExist(Path)
		FileDelete(Path)
	FileAppend(Text, Path, "UTF-8-RAW")
	return Path
}
Show(Owner) {
	Line := ""
	for Key, Value in Owner
		Line .= Key . "=" . Value . ";"
	Out("owner " . Line)
}

Paths() {
	for Root in ["C:\Data", "C:\Data\", "C:\Data/", "C:\Data\/"] {
		EnvSet("LOCALAPPDATA", Root)
		for Path in SecondLaunch_SessionPaths()
			Out(Path)
	}
}
Files() {
	Show(SecondLaunch_OwnerIn(CHILD_OUT . ".absent"))
	Show(SecondLaunch_OwnerIn(Session("junk", "junk")))
	Show(SecondLaunch_OwnerIn(Session("empty", "")))
	Show(SecondLaunch_OwnerIn(Session("full", "pid:5 890123456x")))
	Show(SecondLaunch_OwnerIn(Session("over", "pid:5 890123456xy")))
	Path := Session("locked", "pid:5")
	Lock := FileOpen(Path, "r -rwd")
	Show(SecondLaunch_OwnerIn(Path))
	Lock.Close()
}
Order() {
	Gone := Session("gone", "pid:5")
	Junk := Session("junk", "junk")
	Absent := CHILD_OUT . ".absent"
	for Paths in [[], [Absent], [Junk, Absent], [Absent, Junk], [Junk, Gone], [Gone, Junk]]
		Show(SecondLaunch_Owner(Paths))
}
Identify() {
	global State
	State["handles"][5] := 900
	State["windows"] := [[31, 4, "other"], [32, 5, "the title"]]
	Path := Session("owner", "pid:5")
	Show(SecondLaunch_Owner([Path, CHILD_OUT . ".never"]))
	State["refusal"] := "not_this_application"
	Show(SecondLaunch_OwnerIn(Path))
	State["refusal"] := "", State["throw"] := "boom"
	Show(SecondLaunch_OwnerIn(Path))
	State["throw"] := "", State["times"] := 0
	Show(SecondLaunch_OwnerIn(Path))
}
Ask() {
	global State
	Out(SecondLaunch_Ask(Map("window", 64)))
	State["post"] := 0
	Out(SecondLaunch_Ask(Map("window", 64)))
	State["error"] := 1400
	Out(SecondLaunch_Ask(Map("window", 64)))
}
Windows() {
	global State
	Out(SecondLaunch_MainWindow(7, &Title := "stale") . " <" . Title . ">")
	State["windows"] := [[31, 4, "a"], [32, 7, "the title"], [33, 7, "second"]]
	Out(SecondLaunch_MainWindow(7, &Title) . " <" . Title . ">")
	Out(SecondLaunch_MainWindow(8, &Title) . " <" . Title . ">")
	State["windows"] := [[34, "", "gone"], [35, 1, ""]]
	Out(SecondLaunch_MainWindow(1, &Title) . " <" . Title . ">")
}
Facts() {
	global State
	Out(SecondLaunch_WindowsSession(9))
	Out(SecondLaunch_CreationTime(77))
	Out(SecondLaunch_FileWriteTime("C:\f"))
	Out(SecondLaunch_ImagePath(88))
	State["pidfail"] := 1, State["times"] := 0, State["attrs"] := 0, State["image"] := 0
	for Read in [() => SecondLaunch_WindowsSession(9), () => SecondLaunch_CreationTime(77),
			() => SecondLaunch_FileWriteTime("C:\f"), () => SecondLaunch_ImagePath(88)] {
		try Read.Call()
		catch OSError as Err
			Out("OSError " . Err.Number . " in " . Err.What . " " . Err.Extra)
	}
}
Product() {
	global State
	Out("<" . SecondLaunch_ProductName("C:\a.exe") . ">")
	State["translation_length"] := 3
	Out("<" . SecondLaunch_ProductName("C:\a.exe") . ">")
	State["translation_length"] := 5, State["product_length"] := 0
	Out("<" . SecondLaunch_ProductName("C:\a.exe") . ">")
	for Key in ["product", "translation", "verread", "versize"] {
		State["product_length"] := 9, State[Key] := 0
		Out("<" . SecondLaunch_ProductName("C:\a.exe") . ">")
	}
}
PortsRun() {
	global State
	State["handles"][5] := 900
	EnvSet("LOCALAPPDATA", CHILD_OUT . ".la")
	Ports := SecondLaunch_Ports(70)
	Out(Ports.Count . " " . Ports["wait"].Call(250))
	DirCreate(CHILD_OUT . ".la\Older\control")
	FileAppend("junk", CHILD_OUT . ".la\Older\control\session.json", "UTF-8-RAW")
	Show(Ports["owner"].Call())
	DirDelete(CHILD_OUT . ".la", true)
	Out(Ports["ask"].Call(Map("window", 64)))
	Ports["close"].Call(Map("handle", 33, "window", 64))
	Ports["log"].Call("a line")
	State["logfails"] := 1
	Ports["log"].Call("lost")
	Before := A_TickCount
	Now := Ports["now"].Call()
	Out(Now >= Before && Now <= A_TickCount ? "now is the tick" : "now " . Now)
}
Box() {
	global State
	Out(SecondLaunch_ShowRefusal("denied"))
	Out(SecondLaunch_ShowRefusal("still_running", true))
	State["box"] := "OK"
	Out(SecondLaunch_ShowRefusal("denied", true))
	State["box"] := "Cancel"
	Out(SecondLaunch_ShowRefusal("denied", true))
}
Relaunch() {
	SetWorkingDir(A_WinDir)
	SecondLaunch_Relaunch()
}

ChildMain(Map("paths", Paths, "files", Files, "order", Order, "identify", Identify, "ask", Ask,
	"windows", Windows, "facts", Facts, "product", Product, "ports", PortsRun, "box", Box, "relaunch", Relaunch))
