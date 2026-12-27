; tests/unit/hotstrings/ui/test_editor_shortcut_last_wait.ahk

; ==============================================================================
; MODULE: Hotstring Editor Shortcut Last Wait
; DESCRIPTION:
; A field that does not say yet whether it holds a password is waited for as
; long as the shared timings allow, the last moment included; past it, nothing is
; read. The desktop is the one of test_hotstring_editor_shortcut.ahk.
; ==============================================================================

#Requires AutoHotkey v2.0

; Presses the shortcut when the wait lasts WaitMs, asked every 10 ms, on a field
; that answers after Withheld questions.
_ESLW_Press(WaitMs, Withheld) {
	Times := Map("template_prefetch_poll_ms", 10, "editor_selection_timeout_ms", WaitMs, "editor_selection_max_chars", 1000)
	return _HUI_With([[TimingsGet, (Section, Name) => Times[Name]]], () => _HSEST_Press({ Text: "chosen", Secure: Withheld }))
}

_ESLW_LastWait() {
	; Two whole waits, with or without one millisecond left for a third one.
	for Row in [[20, 2, "chosen"], [20, 3, ""], [21, 3, "chosen"], [21, 4, ""]] {
		Seen := _ESLW_Press(Row[1], Row[2])
		Told := Row[2] . " questions in " . Row[1] . " ms"
		AssertEqual(1, Seen.Opened.Length, Told)
		AssertExact(Row[3], Seen.Opened[1]["output"], Told)
		AssertEqual(Row[3] == "" ? 0 : 1, Seen.Captures, Told . ": a field still unknown is never copied from")
	}
}
Test("editor shortcut: a field is waited for to the end of the time allowed (editor-shortcut-last-wait)", _ESLW_LastWait)
