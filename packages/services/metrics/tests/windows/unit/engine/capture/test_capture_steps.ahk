; tests/unit/metrics/engine/capture/test_capture_steps.ahk

; ==============================================================================
; MODULE: Capture Step Tests
; DESCRIPTION:
; Who owns what observes the user while it is started, stopped or refused, and what
; the store of application categories knows of its file. Each in its own process.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include %A_ScriptDir%/support/metrics/child_cases.ahk

Test("Capture steps: the follower of the window in front has one owner (capture-steps)",
	ChildCases_Run.Bind("private\filters_steps_body.ahk", 2))
Test("Capture steps: the follower of the focused field has one owner (capture-steps)",
	ChildCases_Run.Bind("private\password_steps_body.ahk", 1))
Test("Capture steps: a clipboard capture that fails at its last step observes nothing (capture-steps)",
	ChildCases_Run.Bind("private\clipboard_steps_body.ahk", 1))
Test("Capture steps: the category store follows its file, spelling included (capture-steps)",
	ChildCases_Run.Bind("categories\category_model_body.ahk", 2))
Test("Capture steps: the application editor takes back its own question only (capture-steps)",
	ChildCases_Run.Bind("categories\editor_steps_body.ahk", 2))
