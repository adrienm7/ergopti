; tests/unit/tray/test_dispatcher_delivery_behaviour.ahk

; ==============================================================================
; MODULE: Menu Dispatcher Delivery Behaviour
; DESCRIPTION:
; How one click reaches its command: native delivery, the WM_COMMAND retry and
; its fences, the bypass receipt that stops a second run, and the check-row
; state a late command must honour. Driven on one private registration.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include %A_ScriptDir%/support/core/timers_due.ahk





; ==========================
; ==========================
; ======= 1/ Fixture =======
; ==========================
; ==========================

global _DPD_Runs := []
global _DPD_Checked := false

_DPD_Command(Args*) {
	global _DPD_Runs
	_DPD_Runs.Push(Args.Length)
	return "ran"
}

_DPD_IsChecked() {
	global _DPD_Checked
	return _DPD_Checked
}

_DPD_Unreadable() {
	throw Error("unreadable checkmark")
}

_DPD_Boom(*) {
	throw Error("command failed")
}

; One registered id on private dispatcher tables; no timer and no native row. A tray
; rebuild another test asked for comes due at any line: it emptied these tables, or
; dropped the row of no live menu, and the click then ran nothing. It leaves them alone
; here, and no other test's write keeps a command waiting.
_DPD_Isolated(Scenario) {
	global _MenuDispatchCallbacks, _MenuDispatchLastFire, _MenuDispatchTokens, _MenuDispatchCheckedFns
	global _MenuDispatchClickSequences, _MenuDispatchBypassedClicks, _DPD_Runs, _DPD_Checked
	Saved := [_MenuDispatchCallbacks, _MenuDispatchLastFire, _MenuDispatchTokens, _MenuDispatchCheckedFns,
		_MenuDispatchClickSequences, _MenuDispatchBypassedClicks]
	_MenuDispatchCallbacks := Map(40200, _DPD_Command), _MenuDispatchLastFire := Map(40200, 0)
	_MenuDispatchTokens := Map(40200, 11), _MenuDispatchCheckedFns := Map()
	_MenuDispatchClickSequences := Map(), _MenuDispatchBypassedClicks := Map()
	_DPD_Runs := [], _DPD_Checked := false
	Others := [MenuDispatcher_Reset, MenuDispatcher_BeginReplacement, MenuDispatcher_PruneMenu, MenuCommandConfigBusy]
	for Fn in Others
		Fn.DefineProp("Call", { Call: (*) => false })
	try Scenario.Call()
	finally {
		for Fn in Others
			Fn.DeleteProp("Call")
		_MenuDispatchCallbacks := Saved[1], _MenuDispatchLastFire := Saved[2]
		_MenuDispatchTokens := Saved[3], _MenuDispatchCheckedFns := Saved[4]
		_MenuDispatchClickSequences := Saved[5], _MenuDispatchBypassedClicks := Saved[6]
	}
}





; ==================================
; ==================================
; ======= 2/ Native delivery =======
; ==================================
; ==================================

_DPD_TrackedScenario() {
	global _DPD_Runs, _MenuDispatchLastFire, _MenuDispatchClickSequences, _MenuDispatchBypassedClicks
	Live := {ItemId: 40200, Token: 11, Callback: _DPD_Command}
	_TrackedDispatch({ItemId: 40200, Token: 10, Callback: _DPD_Command}, "Row", 1, 0)
	_TrackedDispatch({ItemId: 40201, Token: 11, Callback: _DPD_Command}, "Row", 1, 0)
	AssertEqual(0, _DPD_Runs.Length, "a replaced or unknown registration runs nothing")
	AssertEqual(0, _MenuDispatchLastFire[40200], "and records no delivery")

	Before := A_TickCount
	_TrackedDispatch(Live, "Row", 1, 0)
	AssertEqual(1, _DPD_Runs.Length, "the live registration runs")
	AssertEqual(3, _DPD_Runs[1], "with the menu's arguments")
	Assert(_MenuDispatchLastFire[40200] >= Before, "the delivery is stamped for the retry to see")

	_MenuDispatchClickSequences[40200] := 2
	_MenuDispatchBypassedClicks[40200] := 2
	_MenuDispatchLastFire[40200] := 5
	_TrackedDispatch(Live, "Row", 1, 0)
	AssertEqual(1, _DPD_Runs.Length, "a late delivery of a bypassed click runs nothing")
	AssertEqual(5, _MenuDispatchLastFire[40200], "and leaves the stamp alone")
	_MenuDispatchClickSequences[40200] := 3
	_TrackedDispatch(Live, "Row", 1, 0)
	AssertEqual(2, _DPD_Runs.Length, "a newer click on the same row runs")
	_TrackedDispatch({ItemId: 0, Token: 0, Callback: _DPD_Command}, "Row", 1, 0)
	AssertEqual(3, _DPD_Runs.Length, "a row whose id was never found has this delivery alone, and runs")
}
Test("menu_dispatcher behaviour: native delivery runs the live registration once per click",
	_DPD_Isolated.Bind(_DPD_TrackedScenario))

