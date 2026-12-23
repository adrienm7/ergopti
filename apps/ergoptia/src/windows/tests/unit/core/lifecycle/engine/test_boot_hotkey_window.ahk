; tests/unit/core/lifecycle/engine/test_boot_hotkey_window.ahk

; ==============================================================================
; MODULE: Boot Hotkey Window Tests
; DESCRIPTION:
; AutoHotkey re-manifests every hotkey after each enabled Hotkey() call, so the
; boot's layout stage cost grew with the square of its hotkeys (1.6-1.7 s on the
; maintainer's PC, 2026-12-12). The stage now creates them suspended and lifts
; the suspension once. These tests pin the owner, the cost it removes and its
; place in the boot.
; ==============================================================================

#Requires AutoHotkey v2.0

_BHW_Calls := []

_BHW_RecordSuspend(Value) {
	global _BHW_Calls
	_BHW_Calls.Push(Value ? "on" : "off")
}

_BHW_TakesAndLiftsItsOwnSuspension() {
	global _BHW_Calls
	_BHW_Calls := []
	State := BootHotkeyWindowNew()
	AssertEqual(true, BootHotkeyWindowOpen(State, _BHW_RecordSuspend, () => false))
	AssertEqual(true, BootHotkeyWindowClose(State, _BHW_RecordSuspend))
	AssertEqual("on,off", _BHW_Join(_BHW_Calls), "the window suspends once and lifts once")
}
Test("boot hotkey window: suspends the registration and lifts it once (boot-hotkey-window)",
	_BHW_TakesAndLiftsItsOwnSuspension)

_BHW_LeavesAnExistingSuspension() {
	global _BHW_Calls
	_BHW_Calls := []
	State := BootHotkeyWindowNew()
	AssertEqual(false, BootHotkeyWindowOpen(State, _BHW_RecordSuspend, () => true))
	AssertEqual(false, BootHotkeyWindowClose(State, _BHW_RecordSuspend))
	AssertEqual("", _BHW_Join(_BHW_Calls), "a quarantined smoke or a worker stays suspended")
}
Test("boot hotkey window: never lifts a suspension it did not take (boot-hotkey-window)",
	_BHW_LeavesAnExistingSuspension)

_BHW_RejectsInvalidOwnership() {
	State := BootHotkeyWindowNew()
	AssertThrows(() => BootHotkeyWindowClose(State, _BHW_RecordSuspend), "a close without an open")
	BootHotkeyWindowOpen(State, _BHW_RecordSuspend, () => true)
	AssertThrows(() => BootHotkeyWindowOpen(State, _BHW_RecordSuspend, () => true), "a second open")
	BootHotkeyWindowClose(State, _BHW_RecordSuspend)
	AssertThrows(() => BootHotkeyWindowClose(State, _BHW_RecordSuspend), "a second close")
	AssertThrows(() => BootHotkeyWindowOpen(State, _BHW_RecordSuspend, () => true), "a reopen")
}
Test("boot hotkey window: rejects a second open or close (boot-hotkey-window)",
	_BHW_RejectsInvalidOwnership)

_BHW_Join(Items) {
	Text := ""
	for Item in Items
		Text .= (Text == "" ? "" : ",") . Item
	return Text
}

