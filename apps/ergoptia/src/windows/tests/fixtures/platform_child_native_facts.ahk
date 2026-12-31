; tests/fixtures/platform_child_native_facts.ahk

; ==============================================================================
; MODULE: Time Zone, Language And Raw Input Fixture
; DESCRIPTION:
; Loads time_zone.ahk, languages.ahk with locale.ahk, and raw_input.ahk over a recorder standing for
; kernel32, user32 and hid: each call writes the values a scenario sets.
; ==============================================================================

#Include %A_LineFile%\..\platform_child_common.ahk
#Include %A_LineFile%\..\..\..\platform\system\time_zone.ahk
#Include %A_LineFile%\..\..\..\platform\system\languages.ahk
#Include %A_LineFile%\..\..\..\gestures\adapters\touchpad_hid.ahk
#Include %A_LineFile%\..\..\..\platform\system\raw_input.ahk

global State := Map("tz", 0, "bias", -60, "standard", 5, "daylight", -30, "zone", 1, "ok", 1, "language", 0x040C,
	"length", 3, "register", 1, "raw", [], "size", 0, "size2", 1, "type", 2, "devinfo", 1, "page", 0x0D,
	"status", 0x00110000, "value", 1234, "buttons", [], "module", 5, "proc", 7, "usages", 8, "got", 2, "keyboards", [])

LoggerWarn(Source, *) => Out("warn " . Source)

