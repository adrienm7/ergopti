; tests/unit/metrics/engine/reader_edges/test_image_upgrade.ahk

; ==============================================================================
; MODULE: Reader Image Upgrade Edge Tests
; DESCRIPTION:
; An older reader image brought up to date on a private copy: the copy that
; cannot be made, and the one that cannot be closed.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include %A_ScriptDir%/support/metrics/child_cases.ahk

Test("Reader upgrade: a copy that stays open refuses the next one (reader-upgrade-retired)",
	ChildCases_Run.Bind("reader\upgrade_retirement_body.ahk", 4))
