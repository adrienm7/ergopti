; tests/unit/core/lifecycle/engine/test_lifecycle_reload.ahk

; ==============================================================================
; MODULE: Lifecycle Reload Tests
; DESCRIPTION:
; What a reload asks before it launches the next driver, who owns the configuration
; lease at each end, and how a prepared driver takes the keys or gives up.
; The child of tests/support/core/lifecycle_child/child.ahk runs the real lifecycle.ahk
; over recorders: no exit, reload or key is real.
; ==============================================================================

#Requires AutoHotkey v2.0
#Include ../../../../support/core/lifecycle_child/report.ahk





; ==============================
; ==============================
; ======= 1/ The Request =======
; ==============================
; ==============================

; Each line: the answer, whether a reload is under way, what the caller's own stage
; report heard, the calls, then the log.
_LCXL_Reloads() {
	Asked := "«ProgramActions_Stop(0) | ConfigWriteAcquireLifecycleBundle | "
	Owned := "_ConfigWriteLeaseSelectOwner(C:\cfg\config.toml) | "
	Launch := 'Run("AHK" /restart /ErrorStdOut "SCRIPT") | '
	Waiting := "<I *Caller*suspended=false* | S *30000 ms*PID*>"
	AssertLifecycleReport("Reloads", [
		"plain: 1 1 told= " . Asked . Owned . Launch . "TimerArmOneShotMs(500) | NotifierSend(menu.reloading)» " . Waiting,
		"suspended: 1 1 told= " . StrReplace(Asked, "(0)", "(1)") . Owned . "ScriptShortcutPausedChordsCarry | "
			. "FSWriteDurable(C:\cfg\suspend_restore.marker.pending.stage,INTENT) | FSRead(C:\cfg\suspend_restore.marker.pending.stage) | "
			. "FSAtomicMoveReplace(C:\cfg\suspend_restore.marker.pending.stage,C:\cfg\suspend_restore.marker.pending) | "
			. Launch . "TimerArmOneShotMs(500) | NotifierSend(menu.reloading)»"
			. " <I *Caller*suspended=true* | I *suspend_restore.marker* | S *30000 ms*PID*>",
		"program: 0 0 told= «ProgramActions_Stop(0)» <I *Caller*>",
		"program text: 0 0 told= «ProgramActions_Stop(0)» <I *Caller*>",
		"program raise: 0 0 told= «ProgramActions_Stop(0)» <I *Caller* | E *broken*>",
		"barrier: 1 1 told= «ProgramActions_Stop(0) | " . Owned . Launch . "TimerArmOneShotMs(500) | NotifierSend(menu.reloading)» " . Waiting,
		"busy: 1 0 told= " . Asked . "TimerArmOneShotMs(100)» <I *Caller* | I *configuration write*>",
		"busy quiet: 0 0 told=config-lease C:\cfg\config.toml " . SubStr(Asked, 1, -3) . "» <I *Caller* | E *config*>",
		"stale: 0 0 told= " . Asked . Owned . "NotifierSend(onboarding.error.write_failed) | _ConfigWriteTerminalRelease»"
			. " <I *Caller* | E *bundle* | E *config-owner*C:\cfg\config.toml*>",
		"stale quiet: 0 0 told=config-owner C:\cfg\config.toml " . Asked . Owned . "_ConfigWriteTerminalRelease» <I *Caller* | E *bundle*>",
		"quiet: 1 1 told= " . Asked . Owned . Launch . "TimerArmOneShotMs(500)» " . Waiting,
		"no process: 0 0 told= " . Asked . Owned . Launch . "_ConfigWriteTerminalRelease» <I *Caller* | E *successor*process id*>",
		"chords: 0 0 told= " . StrReplace(Asked, "(0)", "(1)") . Owned . "ScriptShortcutPausedChordsCarry | "
			. "NotifierSend(onboarding.error.write_failed) | _ConfigWriteTerminalRelease»"
			. " <I *Caller* | E *prepare*suspend_restore.marker*>"
	])
	; The next driver starts once the lease is owned and the pause is on disk.
	AssertLifecycleOrder("Reloads", 2, "ProgramActions_Stop", "ConfigWriteAcquireLifecycleBundle", "_ConfigWriteLeaseSelectOwner",
		"FSWriteDurable", "FSRead", "FSAtomicMoveReplace", "Run", "NotifierSend")
	AssertLifecycleOrder("Reloads", 12, "Run", "_ConfigWriteTerminalRelease")
}
Test("reload: it launches one successor or says at which stage it stopped (lifecycle-reload)",
	_LCXL_Reloads)

