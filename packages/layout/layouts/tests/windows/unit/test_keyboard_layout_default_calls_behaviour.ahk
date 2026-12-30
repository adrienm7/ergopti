; tests/unit/layouts/test_keyboard_layout_default_calls_behaviour.ahk

; ==============================================================================
; MODULE: Keyboard Layout Default Calls Behavior
; DESCRIPTION:
; Without a port the settings are opened by Run itself, and loading a layout
; leaves the active one in place.
; ==============================================================================

#Requires AutoHotkey v2.0





; ================================
; ================================
; ======= 1/ Default calls =======
; ================================
; ================================

_KLDC_OpenByDefault() {
	global KLS_SETTINGS_URI
	Saved := KLS_SETTINGS_URI
	try {
		; A target that opens nothing on screen stands for the settings page. A command
		; interpreter shows its console, which took the foreground from the next test.
		KLS_SETTINGS_URI := '"' . A_WinDir . '\System32\rundll32.exe"'
		AssertEqual(true, KLS_OpenSettings(), "the target is run when no port is given")
	} finally KLS_SETTINGS_URI := Saved
}
Test("layout default calls: the settings target is run without a port", _KLDC_OpenByDefault)

_KLDC_Current() => DllCall("User32\GetKeyboardLayout", "UInt", 0, "Ptr")

_KLDC_LoadKeepsActive() {
	Before := _KLDC_Current()
	Other := (Before & 0xFFFF) == 0x040C ? "00000409" : "0000040C"
	Listed := Map()
	for Hkl in KS_InstalledKeyboardLayouts()
		Listed[Hkl] := true
	Loaded := 0
	try {
		Loaded := KLS_Load(Other)
		AssertEqual(Before, _KLDC_Current(), "loading a layout does not switch to it")
	} finally {
		DllCall("User32\ActivateKeyboardLayout", "Ptr", Before, "UInt", 0)
		if Loaded && Loaded != Before && !Listed.Has(Loaded)
			DllCall("User32\UnloadKeyboardLayout", "Ptr", Loaded)
	}
}
Test("layout default calls: a loaded layout is not made active", _KLDC_LoadKeepsActive)
