; tests/unit/platform/system/test_raw_input.ahk

; ==============================================================================
; MODULE: Raw Input HID Adapter Tests
; DESCRIPTION:
; What platform/system/raw_input.ahk registers, reads and answers: the device
; structure handed to user32, one WM_INPUT's HID payload, the buffer growth, the
; device descriptor and the HidP values of a report, and each failure. The
; native boundary is recorded in a child process
; (fixtures/platform_child_native_facts.ahk).
; ==============================================================================

#Requires AutoHotkey v2.0
#Include %A_LineFile%\..\..\..\..\support\platform_child.ahk

_RIN_RegistrationCarriesTheCollection() {
	PlatformChildExpect("native_facts.ahk", "register", "register 13 5 256 4321 count 1 size 8 buffer 8",
		"register 1 2 1 0 count 1 size 8 buffer 8", "OSError 87 RegisterRawInputDevices")
}
Test("raw input: a collection is registered with its flags and window, a refusal raises",
	_RIN_RegistrationCarriesTheCollection)

_RIN_ReportsAreReadFromOneGrowingBuffer() {
	Small := "raw 99 268435459 buffer 1024 1024 header 24", Large := "raw 99 268435459 buffer 2000 2000 header 24"
	Ask := "raw 99 268435459 size-only 0 header 24", Payload := "device 4321 size 11 count 3 at 32"
	PlatformChildExpect("native_facts.ahk", "reports", Small, Payload, Small, "<>", Small, Ask, Large, Payload, Large, Payload,
		Large, Ask, Large, "OSError 122 GetRawInputData", Small, Ask, "OSError 122 GetRawInputData")
}
Test("raw input: a HID payload is read, the buffer grown once, other types and failures told apart",
	_RIN_ReportsAreReadFromOneGrowingBuffer)

_RIN_DescriptorAndDigitizerUsage() {
	Info := "info 32 536870923 32 32 32"
	PlatformChildExpect("native_facts.ahk", "descriptor", "preparsed size 31", "OSError 0 GetRawInputDeviceInfoW size",
		"preparsed size 31", "preparsed 31 48 48", "48",
		"preparsed size 31", "preparsed 31 48 48", "OSError 6 GetRawInputDeviceInfoW",
		Info, "5", Info, "0", Info, "0", Info, "0", Info, "OSError 6 GetRawInputDeviceInfoW info")
}
Test("raw input: a device's descriptor and digitizer usage, 0 for any other device", _RIN_DescriptorAndDigitizerUsage)

_RIN_CapabilitiesAreSizedByCount() {
	PlatformChildExpect("native_facts.ahk", "caps", "caps 64 64", "input_report_length=27;input_value_caps=9;usage=5;usage_page=13;",
		"valuecaps 0 216 3 64", "216 got 2", "valuecaps 0 72 1 64", "72", "valuecaps 0 72 0 64", "72",
		"caps 64 64", "HidP_GetCaps failed: 0xC0110001.", "valuecaps 0 72 1 64",
		"HidP_GetValueCaps failed: 0xC0110001.")
}
Test("raw input: the HID capabilities are decoded and a HidP failure names its status",
	_RIN_CapabilitiesAreSizedByCount)

_RIN_ReportValuesAndButtons() {
	Tip := "usages 0 13 2 32 16 640 5000 27", Confidence := "usages 0 13 3 32 16 640 5000 27"
	PlatformChildExpect("native_facts.ahk", "values", "module hid.dll", "proc 5 HidP_GetUsageValue", "proc 5 HidP_GetUsages",
		"value 0 1 2 48 640 5000 27", "1234", "value 0 1 3 49 640 5000 27", "<>", Tip, "0",
		"value 0 13 4 81 640 5000 27", "HidP_GetUsageValue(0xD, 0x51, 4) failed: 0xC0110007.",
		"usages 0 13 4 32 16 640 5000 27", "HidP_GetUsages(4) failed: 0xC0110007.",
		Tip, Confidence, "0 0", Tip, Confidence, "1 0", Tip, Confidence, "0 1",
		Tip, Confidence, "1 0", Tip, Confidence, "1 1")
}
Test("raw input: a report's values, tip and confidence, an absent usage and a failure",
	_RIN_ReportValuesAndButtons)

_RIN_ReaderNeedsBothEntryPoints() {
	Procs := ["proc 5 HidP_GetUsageValue", "proc 5 HidP_GetUsages"]
	PlatformChildExpect("native_facts.ahk", "noproc", "module hid.dll", Procs[1], Procs[2], "OSError 127 GetProcAddress HidP",
		Procs[1], Procs[2], "OSError 127 GetProcAddress HidP")
	PlatformChildExpect("native_facts.ahk", "nomodule", "module hid.dll", "OSError 126 GetModuleHandleW hid.dll")
}
Test("raw input: a reader without hid.dll or one of its entry points is refused", _RIN_ReaderNeedsBothEntryPoints)
