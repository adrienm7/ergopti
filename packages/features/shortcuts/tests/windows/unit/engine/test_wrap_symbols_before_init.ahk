; packages/features/shortcuts/tests/windows/unit/engine/test_wrap_symbols_before_init.ahk

; ==============================================================================
; MODULE: Wrap Symbols Before Initialization
; DESCRIPTION:
; A change asked for before the settings know their directory is refused and
; reserves no file: it would otherwise write a stray file wherever the driver
; was started from. Run in a process of its own, where nothing initialized them.
; ==============================================================================

#Requires AutoHotkey v2.0

_WSBI_NothingIsWritten() {
	Refusal := "WrapSymbols: Refusing to save wrap symbols before initialization provided a target path."
	PlatformChildExpect("wrap_symbols.ahk", "before_init", Refusal, "reset=0", Refusal, "save=0")
}
Test("wrap symbols: a change before the settings have a directory is refused", _WSBI_NothingIsWritten)
