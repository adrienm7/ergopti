; tests/unit/metrics/engine/capture/test_capture_hook.ahk

; ==============================================================================
; MODULE: Capture Hook Tests
; DESCRIPTION:
; The capture hook over the real journal owner, in a process of its own: what it
; records of each key, and the time each window was in front.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include %A_ScriptDir%/support/metrics/child_cases.ahk

Test("Capture hook: each key is recorded once, whole and in its window (capture-hook-keys)",
	ChildCases_Run.Bind("journal\capture_hook_body.ahk", 21))
Test("Capture hook: each window's time is written once (capture-hook-windows)",
	ChildCases_Run.Bind("journal\capture_context_body.ahk", 15))
Test("Capture hook: stopping writes the last window and frees the keyboard (capture-hook-stop)",
	ChildCases_Run.Bind("journal\capture_stop_body.ahk", 6))
