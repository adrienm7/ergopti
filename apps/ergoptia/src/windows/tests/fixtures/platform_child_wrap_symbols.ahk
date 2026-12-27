; tests/fixtures/platform_child_wrap_symbols.ahk

; ==============================================================================
; MODULE: Wrap Symbols Fixture
; DESCRIPTION:
; Loads the wrap-symbol settings as the driver starts, before anything gave them
; a configuration directory, over recorders for the log and the file they would
; reserve. The suite itself initializes them long before a test can look.
; ==============================================================================

#Include %A_LineFile%\..\platform_child_common.ahk
#Include %A_LineFile%\..\..\..\keyboard\engine\wrap_symbols_config.ahk

LoggerError(Module, Message, *) => Out(Module . ": " . Message)
_ConfigWriteLeaseTryAcquire(Path, Purpose) => (Out("reserves " . Path), 0)

ChangesBeforeInit() {
	Out("reset=" . WrapSymbols_Reset())
	Out("save=" . _WS_Save())
}

ChildMain(Map("before_init", ChangesBeforeInit))
