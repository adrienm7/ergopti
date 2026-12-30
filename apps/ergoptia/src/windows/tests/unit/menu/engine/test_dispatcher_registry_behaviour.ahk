; tests/unit/menu/engine/test_dispatcher_registry_behaviour.ahk

; ==============================================================================
; MODULE: Menu Dispatcher Registry Behaviour Tests
; DESCRIPTION:
; What menu/engine/dispatcher.ahk records when a row is registered or inserted,
; what a reset, a single-menu prune and the terminal retirement remove, and how
; an item identifier is read back from a native menu. Private menus and fresh
; dispatcher tables stand for the tray's.
; ==============================================================================

#Requires AutoHotkey v2.0

; Runs Body with fresh dispatcher tables, then restores the live ones.
_DRB_Isolated(Body) {
	global _MenuDispatchCallbacks, _MenuDispatchLastFire, _MenuDispatcherEpoch, _MenuDispatchTokens
	global _MenuDispatchTokenCounter, _MenuDispatchClickSequences, _MenuDispatchBypassedClicks
	global _MenuDispatchOwnerHandles, _MenuDispatchCheckedFns, _MenuReloadReplayIdentities
	global _MenuItemRefGreyedReasons, _MenuRowEntryLeaves
	Saved := [_MenuDispatchCallbacks, _MenuDispatchLastFire, _MenuDispatcherEpoch, _MenuDispatchTokens,
		_MenuDispatchTokenCounter, _MenuDispatchClickSequences, _MenuDispatchBypassedClicks,
		_MenuDispatchOwnerHandles, _MenuDispatchCheckedFns, _MenuReloadReplayIdentities,
		_MenuItemRefGreyedReasons, _MenuRowEntryLeaves]
	Menus := []
	try {
		_MenuDispatchCallbacks := Map(), _MenuDispatchLastFire := Map(), _MenuDispatchTokens := Map()
		_MenuDispatchClickSequences := Map(), _MenuDispatchBypassedClicks := Map()
		_MenuDispatchOwnerHandles := Map(), _MenuDispatchCheckedFns := Map()
		_MenuReloadReplayIdentities := Map(), _MenuItemRefGreyedReasons := Map(), _MenuRowEntryLeaves := Map()
		Body.Call(Menus)
	} finally {
		for NativeMenu in Menus
			NativeMenu.Delete()
		_MenuDispatchCallbacks := Saved[1], _MenuDispatchLastFire := Saved[2]
		_MenuDispatcherEpoch := Saved[3], _MenuDispatchTokens := Saved[4]
		_MenuDispatchTokenCounter := Saved[5], _MenuDispatchClickSequences := Saved[6]
		_MenuDispatchBypassedClicks := Saved[7], _MenuDispatchOwnerHandles := Saved[8]
		_MenuDispatchCheckedFns := Saved[9], _MenuReloadReplayIdentities := Saved[10]
		_MenuItemRefGreyedReasons := Saved[11], _MenuRowEntryLeaves := Saved[12]
	}
}

; The log lines Body writes.
_DRB_Logged(Body) {
	global _LOGGER_TEST_SINK
	Lines := []
	Snapshot := _TLOG_CaptureLoggerState()
	SavedSink := _LOGGER_TEST_SINK
	try {
		_ResetLogger()
		_LOGGER_TEST_SINK := (Line) => Lines.Push(Line)
		Body.Call()
	} finally {
		_LOGGER_TEST_SINK := SavedSink
		_TLOG_RestoreLoggerState(Snapshot)
	}
	return Lines
}

_DRB_Count(Lines, Text) {
	Count := 0
	for Line in Lines
		Count += InStr(Line, Text) ? 1 : 0
	return Count
}

_DRB_Menu(Menus) {
	NativeMenu := Menu()
	Menus.Push(NativeMenu)
	return NativeMenu
}

