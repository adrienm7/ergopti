; tests/unit/platform/input/refusals/test_probe_native_refusals.ahk

; ==============================================================================
; MODULE: Input Probe Native Refusals
; DESCRIPTION:
; A refused hook install or removal of platform/input/probe_native.ahk raises
; an OSError that names the Windows call that refused and keeps its error
; code: the input probe's report quotes both. The refusals are recorded in a
; child process (fixtures/platform_child_probe_native_refusals.ahk).
; ==============================================================================

#Requires AutoHotkey v2.0
#Include %A_LineFile%\..\..\..\..\..\support\platform_child.ahk

_IPR_RefusalsNameTheCall() {
	PlatformChildExpect("probe_native_refusals.ahk", "refusals", "OSError 87 SetWindowsHookExW",
		"OSError 6 UnhookWindowsHookEx")
}
Test("input probe native: a refused hook names the Windows call and its error (probe-native-refusals)",
	_IPR_RefusalsNameTheCall)