_DPD_BypassedReceipts() {
	global _MenuDispatchClickSequences, _MenuDispatchBypassedClicks
	AssertFalse(MenuDispatchClickAlreadyBypassed(40200), "no receipt, no click")
	_MenuDispatchBypassedClicks[40200] := 1
	AssertFalse(MenuDispatchClickAlreadyBypassed(40200), "a receipt without a sequence proves nothing")
	_MenuDispatchClickSequences[40200] := 2
	AssertFalse(MenuDispatchClickAlreadyBypassed(40200), "an older receipt does not cover a newer click")
	_MenuDispatchClickSequences[40200] := 1
	AssertTrue(MenuDispatchClickAlreadyBypassed(40200))
	_MenuDispatchBypassedClicks.Delete(40200)
	AssertFalse(MenuDispatchClickAlreadyBypassed(40200), "a sequence without a receipt is a fresh click")
}
Test("menu_dispatcher behaviour: a bypass receipt covers exactly its own click",
	_DPD_Isolated.Bind(_DPD_BypassedReceipts))





; ===========================================
; ===========================================
; ======= 3/ WM_COMMAND and the retry =======
; ===========================================
; ===========================================

_DPD_WmFilters() {
	global _MenuDispatchClickSequences, _MenuDispatchTokens, _MenuDispatchCallbacks, _DPD_Runs
	_OnMenuCommandWmCommand(40200, 1234, 0x111, 0)
	_OnMenuCommandWmCommand(40201, 0, 0x111, 0)
	AssertEqual(0, _MenuDispatchClickSequences.Count, "a control notification or an unknown id is ignored")
	_MenuDispatchTokens.Delete(40200)
	_OnMenuCommandWmCommand(40200, 0, 0x111, 0)
	AssertEqual(0, _MenuDispatchClickSequences.Count, "a registration without a token is ignored")
	_MenuDispatchTokens[40200] := 11
	_MenuDispatchCallbacks.Delete(40200)
	_OnMenuCommandWmCommand(40200, 0, 0x111, 0)
	AssertEqual(0, _MenuDispatchClickSequences.Count, "a token without a callback is ignored")
	Sleep(200) ; host-bound: a run that must not happen can only be observed over a window
	AssertEqual(0, _DPD_Runs.Length, "no retry was armed")
}
Test("menu_dispatcher behaviour: only a registered menu selection arms a retry",
	_DPD_Isolated.Bind(_DPD_WmFilters))

_DPD_WmRetry() {
	global _MenuDispatchClickSequences, _DPD_Runs, _MenuDispatchBypassedClicks
	; Both clicks come before the retry of the first one.
	TestTimersHeld(() => (_OnMenuCommandWmCommand(40200, 0, 0x111, 0),
		AssertEqual(1, _MenuDispatchClickSequences[40200]),
		AssertEqual(0, _DPD_Runs.Length, "AutoHotkey is given time to deliver the click itself"),
		_OnMenuCommandWmCommand(40200, 0, 0x111, 0),
		AssertEqual(2, _MenuDispatchClickSequences[40200], "each click advances the row's sequence")))
	Deadline := A_TickCount + TEST_NATIVE_SETTLE_TIMEOUT_MS
	while _DPD_Runs.Length == 0 && A_TickCount < Deadline
		Sleep(10)
	AssertEqual(1, _DPD_Runs.Length, "only the newest click's retry runs the command")
	AssertEqual(2, _MenuDispatchBypassedClicks[40200], "which records that click as served")
}
Test("menu_dispatcher behaviour: an undelivered click is run by its retry, once",
	_DPD_Isolated.Bind(_DPD_WmRetry))