DllCall(Name, A*) {
	global State
	if Name is Integer
		return Hid(Name, A)
	switch Name {
		case "Kernel32\GetTimeZoneInformation":
			Out("tz " . A[2].Size)
			NumPut("Int", State["bias"], A[2], 0)
			NumPut("Int", State["standard"], A[2], 84)
			NumPut("Int", State["daylight"], A[2], 168)
			return State["tz"]
		case "Kernel32\GetDynamicTimeZoneInformation":
			Out("zone " . A[2].Size)
			A_LastError := 3
			return State["zone"]
		case "Kernel32\SystemTimeToTzSpecificLocalTime", "Kernel32\SystemTimeToTzSpecificLocalTimeEx":
			Out(StrSplit(Name, "\")[2] . " " . (IsObject(A[2]) ? "zone" : A[2]) . " " . NumGet(A[4], 0, "UShort") . " " . A[6].Size)
			NumPut("UShort", 1999, A[6], 0)
			A_LastError := 13
			return State["ok"]
		case "Kernel32\TzSpecificLocalTimeToSystemTimeEx":
			Out("toutc zone " . NumGet(A[4], 0, "UShort") . " " . A[6].Size)
			NumPut("UShort", 2001, A[6], 0)
			A_LastError := 13
			return State["ok"]
		case "Kernel32\GetUserDefaultUILanguage":
			return State["language"]
		case "Kernel32\GetLocaleInfoW":
			Out("locale " . A[2] . " " . A[4] . " " . A[6].Size . " " . A[8])
			StrPut("fr", A[6], "UTF-16")
			return State["length"]
		case "User32\GetKeyboardLayoutList":
			Out("keyboards " . A[2])
			if !A[2]
				return State["keyboards"].Length
			for Index, Layout in State["keyboards"]
				NumPut("Ptr", Layout, A[4], (Index - 1) * A_PtrSize)
			return A[2]
		case "User32\RegisterRawInputDevices":
			Device := A[2]
			Out("register " . NumGet(Device, 0, "UShort") . " " . NumGet(Device, 2, "UShort") . " "
				. NumGet(Device, 4, "UInt") . " " . NumGet(Device, 8, "Ptr") . " count " . A[4] . " size "
				. (A[6] - A_PtrSize) . " buffer " . (Device.Size - A_PtrSize))
			A_LastError := 87
			return State["register"]
		case "User32\GetRawInputData":
			return RawData(A)
		case "User32\GetRawInputDeviceInfoW":
			return DeviceInfo(A)
		case "Hid\HidP_GetCaps":
			Out("caps " . A[2] . " " . A[4].Size)
			NumPut("UShort", 5, "UShort", 13, "UShort", 27, A[4], 0)
			NumPut("UShort", 9, A[4], 48)
			return State["status"]
		case "Hid\HidP_GetValueCaps":
			Out("valuecaps " . A[2] . " " . A[4].Size . " " . %A[6]% . " " . A[8])
			%A[6]% := State["got"]
			return State["status"]
		case "Kernel32\GetModuleHandleW":
			Out("module " . A[2])
			A_LastError := 126
			return State["module"]
		case "Kernel32\GetProcAddress":
			Out("proc " . A[2] . " " . A[4])
			A_LastError := 127
			return A[4] == "HidP_GetUsageValue" ? State["proc"] : State["usages"]
	}
	throw Error("Unexpected native call " . Name)
}

; A RAWINPUT: header, then dwSizeHid, dwCount and the reports.
RawData(A) {
	global State
	Size := %A[8]%
	Out("raw " . A[2] . " " . A[4] . " " . (IsObject(A[6]) ? "buffer " . A[6].Size : "size-only") . " " . Size
		. " header " . A[10])
	A_LastError := 122
	if !IsObject(A[6]) {
		%A[8]% := State["size"]
		return 0
	}
	if A[6].Size < State["size"]
		return 0xFFFFFFFF
	if State["size2"] == 0
		return 0xFFFFFFFF
	Header := 8 + 2 * A_PtrSize
	NumPut("UInt", State["type"], A[6], 0)
	NumPut("Ptr", 4321, A[6], 8)
	NumPut("UInt", 11, "UInt", 3, A[6], Header)
	return 40
}

DeviceInfo(A) {
	global State
	Command := A[4]
	if !IsObject(A[6]) && Command == 0x20000005 {
		Out("preparsed size " . A[2])
		%A[8]% := State["size"]
		return 0
	}
	if Command == 0x20000005 {
		Out("preparsed " . A[2] . " " . A[6].Size . " " . %A[8]%)
		A_LastError := 6
		return State["size2"] ? 5 : 0xFFFFFFFF
	}
	Out("info " . A[2] . " " . Command . " " . A[6].Size . " " . NumGet(A[6], 0, "UInt") . " " . %A[8]%)
	NumPut("UInt", State["type"], A[6], 4)
	NumPut("UShort", State["page"], "UShort", 5, A[6], 20)
	A_LastError := 6
	return State["devinfo"] ? 32 : 0xFFFFFFFF
}

; The two HidP entry points, called by address.
Hid(Address, A) {
	global State
	if Address == 7 {
		Out("value " . A[2] . " " . A[4] . " " . A[6] . " " . A[8] . " " . A[12] . " " . A[14] . " " . A[16])
		%A[10]% := State["value"]
		return State["status"]
	}
	Out("usages " . A[2] . " " . A[4] . " " . A[6] . " " . A[8].Size . " " . %A[10]% . " " . A[12] . " " . A[14] . " " . A[16])
	for Index, Button in State["buttons"]
		NumPut("UShort", Button, A[8], (Index - 1) * 2)
	%A[10]% := State["buttons"].Length
	return State["status"]
}

Attempt(Read) {
	try Out(Read.Call())
	catch OSError as Err
		Out("OSError " . Err.Number . " " . Err.Extra)
	catch Error as Err
		Out(Err.Message)
}

Offsets() {
	global State
	for Vector in [[0, -60], [1, -60], [2, -60], [3, -60], [0xFFFFFFFF, -60], [2, 300]] {
		State["tz"] := Vector[1], State["bias"] := Vector[2]
		Out("<" . NativeTimeZoneOffsetMinutesEast() . ">")
	}
	State["bias"] := "not a number"
	Out("<" . NativeTimeZoneOffsetMinutesEast() . ">")
}
Zones() {
	global State
	Utc := Buffer(16, 0)
	NumPut("UShort", 2020, Utc)
	Zone := NativeDynamicTimeZone()
	Out(Zone.Size)
	Out(NumGet(NativeZoneLocalFromUtc(Zone, Utc, "a"), 0, "UShort"))
	Out(NumGet(NativeZoneLocalFromUtc(0, Utc, "b"), 0, "UShort"))
	Out(NumGet(NativeZoneUtcFromLocal(Zone, Utc, "c"), 0, "UShort"))
	State["ok"] := 0, State["zone"] := 0xFFFFFFFF
	Attempt(() => NativeDynamicTimeZone())
	Attempt(() => NativeZoneLocalFromUtc(0, Utc, "that instant"))
	Attempt(() => NativeZoneUtcFromLocal(Zone, Utc, "that time"))
	State["zone"] := 0
	Out(NativeDynamicTimeZone().Size)
}
Language() {
	global State
	Out("<" . NativeSystemUiLanguageCode() . ">")
	for Length in [2, 1, 0] {
		State["length"] := Length
		Out("<" . NativeSystemUiLanguageCode() . ">")
	}
	State["language"] := 0
	Out("<" . NativeSystemUiLanguageCode() . ">")
	State["language"] := "broken", State["length"] := "broken"
	Out("<" . NativeSystemUiLanguageCode() . ">")
}
Languages() {
	global State
	Show() => Out("<" . NativeSystemLanguages().Length . ">")
	Show()
	; A layout holds its language in the low word, whatever the high one is.
	State["keyboards"] := [0x040C0407, -0x0FFFFBF7]
	Show()
	State["keyboards"] := "broken"
	Show()
}
Register() {
	global State
	RawInput_Register(13, 5, 256, 4321)
	State["register"] := 0
	Attempt(() => RawInput_Register(1, 2, 1, 0))
}
Reports() {
	global State
	Reader := RawInputReceiver()
	Show() {
		Got := Reader.Read(99)
		if IsObject(Got)
			Out("device " . Got.device . " size " . Got.size . " count " . Got.count . " at " . (Got.ptr - Reader._buffer.Ptr))
		else
			Out("<" . Got . ">")
	}
	Show()
	State["type"] := 0
	Show()
	State["type"] := 2, State["size"] := 2000
	Show()
	Show()
	State["size2"] := 0
	Attempt(() => Reader.Read(99))
	State["size"] := 0, Reader := RawInputReceiver()
	A_LastError := 122
	Attempt(() => Reader.Read(99))
}
Descriptor() {
	global State
	Attempt(() => RawInput_PreparsedData(31))
	State["size"] := 48
	Out(RawInput_PreparsedData(31).Size)
	State["size2"] := 0
	Attempt(() => RawInput_PreparsedData(31))
	Out(RawInput_DigitizerUsage(32))
	State["type"] := 1
	Out(RawInput_DigitizerUsage(32))
	State["type"] := 2, State["page"] := 1
	Out(RawInput_DigitizerUsage(32))
	State["type"] := 0, State["page"] := 1
	Out(RawInput_DigitizerUsage(32))
	State["devinfo"] := 0
	Attempt(() => RawInput_DigitizerUsage(32))
}
Caps() {
	global State
	Parsed := RawInput_HidCaps(64)
	Line := ""
	for Key, Value in Parsed
		Line .= Key . "=" . Value . ";"
	Out(Line)
	Out(RawInput_HidValueCaps(64, 3, &Got).Size . " got " . Got)
	Out(RawInput_HidValueCaps(64, 1, &Got).Size)
	Out(RawInput_HidValueCaps(64, 0, &Got).Size)
	State["status"] := 0xC0110001
	Attempt(() => RawInput_HidCaps(64))
	Attempt(() => RawInput_HidValueCaps(64, 1, &Ignored))
}
Values() {
	global State
	Reader := RawInputHidReader(640)
	Reader.Point(5000, 27)
	Out(Reader.Value(1, 0x30, 2))
	State["status"] := 0xC0110004
	Out("<" . Reader.Value(1, 0x31, 3) . ">")
	Out(Reader.Tip(2))
	State["status"] := 0xC0110007
	Attempt(() => Reader.Value(13, 81, 4))
	Attempt(() => Reader.Tip(4))
	State["status"] := 0x00110000
	for Buttons in [[], [0x42], [0x47], [1, 0x42], [0x47, 0x42]] {
		State["buttons"] := Buttons
		Out(Reader.Tip(2) . " " . Reader.Confident(3))
	}
}
NoEntryPoint() {
	global State
	State["proc"] := 0
	Attempt(() => RawInputHidReader(1))
	State["proc"] := 7, State["usages"] := 0
	Attempt(() => RawInputHidReader(1))
}
NoModule() {
	global State
	State["module"] := 0
	Attempt(() => RawInputHidReader(1))
}

ChildMain(Map("offsets", Offsets, "zones", Zones, "language", Language, "languages", Languages, "register", Register, "reports", Reports,
	"descriptor", Descriptor, "caps", Caps, "values", Values, "noproc", NoEntryPoint, "nomodule", NoModule))