_DRB_Register(Menus) {
	global _MenuDispatchCallbacks, _MenuDispatchLastFire, _MenuDispatchTokens, _MenuDispatchTokenCounter
	global _MenuDispatchOwnerHandles, _MenuDispatchCheckedFns
	NativeMenu := _DRB_Menu(Menus)
	First := (*) => 1, Second := (*) => 2, Checked := (*) => true
	Before := _MenuDispatchTokenCounter
	AssertEqual(1, RegisterMenuItem(NativeMenu, "One", First, "menu/one", Checked))
	AssertEqual(1, RegisterMenuItem(NativeMenu, "Two", Second))
	One := _MenuItemIdAtPosition(NativeMenu, 0), Two := _MenuItemIdAtPosition(NativeMenu, 1)
	AssertTrue(One > 0 && Two > 0 && One != Two)
	AssertTrue(_MenuDispatchCallbacks[One] == First && _MenuDispatchCallbacks[Two] == Second)
	AssertEqual(Before + 1, _MenuDispatchTokens[One], "each registration takes the next token")
	AssertEqual(Before + 2, _MenuDispatchTokens[Two])
	AssertEqual(0, _MenuDispatchLastFire[One], "a fresh row has never fired")
	AssertEqual("menu/one", _MenuReloadReplayIdentityOf(One))
	AssertEqual("", _MenuReloadReplayIdentityOf(Two))
	AssertTrue(_MenuDispatchCheckedFns[One].Fn == Checked)
	AssertFalse(_MenuDispatchCheckedFns.Has(Two))
	AssertTrue(_MenuDispatchOwnerHandles.Has(NativeMenu.Handle), "the menu is owned before it is attached")
	; A re-registration without a predicate drops the old one.
	AssertEqual(1, RegisterMenuItem(NativeMenu, "One", Second))
	AssertFalse(_MenuDispatchCheckedFns.Has(One))
	AssertEqual(2, _MenuItemCount(NativeMenu))
}
Test("dispatcher registry: a registered row records its callback, token, identity and checkmark",
	(*) => _DRB_Isolated(_DRB_Register))

_DRB_Refusals(Menus) {
	global _MenuDispatchCallbacks
	NativeMenu := _DRB_Menu(Menus)
	AssertThrows(() => RegisterMenuItem(NativeMenu, "x", (*) => 0, 5), "an identity is a String")
	AssertThrows(() => RegisterMenuItem(NativeMenu, "x", (*) => 0, "", 5), "a predicate is callable or 0")
	AssertThrows(() => RegisterMenuItem(NativeMenu, "x", (*) => 0, "", "yes"))
	AssertThrows(() => RegisterMenuItemInsert(NativeMenu, "1&", "x", (*) => 0, 5))
	AssertEqual(0, _MenuItemCount(NativeMenu), "a refused registration adds no row")
	Failing := {Handle: 0}
	Failing.DefineProp("Add", {Call: (*) => _DRB_Throw("add refused")})
	Failing.DefineProp("Insert", {Call: (*) => _DRB_Throw("insert refused")})
	Result := Map()
	Lines := _DRB_Logged(() => (Result["add"] := RegisterMenuItem(Failing, "Lost", (*) => 0),
		Result["insert"] := RegisterMenuItemInsert(Failing, "3&", "Lost too", (*) => 0)))
	AssertEqual(0, Result["add"])
	AssertEqual(0, Result["insert"])
	AssertEqual(0, _MenuDispatchCallbacks.Count)
	AssertEqual(1, _DRB_Count(Lines, "Menu.Add failed for 'Lost': add refused"))
	AssertEqual(1, _DRB_Count(Lines, "Menu.Insert failed for 'Lost too' before '3&': insert refused"))
}
_DRB_Throw(Message) {
	throw Error(Message)
}
Test("dispatcher registry: an invalid or refused registration is reported and records nothing",
	(*) => _DRB_Isolated(_DRB_Refusals))

