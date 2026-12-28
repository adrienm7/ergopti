; tests/fixtures/platform_child_raw_input_signatures.ahk

; ==============================================================================
; MODULE: Raw Input Signature Fixture
; DESCRIPTION:
; Loads raw_input.ahk over a recorder standing for user32, kernel32 and hid that
; writes the native signature of each call (argument types, then the return
; type), the constants the adapter offers and what each refusal names.
; ==============================================================================

#Include %A_LineFile%\..\platform_child_common.ahk
#Include %A_LineFile%\..\..\..\gestures\adapters\touchpad_hid.ahk
#Include %A_LineFile%\..\..\..\platform\system\raw_input.ahk

; "fail" is the name of the call that refuses; "grow" makes GetRawInputData ask
; for a larger buffer once.
global State := Map("fail", "", "grow", false)

DllCall(Name, A*) {
	global State
	Label := Name is Integer ? (Name == 71 ? "HidP_GetUsageValue" : "HidP_GetUsages") : StrSplit(Name, "\")[2]
	Types := ""
	loop (A.Length + 1) // 2
		Types .= (A_Index > 1 ? "," : "") . A[A_Index * 2 - 1]
	Out(Label . "(" . Types . ")")
	Refused := State["fail"] == Label
	A_LastError := 5
	switch Label {
		case "RegisterRawInputDevices":
			return Refused ? 0 : 1
		case "GetRawInputData":
			if State["grow"] && IsObject(A[6]) && A[6].Size < 2000 {
				return 0xFFFFFFFF
			}
			if !IsObject(A[6]) {
				Out("size only, data " . A[6])
				; Writing a line resets the code the adapter is about to read.
				A_LastError := 5
				if !Refused
					%A[8]% := 2000
				return 0
			}
			if State["fail"] == "retry"
				return 0xFFFFFFFF
			NumPut("UInt", 2, A[6], 0)
			return Refused ? 0xFFFFFFFF : 40
		case "GetRawInputDeviceInfoW":
			; A refused size query leaves the size as the caller set it.
			if !IsObject(A[6]) {
				Out("size only, data " . A[6])
				; Writing a line resets the code the adapter is about to read.
				A_LastError := 5
				if State["fail"] != "size"
					%A[8]% := 48
				return 0
			}
			if State["fail"] == "info"
				return 0xFFFFFFFF
			if A[4] == 0x2000000B
				NumPut("UInt", 2, A[6], 4), NumPut("UShort", 13, "UShort", 5, A[6], 20)
			return 32
		case "HidP_GetCaps", "HidP_GetValueCaps":
			return 0x00110000
		case "GetModuleHandleW":
			return Refused ? 0 : 5
		case "GetProcAddress":
			return Refused ? 0 : (A[4] == "HidP_GetUsageValue" ? 71 : 72)
		case "HidP_GetUsageValue", "HidP_GetUsages":
			if !Refused
				return 0x00110000
			return 0xC0110007
	}
	throw Error("Unexpected native call " . Label)
}

; Runs one call with `Name` refusing, and writes what the failure names.
Refuse(Name, Call) {
	global State
	State["fail"] := Name
	try Call.Call(), Out("accepted")
	catch OSError as Err
		Out("OSError " . Err.Number . " in " . Err.What . " " . Err.Extra)
	State["fail"] := ""
}

; The Windows values the owner of the reader registers and filters with.
Constants() {
	Out(Format("messages {:X} {:X}", RAW_INPUT_WM_INPUT, RAW_INPUT_WM_INPUT_DEVICE_CHANGE))
	Out(Format("flags {:X} {:X} {:X}", RAW_INPUT_RIDEV_REMOVE, RAW_INPUT_RIDEV_INPUTSINK, RAW_INPUT_RIDEV_DEVNOTIFY))
	Out("removal " . RAW_INPUT_GIDC_REMOVAL)
}

Signatures() {
	global State
	RawInput_Register(13, 5, 0x100, 1)
	RawInputReceiver().Read(9)
	State["grow"] := true
	RawInputReceiver().Read(9)
	State["grow"] := false
	RawInput_PreparsedData(31)
	RawInput_DigitizerUsage(32)
	RawInput_HidCaps(64)
	RawInput_HidValueCaps(64, 2, &Got)
	Reader := RawInputHidReader(640)
	; A reader that was not pointed at a report yet reads an empty one.
	Out("report " . Reader._report . " " . Reader._length)
	Reader.Point(5000, 27)
	Reader.Value(1, 0x30, 2)
	Reader.Tip(2)
}

Refusals() {
	global State
	Refuse("RegisterRawInputDevices", () => RawInput_Register(1, 2, 1, 0))
	State["grow"] := true
	Refuse("GetRawInputData", () => RawInputReceiver().Read(9))
	State["grow"] := false
	Refuse("GetRawInputData", () => RawInputReceiver().Read(9))
	; The buffer was grown to the size asked for, and the second read still fails.
	Refuse("retry", () => RawInputReceiver().Read(9))
	Refuse("size", () => RawInput_PreparsedData(31))
	Refuse("info", () => RawInput_PreparsedData(31))
	Refuse("info", () => RawInput_DigitizerUsage(32))
	Refuse("GetProcAddress", () => RawInputHidReader(1))
	; A value the report cannot give is reported as 0 until the call writes one.
	State["fail"] := ""
	Out("value " . RawInputHidReader(1).Value(1, 1, 1))
}

; The module handle is looked up once per process, so its refusal has a scenario of its own.
NoModule() {
	Refuse("GetModuleHandleW", () => RawInputHidReader(1))
}

ChildMain(Map("constants", Constants, "signatures", Signatures, "refusals", Refusals, "nomodule", NoModule))
