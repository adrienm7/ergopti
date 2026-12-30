; tests/meta/platform/input/test_serialization.ahk

; ==============================================================================
; MODULE: Keystroke-Path Serialization Wiring
; DESCRIPTION:
; Two keys typed fast must come out in their order, and an expansion must not be
; cut by the next key. What each sender does is run by the tests of the layouts,
; of the prefix watcher and of the hotstring engine. What is read here is only
; the wiring no test can reach: which handler a real hotkey is given.
; ==============================================================================

#Requires AutoHotkey v2.0

_MIS_RemapsKeepTheirSerializedSender() {
	Body := _StripFullLineComments(_DriverFuncBody("RemapKey"))
	Assert(InStr(Body, "_RemapEmit.Bind("),
		"RemapKey must bind _RemapEmit for its remap hotkeys")
	Assert(!InStr(_StripFullLineComments(_DriverSymbolFileSource("RemapKey")), '(*) => SendEvent("{Blind}"'),
		"a bare SendEvent lambda per key reorders fast typing (comme typed as cmooe)")
}
Test("meta input: a remapped key keeps its serialized sender", _MIS_RemapsKeepTheirSerializedSender)

; The mirror of the typed letter to the AI precedes the engine: an expansion
; fired by that letter would otherwise reach the AI before it.
_MIS_AiMirrorPrecedesTheEngine() {
	Body := _DriverFuncBody("_OnPrefixChar")
	MirrorPos := InStr(Body, "LLM_Bridge_FeedCharForPrefix(Char)")
	Assert(MirrorPos > 0 && MirrorPos < InStr(Body, "HSE_FeedChar(Char, true)"),
		"the AI mirror must come before the engine reads the letter")
}
Test("meta input: the AI hears a letter before the engine expands it", _MIS_AiMirrorPrecedesTheEngine)

_MIS_NotepadKeepsItsNativeRoute() {
	_NHAB_AssertNativeRoute()
}
Test("meta input: an expansion in Notepad keeps its native route", _MIS_NotepadKeepsItsNativeRoute)

; The Shift layer types a narrow space and a symbol for French punctuation in one
; uninterruptible step, so what that step calls must never wait.
_MIS_ShiftSymbolsNeverWait() {
	Assert(!InStr(_StripFullLineComments(_DriverFuncBody("ActivateHotstrings")), "Sleep("),
		"ActivateHotstrings runs under Critical on the Shift layer and must not wait")
}
Test("meta input: what the Shift layer calls never waits", _MIS_ShiftSymbolsNeverWait)
