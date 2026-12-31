; tests/unit/metrics/engine/capture/test_capture_barriers.ahk

; ==============================================================================
; MODULE: Capture Barrier Tests
; DESCRIPTION:
; What the capture does when something changes in the middle of one step, and in a
; process that counts no words. Each in its own process.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include %A_ScriptDir%/support/metrics/child_cases.ahk

Test("Capture barriers: a change in the middle of a step is met at that step (capture-barriers)",
	ChildCases_Run.Bind("journal\capture_barriers_body.ahk", 17))
Test("Capture barriers: the capture works without the counters of words (capture-barriers-alone)",
	ChildCases_Run.Bind("journal\capture_alone_body.ahk", 2))
