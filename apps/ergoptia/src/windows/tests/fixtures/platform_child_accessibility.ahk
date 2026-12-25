; tests/fixtures/platform_child_accessibility.ahk

; ==============================================================================
; MODULE: System Accessibility Fixture
; DESCRIPTION:
; Loads platform/system/accessibility.ahk over recorders for user32, the
; registry and the annotation calls, so no session setting is ever written.
; ==============================================================================

#Include %A_LineFile%\..\platform_child_common.ahk
#Include %A_LineFile%\..\..\..\platform\system\accessibility.ahk

global State := Map("spi", 1, "flags", 0, "reader", 0, "window", 1, "guid", 0, "scale", 100, "color", 0x00332211,
	"refuse", false)
global Guids := Map()
global Quiet := false

DllCall(Name, A*) {
	global State, Guids, Quiet
	if Quiet
		return 1
	switch Name {
		case "SystemParametersInfoW":
			Action := A[2]
			if (Action == 0x42) {
				Out("contrast " . A[4] . " " . A[6].Size . " " . NumGet(A[6], 0, "UInt") . " " . A[8])
				NumPut("UInt", State["flags"], A[6], 4)
			} else if (Action == 0x46) {
				Out("reader " . A[4] . " " . A[8])
				NumPut("Int", State["reader"], A[6])
			} else
				Out("set " . Action . " " . A[4] . " " . A[6] . " " . A[8])
			return State["spi"]
		case "GetSysColor":
			Out("color " . A[2])
			return State["color"]
		case "IsWindow":
			return A[2] == State["window"]
		case "ole32\CLSIDFromString":
			Guids[A[4].Ptr] := A[2]
			return State["guid"]
		case "NotifyWinEvent":
			Out(Format("event 0x{:X} {} {} {}", A[2], A[4], A[6], A[8]))
			return 0
	}
	throw Error("Unexpected native call " . Name)
}
ComCall(Slot, Services, A*) {
	global State, Guids
	if State["refuse"]
		throw Error("refused")
	Line := "annotate slot " . Slot . " " . Type(Services) . " " . A[2] . " " . A[4] . " " . A[6] . " " . Guids[A[8].Ptr]
		. " " . A[9]
	Value := A[10]
	Line .= IsObject(Value) ? " type " . NumGet(Value, 0, "UShort") . " value " . NumGet(Value, 8, "Int")
		. " size " . Value.Size : " " . Value
	Out(Line . " of " . A.Length)
}
RegRead(Key, ValueName, Default) {
	global State
	Out("registry " . Key . " " . ValueName . " " . Default)
	if (State["scale"] == "denied")
		throw OSError(5)
	return State["scale"]
}
LoggerWarn(Source, Text, Args*) => Out("warn " . Source . " " . Text)

Contrast() {
	global State
	for Flags in [0, 1, 2, 3] {
		State["flags"] := Flags
		Out(A11ySystem_HighContrastOn())
	}
	State["spi"] := 0
	Out(A11ySystem_HighContrastOn())
}
ReaderFlag() {
	global State
	for Value in [0, 1, 2] {
		State["reader"] := Value
		Out(A11ySystem_ScreenReaderOn())
	}
	State["spi"] := 0
	Out(A11ySystem_ScreenReaderOn())
}
Announcement() {
	global State, Quiet
	Held := A11yUiaAnnouncement()
	Out("held")
	Held := 0
	Out("released")
	State["spi"] := 0
	_A11ySystem_SetScreenReader(true)
	State["spi"] := 1
	A11ySystem_AnnounceUiaUse()
	Out("again")
	A11ySystem_AnnounceUiaUse()
	Quiet := true
}
Scale() {
	global State
	for Value in [99, 100, 101, 150, 224, 225, 226, "175", "large", "", "denied"] {
		State["scale"] := Value
		Out(A11ySystem_TextScalePercent())
	}
}
Colors() {
	global State
	Out(A11ySystem_SysColorHex(23))
	State["color"] := 0x00000A0B
	Out(A11ySystem_SysColorHex(24))
	State["color"] := 0x00332211, State["flags"] := 1, State["scale"] := 150
	Full := A11ySystem_State()
	Out(Full.HighContrast . " " . Full.TextScalePercent . " " . Full.InfoBkHex . " " . Full.InfoTextHex)
}
Names() {
	global State
	State["window"] := 640
	Out(A11ySystem_SetAccessibleName(640, "Restore"))
	Out(A11ySystem_SetAccessibleName(640, 12))
	Out(A11ySystem_SetAccessibleName(641, "other"))
	Out(A11ySystem_SetAccessibleName(0, "none"))
	State["guid"] := 1
	Out(A11ySystem_SetAccessibleName(640, "bad"))
}
Announce() {
	global State
	State["window"] := 640
	Out(A11ySystem_Announce(640, "preview"))
	Out(A11ySystem_Announce(640, ""))
	State["refuse"] := true
	Out(A11ySystem_Announce(640, "preview"))
}
Integers() {
	global State
	State["window"] := 640
	_A11ySystem_SetHwndProp(640, A11Y_LIVE_SETTING_PROPERTY, 7)
}

ChildMain(Map("contrast", Contrast, "reader", ReaderFlag, "announcement", Announcement, "scale", Scale,
	"colors", Colors, "names", Names, "announce", Announce, "integers", Integers))
