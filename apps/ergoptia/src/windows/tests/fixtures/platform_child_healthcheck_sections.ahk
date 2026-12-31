; tests/fixtures/platform_child_healthcheck_sections.ahk

; ==============================================================================
; MODULE: Diagnostics Sections Fixture
; DESCRIPTION:
; Loads the diagnostics collectors over a machine that answers everything or
; refuses everything, and tells each section whole. The optional owners (the
; navigation hook, the metrics and the AI menu) are not loaded here.
; ==============================================================================

#Include %A_LineFile%\..\platform_child_common.ahk
#Include %A_LineFile%\..\..\..\diagnostics\ui\healthcheck\helpers.ahk

; Whether the machine answers, and what each stand-in is told to do.
global Known := true, Held := "", LogsFolder := "C:\logs\", Layout := 0x40C, Windows := [], Memory := 72
global Handles := 1, Silent := "", _SharedDir := ""

Answer(Name, Value) {
	global Known
	if !Known
		throw Error("no " . Name)
	return Value
}
; The product's name in a label is told as « the driver ».
LoggerWarn(Module, Template, Args*) => Out(RegExReplace("warn " . Module . " " . Format(Template, Args*),
	"the E\w+ (version|memory):", "the driver's $1:"))
LoggerTodayLogPath() => LogsFolder = "" ? "" : LogsFolder . "today.log"
LoggerTodayErrorsPath() => LogsFolder = "" ? "" : LogsFolder . "errors.log"
LoggerLogsDir() => LogsFolder
CrashReport_Dir() => Answer("crash", "C:\logs\crash")
Updater_CurrentVersion() => Answer("version", "9.9.9")
DiagSnapshot_ResolveCommit(*) => Map("commit", "abc", "source", "test")
DiagSnapshot_NativeArchitecture() => Answer("arch", "x64")
DiagSnapshot_OsInfo() => Map("os", "Test OS", "os_version", "1")
KS_ResolveKeyboardLayout() => Layout
KS_IsDown(Key) => Key = Held
KS_AltGrKeyName() => "SC138"
GetKeyState(Key, Mode) => Key = Held && Mode = "T"
IsCategoryGated(Name) => InStr("Hotstrings Shortcuts TapHolds Layout", Name) = InStr("Hotstrings Shortcuts TapHolds Layout", Held)
RegRead(Key, Name, Fallback?) {
	if Known
		return " " . Name . " "
	if (IsSet(Fallback) && Silent != "RegRead")
		return Fallback
	throw Error("no " . Name)
}
EnvGet(Name) => Known ? "16" : "many"
MonitorGetPrimary() => Answer("screen", 1)
MonitorGetCount() => 1
MonitorGet(Index, &Left, &Top, &Right, &Bottom) {
	Left := 100, Top := 50, Right := 1100, Bottom := 850
}
DriveGetSpaceFree(Path) {
	Out("disk " . Path)
	return Answer("disk", 2)
}
WIGetAll() => Answer("apps", Windows)

DllCall(Name, Args*) {
	global Handles
	if (Name = "GetCurrentProcess")
		return -1
	if (Name = "GetRawInputDeviceList") {
		if (Silent = Name)
			return -1
		if (Args[2] = 0) {
			%Args[4]% := 1
			return 0
		}
		NumPut("Ptr", 7, Args[2], 0), NumPut("UInt", 1, Args[2], A_PtrSize)
		return Handles
	}
	if (Name = "GetRawInputDeviceInfoW") {
		if (Args[6] = 0)
			%Args[8]% := 6
		else if (Silent != Name)
			StrPut("\\?\a", Args[6], "UTF-16")
		return Silent = Name ? -1 : 5
	}
	if (Name = "CreateFileW" || Name = "CloseHandle" || Name = "hid\HidD_GetProductString")
		return 1
	Answer(Name, 0)
	if (Name = "GlobalMemoryStatusEx") {
		NumPut("UInt64", 8000, Args[2], 8), NumPut("UInt64", 3000, Args[2], 16)
	} else if (Name = "K32GetProcessMemoryInfo") {
		Out("counters " . Args[1] . " " . Args[2] . " " . Args[3] . " " . NumGet(Args[4], 0, "UInt") . " " . Args[4].Size
			. " " . Args[5] . " " . Args[6])
		NumPut("UPtr", 4096, Args[4], 16)
	} else {
		Out("locale " . Args[1] . " " . Args[3] . " " . Args[4])
		StrPut("xx-XX", Args[2], "UTF-16")
	}
	return 1
}