; A row added by the caller itself, so two rows can share one caption.
_DRB_Insert(Menus) {
	global _MenuDispatchCallbacks, _MenuDispatchTokens, _MenuDispatchLastFire, _MenuDispatchOwnerHandles
	global _MenuDispatchTokenCounter
	NativeMenu := _DRB_Menu(Menus)
	AssertEqual(1, RegisterMenuItem(NativeMenu, "Last", (*) => 0))
	Before := _MenuDispatchTokenCounter
	Callback := (*) => 1
	_MenuDispatchOwnerHandles := Map()
	AssertEqual(1, RegisterMenuItemInsert(NativeMenu, "1&", "First", Callback, "menu/first"))
	Id := _MenuItemIdAtPosition(NativeMenu, 0)
	AssertEqual("First", TrayMenuHandleItemCaption(NativeMenu.Handle, 0))
	AssertTrue(_MenuDispatchCallbacks[Id] == Callback)
	AssertEqual(Before + 1, _MenuDispatchTokens[Id])
	AssertEqual(0, _MenuDispatchLastFire[Id])
	AssertEqual("menu/first", _MenuReloadReplayIdentityOf(Id))
	AssertTrue(_MenuDispatchOwnerHandles.Has(NativeMenu.Handle))
	; Named by caption rather than position: the unique caption finds the new row.
	Named := (*) => 2
	AssertEqual(1, RegisterMenuItemInsert(NativeMenu, "Last", "Middle", Named))
	AssertEqual("Middle", TrayMenuHandleItemCaption(NativeMenu.Handle, 1))
	AssertTrue(_MenuDispatchCallbacks[_MenuItemIdAtPosition(NativeMenu, 1)] == Named)
	; A caption present twice names no row when no position is given.
	Count := _MenuDispatchCallbacks.Count
	Result := Map()
	Lines := _DRB_Logged(() => (Result["twin"] := RegisterMenuItemInsert(NativeMenu, "Middle", "Last", (*) => 3)))
	AssertEqual(0, Result["twin"])
	AssertEqual(Count, _MenuDispatchCallbacks.Count)
	AssertEqual(1, _DRB_Count(Lines, "Ambiguous insert label (matched 2 items)"))
	AssertEqual(1, _DRB_Count(Lines, "Could not resolve an item id for 'Last'"))
	; The same twin in an Add is the first row of that caption, the one AutoHotkey updates.
	Updated := (*) => 4
	Lines := _DRB_Logged(() => (Result["add"] := RegisterMenuItem(NativeMenu, "Last", Updated)))
	AssertEqual(1, Result["add"])
	AssertEqual("Last", TrayMenuHandleItemCaption(NativeMenu.Handle, 1))
	AssertTrue(_MenuDispatchCallbacks[_MenuItemIdAtPosition(NativeMenu, 1)] == Updated)
	AssertEqual(0, Lines.Length, "nothing is wrong with it")
}
Test("dispatcher registry: an inserted row is bound by position, else by its unique caption",
	(*) => _DRB_Isolated(_DRB_Insert))

_DRB_Positions(Menus) {
	NativeMenu := _DRB_Menu(Menus), Child := _DRB_Menu(Menus)
	Child.Add("inner", (*) => 0)
	NativeMenu.Add("Leaf", (*) => 0)
	NativeMenu.Add("Parent", Child)
	Leaf := _MenuItemIdAtPosition(NativeMenu, 0)
	AssertTrue(Leaf > 0)
	AssertEqual(0, _MenuItemIdAtPosition(NativeMenu, -1))
	AssertEqual(0, _MenuItemIdAtPosition(NativeMenu, 2))
	AssertEqual(0, _MenuItemIdAtPosition(NativeMenu, 1), "a submenu row has no command id")
	AssertEqual(0, _MenuItemIdAtPosition({Handle: 0}, 0))
	AssertEqual(0, _MenuItemIdAtPosition({}, 0), "an object without a handle")
	AssertEqual(2, _MenuItemCount(NativeMenu))
	AssertEqual(-1, _MenuItemCount({}))
	AssertEqual(Leaf, _FindUniqueMenuItemIdByName(NativeMenu, "Leaf"))
	AssertEqual(0, _FindUniqueMenuItemIdByName(NativeMenu, "Parent"), "a submenu row is no command")
	AssertEqual(0, _FindUniqueMenuItemIdByName(NativeMenu, "Absent"))
	AssertEqual(0, _FindUniqueMenuItemIdByName(NativeMenu, "Lea"))
	AssertEqual(0, _FindUniqueMenuItemIdByName({Handle: 0}, "Leaf"))
	AssertEqual(0, _FindUniqueMenuItemIdByName({}, "Leaf"))
	AssertEqual(1, _ParseInsertPosition("1&"))
	AssertEqual(12, _ParseInsertPosition("12&"))
	for Text in ["0&", "a&", "x1&", "1&x", "1", "&1", ""]
		AssertEqual(0, _ParseInsertPosition(Text), Text)
	AssertEqual(0, _ParseInsertPosition(3), "a number is not the notation")
}
Test("dispatcher registry: item ids, captions and insert positions are read back exactly",
	(*) => _DRB_Isolated(_DRB_Positions))

