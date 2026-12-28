; tests/unit/platform/focus/test_secure_field_detector_workers.ahk

; ==============================================================================
; MODULE: Secure-Field Focus Hook And Worker
; DESCRIPTION:
; How platform/focus/secure_field_detector.ahk installs and removes its focus
; hook, which cached verdict it reuses, when it asks its UIA worker, what it
; accepts from it and which processes it leaves alone. The hook, the timers and
; the worker ports are recorded in a child process
; (fixtures/platform_child_secure_field_probes.ahk).
; ==============================================================================

#Requires AutoHotkey v2.0
#Include %A_LineFile%\..\..\..\..\support\platform_child.ahk

_SFW_Hooked() {
	PlatformChildExpect("secure_field_probes.ahk", "hooked", "-> <1>", "CallbackCreate(SFD_FocusEventCallback F 7)",
		"SetWinEventHook(UInt 32773 UInt 32773 Ptr 0 Ptr 9000 UInt 0 UInt 0 UInt 0 Ptr)", "-> <1>",
		"cache 0 1  2 0  88 9000 1 0 0 at=0 latch=0 critical=0", "-> <1>", "UnhookWinEvent(Ptr 88)", "-> <0>",
		"cache 0 1  3 0  88 9000 0 0 0 at=0 latch=0 critical=0", "-> <0>", "UnhookWinEvent(Ptr 88)",
		"warn SecureField: Focus tracking hook teardown failed: UnhookWinEvent failed.", "-> <0>",
		"UnhookWinEvent(Ptr 88)", "CallbackFree(9000)",
		"warn SecureField: Focus callback teardown failed: CallbackFree failed.", "-> <0>",
		"cache 0 1  5 0  0 9000 0 0 0 at=0 latch=0 critical=0", "-> <0>", "CallbackFree(9000)", "-> <1>",
		"cache 0 1  6 0  0 0 0 0 0 at=0 latch=0 critical=0")
}
Test("secure field: the focus hook is installed once and its debts are kept (secure-field-workers)",
	_SFW_Hooked)

_SFW_Refused() {
	PlatformChildExpect("secure_field_probes.ahk", "refused", "CallbackCreate(SFD_FocusEventCallback F 7)",
		"error SecureField: Focus callback creation failed: CallbackCreate failed.", "-> <0>",
		"cache 0 1  1 0  0 0 0 0 0 at=0 latch=0 critical=0", "CallbackCreate(SFD_FocusEventCallback F 7)",
		"SetWinEventHook(UInt 32773 UInt 32773 Ptr 0 Ptr 9000 UInt 0 UInt 0 UInt 0 Ptr)", "CallbackFree(9000)",
		"error SecureField: Focus tracking hook creation failed: SetWinEventHook failed.", "-> <0>",
		"cache 0 1  1 0  0 0 0 0 0 at=0 latch=0 critical=0", "CallbackCreate(SFD_FocusEventCallback F 7)",
		"SetWinEventHook(UInt 32773 UInt 32773 Ptr 0 Ptr 9000 UInt 0 UInt 0 UInt 0 Ptr)", "CallbackFree(9000)",
		"warn SecureField: Focus callback teardown failed: CallbackFree failed.",
		"error SecureField: Focus tracking hook creation failed: SetWinEventHook failed.", "-> <0>",
		"cache 0 1  1 0  0 9000 0 0 0 at=0 latch=0 critical=0", "CallbackCreate(SFD_FocusEventCallback F 7)",
		"SetWinEventHook(UInt 32773 UInt 32773 Ptr 0 Ptr 9000 UInt 0 UInt 0 UInt 0 Ptr)", "CallbackFree(9000)",
		"error SecureField: Focus tracking hook failed; negative UIA verdicts remain fail-closed.", "-> <0>",
		"cache 0 1  1 0  0 0 0 0 0 at=0 latch=0 critical=0", "CallbackCreate(SFD_FocusEventCallback F 7)",
		"SetWinEventHook(UInt 32773 UInt 32773 Ptr 0 Ptr 9000 UInt 0 UInt 0 UInt 0 Ptr)", "CallbackFree(9000)",
		"warn SecureField: Focus callback teardown failed: CallbackFree failed.",
		"error SecureField: Focus tracking hook failed; negative UIA verdicts remain fail-closed.", "-> <0>",
		"cache 0 1  1 0  0 9000 0 0 0 at=0 latch=0 critical=0", "CallbackFree(9000)", "-> <1>",
		"cache 0 1  2 0  0 0 0 0 0 at=0 latch=0 critical=0", "-> <1>", "-> <0>")
}
Test("secure field: a refused focus hook leaves every unknown field secure (secure-field-workers)",
	_SFW_Refused)

