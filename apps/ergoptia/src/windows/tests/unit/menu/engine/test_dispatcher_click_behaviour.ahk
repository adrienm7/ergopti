; tests/unit/menu/engine/test_dispatcher_click_behaviour.ahk

; ==============================================================================
; MODULE: Menu Dispatcher Click Behaviour Tests
; DESCRIPTION:
; What a click on a registered row does: the state a check row asks for, the
; native delivery, the bypass of a dropped click, the deferral behind a write
; and every refusal, with the lines each one logs.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include %A_ScriptDir%/support/core/timers_due.ahk

; Registers one row in a private menu and returns its identity.
_DCB_Row(Menus, Callback, CheckedFn := 0, Label := "row") {
	global _MenuDispatchTokens
	NativeMenu := _DRB_Menu(Menus)
	AssertEqual(1, RegisterMenuItem(NativeMenu, Label, Callback, "", CheckedFn))
	ItemId := _MenuItemIdAtPosition(NativeMenu, 0)
	return {Menu: NativeMenu, ItemId: ItemId, Token: _MenuDispatchTokens[ItemId]}
}

_DCB_ClickState(Menus) {
	global _MenuDispatchTokens
	Live := Map("value", false)
	Row := _DCB_Row(Menus, (*) => 0, () => Live["value"])
	Args := ["row", 1, Row.Menu]
	Click := _MenuDispatchClickRegistration(Row.ItemId, Row.Token, Args)
	AssertEqual(Row.ItemId, Click.ItemId)
	AssertEqual(Row.Token, Click.Token)
	AssertEqual(1, Click.Desired, "an unchecked row is asked to be checked")
	Row.Menu.Check("row")
	AssertEqual(0, _MenuDispatchClickRegistration(Row.ItemId, Row.Token, Args).Desired,
		"the checkmark the user saw wins over the predicate")
	Row.Menu.Uncheck("row")
	Live["value"] := true
	AssertEqual(1, _MenuDispatchClickRegistration(Row.ItemId, Row.Token, Args).Desired)
	for Unreadable in [["", 0, 0], ["row", 1], ["row", 0, Row.Menu], ["row", "1", Row.Menu],
			["row", 9, Row.Menu], ["row", 1, "menu"]]
		AssertEqual(0, _MenuDispatchClickRegistration(Row.ItemId, Row.Token, Unreadable).Desired,
			"without a readable native row the predicate answers")
	Live["value"] := false
	AssertEqual(1, _MenuDispatchClickRegistration(Row.ItemId, Row.Token, ["", 0, 0]).Desired)
	Plain := _DCB_Row(Menus, (*) => 0)
	AssertFalse(_MenuDispatchClickRegistration(Plain.ItemId, Plain.Token, Args).HasOwnProp("Desired"))
	AssertFalse(_MenuDispatchClickRegistration(Row.ItemId, Row.Token + 100, Args).HasOwnProp("Desired"),
		"a retired token has no predicate")
	Broken := _DCB_Row(Menus, (*) => 0, () => _DRB_Throw("unreadable"))
	Result := Map()
	Lines := _DRB_Logged(() => (Result["click"] := _MenuDispatchClickRegistration(Broken.ItemId, Broken.Token,
		["", 0, 0])))
	AssertFalse(Result["click"].HasOwnProp("Desired"))
	AssertEqual(1, _DRB_Count(Lines, "checkmark of menu item " . Broken.ItemId . " could not be read: unreadable"))
}
Test("dispatcher click: a check row records the opposite of the checkmark the user saw",
	(*) => _DRB_Isolated(_DCB_ClickState))