_DRB_Reset(Menus) {
	global _MenuDispatchCallbacks, _MenuDispatchLastFire, _MenuDispatcherEpoch, _MenuDispatchTokens
	global _MenuDispatchClickSequences, _MenuDispatchBypassedClicks, _MenuDispatchOwnerHandles
	global _MenuDispatchCheckedFns, _MenuReloadReplayIdentities, _MenuItemRefGreyedReasons, _MenuRowEntryLeaves
	Tables := () => [_MenuDispatchCallbacks, _MenuDispatchLastFire, _MenuDispatchTokens,
		_MenuDispatchCheckedFns, _MenuReloadReplayIdentities, _MenuItemRefGreyedReasons,
		_MenuRowEntryLeaves, _MenuDispatchOwnerHandles, _MenuDispatchClickSequences, _MenuDispatchBypassedClicks]
	_DRB_Fill(Tables.Call())
	Epoch := _MenuDispatcherEpoch
	MenuDispatcher_BeginReplacement()
	AssertEqual(Epoch + 1, _MenuDispatcherEpoch, "a replacement voids pending retries")
	for Index, Table in Tables.Call()
		AssertEqual(Index > 8 ? 0 : 1, Table.Count, "replacement keeps registrations, drops clicks: " . Index)
	_DRB_Fill(Tables.Call())
	MenuDispatcher_Reset()
	AssertEqual(Epoch + 2, _MenuDispatcherEpoch)
	for Index, Table in Tables.Call()
		AssertEqual(0, Table.Count, "a reset forgets everything: " . Index)
}
_DRB_Fill(Tables) {
	for Table in Tables
		Table[1] := 1
}
Test("dispatcher registry: a replacement drops pending clicks, a reset drops every registration",
	(*) => _DRB_Isolated(_DRB_Reset))

; Marks every per-item table for one id.
_DRB_Note(Id) {
	global _MenuDispatchLastFire, _MenuDispatchClickSequences, _MenuDispatchBypassedClicks
	global _MenuDispatchCheckedFns
	_MenuDispatchLastFire[Id] := 5
	_MenuDispatchClickSequences[Id] := 1
	_MenuDispatchBypassedClicks[Id] := 1
	_MenuDispatchCheckedFns[Id] := 1
}

_DRB_AssertTracked(Id, Expected, What) {
	global _MenuDispatchCallbacks, _MenuDispatchLastFire, _MenuDispatchTokens, _MenuDispatchClickSequences
	global _MenuDispatchBypassedClicks, _MenuDispatchCheckedFns, _MenuReloadReplayIdentities
	for Index, Table in [_MenuDispatchCallbacks, _MenuDispatchLastFire, _MenuDispatchTokens,
			_MenuDispatchClickSequences, _MenuDispatchBypassedClicks, _MenuDispatchCheckedFns,
			_MenuReloadReplayIdentities]
		AssertEqual(Expected, Table.Has(Id), What . " (table " . Index . ")")
}

