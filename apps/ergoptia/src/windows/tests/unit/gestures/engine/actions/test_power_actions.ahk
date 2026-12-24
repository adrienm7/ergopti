; tests/unit/gestures/engine/actions/test_power_actions.ahk

; ==============================================================================
; MODULE: Power Actions (Windows)
; DESCRIPTION:
; Runs the sleep, log out, restart and shut down actions on a recording double of
; SystemControl, and reads the real power capabilities of this computer.
;
; ROOT CAUSES ENCODED:
; 1. The displays could be put to sleep from a shortcut, the computer could not.
; 2. shutdown.exe /f, or any wait above zero (which implies it), closes an
;    application over its unsaved document.
; 3. A modern standby device has no standby state: SetSuspendState refuses there.
; ==============================================================================

#Requires AutoHotkey v2.0

; A recording double of the power part of SystemControl.
class _PowerActionsFake {
	Standby := true
	ModernStandby := false
	Calls := []
	Deferred := []
	Defer(Fn, DelayMs := 1) => this.Deferred.Push({ Fn: Fn, DelayMs: DelayMs })
	SleepCapabilities() => { Standby: this.Standby, ModernStandby: this.ModernStandby }
	Suspend() {
		this.Calls.Push("suspend")
		return true
	}
	PostBroadcast(Msg, WParam, LParam) {
		this.Calls.Push(Format("broadcast {:#x} {:#x} {}", Msg, WParam, LParam))
		return true
	}
	SpawnObserved(Executable, Args, OnDone) {
		Line := Executable
		for Argument in Args
			Line .= " " . Argument
		this.Calls.Push(Line)
		return true
	}
}

_PWA_SleepWaitsForTheKeys() {
	global GESTURE_SYS_DISPLAY_SLEEP_DELAY_MS
	Fake := _PowerActionsFake()
	GestureSysSleepComputer(Fake)
	AssertEqual(0, Fake.Calls.Length, "the release of the keys would wake the computer")
	AssertEqual(GESTURE_SYS_DISPLAY_SLEEP_DELAY_MS, Fake.Deferred[1].DelayMs)
	Fake.Deferred[1].Fn.Call()
	AssertEqual("suspend", Fake.Calls[1])
	AssertEqual(1, Fake.Calls.Length)
}
Test("power actions: sleep_computer waits for the keys, then suspends (power-actions)", _PWA_SleepWaitsForTheKeys)

_PWA_ModernStandbyTurnsTheDisplaysOff() {
	Fake := _PowerActionsFake()
	Fake.Standby := false, Fake.ModernStandby := true
	GestureSysSleepComputer(Fake)
	Fake.Deferred[1].Fn.Call()
	AssertEqual(1, Fake.Calls.Length)
	AssertEqual("broadcast 0x112 0xf170 2", Fake.Calls[1], "Windows sleeps once the displays are off")
}
Test("power actions: a modern standby computer sleeps through its displays (power-actions)", _PWA_ModernStandbyTurnsTheDisplaysOff)

_PWA_SessionEndsWithoutForce() {
	global GESTURE_ACTIONS
	Tool := A_WinDir . "\System32\shutdown.exe"
	for Action, Expected in Map("log_out", " /l", "restart_computer", " /r /t 0", "shut_down", " /s /t 0") {
		Fake := _PowerActionsFake()
		AssertTrue(GestureSysEndSession(Action, Fake))
		AssertEqual(Tool . Expected, Fake.Calls[1], "nothing closes an application over its unsaved document")
		AssertTrue(GESTURE_ACTIONS.Has(Action), Action . " must be a registered action")
		AssertTrue(GestureActionNeedsConfirm(Action), Action . " asks first")
	}
	AssertTrue(GESTURE_ACTIONS.Has("sleep_computer"))
	AssertFalse(GestureActionNeedsConfirm("sleep_computer"), "sleeping loses nothing")
}
Test("power actions: the session ends by the documented commands, asked for first (power-actions)", _PWA_SessionEndsWithoutForce)

_PWA_NativeCapabilitiesAreReadable() {
	Sleeps := SystemControl().SleepCapabilities()
	AssertTrue(Sleeps.HasOwnProp("Standby") && Sleeps.HasOwnProp("ModernStandby"), "both answers are present")
}
Test("power actions: the native power capabilities are readable (power-actions)", _PWA_NativeCapabilitiesAreReadable)