_DCB_AlreadyApplied(Menus) {
	Live := Map("value", true)
	Row := _DCB_Row(Menus, (*) => 0, () => Live["value"])
	Wants := (Desired) => {ItemId: Row.ItemId, Token: Row.Token, Desired: Desired}
	AssertFalse(_MenuCommandAlreadyApplied(0))
	AssertFalse(_MenuCommandAlreadyApplied({ItemId: Row.ItemId, Token: Row.Token}))
	AssertFalse(_MenuCommandAlreadyApplied({ItemId: Row.ItemId, Token: Row.Token + 100, Desired: 1}))
	AssertFalse(_MenuCommandAlreadyApplied(Wants.Call(0)), "the state differs: the command runs")
	Result := Map()
	Lines := _DRB_Logged(() => (Result["on"] := _MenuCommandAlreadyApplied(Wants.Call(1))))
	AssertTrue(Result["on"])
	AssertEqual(1, _DRB_Count(Lines, "already checked, the state its click asked for"))
	Live["value"] := false
	Lines := _DRB_Logged(() => (Result["off"] := _MenuCommandAlreadyApplied(Wants.Call(0))))
	AssertTrue(Result["off"])
	AssertEqual(1, _DRB_Count(Lines, "already unchecked"))
	Broken := _DCB_Row(Menus, (*) => 0, () => _DRB_Throw("gone"))
	Lines := _DRB_Logged(() => (Result["bad"] := _MenuCommandAlreadyApplied(
		{ItemId: Broken.ItemId, Token: Broken.Token, Desired: 1})))
	AssertFalse(Result["bad"], "an unreadable state lets the command run")
	AssertEqual(1, _DRB_Count(Lines, "could not be read before its command: gone"))
}
Test("dispatcher click: a late command is skipped only when its row already shows the asked state",
	(*) => _DRB_Isolated(_DCB_AlreadyApplied))

_DCB_Tracked(Menus) {
	global _MenuDispatchLastFire, _MenuDispatchTokens, _MenuDispatchBypassedClicks
	global _MenuDispatchClickSequences
	Seen := []
	Callback := (Args*) => Seen.Push(Args)
	Row := _DCB_Row(Menus, Callback)
	Tracked := {ItemId: Row.ItemId, Token: Row.Token, Callback: Callback}
	_TrackedDispatch(Tracked, "row", 1, Row.Menu)
	AssertEqual(1, Seen.Length)
	AssertEqual("row", Seen[1][1])
	AssertEqual(3, Seen[1].Length, "the native arguments reach the command")
	AssertTrue(_MenuDispatchLastFire[Row.ItemId] > 0, "the retry learns the click was delivered")
	_TrackedDispatch({ItemId: Row.ItemId + 500, Token: Row.Token, Callback: Callback})
	_TrackedDispatch({ItemId: Row.ItemId, Token: Row.Token + 1, Callback: Callback})
	AssertEqual(1, Seen.Length, "an unknown or replaced registration runs nothing")
	_TrackedDispatch({ItemId: 0, Token: 0, Callback: Callback}, "row", 1, Row.Menu)
	AssertEqual(2, Seen.Length, "a row whose id was never found runs its command")
	AssertEqual(3, Seen.RemoveAt(2).Length, "with its native arguments")
	_MenuDispatchClickSequences[Row.ItemId] := 3
	_MenuDispatchBypassedClicks[Row.ItemId] := 3
	_MenuDispatchLastFire[Row.ItemId] := 0
	Lines := _DRB_Logged(() => _TrackedDispatch(Tracked, "row", 1, Row.Menu))
	AssertEqual(1, Seen.Length, "the late native delivery of a bypassed click runs nothing")
	AssertEqual(0, _MenuDispatchLastFire[Row.ItemId])
	AssertEqual(1, _DRB_Count(Lines, "Late native delivery of ItemId=" . Row.ItemId))
	_MenuDispatchClickSequences[Row.ItemId] := 4
	_TrackedDispatch(Tracked)
	AssertEqual(2, Seen.Length, "a newer click runs")
}
Test("dispatcher click: the native delivery runs a live registration once",
	(*) => _DRB_Isolated(_DCB_Tracked))

_DCB_Bypassed(Menus) {
	global _MenuDispatchBypassedClicks, _MenuDispatchClickSequences
	AssertFalse(MenuDispatchClickAlreadyBypassed(7))
	_MenuDispatchBypassedClicks[7] := 2
	AssertFalse(MenuDispatchClickAlreadyBypassed(7), "no click sequence, nothing bypassed")
	_MenuDispatchClickSequences[7] := 3
	AssertFalse(MenuDispatchClickAlreadyBypassed(7))
	_MenuDispatchClickSequences[7] := 2
	AssertTrue(MenuDispatchClickAlreadyBypassed(7))
	_MenuDispatchBypassedClicks.Delete(7)
	AssertFalse(MenuDispatchClickAlreadyBypassed(7))
}
Test("dispatcher click: only the recorded click sequence counts as already bypassed",
	(*) => _DRB_Isolated(_DCB_Bypassed))

