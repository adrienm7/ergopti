; tests/meta/hotstrings/adapters/test_uia_wrap_resets_both_buffers.ahk

; ==============================================================================
; MODULE: Regression — the wrap of a selection keeps the typed symbol
;         (uia-wrap-resets-only-the-preview-buffer)
; DESCRIPTION:
; Typing a wrapping symbol over a selection replaces it by the wrapped text. The
; symbol the application already received is the fallback when the clipboard
; refuses: an erase sent before the wrap is ready would lose it.
;
; SCOPE: source-level, for the absence of that early erase only. The resets of
; both buffers and the return to normal typing run in the tests of the prefix
; watcher.
; ==============================================================================

#Requires AutoHotkey v2.0





; ====================================================
; ====================================================
; ====================================================
; ====================================================
; ====================================================

_UWB_NoEraseBeforeTheWrap() {
	Body := _DriverFuncBody("_PrefixTryWrapSelection")
	Assert(Body != "", "_PrefixTryWrapSelection() must be readable")
	Assert(InStr(Body, "SendEvent(") == 0,
		"UIA wrapping must not erase the physical fallback before clipboard preparation")
}
Test("meta hotstrings: the selection wrap erases nothing on its own (uia-wrap-resets-only-the-preview-buffer)",
	_UWB_NoEraseBeforeTheWrap)