_DRB_Prune(Menus) {
	global _MenuDispatchCallbacks
	Rebuilt := _DRB_Menu(Menus), Detached := _DRB_Menu(Menus), Deep := _DRB_Menu(Menus)
	Deeper := _DRB_Menu(Menus)
	RegisterMenuItem(Rebuilt, "kept", (*) => 0, "i/kept")
	RegisterMenuItem(Rebuilt, "gone", (*) => 0, "i/gone")
	RegisterMenuItem(Detached, "elsewhere", (*) => 0, "i/elsewhere")
	RegisterMenuItem(Deeper, "deep", (*) => 0, "i/deep")
	Deep.Add("deeper", Deeper)
	Detached.Add("deep", Deep)
	Kept := _MenuItemIdAtPosition(Rebuilt, 0), Gone := _MenuItemIdAtPosition(Rebuilt, 1)
	Elsewhere := _MenuItemIdAtPosition(Detached, 0), DeepId := _MenuItemIdAtPosition(Deeper, 0)
	for Id in [Kept, Gone, Elsewhere, DeepId]
		_DRB_Note(Id)
	Lines := _DRB_Logged(() => MenuDispatcher_PruneMenu(Rebuilt))
	AssertEqual(0, _DRB_Count(Lines, "Pruned"), "nothing dead, nothing reported")
	Rebuilt.Delete("gone")
	Lines := _DRB_Logged(() => MenuDispatcher_PruneMenu(Rebuilt))
	AssertEqual(1, _DRB_Count(Lines, "Pruned 1 dead menu-item ID(s)"))
	_DRB_AssertTracked(Gone, false, "a deleted row leaves every table")
	_DRB_AssertTracked(Kept, true, "a row of the rebuilt menu stays")
	_DRB_AssertTracked(Elsewhere, true, "a row of a detached menu stays")
	_DRB_AssertTracked(DeepId, true, "as does one two submenus down")
}
Test("dispatcher registry: a single-menu prune drops only the rows no owned menu holds",
	(*) => _DRB_Isolated(_DRB_Prune))

_DRB_PruneReleased(Menus) {
	global _MenuDispatchOwnerHandles, _MenuDispatchCallbacks
	Living := _DRB_Menu(Menus)
	RegisterMenuItem(Living, "kept", (*) => 0)
	Released := Menu()
	RegisterMenuItem(Released, "lost", (*) => 0)
	Handle := Released.Handle, Lost := _MenuItemIdAtPosition(Released, 0)
	Released := 0
	AssertTrue(_MenuDispatchOwnerHandles.Has(Handle), "the ledger keeps no reference to the menu")
	MenuDispatcher_PruneMenu(Living)
	AssertFalse(_MenuDispatchOwnerHandles.Has(Handle), "a destroyed handle leaves the ledger")
	AssertFalse(_MenuDispatchCallbacks.Has(Lost))
	AssertEqual(1, _MenuDispatchCallbacks.Count)
	; A menu whose handle cannot be read says nothing about which rows are dead.
	_MenuDispatchCallbacks[424242] := 1
	MenuDispatcher_PruneMenu({})
	AssertTrue(_MenuDispatchCallbacks.Has(424242))
}
Test("dispatcher registry: a destroyed menu leaves the ledger and its rows are dropped",
	(*) => _DRB_Isolated(_DRB_PruneReleased))

_DRB_Receipts(Menus) {
	global _MenuDispatchOwnerHandles, MENU_DISPATCH_OWNER_PROPERTY
	NativeMenu := _DRB_Menu(Menus)
	AssertFalse(_MenuDispatchOwnerReceipt(NativeMenu))
	_MenuDispatchTrackOwner(NativeMenu)
	Receipt := _MenuDispatchOwnerReceipt(NativeMenu)
	AssertTrue(Receipt is Object && _MenuDispatchOwnerHandles[NativeMenu.Handle] == Receipt)
	_MenuDispatchTrackOwner(NativeMenu)
	AssertTrue(_MenuDispatchOwnerReceipt(NativeMenu) == Receipt, "one receipt per menu lifetime")
	AssertThrows(() => _MenuDispatchTrackOwner({Handle: 0}), "a menu without a handle cannot be owned")
	Handle := NativeMenu.Handle
	AssertTrue(_MenuDispatchResolveOwner(Handle, Receipt) == NativeMenu)
	AssertFalse(_MenuDispatchResolveOwner(Handle, {}), "another lifetime's receipt")
	AssertFalse(_MenuDispatchResolveOwner(Handle, 0))
	AssertFalse(_MenuDispatchResolveOwner(0, Receipt), "no such handle")
	Broken := _DRB_Menu(Menus)
	Broken.DefineProp(MENU_DISPATCH_OWNER_PROPERTY, {Value: "text"})
	AssertThrows(() => _MenuDispatchTrackOwner(Broken), "a damaged receipt is refused")
	Getter := _DRB_Menu(Menus)
	Getter.DefineProp(MENU_DISPATCH_OWNER_PROPERTY, {Get: (*) => _DRB_Throw("getter invoked")})
	AssertFalse(_MenuDispatchOwnerReceipt(Getter), "a getter is never invoked")
}
Test("dispatcher registry: a menu is owned through its own data receipt",
	(*) => _DRB_Isolated(_DRB_Receipts))

