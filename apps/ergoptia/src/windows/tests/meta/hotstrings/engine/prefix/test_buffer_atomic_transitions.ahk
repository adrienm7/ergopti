; tests/meta/hotstrings/engine/prefix/test_buffer_atomic_transitions.ahk

; ==============================================================================
; MODULE: Prefix/Engine Buffer Atomic Transition Guard
; DESCRIPTION:
; Every user-reachable edit that mutates both HSE_Buffer and _PrefixBuffer must
; publish them through one Critical owner. A physical hook callback can interrupt
; TooltipHide or analytics after the first write; the next character would then
; enter only one buffer and make the tooltip disagree with the engine. The reset
; and its owner are run by the tests of the matching engine; the two keys whose
; effect on each buffer differs are run here.
;
; Space is the deliberate exception: HSE keeps the terminator and left context
; for triggers containing an internal boundary, while the preview begins a new
; word. Its OnChar is the engine's one authoritative feed.
; ==============================================================================

#Requires AutoHotkey v2.0+

; The two buffers after one physical key on the live callback, without modifiers.
_PBAT_Key(VK, SC, Engine, Preview) {
	global _PrefixModifierIsDown, HSE_Buffer, _PrefixBuffer
	SavedEngine := HSE_Buffer
	SavedPreview := _PrefixBuffer
	HSE_Buffer := Engine
	_PrefixBuffer := Preview
	_PrefixModifierIsDown := (*) => false
	try {
		_OnPrefixKeyDown(0, VK, SC)
		return { Engine: HSE_Buffer, Preview: _PrefixBuffer }
	} finally {
		HSE_Buffer := SavedEngine
		_PrefixBuffer := SavedPreview
		; The key scheduled a preview render. Its timer runs below every test
		; thread's priority, so it would still be armed for the next test.
		_PrefixCancelRender()
	}
}

_PBAT_BackspaceHasOneAtomicDecrement() {
	After := _PBAT_Key(0x08, 0x0E, "abc", "abc")
	AssertEqual("ab", After.Engine, "physical Backspace must decrement the engine exactly once")
	AssertEqual("ab", After.Preview, "physical Backspace must decrement the preview exactly once")
}

_PBAT_SpaceKeepsEngineLeftContext() {
	After := _PBAT_Key(0x20, 0x39, "abc", "abc")
	AssertEqual("abc", After.Engine,
		"Space keydown must not erase the engine's left context before HSE_FeedChar receives its terminator")
	AssertEqual("", After.Preview, "Space starts a new word in the preview")
	Nav := _PBAT_Key(0x1B, 0x01, "abc", "abc")
	AssertEqual("", Nav.Engine, "a paired navigation reset does clear the engine, which Space must not")
	AssertEqual("", Nav.Preview, "a paired navigation reset clears the preview too")
}

Test("meta hotstrings: Backspace decrements both buffers exactly once (prefix-buffer-atomic-transitions)",
	_PBAT_BackspaceHasOneAtomicDecrement)
Test("meta hotstrings: Space preserves engine left context (prefix-buffer-atomic-transitions)",
	_PBAT_SpaceKeepsEngineLeftContext)
