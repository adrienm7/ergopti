; tests/unit/platform/system/test_raw_input_signatures.ahk

; ==============================================================================
; MODULE: Raw Input Native Signatures
; DESCRIPTION:
; The types platform/system/raw_input.ahk hands to Windows for each call, the
; message and registration values it offers its owner, and what each refusal
; names. A wrong type or value only shows on a real touchpad, so the native
; boundary is recorded in a child process
; (fixtures/platform_child_raw_input_signatures.ahk).
; ==============================================================================

#Requires AutoHotkey v2.0
#Include %A_LineFile%\..\..\..\..\support\platform_child.ahk

_RIS_Constants() {
	PlatformChildExpect("raw_input_signatures.ahk", "constants", "messages FF FE", "flags 1 100 2000", "removal 2")
}
Test("raw input: the message and registration values are those of Windows",
	_RIS_Constants)

_RIS_Signatures() {
	PlatformChildExpect("raw_input_signatures.ahk", "signatures", "RegisterRawInputDevices(Ptr,UInt,UInt,Int)",
		"GetRawInputData(Ptr,UInt,Ptr,UInt*,UInt,UInt)", "GetRawInputData(Ptr,UInt,Ptr,UInt*,UInt,UInt)",
		"GetRawInputData(Ptr,UInt,Ptr,UInt*,UInt,UInt)", "size only, data 0",
		"GetRawInputData(Ptr,UInt,Ptr,UInt*,UInt,UInt)", "GetRawInputDeviceInfoW(Ptr,UInt,Ptr,UInt*,UInt)",
		"size only, data 0", "GetRawInputDeviceInfoW(Ptr,UInt,Ptr,UInt*,UInt)",
		"GetRawInputDeviceInfoW(Ptr,UInt,Ptr,UInt*,UInt)", "HidP_GetCaps(Ptr,Ptr,UInt)",
		"HidP_GetValueCaps(Int,Ptr,UShort*,Ptr,UInt)", "GetModuleHandleW(Str,Ptr)", "GetProcAddress(Ptr,AStr,Ptr)",
		"GetProcAddress(Ptr,AStr,Ptr)", "report 0 0",
		"HidP_GetUsageValue(Int,UShort,UShort,UShort,UInt*,Ptr,Ptr,UInt,UInt)",
		"HidP_GetUsages(Int,UShort,UShort,Ptr,UInt*,Ptr,Ptr,UInt,UInt)")
}
Test("raw input: each native call hands Windows the types its signature has",
	_RIS_Signatures)

_RIS_Refusals() {
	PlatformChildExpect("raw_input_signatures.ahk", "refusals", "RegisterRawInputDevices(Ptr,UInt,UInt,Int)",
		"OSError 5 in RawInput_Register RegisterRawInputDevices", "GetRawInputData(Ptr,UInt,Ptr,UInt*,UInt,UInt)",
		"GetRawInputData(Ptr,UInt,Ptr,UInt*,UInt,UInt)", "size only, data 0",
		"OSError 5 in RawInputReceiver.Prototype.Read GetRawInputData",
		"GetRawInputData(Ptr,UInt,Ptr,UInt*,UInt,UInt)", "GetRawInputData(Ptr,UInt,Ptr,UInt*,UInt,UInt)",
		"size only, data 0", "OSError 5 in RawInputReceiver.Prototype.Read GetRawInputData",
		"GetRawInputData(Ptr,UInt,Ptr,UInt*,UInt,UInt)", "GetRawInputData(Ptr,UInt,Ptr,UInt*,UInt,UInt)",
		"size only, data 0", "GetRawInputData(Ptr,UInt,Ptr,UInt*,UInt,UInt)",
		"OSError 5 in RawInputReceiver.Prototype.Read GetRawInputData",
		"GetRawInputDeviceInfoW(Ptr,UInt,Ptr,UInt*,UInt)", "size only, data 0",
		"OSError 5 in RawInput_PreparsedData GetRawInputDeviceInfoW size",
		"GetRawInputDeviceInfoW(Ptr,UInt,Ptr,UInt*,UInt)", "size only, data 0",
		"GetRawInputDeviceInfoW(Ptr,UInt,Ptr,UInt*,UInt)",
		"OSError 5 in RawInput_PreparsedData GetRawInputDeviceInfoW",
		"GetRawInputDeviceInfoW(Ptr,UInt,Ptr,UInt*,UInt)",
		"OSError 5 in RawInput_DigitizerUsage GetRawInputDeviceInfoW info", "GetModuleHandleW(Str,Ptr)",
		"GetProcAddress(Ptr,AStr,Ptr)", "GetProcAddress(Ptr,AStr,Ptr)",
		"OSError 5 in RawInputHidReader.Prototype.__New GetProcAddress HidP", "GetProcAddress(Ptr,AStr,Ptr)",
		"GetProcAddress(Ptr,AStr,Ptr)", "HidP_GetUsageValue(Int,UShort,UShort,UShort,UInt*,Ptr,Ptr,UInt,UInt)",
		"value 0")
	PlatformChildExpect("raw_input_signatures.ahk", "nomodule", "GetModuleHandleW(Str,Ptr)",
		"OSError 5 in RawInputHidReader.Prototype.__New GetModuleHandleW hid.dll")
}
Test("raw input: a refused call raises its code and names the adapter and the call",
	_RIS_Refusals)
