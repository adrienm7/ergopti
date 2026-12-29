; tests/unit/menu/engine/test_dispatcher_boundaries_behaviour.ahk

; ==============================================================================
; MODULE: Menu Dispatcher Boundary Tests
; DESCRIPTION:
; How the click hook starts, how a row is found among captions changed natively,
; the reason of each refusal, and the cases at the limits of a click
; (menu/engine/dispatcher.ahk).
; ==============================================================================

#Requires AutoHotkey v2.0

; Whether the hook the module installs as it loads hears a menu selection.
_DBB_HookHears() {
	global _MenuDispatchCallbacks, _MenuDispatchTokens, _MenuDispatchClickSequences
	_MenuDispatchCallbacks[99] := (*) => 0, _MenuDispatchTokens[99] := 1
	DllCall("SendMessageW", "ptr", A_ScriptHwnd, "uint", 0x111, "ptr", 99, "ptr", 0)
	Heard := _MenuDispatchClickSequences.Has(99)
	_MenuDispatchCallbacks.Delete(99), _MenuDispatchTokens.Delete(99)
	if Heard
		_MenuDispatchClickSequences.Delete(99)
	return Heard
}
; What a freshly started instance holds, read before any test can change it.
global _DBB_AtStart := {Epoch: _MenuDispatcherEpoch, Token: _MenuDispatchTokenCounter, Heard: _DBB_HookHears()}

_DBB_Start() {
	global _DBB_AtStart
	AssertEqual(0, _DBB_AtStart.Epoch, "no tray was rebuilt yet")
	AssertEqual(0, _DBB_AtStart.Token, "no row was registered yet")
	AssertTrue(_DBB_AtStart.Heard, "the first tray click is already watched")
	AssertEqual(-1, _MenuItemCount({}))
}
Test("dispatcher boundaries: a started instance watches clicks and holds no registration (dispatcher-boundaries)",
	_DBB_Start)

_DBB_Reasons() {
	NativeMenu := Menu()
	Identity := "A menu replay identity must be a String."
	AssertEqual(Identity, _RRA_Message(() => RegisterMenuItem(NativeMenu, "x", (*) => 0, 5)))
	AssertEqual(Identity, _RRA_Message(() => RegisterMenuItemInsert(NativeMenu, "1&", "x", (*) => 0, 5)))
	AssertEqual("A menu checkmark predicate must be callable or 0.",
		_RRA_Message(() => RegisterMenuItem(NativeMenu, "x", (*) => 0, "", 5)))
	AssertEqual("A menu command must be callable.", _RRA_Message(() => MenuCommandRun("x", [])))
	for Bad in ["x", 1, {ItemId: 1}, {Token: 1}]
		AssertEqual("A menu command registration requires an item and token.",
			_RRA_Message(_MenuCommandRegistrationSnapshot.Bind(Bad)))
	AssertEqual("A menu command registration requires positive integer identity.",
		_RRA_Message(() => _MenuCommandRegistrationSnapshot({ItemId: 0, Token: 1})))
	AssertEqual("A menu click's requested check state must be 0 or 1.",
		_RRA_Message(() => _MenuCommandRegistrationSnapshot({ItemId: 1, Token: 1, Desired: 2})))
	AssertEqual(0, _ParseInsertPosition({}), "an object names no position")
}
Test("dispatcher boundaries: each refused registration says why (dispatcher-boundaries)", _DBB_Reasons)

; Changes a row's native caption behind AutoHotkey's back.
_DBB_Retitle(NativeMenu, Position, Caption) {
	Id := DllCall("GetMenuItemID", "ptr", NativeMenu.Handle, "int", Position, "uint")
	AssertTrue(DllCall("ModifyMenuW", "ptr", NativeMenu.Handle, "uint", Position, "uint", 0x400,
		"ptr", Id, "wstr", Caption, "int") != 0, "the native caption changed")
}

_DBB_Captions(Menus) {
	global _MenuDispatchCallbacks
	NativeMenu := _DRB_Menu(Menus)
	RegisterMenuItem(NativeMenu, "Old", (*) => 0)
	_DBB_Retitle(NativeMenu, 0, "New")
	Callback := (*) => 1
	AssertEqual(1, RegisterMenuItem(NativeMenu, "New", Callback),
		"an appended row is bound by its place, whatever the other captions")
	AssertTrue(_MenuDispatchCallbacks[_MenuItemIdAtPosition(NativeMenu, 1)] == Callback)
	Short := _DRB_Menu(Menus)
	Short.Add("A", (*) => 0)
	Short.Add("Other", (*) => 0)
	AssertEqual(_MenuItemIdAtPosition(Short, 0), _FindUniqueMenuItemIdByName(Short, "A"), "one letter is a caption")
	Lines := _DRB_Logged(() => AssertEqual(0, _FindUniqueMenuItemIdByName(Short, "Absent")))
	AssertEqual(0, _DRB_Count(Lines, "Ambiguous"), "an absent caption is not an ambiguous one")
	_DBB_Retitle(Short, 1, "")
	AssertEqual(0, _FindUniqueMenuItemIdByName(Short, ""), "a row without text has no caption to find")
	Inserted := _DRB_Menu(Menus)
	RegisterMenuItem(Inserted, "Last", (*) => 0)
	RegisterMenuItemInsert(Inserted, "1&", "First", (*) => 0)
	AssertEqual("", _MenuReloadReplayIdentityOf(_MenuItemIdAtPosition(Inserted, 0)))
}
Test("dispatcher boundaries: a row is found by its place, else by a caption it really has (dispatcher-boundaries)",
	(*) => _DRB_Isolated(_DBB_Captions))