_LCXL_JoinedReloads() {
	AssertLifecycleReport("JoinedReloads", [
		"TypeError: *refusal callback*",
		"100 I *Caller* | I *pid 31* | I *Caller* | E *pid 31* | I *Caller* | E *pid 31*",
		"1 acquired=0 same=1 release=0",
		"0 released=0",
		"10000",
		"001",
		"late «NotifierSend(init.reload_refused_body)»"
	])
}
Test("reload: a request joins the one under way unless it has duties of its own (lifecycle-reload)",
	_LCXL_JoinedReloads)





; =============================
; =============================
; ======= 2/ The Launch =======
; =============================
; =============================

_LCXL_Workers() {
	Asked := " «KLPF_CancelAll | UIASW_Stop(canceled)» "
	AssertLifecycleReport("Workers", [
		"1 1 0: 1" . Asked . "<>",
		"1 0 0: 1" . Asked . "<>",
		"1 0 1: 0" . Asked . "<W *true*false*>",
		"0 1 0: 0" . Asked . "<W *false*true*>",
		"raise 1 0: 0" . Asked . "<E *etrics projection*broken* | W *false*true*>",
		"1 raise 0: 1" . Asked . "<E *UIA*broken*>",
		"1 raise 1: 0" . Asked . "<E *UIA*broken* | W *true*false*>",
		"1 1 1: 1" . Asked . "<>"
	])
}
Test("reload: a worker that may still run is reported before the launch (lifecycle-reload)",
	_LCXL_Workers)

_LCXL_Launches() {
	AssertLifecycleReport("Launches", [
		'"AHK" /restart /ErrorStdOut "SCRIPT" offer=0 after= 4242 77',
		'"AHK" /force /ErrorStdOut "SCRIPT" offer=1 after= 4242 77'
	])
}
Test("reload: a prepared successor starts beside this driver with an offer (lifecycle-reload)",
	_LCXL_Launches)

_LCXL_Handover() {
	Asked := "«PLC_OpenProcessHandle(9,1) | PLC_OpenNamedEvent(E) | PLC_AskReloadClose(8) | PLC_CloseNativeHandle(77) | PLC_CloseNativeHandle(55)"
	Again := ' | Run("AHK" /force /ErrorStdOut "SCRIPT") | PLC_OpenProcessHandle(4242,7) | ExitApp(0)» '
	Released := "«KeyboardHookGuard_Stop | HotstringPrefixWatcherStop | HookDispatcher.Stop | KeyboardHookGuard_AnswerNow | "
		. "LLM_NavEventOwner_Stop(0,1) | KeyboardHookGuard_RemoveHooks | PLC_SetEventHandle(66)»"
	AssertLifecycleReport("Handover", [
		"released: " . Asked . "» reason= after= <I *why* | I *released*>",
		"ended: " . Asked . "» reason= after= <I *why* | I *ended*>",
		"silent: " . Asked . Again . "reason=*50 ms* after= <I *why*>",
		"changed: " . Asked . Again . "reason=a changed file: x after= <I *why*>",
		"0«»",
		"1 " . Released . " <I *true*>",
		"0 " . Released . " <W *hook* | I *false*>"
	])
	; The guard would install the hook again, and the hook's thread is answered before
	; it is joined. The next driver is told once nothing here holds a key.
	for Line in [6, 7] {
		AssertLifecycleOrder("Handover", Line, "KeyboardHookGuard_Stop", "KeyboardHookGuard_RemoveHooks", "PLC_SetEventHandle")
		AssertLifecycleOrder("Handover", Line, "KeyboardHookGuard_AnswerNow", "LLM_NavEventOwner_Stop", "KeyboardHookGuard_RemoveHooks")
	}
	AssertLifecycleOrder("Handover", 3, "PLC_AskReloadClose", "Run", "ExitApp")
}
Test("reload: the prepared driver takes the keys, or an ordinary boot replaces it (lifecycle-reload)",
	_LCXL_Handover)
