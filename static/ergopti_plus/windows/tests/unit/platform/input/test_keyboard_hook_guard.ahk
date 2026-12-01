; tests/unit/platform/input/test_keyboard_hook_guard.ahk

; ==============================================================================
; MODULE: Keyboard Hook Guard
; DESCRIPTION:
; Windows removes a slow low-level keyboard hook without telling the process
; (maintainer decision of 2026-11-26: reinstall it periodically with
; InstallKeybdHook(true, true)). The reinstall rebuilds the hook's key state,
; so it must never run while a key is held or an input transaction is in
; flight (a held key repeats, so the idle clock covers it; the driver's synthetic
; holds are read from its ledgers). A fake port replays the decisions; the real hook is never touched.
; The Node twin tools/test/test-keyboard-hook-guard-contract.cjs pins the
; registry keys and the wiring where AutoHotkey does not run.
; ==============================================================================

#Requires AutoHotkey v2.0




; A port recording every native call: "idle" the physical idle time, "busy" a
; synthetic hold or an input transaction, "fail" a refused reinstall.
_KHGT_Port(State) {
	Install() {
		if State["fail"]
			throw OSError(5, -1, "InstallKeybdHook")
		State["installs"] += 1
	}
	Schedule(Fn, Ms) {
		State["timer"] := Ms == 0 ? 0 : Fn
		State["timer_ms"] := Ms
	}
	return Map("idle", () => State["idle"], "busy", () => State["busy"],
		"install", Install, "schedule", Schedule)
}

_KHGT_State() {
	return Map("idle", 60000, "busy", false, "fail", false,
		"installs", 0, "timer", 0, "timer_ms", -1)
}

; The tick reinstalls once when the person is idle, at the registry cadence.
_KHGT_ReinstallsWhenIdle() {
	State := _KHGT_State()
	AssertTrue(KeyboardHookGuard_Start(_KHGT_Port(State)))
	try {
		AssertTrue(KeyboardHookGuard_IsRunning())
		AssertEqual(TimingsGet("adapters", "keyboard_hook_reinstall_interval_ms"), State["timer_ms"],
			"the guard ticks at the registry interval")
		State["timer"].Call()
		AssertEqual(1, State["installs"], "an idle tick reinstalls the hook")
		State["timer"].Call()
		AssertEqual(2, State["installs"], "every idle tick reinstalls it again")
	} finally KeyboardHookGuard_Stop()
}

; A recent physical input and a busy driver each skip the tick: the reinstall
; would rebuild the key state under the hand.
_KHGT_SkipsWhileInputIsInFlight() {
	State := _KHGT_State()
	KeyboardHookGuard_Start(_KHGT_Port(State))
	try {
		State["idle"] := TimingsGet("adapters", "keyboard_hook_reinstall_idle_ms") - 1
		State["timer"].Call()
		AssertEqual(0, State["installs"], "input within the idle requirement skips the tick")
		State["idle"] := TimingsGet("adapters", "keyboard_hook_reinstall_idle_ms")
		State["busy"] := true
		State["timer"].Call()
		AssertEqual(0, State["installs"], "a synthetic hold or an input transaction skips the tick")
		State["busy"] := false
		State["timer"].Call()
		AssertEqual(1, State["installs"], "the first idle tick after them reinstalls")
	} finally KeyboardHookGuard_Stop()
}

; The live busy test reads the driver's own ledgers: a held tap-hold modifier, a
; pending release and a held game key each keep the hook from being reinstalled.
_KHGT_LedgersMakeTheDriverBusy() {
	global _TH_SyntheticHeldKeys, _TH_SyntheticReleasePendingKeys, _GK_Held
	AssertFalse(_KeyboardHookGuardInputBusy(), "an idle headless driver is not busy")
	for Ledger in [_TH_SyntheticHeldKeys, _TH_SyntheticReleasePendingKeys, _GK_Held] {
		Ledger["probe"] := 1
		try
			AssertTrue(_KeyboardHookGuardInputBusy(), "a held ledger entry makes the driver busy")
		finally
			Ledger.Delete("probe")
	}
	AssertFalse(_KeyboardHookGuardInputBusy(), "the ledgers are empty again")
}

; A refused reinstall is not fatal and not counted: the next tick tries again.
_KHGT_RefusedReinstallIsRetried() {
	State := _KHGT_State()
	State["fail"] := true
	KeyboardHookGuard_Start(_KHGT_Port(State))
	try {
		State["timer"].Call()
		AssertEqual(0, State["installs"], "a refused reinstall installs nothing")
		State["fail"] := false
		State["timer"].Call()
		AssertEqual(1, State["installs"], "the next tick reinstalls")
	} finally KeyboardHookGuard_Stop()
}

; A second start is refused, the stop ends the timer, and a tick queued before
; the stop reinstalls nothing.
_KHGT_Lifecycle() {
	State := _KHGT_State()
	KeyboardHookGuard_Start(_KHGT_Port(State))
	try {
		AssertThrows(() => KeyboardHookGuard_Start(_KHGT_Port(_KHGT_State())))
		StaleTick := State["timer"]
		AssertTrue(KeyboardHookGuard_Stop())
		AssertEqual(0, State["timer"], "the stop cancels the timer")
		AssertFalse(KeyboardHookGuard_IsRunning())
		StaleTick.Call()
		AssertEqual(0, State["installs"], "a tick queued before the stop reinstalls nothing")
		AssertTrue(KeyboardHookGuard_Stop(), "stopping a stopped guard is a no-op")
	} finally KeyboardHookGuard_Stop()
}

; The entry starts the guard after the layout watch, and shutdown stops it.
_KHGT_DriverWiring() {
	Source := _DriverSourceNoComments()
	Watch := RegExMatch(Source, "m)^LayoutRegistryWatch_Start\(CheckKeyboardLayoutChange\)")
	Start := RegExMatch(Source, "m)^KeyboardHookGuard_Start\(\)")
	AssertTrue(Watch > 0 && Start > Watch, "the entry starts the keyboard hook guard at boot")
	AssertTrue(InStr(_StripFullLineComments(_DriverFuncBody("Ergopti_OnShutdown")), "KeyboardHookGuard_Stop()") > 0,
		"shutdown must stop the guard")
	AssertTrue(InStr(_DriverFuncBody("_KeyboardHookGuardNativePort"), "InstallKeybdHook(true, true)") > 0,
		"the live reinstall forces the hook (a removed one is not believed installed)")
}

Test("keyboard hook guard: an idle tick reinstalls the hook at the registry cadence", _KHGT_ReinstallsWhenIdle)
Test("keyboard hook guard: recent input or a busy driver skips the reinstall", _KHGT_SkipsWhileInputIsInFlight)
Test("keyboard hook guard: a synthetic hold makes the driver busy", _KHGT_LedgersMakeTheDriverBusy)
Test("keyboard hook guard: a refused reinstall is retried at the next tick", _KHGT_RefusedReinstallIsRetried)
Test("keyboard hook guard: one start, a stop that cancels the timer", _KHGT_Lifecycle)
Test("keyboard hook guard: boot starts it and shutdown stops it", _KHGT_DriverWiring)
