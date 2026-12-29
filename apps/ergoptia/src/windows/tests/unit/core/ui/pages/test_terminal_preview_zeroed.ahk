; tests/unit/core/ui/pages/test_terminal_preview_zeroed.ahk

; ==============================================================================
; MODULE: The Zeroed Buffers Of A Terminal Preview
; DESCRIPTION:
; The native side of a terminal preview writes only the fields it owns: the
; reserved bytes and flags of its head and units keep the zero the caller gave
; them, which the guard then requires (terminal_preview_zeroed_body.ahk).
; ==============================================================================

#Requires AutoHotkey v2.0
#Include %A_LineFile%\..\..\..\..\..\support\core\report_child.ahk

_previewZeroed_OwnFieldsOnly() {
	AssertChildReport(["preview", "4 a0a1b0b1", "head", "zeroed", "units", "zeroed"],
		TestReportOfChild("fixtures\core\ui\terminal_preview_zeroed_body.ahk"))
}
Test("terminal preview: a native side that writes only its own fields is believed (terminal-preview-zeroed)", _previewZeroed_OwnFieldsOnly)
