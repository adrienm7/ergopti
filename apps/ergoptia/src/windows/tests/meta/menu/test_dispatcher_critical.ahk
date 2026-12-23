; tests/meta/menu/test_dispatcher_critical.ahk

; ==============================================================================
; MODULE: MenuDispatcher Critical-Section Guard Meta Test
; DESCRIPTION:
; Regression guard for the "Critical held across callback starves keyboard
; hook" finding (bypass-dispatch-critical-starves-keyboard-hook).
;
; menu/engine/dispatcher.ahk _DispatchIfMissed() previously opened Critical
; at the top of the function and never released it before Callback.Call().
; AHK's Critical mode prevents the current thread from being interrupted — it
; also prevents the low-level keyboard hook thread from delivering keystrokes
; beyond the OS LowLevelHooksTimeout (~300 ms). Any menu action that takes
; longer than that budget (network calls, file I/O, GUI rebuilds) would cause
; Windows to silently drop the physical keystroke that triggered it.
;
; The fix: Critical "Off" is released immediately after the atomic state check
; (gate / LastFire stamp) and before Callback.Call(). These tests assert the
; command runs with Critical off: they drive the bypass on a real menu row.
; ==============================================================================

#Requires AutoHotkey v2.0




; ===================================================
; ===================================================
; ======= 1/ Bypass fixture =========================
; ===================================================
; ===================================================

; A row whose command takes the three menu-callback parameters exactly: a
; bypass that passed fewer would raise instead of running it.
_MDC_BypassedCommand(State, ItemName, ItemPos, MenuObj) {
	State.Runs += 1
	State.Critical := A_IsCritical
	State.Arity := [ItemName, ItemPos, MenuObj].Length
}

; Registers that row and runs the bypass the dispatcher fires when
; AutoHotkey's own delivery of a click is late.
_MDC_RunBypass(State) {
	global _MenuDispatchTokens, _MenuDispatchClickSequences, _MenuDispatchLastFire, _MenuDispatcherEpoch
	RowMenu := Menu()
	try {
		AssertEqual(1, RegisterMenuItem(RowMenu, "bypass", _MDC_BypassedCommand.Bind(State)), "a plain command row")
		ItemId := _MenuItemIdAtPosition(RowMenu, 0)
		_MenuDispatchClickSequences[ItemId] := 1
		LastFire := _MenuDispatchLastFire.Has(ItemId) ? _MenuDispatchLastFire[ItemId] : 0
		_DispatchIfMissed(ItemId, LastFire, _MenuDispatcherEpoch, _MenuDispatchTokens[ItemId], 1)
	} finally {
		RowMenu.Delete()
		MenuDispatcher_PruneMenu(RowMenu)
	}
}




; ===================================================
; ===================================================
; ======= 2/ Critical-release assertions ============
; ===================================================
; ===================================================

; The command observes the thread's Critical state while it runs: the bypass
; releases it before the command, so the hook thread is never starved.
_MDC_CriticalReleasedBeforeCallback() {
	State := { Runs: 0, Critical: -1, Arity: 0 }
	PreviousCritical := Critical("Off")
	try _MDC_RunBypass(State)
	finally Critical(PreviousCritical)
	AssertEqual(1, State.Runs, "the bypass runs the late click once")
	AssertEqual(0, State.Critical, "_DispatchIfMissed must release Critical before the command runs")
	AssertEqual(0, A_IsCritical, "the bypass leaves no Critical behind")
}
Test("menu_dispatcher: _DispatchIfMissed releases Critical before Callback.Call()", _MDC_CriticalReleasedBeforeCallback)
