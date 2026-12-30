; tests/fixtures/platform_child_hook_guard.ahk

; ==============================================================================
; MODULE: Keyboard Hook Guard Fixture
; DESCRIPTION:
; Asks the hook guard what it counted before anything started it, which the suite
; has long done, and whether the driver is busy over the parts of the driver the
; suite does not load.
; ==============================================================================

#Include %A_LineFile%\..\platform_child_common.ahk
#Include %A_LineFile%\..\..\..\platform\input\keyboard_hook_guard.ahk

global Leaving := false, ScreenIsRead := true
global _SpaceHoldInputHook := 0
ExitKeysAreOut() => Leaving
LoggerDebug(Module, Message, Args*) => Out("debug " . Module . ": " . Format(Message, Args*))
_EmitReachedScreen() {
	if !ScreenIsRead
		throw Error("no screen")
	return true
}

Busy() {
	global Leaving, ScreenIsRead, _SpaceHoldInputHook
	Out("idle: " . _KeyboardHookGuardInputBusy())
	Leaving := true
	Out("leaving: " . _KeyboardHookGuardInputBusy())
	Leaving := false, _SpaceHoldInputHook := {}
	Out("holding Space: " . _KeyboardHookGuardInputBusy())
	_SpaceHoldInputHook := 0, ScreenIsRead := false
	Out("unread: " . _KeyboardHookGuardInputBusy())
}

Fresh() {
	Out("running=" . KeyboardHookGuard_IsRunning())
	Out("menu=" . KeyboardHookGuard_TakeModalMs(500))
	Out("served=" . KeyboardHookGuard_ServeHook(500, () => Out("peeked")))
	Out("held=" . KeyboardHookGuard_TakePumpHoldMs(500))
	Out("callback=" . _KeyboardHookGuardPump.callback)
	_KeyboardHookGuardServe.interval_ms := 20
	Out("served at its interval=" . KeyboardHookGuard_ServeHook(20, () => Out("peeked")))
}

ChildMain(Map("fresh", Fresh, "busy", Busy))
