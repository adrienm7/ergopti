; tests/unit/platform/input/test_probe_native.ahk

; ==============================================================================
; MODULE: Input Probe Native Adapter Tests
; DESCRIPTION:
; What platform/input/probe_native.ahk asks of Windows for the input probe: the
; focus test, the low-level hook it installs and removes, and its own hotkey
; variant. The native boundary is recorded in a child process
; (fixtures/platform_child_input_hooks.ahk), so no hook is installed.
; ==============================================================================

#Requires AutoHotkey v2.0
#Include %A_LineFile%\..\..\..\..\support\platform_child.ahk

_IPN_FocusHookAndHotkey() {
	PlatformChildExpect("input_hooks.ahk", "probe", "1000", "wait ahk_id 10 <> 1.5", "55", "next 0 1 2 3", "77",
		"hook 13 1234 4000 0", "900", "unhook 900", "hook 13 1234 4000 0", "OSError 87", "unhook 901", "OSError 6",
		"hotif own 1", "hotkey F20 callback On I0", "hotif global",
		"hotif own 1", "hotkey F20 Off ", "hotif global",
		"hotif own 1", "hotkey F21 callback On I0", "hotif global", "raised",
		"hotif own 1", "hotkey F21 Off ", "hotif global", "raised")
}
Test("input probe native: the focus test, the keyboard hook and the probe's own hotkey variant",
	_IPN_FocusHookAndHotkey)
