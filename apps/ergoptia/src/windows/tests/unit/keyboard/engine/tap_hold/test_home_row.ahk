; tests/unit/keyboard/engine/tap_hold/test_home_row.ahk

; ==============================================================================
; MODULE: The home row as the Windows driver runs it
; DESCRIPTION:
; The decision machine is held by the shared corpus
; (tests/meta/keyboard/tap_hold/test_corpus_home_row.ahk). This file drives the
; runtime around it (tap_hold/engine/home_row_input.ahk) with a clock and senders of
; its own: which keys it takes, what it sends and under which modifiers, and what a
; pause leaves behind. test-ahk-home-row-live.cjs types into the real driver.
; ==============================================================================

#Requires AutoHotkey v2.0





; ====================================
; ====================================
; ======= 1/ A world to run in =======
; ====================================
; ====================================

global _THR_F := "SC021", _THR_D := "SC020", _THR_R := "SC013", _THR_U := "SC016"

; Runs Body(World) with the home row of Text, a [home_row] table, in force, and every
; port recording into World["log"]. Whatever happens, all is restored.
_THR_With(Text, Body) {
	global LayerEnabled, _TapHoldModifierIsHeld, _HomeRowSendSink, _HomeRowYield, _HomeRowTickNow
	global _HomeRowPressKey, _HomeRowReleaseKey
	Saved := [LayerEnabled, _TapHoldModifierIsHeld, _HomeRowSendSink, _HomeRowYield, _HomeRowTickNow,
		_HomeRowPressKey, _HomeRowReleaseKey]
	World := Map("now", 1000, "log", "", "held", Map())
	Log := (Text) => World["log"] .= (World["log"] == "" ? "" : " ") . Text
	Board := ParseTomlFile(A_ScriptDir . "\..\..\_shared\tap_hold\data\home_row.toml")
	Settings := HomeRowReadSettings(_ParseTomlFileImpl("", false, false, Text), Board, "windows", (*) => 0)
	try {
		LayerEnabled := false
		_TapHoldModifierIsHeld := (Name) => World["held"].Has(Name)
		_HomeRowSendSink := (Keys) => Log.Call(Keys)
		_HomeRowYield := () => Log.Call("yield")
		_HomeRowTickNow := () => World["now"]
		_HomeRowPressKey := (Key, Owner) => (Log.Call("+" . Key), true)
		_HomeRowReleaseKey := (Key, Owner, Unused) => (Log.Call("-" . Key . (Unused ? "?" : "")), true)
		HomeRowInstall(HomeRowMachineSettings(Settings, Board, _HomeRowScanCode, 500))
		World["log"] := "", _HomeRowState()["sent"] := false
		Body.Call(World)
	} finally {
		HomeRowInstall("")
		LayerEnabled := Saved[1], _TapHoldModifierIsHeld := Saved[2], _HomeRowSendSink := Saved[3]
		_HomeRowYield := Saved[4], _HomeRowTickNow := Saved[5], _HomeRowPressKey := Saved[6], _HomeRowReleaseKey := Saved[7]
	}
}

; Runs the delay's timer now. It has fired then, so the real one must not follow.
_THR_FireTimer() {
	Armed := _HomeRowState()["timer"]
	if Armed
		TimerCancel(Armed)
	_HomeRowOnTimer("timer", "tick")
}

; Plays [op, at, scan code] events and returns what they sent, clearing the log.
; A press the hotkeys would not take is left to the system, as the hook does.
_THR_Play(World, Events*) {
	for Event in Events {
		World["now"] := 1000 + Event[2]
		switch Event[1] {
			case "down", "up":
				Name := "*$" . Event[3] . (Event[1] == "up" ? " up" : "")
				if HomeRowTakes(Name)
					HomeRowKey(Name)
				else
					World["log"] .= (World["log"] == "" ? "" : " ") . "system:" . Event[3]
			case "tick": _THR_FireTimer()
			case "other": HomeRowOnOtherKey(Event[3])
			case "click": HomeRowOnPointer()
			case "release": HomeRowReleaseAll()
			default: throw ValueError("Unknown home row test event.", -1, Event[1])
		}
	}
	Sent := StrReplace(World["log"], "{Blind}{")
	World["log"] := ""
	return StrReplace(StrReplace(Sent, " down}", "v"), " up}", "^")
}

global _THR_ON := "[home_row]`nenabled = true`n"





; ==========================================
; ==========================================
; ======= 2/ What it takes and sends =======
; ==========================================
; ==========================================

_THR_TapAndShortcut() {
	global _THR_ON, _THR_F, _THR_U
	_THR_With(_THR_ON, (World) => (
		AssertTrue(HomeRowIsOn(), "the home row is on"),
		AssertEqual("SC021v SC021^", _THR_Play(World, ["down", 0, _THR_F], ["up", 60, _THR_F])),
		AssertEqual("yield +LShift SC016v SC016^", _THR_Play(World, ["down", 1000, _THR_F], ["down", 1040, _THR_U], ["up", 1090, _THR_U])),
		AssertEqual("yield -LShift", _THR_Play(World, ["up", 1120, _THR_F]),
			"the emulation's thread types its letter before the Shift goes up")))
}
Test("home row: a tap is the letter and a nested key its shortcut (home-row-send)", _THR_TapAndShortcut)

_THR_OrdinaryKeysStayTheSystems() {
	global _THR_ON, _THR_U, _THR_R
	_THR_With(_THR_ON, (World) => (
		AssertEqual("system:" . _THR_U . " system:" . _THR_U, _THR_Play(World, ["down", 0, _THR_U], ["up", 60, _THR_U]),
			"nothing waits or holds: the key is not even taken"),
		AssertFalse(HomeRowTakes("*$" . _THR_R . " up"), "nor is a release whose press was not")))
}
Test("home row: an ordinary key is left to the system (home-row-hook)", _THR_OrdinaryKeysStayTheSystems)