_DCB_WmCommand(Menus) {
	global _MenuDispatchClickSequences, _MenuDispatchBypassedClicks
	Runs := []
	Row := _DCB_Row(Menus, (*) => Runs.Push(1))
	Id := Row.ItemId
	_OnMenuCommandWmCommand(Id, 12, 0x111, 0)
	_OnMenuCommandWmCommand(Id | 0x10000, 0, 0x111, 0)
	_OnMenuCommandWmCommand(Id + 500, 0, 0x111, 0)
	AssertEqual(0, _MenuDispatchClickSequences.Count, "controls, accelerators and unknown ids are ignored")
	; Both clicks come before the retry of the first one.
	TestTimersHeld(() => (_OnMenuCommandWmCommand(Id, 0, 0x111, 0),
		AssertEqual(1, _MenuDispatchClickSequences[Id]),
		_OnMenuCommandWmCommand(Id, 0, 0x111, 0),
		AssertEqual(2, _MenuDispatchClickSequences[Id], "each click has its own sequence")))
	Deadline := A_TickCount + TEST_NATIVE_SETTLE_TIMEOUT_MS
	while !_MenuDispatchBypassedClicks.Has(Id) && A_TickCount < Deadline
		Sleep(5)
	AssertEqual(1, Runs.Length, "the retry runs the dropped click once, for the newest click only")
	AssertEqual(2, _MenuDispatchBypassedClicks[Id])
}
Test("dispatcher click: a menu selection nothing delivered is run by the retry",
	(*) => _DRB_Isolated(_DCB_WmCommand))

_DCB_Missed(Menus) {
	global _MenuDispatchLastFire, _MenuDispatcherEpoch, _MenuDispatchTokens, _MenuDispatchClickSequences
	global _MenuDispatchBypassedClicks, _MenuDispatchCallbacks
	Seen := []
	Row := _DCB_Row(Menus, (Args*) => Seen.Push(Args))
	Id := Row.ItemId, Token := Row.Token, Epoch := _MenuDispatcherEpoch
	_MenuDispatchClickSequences[Id] := 4
	Critical("Off")
	for Stale in [[0, Epoch + 1, Token, 4], [0, Epoch, Token + 1, 4], [0, Epoch, Token, 3],
			[1, Epoch, Token, 4]] {
		_DispatchIfMissed(Id, Stale*)
		AssertEqual(0, A_IsCritical, "a refused retry leaves the thread interruptible")
		AssertEqual(0, Seen.Length, "stale retry " . A_Index)
	}
	_DispatchIfMissed(Id + 500, 0, Epoch, 1, 0)
	_DispatchIfMissed(Id + 500, 0, Epoch, 0, 1)
	_DispatchIfMissed(Id + 500, 0, 0, 0, 0)
	AssertEqual(0, A_IsCritical)
	AssertEqual(0, Seen.Length)
	AssertEqual(0, _MenuDispatchBypassedClicks.Count)
	Lines := _DRB_Logged(() => _DispatchIfMissed(Id, 0, Epoch, Token, 4))
	AssertEqual(0, A_IsCritical)
	AssertEqual(1, Seen.Length)
	AssertEqual(3, Seen[1].Length)
	AssertEqual("", Seen[1][1])
	AssertEqual(0, Seen[1][2])
	AssertEqual(4, _MenuDispatchBypassedClicks[Id])
	AssertTrue(_MenuDispatchLastFire[Id] > 0)
	AssertEqual(1, _DRB_Count(Lines, "AHK drop detected for ItemId=" . Id))
	; Zero means « do not check ».
	_MenuDispatchLastFire[Id] := 0
	_DispatchIfMissed(Id, 0)
	AssertEqual(2, Seen.Length)
	_MenuDispatchCallbacks.Delete(Id)
	_MenuDispatchLastFire[Id] := 0
	_DispatchIfMissed(Id, 0)
	AssertEqual(2, Seen.Length, "a pruned row has no command left")
	_MenuDispatchCallbacks[Id] := (*) => _DRB_Throw("command failed")
	Result := Map()
	Lines := _DRB_Logged(() => (Result["threw"] := _DCB_Throws(() => _DispatchIfMissed(Id, 0))))
	AssertTrue(Result["threw"], "the failure still reaches the global handler")
	AssertEqual(1, _DRB_Count(Lines, "Bypass dispatch for ItemId=" . Id . " threw: command failed"))
}
_DCB_Throws(Body) {
	try Body.Call()
	catch
		return true
	return false
}
Test("dispatcher click: a retry runs only the click and registration it was armed for",
	(*) => _DRB_Isolated(_DCB_Missed))

