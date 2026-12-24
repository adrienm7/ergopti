; tests/meta/platform/input/dispatch/test_bypass_dispatch_arity.ahk

; ==============================================================================
; MODULE: Bypass Dispatch Arity Meta Test
; DESCRIPTION:
; Regression guard for the "bypass-dispatch-wrong-arity" finding (T-W06).
;
; _DispatchIfMissed() in menu/engine/dispatcher.ahk previously called the stored
; callback with a single string argument: Callback.Call("bypass_dispatch").
; AHK menu callbacks registered via Menu.Add receive three positional params
; (ItemName, ItemPos, MenuObj), so passing only one argument causes AHK to
; throw a "too few arguments" error at the call site, silently swallowed by
; the surrounding try block — the bypass fires but the real callback never
; runs, giving the user no feedback that anything happened.
;
; The fix: call Callback.Call("", 0, 0) to satisfy the three-parameter
; contract expected by every menu-item callback in the codebase.
;
; The test drives the bypass on a real menu row whose command takes exactly
; the three menu-callback parameters.
; ==============================================================================

#Requires AutoHotkey v2.0




; =====================================================
; =====================================================
; ======= 1/ Bypass fixture =========================
; =====================================================
; =====================================================

; A row whose command takes the three menu-callback parameters exactly: a
; bypass that passed fewer would raise instead of running it.
_BDA_BypassedCommand(State, ItemName, ItemPos, MenuObj) {
	State.Runs += 1
	State.Critical := A_IsCritical
	State.Arity := [ItemName, ItemPos, MenuObj].Length
}

; Registers that row and runs the bypass the dispatcher fires when
; AutoHotkey's own delivery of a click is late.
_BDA_RunBypass(State) {
	global _MenuDispatchTokens, _MenuDispatchClickSequences, _MenuDispatchLastFire, _MenuDispatcherEpoch
	RowMenu := Menu()
	try {
		AssertEqual(1, RegisterMenuItem(RowMenu, "bypass", _BDA_BypassedCommand.Bind(State)), "a plain command row")
		ItemId := _MenuItemIdAtPosition(RowMenu, 0)
		_MenuDispatchClickSequences[ItemId] := 1
		LastFire := _MenuDispatchLastFire.Has(ItemId) ? _MenuDispatchLastFire[ItemId] : 0
		_DispatchIfMissed(ItemId, LastFire, _MenuDispatcherEpoch, _MenuDispatchTokens[ItemId], 1)
	} finally {
		RowMenu.Delete()
		MenuDispatcher_PruneMenu(RowMenu)
	}
}




; =====================================================
; =====================================================
; ======= 2/ Arity assertions =======================
; =====================================================
; =====================================================

_BDA_ThreeArgCallPresent() {
	State := { Runs: 0, Critical: -1, Arity: 0 }
	_BDA_RunBypass(State)
	AssertEqual(1, State.Runs, "the bypass must run a three-parameter menu command, not raise on it")
	AssertEqual(3, State.Arity, "the command receives the three menu-callback arguments")
}
Test("menu_dispatcher: _DispatchIfMissed calls Callback with 3 args not 1", _BDA_ThreeArgCallPresent)
