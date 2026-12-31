; tests/fixtures/platform_child_healthcheck.ahk

; ==============================================================================
; MODULE: Diagnostics Collector Fixture
; DESCRIPTION:
; Loads the diagnostics collectors over recorders standing for the registry, the
; monitors, the window list and the raw input calls they read, so one known
; machine can be described to them.
; ==============================================================================

#Include %A_LineFile%\..\platform_child_common.ahk
#Include %A_LineFile%\..\..\..\diagnostics\ui\healthcheck\helpers.ahk

global Registry := Map()
global Devices := []
global Product := Map()
global Layout := 0
; The one native call Windows refuses, "" for none.
global Refused := ""
global _SharedDir := ""

LoggerWarn(*) => 0
LoggerDebug(*) => 0
LoggerError(*) => 0
RegRead(Key, Name, Fallback?) {
	global Registry
	if Registry.Has(Key . "|" . Name)
		return Registry[Key . "|" . Name]
	if IsSet(Fallback)
		return Fallback
	throw OSError(2, -1, "RegRead")
}
Updater_CurrentVersion() => "9.9.9"
DiagSnapshot_ResolveCommit(*) => Map("commit", "abc", "source", "test")
DiagSnapshot_NativeArchitecture() => "x64"
DiagSnapshot_OsInfo() => Map("os", "Test OS", "os_version", "1")
KS_ResolveKeyboardLayout() => Layout
MonitorGetPrimary() => 2
MonitorGetCount() => 2
MonitorGet(Index, &Left, &Top, &Right, &Bottom) {
	Left := 0, Top := 0, Right := 1000 * Index, Bottom := 500 * Index
}
WIGetAll() => [Map("windowTitle", "b", "appId", "beta.exe"), Map("windowTitle", "", "appId", "hidden.exe"),
	Map("windowTitle", "a", "appId", "alpha.exe"), Map("windowTitle", "b2", "appId", "beta.exe")]

; The driver's parser makes native calls of its own; the two bounds are all the
; scenarios need of it.
JsonParse(Text) {
	Data := Map()
	for Key in ["errors_tail_max_bytes", "max_entries"]
		if RegExMatch(Text, Chr(34) . Key . Chr(34) . ": (\d+)", &Found)
			Data[Key] := Integer(Found[1])
	return Data
}

DllCall(Name, Args*) {
	global Devices, Product, Refused
	if (Name == Refused && !(Name == "GetRawInputDeviceList" && Args[2] = 0)) {
		A_LastError := 5
		return Name == "GetRawInputDeviceList" ? -1 : 0
	}
	switch Name {
		case "GetRawInputDeviceList":
			if Args[2] = 0 {
				%Args[4]% := Devices.Length
				return 0
			}
			for Index, Device in Devices {
				Offset := (Index - 1) * A_PtrSize * 2
				NumPut("Ptr", Index, Args[2], Offset)
				NumPut("UInt", Device["type"], Args[2], Offset + A_PtrSize)
			}
			return Devices.Length
		case "GetRawInputDeviceInfoW":
			Path := Devices[Args[2]]["path"]
			if Args[6] = 0 {
				%Args[8]% := Path == "" ? 0 : StrLen(Path) + 1
				return 0
			}
			StrPut(Path, Args[6], "UTF-16")
			return StrLen(Path)
		case "CreateFileW":
			; Everything after the path: access, sharing, security, creation, flags, template.
			Text := "open"
			Loop Args.Length - 2
				Text .= " " . Args[A_Index + 2]
			Out(Text)
			return Product.Has(Args[2]) ? 7 : -1
		case "hid\HidD_GetProductString":
			Out("product " . Args[1] . " " . Args[2] . " " . Args[6])
			Answer := Product[Product["last"]]
			if Answer != ""
				StrPut(Answer, Args[4], "UTF-16")
			return Answer != "no"
		case "CloseHandle":
			Out("close " . Args[1] . " " . Args[2])
			return 1
		case "GlobalMemoryStatusEx":
			NumPut("UInt64", 8000, Args[2], 8)
			NumPut("UInt64", 3000, Args[2], 16)
			return 1
		case "GetCurrentProcess":
			return -1
		case "GetUserDefaultLocaleName":
			Out("locale buffer " . Args[2].Size . " " . Args[4])
			StrPut("xx-XX", Args[2], "UTF-16")
			return 6
	}
	throw Error("Unexpected native call " . Name)
}

_Item(Item) {
	Line := ""
	for Key in ["bus", "kind", "vendor_id", "product_id", "name"]
		if Item.Has(Key)
			Line .= Key . "=" . Item[Key] . " "
	return RTrim(Line)
}

_List(Detailed) {
	Found := _HealthCheck_Peripherals(Detailed)
	Out("items " . Found["items"].Length)
	for Item in Found["items"]
		Out(_Item(Item))
}

