; tests/fixtures/platform_child_hook_removal.ahk

; ==============================================================================
; MODULE: Hook Removal Fixture
; DESCRIPTION:
; Loads keyboard_hook_guard.ahk over recorders for the two hook built-ins, so
; the default removal call of the guard is observed with no hook installed.
; ==============================================================================

#Include %A_LineFile%\..\platform_child_common.ahk
#Include %A_LineFile%\..\..\..\platform\input\keyboard_hook_guard.ahk

InstallKeybdHook(Install := true, Force := false) => Out("keyboard " . Install . " " . Force)
BootClockWallMs() => A_TickCount

Removal() {
	Out(KeyboardHookGuard_RemoveHooks( , , () => 0, (Install, Force := false) => 0))
}

ChildMain(Map("removal", Removal))