_DCB_Snapshot() {
	AssertEqual(0, _MenuCommandRegistrationSnapshot(0))
	for Bad in ["x", 1, {ItemId: 1}, {Token: 1}, {ItemId: 0, Token: 1}, {ItemId: 1, Token: 0},
			{ItemId: -1, Token: 1}, {ItemId: "1", Token: 1}, {ItemId: 1, Token: "1"},
			{ItemId: 1, Token: 1, Desired: 2}, {ItemId: 1, Token: 1, Desired: -1},
			{ItemId: 1, Token: 1, Desired: "1"}]
		AssertThrows(_MenuCommandRegistrationSnapshot.Bind(Bad), "bad registration " . A_Index)
	Source := {ItemId: 3, Token: 4, Desired: 0}
	Copy := _MenuCommandRegistrationSnapshot(Source)
	Source.ItemId := 9
	AssertEqual(3, Copy.ItemId, "the accepted identity is frozen")
	AssertEqual(4, Copy.Token)
	AssertEqual(0, Copy.Desired)
	AssertEqual(1, _MenuCommandRegistrationSnapshot({ItemId: 1, Token: 1, Desired: 1}).Desired)
	AssertFalse(_MenuCommandRegistrationSnapshot({ItemId: 1, Token: 1}).HasOwnProp("Desired"))
}
Test("dispatcher click: an accepted registration is validated and copied", _DCB_Snapshot)

_DCB_Current(Menus) {
	global _MenuDispatchTokens
	_MenuDispatchTokens[5] := 8
	AssertTrue(_MenuCommandRegistrationCurrent(0))
	AssertTrue(_MenuCommandRegistrationCurrent({ItemId: 5, Token: 8}))
	AssertFalse(_MenuCommandRegistrationCurrent({ItemId: 5, Token: 9}))
	AssertFalse(_MenuCommandRegistrationCurrent({ItemId: 6, Token: 8}))
	AssertFalse(_MenuCommandRegistrationCurrent(1))
	AssertFalse(_MenuCommandRegistrationCurrent("x"))
	_MenuDispatchTokens[5] := "8"
	AssertFalse(_MenuCommandRegistrationCurrent({ItemId: 5, Token: 8}), "only an integer token is a token")
}
Test("dispatcher click: a registration is current while its token is", (*) => _DRB_Isolated(_DCB_Current))

_DCB_Deferral(Menus) {
	global _MenuDispatchTokens
	Runs := [], Armed := []
	Command := (Value) => (Runs.Push(Value), "ran")
	Arm := (Fn, Ms) => Armed.Push({Fn: Fn, Ms: Ms})
	State := Map("busy", true)
	Busy := () => State["busy"]
	Result := Map()
	AssertThrows(() => MenuCommandRun("text", []), "a command is callable")
	Lines := _DRB_Logged(() => (Result["first"] := MenuCommandRun(Command, ["a"], 0, Busy, Arm)))
	AssertEqual("", Result["first"])
	AssertEqual(1, _DRB_Count(Lines, "Menu command deferred: a configuration write is in progress"))
	AssertEqual(100, Armed[1].Ms)
	Lines := _DRB_Logged(Armed[1].Fn)
	AssertEqual(0, _DRB_Count(Lines, "Menu command deferred"), "one line per click, not per look")
	AssertEqual(2, Armed.Length)
	State["busy"] := false
	Lines := _DRB_Logged(Armed[2].Fn)
	AssertEqual(1, Runs.Length)
	AssertEqual("a", Runs[1])
	AssertEqual(1, _DRB_Count(Lines, "Deferred menu command runs after 200 ms"))
	State["busy"] := true
	Lines := _DRB_Logged(() => (Result["last"] := MenuCommandRun(Command, ["b"], 99, Busy, Arm)))
	AssertEqual(3, Armed.Length, "the hundredth look is still armed")
	Lines := _DRB_Logged(() => (Result["over"] := MenuCommandRun(Command, ["c"], 100, Busy, Arm)))
	AssertEqual("ran", Result["over"], "past the bound the command runs and returns its own value")
	AssertEqual("c", Runs[2])
	AssertEqual(1, _DRB_Count(Lines, "did not end in 10000 ms"))
	AssertEqual(0, _DRB_Count(Lines, "Deferred menu command runs after"))
	Lines := _DRB_Logged(() => (Result["now"] := MenuCommandRun(Command, ["d"], 0,
		Busy, (*) => _DRB_Throw("no timer"))))
	AssertEqual("ran", Result["now"], "a command that cannot be scheduled is not lost")
	AssertEqual(1, _DRB_Count(Lines, "could not be scheduled: no timer; it runs now"))
	State["busy"] := false
	Lines := _DRB_Logged(() => MenuCommandRun(Command, ["e"], 0, Busy, Arm))
	AssertEqual(0, _DRB_Count(Lines, "Deferred menu command runs after"))
}
Test("dispatcher click: a command waits for a configuration write, within a bound",
	(*) => _DRB_Isolated(_DCB_Deferral))