Peripherals() {
	global Devices
	_List(false)
	Devices := [Map("type", 1, "path", "\\?\HID#VID_046D&PID_C31C#1"), Map("type", 0, "path", "\\?\HID#BTHLE#2"),
		Map("type", 2, "path", "\\?\HID#VID_1111&PID_2222#3"), Map("type", 1, "path", ""),
		Map("type", 1, "path", "\\?\HID#VID_ABCD#5")]
	_List(false)
}

ProductNames() {
	global Product
	Product["\\?\a"] := "  Board  ", Product["last"] := "\\?\a"
	Out("<" . _HealthCheck_HidProductName("\\?\a") . ">")
	Product["last"] := "\\?\b", Product["\\?\b"] := ""
	Out("<" . _HealthCheck_HidProductName("\\?\b") . ">")
	Product["last"] := "\\?\c", Product["\\?\c"] := "no"
	Out("<" . _HealthCheck_HidProductName("\\?\c") . ">")
	Out("<" . _HealthCheck_HidProductName("\\?\none") . ">")
}

NamedDevices() {
	global Devices, Product
	Path := "\\?\HID#VID_046D&PID_C31C#1"
	Devices := [Map("type", 1, "path", Path)]
	Product[Path] := "Board", Product["last"] := Path
	_List(true)
}

WebView() {
	global Registry, HC_WEBVIEW2_CLIENT
	Machine := "HKLM\SOFTWARE\WOW6432Node\Microsoft\EdgeUpdate\Clients\" . HC_WEBVIEW2_CLIENT
	Native := "HKLM\SOFTWARE\Microsoft\EdgeUpdate\Clients\" . HC_WEBVIEW2_CLIENT
	User := "HKCU\Software\Microsoft\EdgeUpdate\Clients\" . HC_WEBVIEW2_CLIENT
	Out("<" . _HealthCheck_WebView2Version() . ">")
	Out(_HealthCheck_Versions().Has("webview"))
	Registry[Machine . "|pv"] := "0.0.0.0", Registry[User . "|pv"] := "1.2.3"
	Out(_HealthCheck_WebView2Version())
	Registry[Native . "|pv"] := "2.0"
	Out(_HealthCheck_Versions()["webview"])
}

Machine() {
	global Registry
	Bios := "HKLM\HARDWARE\DESCRIPTION\System\BIOS"
	Registry[Bios . "|SystemManufacturer"] := "Maker", Registry[Bios . "|SystemProductName"] := "Model X"
	Hardware := _HealthCheck_Hardware()
	Out(Hardware["model"])
	Out(Hardware["ram_total"])
	for Display in Hardware["displays"]
		Out(Display)
	Out(Hardware.Has("cpu"))
}

Apps() {
	Listed := ""
	for Name in _HealthCheck_RunningApps()
		Listed .= "[" . Name . "]"
	Out(Listed)
}

Locale() {
	Out(_HealthCheck_LocaleName())
}

; Reads the recent-issue bounds from a shared tree of the scenario's own.
_Limits(Content) {
	global _SharedDir, CHILD_OUT
	_SharedDir := CHILD_OUT . ".shared"
	DirCreate(_SharedDir . "\diagnostics\data")
	FileAppend(Content, _SharedDir . "\diagnostics\data\recent_issues.json", "UTF-8-RAW")
	try {
		Limits := _HealthCheck_RecentIssueLimits()
		Out(Limits["tail_max_bytes"] . " " . Limits["max_entries"])
	} catch ValueError as Err
		Out(StrReplace(Err.Message, _SharedDir, "SHARED"))
}

SmallestLimits() {
	_Limits('{"errors_tail_max_bytes": 1, "max_entries": 1}')
}

ZeroLimit() {
	_Limits('{"errors_tail_max_bytes": 1, "max_entries": 0}')
}

NoCount() {
	_Limits('{"errors_tail_max_bytes": 1}')
}

; What the error of a refused query names: the reader, the call and Windows' code.
RefusedQueries() {
	global Devices, Refused
	Devices := [Map("type", 1, "path", "\\?\HID#VID_046D&PID_C31C#1")]
	for Row in [["GlobalMemoryStatusEx", _HealthCheck_Memory],
		["K32GetProcessMemoryInfo", _HealthCheck_ProcessMemory],
		["GetUserDefaultLocaleName", _HealthCheck_LocaleName],
		["GetRawInputDeviceList", _HealthCheck_Peripherals.Bind(false)]] {
		Refused := Row[1]
		try {
			Row[2].Call()
			Out(Refused . " raised nothing")
		} catch OSError as Err
			Out(Err.What . " " . Err.Extra . " " . Err.Number)
	}
}

ChildMain(Map("refused", RefusedQueries, "smallest", SmallestLimits, "zero", ZeroLimit, "uncounted", NoCount, "peripherals", Peripherals, "names", ProductNames, "named", NamedDevices, "webview", WebView,
	"machine", Machine, "apps", Apps, "locale", Locale))