Tell(Name, Section) {
	Line := Name . ":"
	for Key, Value in Section {
		if (Value is Array) {
			Text := ""
			for Item in Value
				Text .= "[" . Item . "]"
			Value := Text
		}
		if (Key != "app_dir" && Key != "elevated")
			Line .= " " . Key . "=" . Value
	}
	Out(Line)
}

Sections() {
	global _ConfigDir, UPDATER_CHANNEL
	Tell("paths", _HealthCheck_Paths("reports"))
	Tell("versions", _HealthCheck_Versions())
	Tell("hardware", _HealthCheck_Hardware())
	Tell("system", _HealthCheck_System(true, 60))
}
Whole() {
	global _ConfigDir := "C:\cfg\", UPDATER_CHANNEL := "beta", Windows
	Windows := [Map("windowTitle", "t", "appId", "alpha.exe"), Map("windowTitle", "t", "appId", "Beta.exe")]
	Sections()
}
Refusing() {
	global Known := false, LogsFolder := "", Layout := 0, Silent := "RegRead"
	Out(_HealthCheck_Hardware().Count)
	Silent := ""
	Sections()
	LogsFolder := "C:\logs\"
	Tell("system", _HealthCheck_System(true, 60))
}

Keys() {
	global Held
	for Key in ["Shift", "Ctrl", "LAlt", "SC138", "LWin", "RWin", "CapsLock"] {
		Held := Key
		Line := Key . ":"
		for Name, Value in _HealthCheck_Input()
			if (Value || Name = "hook_installed")
				Line .= " " . Name
		Out(Line)
	}
	Refuse() {
		throw Error("no hook")
	}
	Out(_HealthCheck_Input(Refuse)["hook_installed"])
}

Switches() {
	global Held
	for Category in ["Hotstrings", "Shortcuts", "TapHolds", "Layout"] {
		Held := Category
		Line := Category . ":"
		for Item in _HealthCheck_Features()["items"]
			if Item["enabled"]
				Line .= " " . Item["id"]
		Out(Line)
	}
	Owner := _HealthCheck_LlmOwner()
	Out(Type(Owner) . Owner)
}

Devices() {
	global Silent, Handles
	Count() => Out(_HealthCheck_Peripherals(true)["items"].Length)
	Item := _HealthCheck_Peripherals(true)["items"][1]
	Out(Item["kind"] . " named " . Item.Has("name"))
	Silent := "GetRawInputDeviceInfoW", Count()
	Out("<" . _HealthCheck_RawInputName(7) . ">")
	Silent := "GetRawInputDeviceList", Count()
	Silent := "", Handles := 0, Count()
}

Apps() {
	global Windows := [Map("windowTitle", "t", "appId", "mutated")]
	Out(_HealthCheck_RunningApps().Length)
	Windows := []
	Out(_HealthCheck_RunningApps().Length)
}

JsonParse(Text) => Text = "none" ? Map("max_entries", 5) : Map("max_entries", 5, "errors_tail_max_bytes", 6)
FileRead(Path, Options) => (Out("read " . Path), _SharedDir)
Limits() {
	global _SharedDir := "none"
	try _HealthCheck_RecentIssueLimits()
	catch as Err
		Out(Err.Message)
	_SharedDir := "both"
	loop 2
		Out(_HealthCheck_RecentIssueLimits()["tail_max_bytes"])
}

ChildMain(Map("whole", Whole, "refusing", Refusing, "keys", Keys, "switches", Switches, "devices", Devices,
	"apps", Apps, "limits", Limits))