_DPD_WmDelivered() {
	global _DPD_Runs, _MenuDispatchLastFire
	TestTimersHeld(() => (_OnMenuCommandWmCommand(40200, 0, 0x111, 0), _MenuDispatchLastFire[40200] := 99))
	Sleep(300) ; host-bound: a run that must not happen can only be observed over a window
	AssertEqual(0, _DPD_Runs.Length, "a click AutoHotkey delivered is not run again")
}
Test("menu_dispatcher behaviour: the retry stands down once the click was delivered",
	_DPD_Isolated.Bind(_DPD_WmDelivered))

_DPD_RetryFences() {
	global _DPD_Runs, _MenuDispatcherEpoch, _MenuDispatchClickSequences, _MenuDispatchCallbacks
	_MenuDispatchClickSequences[40200] := 4
	_DispatchIfMissed(40200, 0, _MenuDispatcherEpoch + 1, 11, 4)
	_DispatchIfMissed(40200, 0, _MenuDispatcherEpoch, 10, 4)
	_DispatchIfMissed(40201, 0, _MenuDispatcherEpoch, 11, 4)
	_DispatchIfMissed(40200, 0, _MenuDispatcherEpoch, 11, 3)
	_DispatchIfMissed(40200, 8, _MenuDispatcherEpoch, 11, 4)
	AssertEqual(0, _DPD_Runs.Length, "a rebuilt, replaced, unknown, superseded or delivered click is dropped")
	AssertEqual(0, A_IsCritical, "every refusal releases Critical")
	_MenuDispatchCallbacks.Delete(40200)
	_DispatchIfMissed(40200, 0, _MenuDispatcherEpoch, 11, 4)
	AssertEqual(0, _DPD_Runs.Length, "a forgotten callback is not invented")
	AssertEqual(0, A_IsCritical)
	_MenuDispatchCallbacks[40200] := _DPD_Command
	Before := A_TickCount
	_DispatchIfMissed(40200, 0, _MenuDispatcherEpoch, 11, 4)
	AssertEqual(1, _DPD_Runs.Length, "the exact click runs")
	AssertEqual(3, _DPD_Runs[1])
	Assert(_MenuDispatchLastFire[40200] >= Before, "the bypass stamps its delivery")
}
Test("menu_dispatcher behaviour: the retry runs only the exact click it was armed for",
	_DPD_Isolated.Bind(_DPD_RetryFences))

_DPD_RetryThrows() {
	global _MenuDispatchCallbacks
	_MenuDispatchCallbacks[40200] := _DPD_Boom
	AssertThrows(() => _DispatchIfMissed(40200, 0), "a failing command is not swallowed by the bypass")
	AssertEqual(0, A_IsCritical)
}
Test("menu_dispatcher behaviour: a command failing in the bypass stays visible",
	_DPD_Isolated.Bind(_DPD_RetryThrows))





; ==================================================
; ==================================================
; ======= 4/ Check rows and command identity =======
; ==================================================
; ==================================================