_SFW_Cached() {
	PlatformChildExpect("secure_field_probes.ahk", "cached", "0 secure 1", "expiry of 1000 at now, started just now",
		"1 secure 1", "0 secure 1", "expiry of 1000 at now, started just now", "1 secure 1",
		"expiry of 1000 at injected, started just now", "0 secure 1", "expiry of 1000 at now, started just now",
		"0 secure 1", "expiry of 1000 at now, started just now", "1 secure 0",
		"expiry of 1000 at now, started just now", "0 secure 1", "expiry of 1000 at now, started just now",
		"0 secure 1", "expiry of 1000 at now, started just now", "0 secure 1",
		"expiry of 1000 at now, started just now", "0 secure 1", "expiry of 1000 at now, started just now",
		"1 secure 0", "expiry of 1000 at now, started just now", "0 secure 1")
}
Test("secure field: a public verdict is reused only for the very element it read (secure-field-workers)",
	_SFW_Cached)

_SFW_Scheduling() {
	PlatformChildExpect("secure_field_probes.ahk", "scheduling", "-> <250>", "-> <250>", "-> <150>", "-> <0>",
		"-> <0>", "SetTimer( -1)", "cache 0 1  1 0  0 0 0 600 1 at=0 latch=0 critical=0", "SetTimer( -1)",
		"SetTimer( -1)", "cache 0 1  1 0  0 0 0 601 2 at=0 latch=0 critical=0",
		"cache 0 1  1 0  0 0 0 601 2 at=0 latch=0 critical=0", "cache 0 1  1 0  0 0 0 0 0 at=0 latch=0 critical=0",
		"SetTimer( -1)", "error SecureField: UIA password probe timer failed: SetTimer failed.",
		"cache 0 1  1 0  0 0 0 0 0 at=0 latch=0 critical=0", "SetTimer( -13)",
		"error SecureField: UIA password probe timer failed: SetTimer failed.", "-> <0>")
}
Test("secure field: one probe is armed per field and focus (secure-field-workers)",
	_SFW_Scheduling)

_SFW_Silenced() {
	PlatformChildExpect("secure_field_probes.ahk", "silenced", "silence read, critical 1", "-> <0>", "marked 1",
		"silence read, critical 1", "expiry of 30000 at now, started just now", "-> <1>", "silence read, critical 1",
		"expiry of 30000 at injected, started just now", "-> <1>", "-> <0>", "silence read, critical 1", "-> <0>",
		"silence read, critical 1", "expiry of 30000 at now, started just now", "silence read, critical 1", "-> <0>",
		"marked 0 critical 0", "silence read, critical 1", "expiry of 30000 at now, started just now",
		"silence read, critical 1", "-> <0>", "marked 1")
}
Test("secure field: a process that did not answer is left alone for a while (secure-field-workers)",
	_SFW_Silenced)