; The cost the window removes, measured in this process: enabled hotkeys under
; a criterion that never holds, so no key is ever taken. Created plainly, each
; one re-manifests all the others; created inside the window, none does. A ratio,
; not a wall-clock budget, so a loaded machine slows both sides alike (measured
; 10 to 17 times on the maintainer's PC).
_BHW_NeverTakes(*) => false
_BHW_NeverTakesEither(*) => false
_BHW_Noop(*) => 0

_BHW_HotkeyNames(Count) {
	Names := []
	for Key in StrSplit("abcdefghijklmnopqrstuvwxyz0123456789")
		for Modifiers in ["", "+", "^", "!", "+^", "#", "+#", "^!", "+!", "^#", "+^!", "!#"]
			for Prefix in ["*", "~"] {
				Names.Push(Prefix . Modifiers . Key)
				if Names.Length == Count
					return Names
			}
	throw Error("Not enough distinct hotkey names for " . Count . ".")
}

_BHW_CreateAll(Names, Criterion) {
	Started := A_TickCount
	HotIf(Criterion)
	try {
		for Name in Names
			Hotkey(Name, _BHW_Noop, "On")
	} finally HotIf()
	return A_TickCount - Started
}

_BHW_RetireAll(Names, Criterion) {
	WasSuspended := A_IsSuspended
	Suspend(true)
	HotIf(Criterion)
	try {
		for Name in Names
			Hotkey(Name, "Off")
	} finally {
		HotIf()
		Suspend(WasSuspended)
	}
}

_BHW_WindowRemovesTheQuadraticCost() {
	Names := _BHW_HotkeyNames(700)
	WasSuspended := A_IsSuspended
	if WasSuspended
		Suspend(false)
	try {
		PlainMs := _BHW_CreateAll(Names, _BHW_NeverTakes)
		_BHW_RetireAll(Names, _BHW_NeverTakes)
		State := BootHotkeyWindowNew()
		Started := A_TickCount
		BootHotkeyWindowOpen(State)
		try _BHW_CreateAll(Names, _BHW_NeverTakesEither)
		finally BootHotkeyWindowClose(State)
		WindowMs := A_TickCount - Started
		_BHW_RetireAll(Names, _BHW_NeverTakesEither)
	} finally Suspend(WasSuspended)
	Assert(PlainMs >= 3 * Max(WindowMs, 16),
		Format("700 enabled hotkeys took {1} ms plainly and {2} ms in the boot window: the window must cut at least two thirds", PlainMs, WindowMs))
}
Test("boot hotkey window: creating hotkeys suspended removes the per-hotkey manifest (boot-hotkey-window)",
	_BHW_WindowRemovesTheQuadraticCost)

; The window covers every dynamic hotkey the layout stage creates, the ★
; broker's 36 variants included (their activation took 31-78 ms after it, 9-43
; ms inside it, on the maintainer's PC on 2026-12-12), and
; closes before the suspend watchdog, which reads the pause at start.
_BHW_BootWrapsTheLayoutStage() {
	Body := _DriverFileSource("Ergoptia.ahk")
	Stage := InStr(Body, 'BootProfile_StageBegin("layout and remaps")')
	; A boot that prepares beside the previous driver opened it at its first statement.
	Open := InStr(Body, "`nif !BootHotkeyWindowIsOpen()`n`tBootHotkeyWindowOpen()")
	AltGr := InStr(Body, "`n_RegisterScriptAltGrHotkeys()")
	; Matched by file name, so a move of either module keeps the order check.
	Layout := RegExMatch(Body, "m)^#Include \S*/layout\.ahk$")
	Remap := RegExMatch(Body, "m)^#Include \S*/remap\.ahk$")
	; That boot keeps it open until it has the keys, which comes later still.
	Close := InStr(Body, "`nif ReloadTakeOver_IsDone()`n`tBootHotkeyWindowClose()")
	Prepared := InStr(Body, "`nif BootHotkeyWindowIsOpen()`n`tBootHotkeyWindowClose()")
	Star := InStr(Body, "`nStarSlotStart()")
	Watchdog := InStr(Body, "`nSuspendWatchdogStart()")
	for Name, Pos in Map("stage", Stage, "open", Open, "altgr", AltGr, "layout", Layout,
			"remap", Remap, "close", Close, "star", Star, "watchdog", Watchdog, "prepared close", Prepared)
		Assert(Pos > 0, "Ergoptia.ahk must contain the " . Name . " step")
	Assert(Stage < Open && Open < AltGr, "the window opens before the stage's first hotkey")
	Assert(Layout < Close && Remap < Close, "the window closes after the layout and tap-hold hotkeys")
	Assert(Star < Close, "the ★ broker creates its variants inside the window")
	Assert(Close < Prepared && Prepared < Watchdog, "the window closes before the suspend watchdog starts")
	StrReplace(Body, "BootHotkeyWindowOpen(", , , &Opens)
	StrReplace(Body, "BootHotkeyWindowClose(", , , &Closes)
	AssertEqual(1, Opens, "one window per boot")
	AssertEqual(2, Closes, "one close at the end of the stage, and one for the boot that did not have the keys there")
}
Test("boot hotkey window: wraps the layout stage's hotkeys at boot (boot-hotkey-window)",
	_BHW_BootWrapsTheLayoutStage)

; The ★ broker records the pause in its decision when it starts, and a decision
; taken as paused stays inactive until a reload: inside the window, the window's
; own suspension must not read as a pause, while a suspension it did not take
; (a quarantined smoke, a worker) still does.
_BHW_WindowSuspensionIsNotAPause() {
	State := _BootHotkeyWindowState(), Saved := State.Clone()
	WasSuspended := A_IsSuspended
	Suspend(true)
	try {
		State["stage"] := "open", State["took_suspend"] := true
		AssertTrue(BootHotkeyWindowHoldsSuspend())
		AssertEqual(false, StarSlotPaused(), "the window's own suspension is not a pause")
		State["took_suspend"] := false
		AssertEqual(true, StarSlotPaused(), "a suspension the window did not take is a pause")
		State["stage"] := "closed", State["took_suspend"] := true
		AssertEqual(true, StarSlotPaused(), "after the window, a suspension is a pause")
	} finally {
		Suspend(WasSuspended)
		for Key, Value in Saved
			State[Key] := Value
	}
}
Test("boot hotkey window: the ★ broker's admission ignores the window's suspension (boot-hotkey-window)",
	_BHW_WindowSuspensionIsNotAPause)