; Clicks the rows of a menu through AutoHotkey's own delivery, the retry unhooked.
_DBB_NativeDelivery(Menus) {
	NativeMenu := _DRB_Menu(Menus)
	Seen := []
	RegisterMenuItem(NativeMenu, "Added", (Name, *) => Seen.Push(Name))
	RegisterMenuItemInsert(NativeMenu, "1&", "Inserted", (Name, *) => Seen.Push(Name))
	OnMessage(0x0111, _OnMenuCommandWmCommand, 0)
	try {
		for Position in [0, 1] {
			Id := _MenuItemIdAtPosition(NativeMenu, Position)
			DllCall("PostMessageW", "ptr", A_ScriptHwnd, "uint", 0x111, "ptr", Id, "ptr", 0)
			Deadline := A_TickCount + TEST_NATIVE_SETTLE_TIMEOUT_MS
			while Seen.Length <= Position && A_TickCount < Deadline
				Sleep(5)
		}
	} finally OnMessage(0x0111, _OnMenuCommandWmCommand)
	AssertEqual("Inserted|Added", _TSCS_Join(Seen), "each row runs its own command")
}
Test("dispatcher boundaries: AutoHotkey's own delivery runs added and inserted rows (dispatcher-boundaries)",
	(*) => _DRB_Isolated(_DBB_NativeDelivery))

_DBB_Predicates(Menus) {
	global _MenuDispatchCheckedFns, _MenuDispatchTokens
	Checked := (*) => true
	_MenuDispatchCheckedFns[5] := {Token: 7, Fn: Checked}, _MenuDispatchTokens[5] := 8
	AssertEqual(0, _MenuDispatchCheckedFnOf(5, 7), "a replaced registration keeps no checkmark")
	AssertEqual(0, _MenuDispatchCheckedFnOf(5, 8), "nor does it take the one before it")
	Lines := _DRB_Logged(() => AssertEqual(false, _MenuCommandAlreadyApplied({ItemId: 5, Token: 7, Desired: 1})))
	AssertEqual(0, _DRB_Count(Lines, "could not be read"), "a row without a checkmark is no failure")
	Row := _DCB_Row(Menus, (*) => 0, Checked)
	Row.Menu.Disable("row")
	Args := ["row", 1, Row.Menu]
	AssertEqual(1, _MenuDispatchClickRegistration(Row.ItemId, Row.Token, Args).Desired,
		"a grayed row is not a checked one")
	_MWT_Override(TrayMenuHandleItemState, (*) => _DRB_Throw("no state"),
		() => AssertEqual(0, _MenuDispatchClickRegistration(Row.ItemId, Row.Token, Args).Desired,
			"an unreadable row leaves the answer to the predicate"))
}
Test("dispatcher boundaries: a checkmark belongs to one live registration (dispatcher-boundaries)",
	(*) => _DRB_Isolated(_DBB_Predicates))

_DBB_FirstLook(Menus) {
	Late := "Deferred menu command runs"
	Seen := []
	Command := (Args*) => Seen.Push(Args.Length)
	Row := _DCB_Row(Menus, Command)
	Tracked := {ItemId: Row.ItemId, Token: Row.Token, Callback: Command}
	for Run in [() => MenuCommandRun(Command, []), () => _TrackedDispatch(Tracked, "row", 1, Row.Menu),
			() => _DispatchIfMissed(Row.ItemId, _MenuDispatchLastFire[Row.ItemId])]
		AssertEqual(0, _DRB_Count(_DRB_Logged(Run), Late), "a click that never waited says nothing of a wait")
	AssertEqual(3, Seen.Length)
	Lines := _DRB_Logged(() => MenuCommandRun(Command, [], 1, () => false))
	AssertEqual(1, _DRB_Count(Lines, Late . " after 100 ms"), "one look is a wait")
	_MenuCommandRetry(Command, [], 0, () => false, 0)
	AssertEqual(5, Seen.Length, "a command without a registration is retried as it is")
}
Test("dispatcher boundaries: only a command that waited says how long (dispatcher-boundaries)",
	(*) => _DRB_Isolated(_DBB_FirstLook))

_DBB_Retries(Menus) {
	global _MenuDispatchLastFire, _MenuDispatcherEpoch, _MenuDispatchTokens, _MenuDispatchCallbacks
	global _MENU_RETRY_DELAY_MS
	Runs := []
	Row := _DCB_Row(Menus, (*) => Runs.Push(1))
	Id := Row.ItemId, Delay := _MENU_RETRY_DELAY_MS
	_MenuDispatcherEpoch := 5
	_DispatchIfMissed(Id, 0)
	AssertEqual(1, Runs.Length, "a retry that names no epoch runs in any")
	_MENU_RETRY_DELAY_MS := 10
	try {
		_MenuDispatchLastFire.Delete(Id)
		_OnMenuCommandWmCommand(Id, 0, 0x111, 0)
		Deadline := A_TickCount + TEST_NATIVE_SETTLE_TIMEOUT_MS
		while Runs.Length < 2 && A_TickCount < Deadline
			Sleep(5)
		AssertEqual(2, Runs.Length, "a row that never fired is retried")
		_MenuDispatchLastFire[Id] := 0
		Sleep(100)
		AssertEqual(2, Runs.Length, "one click arms one retry")
	} finally _MENU_RETRY_DELAY_MS := Delay
	_MenuDispatchCallbacks[777] := (*) => Runs.Push(1)
	_DispatchIfMissed(777, 0)
	AssertEqual(3, Runs.Length, "a command without a registration still runs")
}
Test("dispatcher boundaries: a dropped click is retried once, in any epoch it names (dispatcher-boundaries)",
	(*) => _DRB_Isolated(_DBB_Retries))