_SFW_Parsing() {
	PlatformChildExpect("secure_field_probes.ahk", "parsing", "-> <0>", "-> <0>", "-> ElementId=id Secure=1",
		"-> ElementId=id Secure=0", "-> <0>", "-> <0>", "-> <0>", "-> <0>", "-> <0>", "-> <0>", "-> <0>", "-> <0>",
		"-> <0>", "WinGetProcessName(ahk_id 500)", "-> Control=600 Hwnd=500 InputEpoch=12 ProcName=editor.exe",
		"-> <0>", "-> <0>", "WinGetProcessName(ahk_id 500)", "-> Control=600 Hwnd=500 InputEpoch=12 ProcName=")
}
Test("secure field: only a well-formed worker answer is a verdict (secure-field-workers)",
	_SFW_Parsing)

_SFW_Terminal() {
	PlatformChildExpect("secure_field_probes.ahk", "terminal", "-> <0>", "pending 0 marked 0", "-> <0>",
		"pending 0 marked 0",
		"debug SecureField: UIA password worker returned timeout; the verdict remains fail-closed.", "-> <0>",
		"pending 0 marked 1",
		"debug SecureField: UIA password worker returned failed; the verdict remains fail-closed.", "-> <0>",
		"pending 0 marked 0",
		"debug SecureField: UIA password worker returned timeout; the verdict remains fail-closed.", "-> <0>",
		"pending 0 marked 0", "-> <0>", "pending 0 marked 0", "-> <0>", "pending 0 marked 0", "-> <0>",
		"pending 0 marked 0", "-> <0>", "pending 0 marked 0", "-> <0>", "pending 0 marked 0",
		"told public, critical 1", "-> <1>", "pending 0 marked 0",
		"cache 600 0 uia:1 1 1 uia:1 0 0 0 0 0 at=now latch=0 critical=0")
}
Test("secure field: an answer for a field that lost the focus is dropped (secure-field-workers)",
	_SFW_Terminal)

_SFW_Probing() {
	PlatformChildExpect("secure_field_probes.ahk", "probing", "request a.exe ", "-> <1>", "pending 600",
		"request a.exe ", "start the worker", "-> <0>", "pending 0", "-> <0>", "pending 0",
		"debug SecureField: UIA password probe focus check failed: the focus is unreadable.", "-> <0>", "pending 0",
		"-> <0>", "pending 0", "-> <0>", "pending 0", "-> <0>", "pending 0", "-> <0>", "pending 0",
		"expiry of 30000 at now, started just now", "-> <0>", "pending 0",
		"error SecureField: UIA password worker dispatch failed: Secure-field UIA worker ports are not configured..",
		"-> <0>", "pending 0", "TypeError Secure-field UIA worker ports must be callable objects.",
		"TypeError Secure-field UIA worker ports must be callable objects.",
		"TypeError Secure-field UIA worker ports must be callable objects.", "-> <1>",
		"Error Secure-field UIA worker ports are already configured.", "request a.exe ", "-> <1>", "pending 600",
		"SetTimer( far)", "-> <0>", "pending 600", "SetTimer( far)",
		"error SecureField: UIA password probe timer failed: SetTimer failed.", "-> <0>", "pending 0",
		"SetTimer( -1)", "-> <0>", "pending 600",
		"error SecureField: UIA password worker dispatch failed: Secure-field UIA worker ports are not configured..",
		"-> <0>", "pending 0",
		"error SecureField: UIA password worker dispatch failed: Secure-field UIA worker ports are not configured..",
		"-> <0>", "pending 0",
		"error SecureField: UIA password worker dispatch failed: Secure-field UIA worker ports are not configured..",
		"-> <0>", "pending 0", "-> <0>")
	PlatformChildExpect("secure_field_probes.ahk", "held",
		"Error Secure-field UIA worker ports are already configured.",
		"Error Secure-field UIA worker ports are already configured.",
		"Error Secure-field UIA worker ports are already configured.")
}
Test("secure field: the worker is asked only for the focused field, and frees its request (secure-field-workers)",
	_SFW_Probing)
