; tests/fixtures/metrics/journal/walker_unloaded_body.ahk

; ==============================================================================
; MODULE: Unloaded Walker Child
; DESCRIPTION:
; Loads the walker's constants alone, as the driver does before it has read the
; shared registry: every threshold must still be the sentinel 0.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include ../child_harness.ahk
#Include ../../../../metrics/engine/walker/walker_core.ahk

Case_Sentinels() {
	Text := ""
	for Value in KLW_TimingValues()
		Text .= Value . " "
	Same("0 0 0 0 0 0 ", Text)
}

Child_RunCases(() => 0, Case_Sentinels)