_DCB_Retired(Menus) {
	global _MenuDispatchTokens
	Runs := []
	Command := (*) => (Runs.Push(1), "ran")
	Row := _DCB_Row(Menus, Command)
	Registration := {ItemId: Row.ItemId, Token: Row.Token}
	Result := Map()
	Retire := () => (_MenuDispatchTokens[Row.ItemId] := Row.Token + 1, false)
	Lines := _DRB_Logged(() => (Result["late"] := MenuCommandRun(Command, [], 0, Retire, 0, Registration)))
	AssertEqual(false, Result["late"])
	AssertEqual(1, _DRB_Count(Lines, "registration retired before delivery"))
	Lines := _DRB_Logged(() => (Result["gone"] := MenuCommandRun(Command, [], 0, () => false, 0, Registration)))
	AssertEqual(false, Result["gone"])
	AssertEqual(1, _DRB_Count(Lines, "refused because its native registration was retired"))
	AssertEqual(0, Runs.Length)
	Live := Map("value", true)
	Checked := _DCB_Row(Menus, Command, () => Live["value"])
	Applied := {ItemId: Checked.ItemId, Token: Checked.Token, Desired: 1}
	AssertEqual("", MenuCommandRun(Command, [], 0, () => false, 0, Applied))
	AssertEqual(0, Runs.Length, "the state the click asked for is already there")
	Live["value"] := false
	AssertEqual("ran", MenuCommandRun(Command, [], 0, () => false, 0, Applied))
}
Test("dispatcher click: a retired or already applied command does not run",
	(*) => _DRB_Isolated(_DCB_Retired))

_DCB_HeldFixture(Fixture) {
	global _MenuReloadReplayRoot
	Tray := _MRR_BuildTray(Fixture, "here")
	_MenuReloadReplayRoot := Tray.Root
	_MRR_ReloadPending()
	Result := Map()
	Lines := _DRB_Logged(() => (Result["value"] := MenuCommandRun(Tray.Command, ["Toggle", 2, Tray.Sub], 0,
		() => false, (*) => _DRB_Throw("no timer"), Tray.Identity)))
	AssertEqual("ran", Result["value"], "a held command whose look cannot be armed runs now")
	AssertEqual(0, MenuReloadReplay_HeldCount(), "and is not also handed to the successor")
	AssertEqual(1, _DRB_Count(Lines, "could not be scheduled: no timer; it runs now"))
	Armed := []
	AssertEqual("", MenuCommandRun(Tray.Command, ["Toggle", 2, Tray.Sub], 0, () => false,
		(Fn, Ms) => Armed.Push(Ms), Tray.Identity))
	AssertEqual(100, Armed[1])
}
Test("dispatcher click: a command held for a reload is released when it cannot be scheduled",
	(*) => _MRR_Run(_DCB_HeldFixture))

_DCB_AfterPublication(Fixture) {
	global _MenuReloadReplayRoot, _MenuReloadReplayPublished
	Tray := _MRR_BuildTray(Fixture, "here")
	_MenuReloadReplayRoot := Tray.Root
	_MRR_ReloadPending()
	_MenuReloadReplayPublished := true
	AssertEqual("", MenuCommandRun(Tray.Command, ["Toggle", 2, Tray.Sub], 0, () => false, 0, Tray.Identity))
	AssertEqual(0, Fixture.Runs.Length, "once the successor holds the commands, nothing runs here")
}
Test("dispatcher click: a command after the hand-off runs nowhere in this instance",
	(*) => _MRR_Run(_DCB_AfterPublication))

_DCB_TokenMissing(Menus) {
	global _MenuDispatchCallbacks, _MenuDispatchClickSequences
	_MenuDispatchCallbacks[31] := (*) => 0
	_OnMenuCommandWmCommand(31, 0, 0x111, 0)
	AssertEqual(0, _MenuDispatchClickSequences.Count, "a row without a registration is never retried")
}
Test("dispatcher click: a selection without a token arms no retry", (*) => _DRB_Isolated(_DCB_TokenMissing))