_THR_TypingComesFromTheObservers() {
	global _THR_ON, _THR_F
	Body(World) {
		HomeRowOnOtherKey("", 0x55, 0x016)
		World["now"] := 1080
		AssertEqual("SC021v", _THR_Play(World, ["down", 80, _THR_F]), "a letter just typed")
		_THR_Play(World, ["up", 120, _THR_F])
		World["now"] := 3000
		HomeRowOnOtherKey("", 0xE7, 0)
		AssertEqual("SC021v", _THR_Play(World, ["down", 2060, _THR_F]), "a character the emulation just typed")
	}
	_THR_With(_THR_ON, Body)
}
Test("home row: the flow of typing is what the observers saw (home-row-typing)", _THR_TypingComesFromTheObservers)

_THR_NoModifierOfAnotherKey() {
	global _THR_ON, _THR_F
	Body(World) {
		_THR_Play(World, ["down", 0, _THR_F])
		World["held"]["Shift"] := true
		AssertEqual("{Blind+}{SC021v SC021^", _THR_Play(World, ["up", 60, _THR_F]), "a Shift struck since is not for it")
	}
	_THR_With(_THR_ON, Body)
}
Test("home row: a letter is sent under the modifiers of its own press (home-row-modifiers)", _THR_NoModifierOfAnotherKey)

; A letter struck while the home row's own Shift goes up waits for that release, and
; then came out as a capital (test-ahk-home-row-live.cjs, letter-then-capital).
_THR_OwnModifierIsNotTheKeys() {
	global _THR_ON, _THR_F, _THR_U
	Body(World) {
		_THR_Play(World, ["down", 0, _THR_F], ["tick", 250])
		World["held"]["Shift"] := true
		Struck := _HomeRowNotOwn(TapHoldRollHeldModifiers() | TapHoldRollHotkeyModifiers("+$" . _THR_U))
		_THR_Play(World, ["up", 700, _THR_F])
		World["held"].Delete("Shift")
		_HomeRowSendKey(0x016, HomeRowMachine.DOWN, Struck)
		AssertEqual("{Blind}{SC016 down}", World["log"])
	}
	_THR_With(_THR_ON, Body)
}
Test("home row: its own modifier is none of a key's press (home-row-own-modifier)", _THR_OwnModifierIsNotTheKeys)

_THR_AKeyItCannotHoldBack() {
	global _THR_ON, _THR_F
	_THR_With(_THR_ON, (World) => (
		AssertEqual("SC021v", _THR_Play(World, ["down", 0, _THR_F], ["other", 40, "caps_lock"]), "the letter goes out before CapsLock"),
		AssertEqual("SC021^", _THR_Play(World, ["up", 80, _THR_F]))))
}
Test("home row: a key it cannot hold back lets the letter out first (home-row-order)", _THR_AKeyItCannotHoldBack)

_THR_PauseLeavesNothing() {
	global _THR_ON, _THR_F, _THR_D, _THR_U
	_THR_With(_THR_ON, (World) => (
		AssertEqual("+LShift", _THR_Play(World, ["down", 0, _THR_F], ["tick", 250])),
		AssertEqual("-LShift? SC021v SC021^ SC020v", _THR_Play(World, ["down", 300, _THR_D], ["release", 320]),
			"what is held goes up, and two letters of a hand nothing used are typed"),
		AssertEqual("", _THR_Play(World, ["up", 400, _THR_F]), "the release of a key it held does nothing"),
		AssertEqual("SC020^", _THR_Play(World, ["up", 420, _THR_D])),
		AssertEqual("SC021v SC021^", _THR_Play(World, ["down", 2000, _THR_F], ["up", 2060, _THR_F]), "and it goes on after")))
}
Test("home row: a pause types what waits and lets go of what is held (home-row-release)", _THR_PauseLeavesNothing)

_THR_ClickUsesTheModifier() {
	global _THR_ON, _THR_F
	_THR_With(_THR_ON, (World) => (
		AssertEqual("+LShift -LShift", _THR_Play(World, ["down", 0, _THR_F], ["tick", 250], ["click", 300], ["up", 350, _THR_F]),
			"no letter after a Shift+click")))
}
Test("home row: a click uses the modifier (home-row-click)", _THR_ClickUsesTheModifier)

_THR_OffTakesNothing() {
	global _THR_F
	_THR_With("", (World) => (
		AssertFalse(HomeRowIsOn(), "no machine runs"),
		AssertFalse(HomeRowTakes("*$" . _THR_F), "and none takes a key")))
}
Test("home row: off, no key is taken (home-row-off)", _THR_OffTakesNothing)

_THR_EveryWaitingKeyHasItsHotkeys() {
	Hotkeys := FileRead(A_ScriptDir . "\..\_generated\home_row_hotkeys.ahk", "UTF-8")
	Source := ParseTomlFile(A_ScriptDir . "\..\..\_shared\tap_hold\data\home_row.toml")
	for Hand in ["left", "right"]
		for Code in Source["hands"][Hand] {
			Sc := _HomeRowScanCode(Code)
			if (Sc == "" || Code == "CapsLock")
				continue
			Name := Format("SC{:03X}", Sc)
			AssertTrue(InStr(Hotkeys, "`n*$" . Name . "::") || InStr(Hotkeys, '"' . Name . '"'), Code . " has a hotkey: struck while a letter waits, it must wait too")
		}
}
Test("home row: every key of the typing block can wait (home-row-hotkeys)", _THR_EveryWaitingKeyHasItsHotkeys)