_DPD_CheckState() {
	global _DPD_Checked, _MenuDispatchCheckedFns
	_MenuDispatchCheckedFns[40200] := {Token: 11, Fn: _DPD_IsChecked}
	Off := _MenuDispatchClickRegistration(40200, 11, [])
	AssertEqual(1, Off.Desired, "a click on an unchecked row asks for checked")
	AssertEqual(40200, Off.ItemId)
	AssertEqual(11, Off.Token)
	AssertFalse(_MenuCommandAlreadyApplied(Off), "off to on: the command still has to run")
	_DPD_Checked := true
	AssertEqual(0, _MenuDispatchClickRegistration(40200, 11, ["", 0, 0]).Desired, "and the reverse")

	Done := {ItemId: 40200, Token: 11, Desired: 1}
	AssertTrue(_MenuCommandAlreadyApplied(Done), "a row already in the asked state is left alone")
	AssertFalse(_MenuCommandAlreadyApplied({ItemId: 40200, Token: 10, Desired: 1}), "a stale token proves nothing")
	AssertFalse(_MenuCommandAlreadyApplied({ItemId: 40200, Token: 11}), "a plain click always runs")
	AssertFalse(_MenuCommandAlreadyApplied(0))

	_MenuDispatchCheckedFns[40200] := {Token: 11, Fn: _DPD_Unreadable}
	AssertFalse(_MenuCommandAlreadyApplied(Done), "an unreadable checkmark does not lose the command")
	AssertFalse(_MenuDispatchClickRegistration(40200, 11, []).HasOwnProp("Desired"),
		"an unreadable checkmark leaves a plain toggle")
}
Test("menu_dispatcher behaviour: a check click records and honours the state it asked for",
	_DPD_Isolated.Bind(_DPD_CheckState))

_DPD_Snapshot() {
	AssertEqual(0, _MenuCommandRegistrationSnapshot(0))
	Original := {ItemId: 1, Token: 1, Desired: 0}
	Copy := _MenuCommandRegistrationSnapshot(Original)
	Original.ItemId := 2, Original.Token := 2, Original.Desired := 1
	AssertEqual(1, Copy.ItemId, "the snapshot is frozen")
	AssertEqual(1, Copy.Token)
	AssertEqual(0, Copy.Desired)
	AssertEqual(1, _MenuCommandRegistrationSnapshot({ItemId: 1, Token: 1, Desired: 1}).Desired)
	AssertFalse(_MenuCommandRegistrationSnapshot({ItemId: 1, Token: 1}).HasOwnProp("Desired"))
	for Bad in [1, "", {ItemId: 1}, {Token: 1}, {ItemId: 0, Token: 1}, {ItemId: -1, Token: 1},
			{ItemId: "1", Token: 1}, {ItemId: 1, Token: 0}, {ItemId: 1, Token: "1"},
			{ItemId: 1, Token: 1, Desired: 2}, {ItemId: 1, Token: 1, Desired: -1},
			{ItemId: 1, Token: 1, Desired: "1"}]
		AssertThrows(_MenuCommandRegistrationSnapshot.Bind(Bad), "invalid identity is refused")
}
Test("menu_dispatcher behaviour: a command registration is validated and copied", _DPD_Snapshot)

_DPD_Free() {
	return false
}

; Retires the registration while the dispatcher is asking whether to wait.
_DPD_RetireWhileAsking() {
	global _MenuDispatchTokens
	_MenuDispatchTokens[40200] := 12
	return false
}

_DPD_RunIdentity() {
	global _DPD_Runs, _DPD_Checked, _MenuDispatchCheckedFns, _MenuDispatchTokens
	Live := {ItemId: 40200, Token: 11}
	AssertTrue(_MenuCommandRegistrationCurrent(Live))
	AssertTrue(_MenuCommandRegistrationCurrent(0), "an explicit legacy command has no registration")
	AssertFalse(_MenuCommandRegistrationCurrent(1))
	AssertFalse(_MenuCommandRegistrationCurrent({ItemId: 40200, Token: 10}))
	AssertFalse(_MenuCommandRegistrationCurrent({ItemId: 40201, Token: 11}))

	AssertEqual("ran", MenuCommandRun(_DPD_Command, ["a"], 0, _DPD_Free, 0, Live))
	AssertEqual(false, MenuCommandRun(_DPD_Command, ["a"], 0, _DPD_Free, 0, {ItemId: 40200, Token: 10}),
		"a retired registration is refused")
	AssertEqual(false, MenuCommandRun(_DPD_Command, ["a"], 0, _DPD_RetireWhileAsking, 0, Live),
		"a registration retiring before delivery is refused")
	AssertEqual(1, _DPD_Runs.Length, "neither refusal ran the command")

	_MenuDispatchTokens[40200] := 11
	_MenuDispatchCheckedFns[40200] := {Token: 11, Fn: _DPD_IsChecked}
	_DPD_Checked := true
	AssertEqual("", MenuCommandRun(_DPD_Command, ["a"], 0, _DPD_Free, 0, {ItemId: 40200, Token: 11, Desired: 1}))
	AssertEqual(1, _DPD_Runs.Length, "a late check command does not flip the row back")
}
Test("menu_dispatcher behaviour: a command runs only for a current, unapplied registration",
	_DPD_Isolated.Bind(_DPD_RunIdentity))

