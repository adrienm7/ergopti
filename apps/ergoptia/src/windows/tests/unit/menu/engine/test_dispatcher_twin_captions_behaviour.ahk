; tests/unit/menu/engine/test_dispatcher_twin_captions_behaviour.ahk

; ==============================================================================
; MODULE: Menu Dispatcher Twin Caption Tests
; DESCRIPTION:
; What a click runs once a command was registered under a caption the menu
; already holds: AutoHotkey then updates the first row that bears it, in place.
; Real clicks are posted to native menus, the retry hook included
; (menu/engine/dispatcher.ahk).
; ==============================================================================

#Requires AutoHotkey v2.0





; =========================
; =========================
; ======= 1/ Clicks =======
; =========================
; =========================

; Clicks one row and returns what ran, its retry included.
_DTC_Clicked(NativeMenu, Position, Seen) {
	Seen.Length := 0
	Id := _MenuItemIdAtPosition(NativeMenu, Position)
	DllCall("PostMessageW", "ptr", A_ScriptHwnd, "uint", 0x111, "ptr", Id, "ptr", 0)
	Deadline := A_TickCount + TEST_NATIVE_SETTLE_TIMEOUT_MS
	while !Seen.Length && A_TickCount < Deadline
		Sleep(5)
	; The retry of a click that ran must add nothing.
	Sleep(3 * _MENU_RETRY_DELAY_MS)
	return _TSCS_Join(Seen)
}

_DTC_Twins(Menus) {
	Seen := []
	Raw := _DRB_Menu(Menus)
	RegisterMenuItem(Raw, "Row", (*) => Seen.Push("second"))
	Raw.Insert("1&", "Row", (*) => Seen.Push("raw"))
	Tracked := RegisterMenuItem(Raw, "Row", (*) => Seen.Push("new"))
	AssertEqual("new", _DTC_Clicked(Raw, 0, Seen), "a click on the updated row runs its command")
	AssertEqual(1, Tracked, "the first of two rows is the one updated")
	AssertEqual(2, _MenuItemCount(Raw), "and no row is added")
	AssertEqual("second", _DTC_Clicked(Raw, 1, Seen), "its twin keeps its own")

	Known := _DRB_Menu(Menus)
	RegisterMenuItem(Known, "Row", (*) => Seen.Push("old"))
	Known.Insert(, "Row", (*) => Seen.Push("raw"))
	RegisterMenuItem(Known, "Row", (*) => Seen.Push("new"))
	AssertEqual("new", _DTC_Clicked(Known, 0, Seen), "the replaced command never runs again")
	AssertEqual("raw", _DTC_Clicked(Known, 1, Seen))
}
Test("dispatcher twins: a click runs the command last registered under its caption (menu-twin-caption)",
	(*) => _DRB_Isolated(_DTC_Twins))

_DTC_Case(Menus) {
	Seen := []
	NativeMenu := _DRB_Menu(Menus)
	NativeMenu.Add("Before", (*) => 0)
	RegisterMenuItem(NativeMenu, "alpha", (*) => Seen.Push("old"))
	Tracked := RegisterMenuItem(NativeMenu, "Alpha", (*) => Seen.Push("new"))
	AssertEqual("new", _DTC_Clicked(NativeMenu, 1, Seen))
	AssertEqual(1, Tracked)
	AssertEqual(2, _MenuItemCount(NativeMenu), "AutoHotkey names both captions one row")
}
Test("dispatcher twins: captions that differ by case alone name one row (menu-twin-caption)",
	(*) => _DRB_Isolated(_DTC_Case))

_DTC_Dropped(Menus) {
	global _MenuDispatchLastFire
	Seen := []
	NativeMenu := _DRB_Menu(Menus)
	RegisterMenuItem(NativeMenu, "Row", (*) => Seen.Push("old"))
	NativeMenu.Insert(, "Row", (*) => 0)
	RegisterMenuItem(NativeMenu, "Row", (*) => Seen.Push("new"), "menu/row", (*) => false)
	Id := _MenuItemIdAtPosition(NativeMenu, 0)
	_DispatchIfMissed(Id, _MenuDispatchLastFire[Id])
	AssertEqual("new", _TSCS_Join(Seen), "a click AutoHotkey dropped runs the new command too")
	AssertEqual("menu/row", _MenuReloadReplayIdentityOf(Id), "the row keeps its identity")
	AssertTrue(_MenuDispatchCheckedFns.Has(Id), "and its checkmark")
}
Test("dispatcher twins: a dropped click on an updated row runs its new command (menu-twin-caption)",
	(*) => _DRB_Isolated(_DTC_Dropped))

; A click thread that starts while a caption is registered again must find the old
; registration whole or the new one whole. Each side of the token table is read.
_DTC_Whole(Menus) {
	global _MenuDispatchTokens
	Seen := []
	Look(Self, Args*) => Seen.Push(A_IsCritical ? "whole" : "torn")
	NativeMenu := _DRB_Menu(Menus)
	RegisterMenuItem(NativeMenu, "Row", (*) => 0)
	Tokens := _MenuDispatchTokens
	Tokens.DefineProp("__Item", {
		get: (Table, Id) => Table.Get(Id),
		set: (Table, Token, Id) => (Look(0), Table.Set(Id, Token)) })
	Previous := Critical("Off")
	try {
		_MWT_Override(MenuReloadReplay_RegisterIdentity, Look, () =>
			_MWT_Override(_MenuDispatchTrackOwner, Look, () =>
				RegisterMenuItem(NativeMenu, "Row", (*) => 0)))
		AssertEqual(0, A_IsCritical, "clicks are heard again after the registration")
	} finally {
		Critical(Previous)
		Tokens.DeleteProp("__Item")
	}
	AssertEqual("whole|whole|whole", _TSCS_Join(Seen))
}
Test("dispatcher twins: no click lands inside a registration (menu-twin-caption)",
	(*) => _DRB_Isolated(_DTC_Whole))





; ===============================
; ===============================
; ======= 2/ Unknown Rows =======
; ===============================
; ===============================

_DTC_Unknown(Menus) {
	Seen := [], Result := Map()
	NativeMenu := _DRB_Menu(Menus)
	NativeMenu.Add("Row", (*) => Seen.Push("raw"))
	; "1&" names a place, which AutoHotkey updates: no caption tells which row it is.
	Lines := _DRB_Logged(() => (Result["place"] := RegisterMenuItem(NativeMenu, "1&",
		(Name, Position, *) => Seen.Push(Name . Position))))
	AssertEqual("Row1", _DTC_Clicked(NativeMenu, 0, Seen), "its click still runs its command")
	AssertEqual(0, Result["place"], "the row is not tracked")
	AssertEqual(1, _DRB_Count(Lines, "No menu row found for '1&'"), "and the log says so")
}
Test("dispatcher twins: a row that cannot be found again keeps AutoHotkey's own delivery (menu-twin-caption)",
	(*) => _DRB_Isolated(_DTC_Unknown))
