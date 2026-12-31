; tests/unit/metrics/engine/reader_edges/test_upgrade_failure.ahk

; ==============================================================================
; MODULE: Older Store Upgrade Failure Tests
; DESCRIPTION:
; An older statistics store that cannot be upgraded stays in use, and no copy is
; piled on one that could not be closed.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include %A_ScriptDir%/support/metrics/child_cases.ahk

Test("Store upgrade: a copy that cannot be made or closed changes nothing (upgrade-failure)",
	ChildCases_Run.Bind("reader\upgrade_failure_body.ahk", 2))