; The tick the user saw on the native row decides what the click asks for; the
; live predicate answers only when the click arrives without its menu.
_DPD_NativeTickWins() {
	global _DPD_Checked, _MenuDispatchCheckedFns
	_MenuDispatchCheckedFns[40200] := {Token: 11, Fn: _DPD_IsChecked}
	Native := Menu()
	Native.Add("Row", _DPD_Command)
	try {
		_DPD_Checked := true
		AssertEqual(1, _MenuDispatchClickRegistration(40200, 11, ["Row", 1, Native]).Desired,
			"an unticked row asks for checked, whatever the predicate says by then")
		Native.Check("Row")
		_DPD_Checked := false
		AssertEqual(0, _MenuDispatchClickRegistration(40200, 11, ["Row", 1, Native]).Desired,
			"a ticked row asks for unchecked")
		AssertEqual(1, _MenuDispatchClickRegistration(40200, 11, ["Row", 0, Native]).Desired,
			"without a position the predicate answers")
		AssertEqual(1, _MenuDispatchClickRegistration(40200, 11, ["Row", 9, Native]).Desired,
			"an unreadable native row leaves the predicate to answer")
	} finally Native.Delete()
}
Test("menu_dispatcher behaviour: a check click asks for the opposite of the tick it saw",
	_DPD_Isolated.Bind(_DPD_NativeTickWins))

_DPD_BypassArguments() {
	global _MenuDispatchCallbacks, _MenuDispatchClickSequences, _MenuDispatcherEpoch
	Seen := []
	_MenuDispatchCallbacks[40200] := (Args*) => Seen.Push(Args)
	_MenuDispatchClickSequences[40200] := 1
	_DispatchIfMissed(40200, 0, _MenuDispatcherEpoch, 11, 1)
	AssertEqual(1, Seen.Length)
	AssertEqual(3, Seen[1].Length)
	AssertEqual("", Seen[1][1], "a bypassed click names no row")
	AssertEqual(0, Seen[1][2], "no position")
	AssertEqual(0, Seen[1][3], "and no menu")
}
Test("menu_dispatcher behaviour: the bypass hands the command empty menu arguments",
	_DPD_Isolated.Bind(_DPD_BypassArguments))

_DPD_DeferredDurationIsLogged() {
	global _LOGGER_TEST_SINK, MENU_COMMAND_DEFERRAL_RETRY_MS
	Lines := []
	Snapshot := _TLOG_CaptureLoggerState()
	Saved := _LOGGER_TEST_SINK
	try {
		_ResetLogger()
		_LOGGER_TEST_SINK := (Line) => Lines.Push(Line)
		MenuCommandRun(_DPD_Command, [], 3, _DPD_Free)
	} finally {
		_LOGGER_TEST_SINK := Saved
		_TLOG_RestoreLoggerState(Snapshot)
	}
	Found := 0
	for Line in Lines
		Found += InStr(Line, "Deferred menu command runs after " . (3 * MENU_COMMAND_DEFERRAL_RETRY_MS) . " ms.") ? 1 : 0
	AssertEqual(1, Found, "the wait the user saw is named")
}
Test("menu_dispatcher behaviour: a deferred command logs how long it waited",
	_DPD_Isolated.Bind(_DPD_DeferredDurationIsLogged))