_DRB_Shutdown(Menus) {
	global _MenuDispatchOwnerHandles, _MenuDispatchCallbacks, _MenuDispatchClickSequences, _MenuDispatchTokens
	Root := _DRB_Menu(Menus), Detached := _DRB_Menu(Menus), Child := _DRB_Menu(Menus)
	RegisterMenuItem(Root, "top", (*) => 0)
	RegisterMenuItem(Detached, "other", (*) => 0)
	RegisterMenuItem(Child, "inner", (*) => 0)
	Root.Add("child", Child)
	Stale := _DRB_Menu(Menus)
	_MenuDispatchOwnerHandles[Stale.Handle] := {}
	_MenuDispatchCallbacks[99] := 1, _MenuDispatchTokens[99] := 1
	try {
		AssertThrows(() => MenuDispatcher_Shutdown("tray"), "the root is an owned menu")
		OnMessage(0x0111, _OnMenuCommandWmCommand)
		DllCall("SendMessageW", "ptr", A_ScriptHwnd, "uint", 0x111, "ptr", 99, "ptr", 0)
		AssertEqual(1, _MenuDispatchClickSequences[99], "the click hook is installed")
		Previous := Critical("Off")
		MenuDispatcher_Shutdown(Root)
		AssertEqual(0, A_IsCritical, "the caller's interruptibility is restored")
		Critical(Previous)
		AssertEqual(0, _MenuItemCount(Root))
		AssertEqual(0, _MenuItemCount(Detached), "a detached menu is emptied too")
		AssertEqual(0, _MenuItemCount(Child))
		AssertEqual(0, _MenuDispatchCallbacks.Count)
		AssertEqual(0, _MenuDispatchOwnerHandles.Count, "retired and stale entries alike")
		AssertEqual(0, _MenuItemCount(Stale))
		_MenuDispatchCallbacks[99] := 1, _MenuDispatchTokens[99] := 1
		DllCall("SendMessageW", "ptr", A_ScriptHwnd, "uint", 0x111, "ptr", 99, "ptr", 0)
		AssertFalse(_MenuDispatchClickSequences.Has(99), "a click after retirement is ignored")
	} finally OnMessage(0x0111, _OnMenuCommandWmCommand)
}
Test("dispatcher registry: terminal retirement empties every owned menu and unhooks clicks",
	(*) => _DRB_Isolated(_DRB_Shutdown))

_DRB_ShutdownKeepsForeign(Menus) {
	global _MenuDispatchOwnerHandles
	Root := _DRB_Menu(Menus), Foreign := _DRB_Menu(Menus)
	Foreign.Add("not ours", (*) => 0)
	_MenuDispatchOwnerHandles[Foreign.Handle] := {}
	try MenuDispatcher_Shutdown(Root)
	finally OnMessage(0x0111, _OnMenuCommandWmCommand)
	AssertEqual(1, _MenuItemCount(Foreign), "a handle whose receipt does not match is never emptied")
	AssertFalse(_MenuDispatchOwnerHandles.Has(Foreign.Handle))
}
Test("dispatcher registry: retirement forgets but never empties an unauthenticated menu",
	(*) => _DRB_Isolated(_DRB_ShutdownKeepsForeign))

_DRB_Init() {
	Lines := _DRB_Logged(_MenuDispatcherInit)
	AssertEqual(1, _DRB_Count(Lines, "WM_COMMAND retry hook installed (retry delay: 60 ms)"))
}
Test("dispatcher registry: installing the click hook is reported with its delay", _DRB_Init)
