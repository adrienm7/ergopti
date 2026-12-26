; tests/unit/diagnostics/ui/healthcheck/test_collectors_machine.ahk

; ==============================================================================
; MODULE: Diagnostics Collectors On A Described Machine
; DESCRIPTION:
; What the report says of one known set of input devices, runtimes, screens and
; windows: which devices are listed and how, that a product name is read without
; access to the device, and that an untitled window names no application
; (fixtures/platform_child_healthcheck.ahk).
; ==============================================================================

#Requires AutoHotkey v2.0
#Include %A_LineFile%\..\..\..\..\..\support\platform_child.ahk

_HCM_Peripherals() {
	PlatformChildExpect("healthcheck.ahk", "peripherals", "items 0", "items 3",
		"bus=usb kind=keyboard vendor_id=046d product_id=c31c", "bus=bluetooth kind=mouse",
		"bus=usb kind=keyboard vendor_id=abcd")
}
Test("diagnostics machine: only named keyboards and mice are listed, by bus and ids (healthcheck-machine-devices)",
	_HCM_Peripherals)

_HCM_ProductNames() {
	Open := "open UInt 0 UInt 3 UInt 3"
	PlatformChildExpect("healthcheck.ahk", "names",
		Open, "product Ptr 7 512", "close Ptr 7", "<Board>",
		Open, "product Ptr 7 512", "close Ptr 7", "<>",
		Open, "product Ptr 7 512", "close Ptr 7", "<>",
		Open, "<>")
}
Test("diagnostics machine: a product name is read without access to the device (healthcheck-machine-names)",
	_HCM_ProductNames)

_HCM_Named() {
	PlatformChildExpect("healthcheck.ahk", "named", "open UInt 0 UInt 3 UInt 3", "product Ptr 7 512",
		"close Ptr 7", "items 1", "bus=usb kind=keyboard vendor_id=046d product_id=c31c name=Board")
}
Test("diagnostics machine: the details opt-in adds the product name (healthcheck-machine-names)", _HCM_Named)

_HCM_WebView() {
	PlatformChildExpect("healthcheck.ahk", "webview", "<>", "0", "WebView2 1.2.3", "WebView2 2.0")
}
Test("diagnostics machine: an unregistered or withdrawn runtime is not a version (healthcheck-machine-webview)",
	_HCM_WebView)

_HCM_Hardware() {
	PlatformChildExpect("healthcheck.ahk", "machine", "Maker Model X", "8000", "1000×500",
		"2000×1000 @" . Round(A_ScreenDPI / 96 * 100) . "% (main)", "0")
}
Test("diagnostics machine: the model, memory and screens are described (healthcheck-machine-hardware)",
	_HCM_Hardware)

_HCM_Apps() {
	PlatformChildExpect("healthcheck.ahk", "apps", "[alpha.exe][beta.exe]")
}
Test("diagnostics machine: an untitled window names no running application (healthcheck-machine-apps)", _HCM_Apps)

_HCM_Locale() {
	PlatformChildExpect("healthcheck.ahk", "locale", "locale buffer 170 85", "xx-XX")
}
Test("diagnostics machine: the locale name is read into its documented length (healthcheck-machine-locale)",
	_HCM_Locale)
