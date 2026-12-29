; tests/unit/keyboard/engine/tap_hold/test_home_row_input_taking.ahk

; ==============================================================================
; MODULE: Which keys the home row takes on Windows
; DESCRIPTION:
; The criterion of its hotkeys (HomeRowTakes) and what the keys it cannot hold back
; tell it. A key taken wrongly is a letter that waits or never comes out, so each
; reason to leave a key alone is checked on its own, in the world of
; test_home_row.ahk (_THHI_With,
; test_home_row_input_lost_release.ahk).
; ==============================================================================

#Requires AutoHotkey v2.0





; ===============================
; ===============================
; ======= 1/ Before a key =======
; ===============================
; ===============================

; Read while the files load, before any test has put a home row in force.
global _THHI_AT_START := _HomeRowState().Clone()

_THHI_StartsAtRest() {
	global _THHI_AT_START
	for Name in ["timer", "watch", "trace", "sent", "running"]
		AssertEqual(0, _THHI_AT_START[Name], Name . " is at rest when the driver starts")
	AssertEqual("", _THHI_AT_START["machine"], "no home row before the file is read")
	AssertEqual(0, _THHI_AT_START["queue"].Length, "no event waits")
}
Test("home row input: nothing is armed or waiting when the driver starts (home-row-off)", _THHI_StartsAtRest)

_THHI_ScanCodes() {
	AssertEqual(0x21, _HomeRowScanCode("KeyF"))
	AssertEqual("", _HomeRowScanCode("NoSuchKey"), "a key the registry does not have gets no hotkey")
	Refuse(*) {
		throw Error("The registry was read again.")
	}
	Load := PhysicalSlots.GetOwnPropDesc("Load")
	PhysicalSlots.DefineProp("Load", { Call: Refuse })
	try AssertEqual(0x20, _HomeRowScanCode("KeyD"), "the registry is read once: every key of the board asks")
	finally PhysicalSlots.DefineProp("Load", Load)
}
Test("home row input: a physical key is named by its scan code (home-row-hotkeys)", _THHI_ScanCodes)

_THHI_HotkeyNames() {
	for Name, Wanted in Map("*$SC021", "33", "+$SC021", "33", "*$SC021 up", "33 up", "^$SC11D up", "285 up")
		AssertEqual(Wanted, _HomeRowEventOf(Name) . "", Name . " is the event of its key, whatever its modifiers")
	Told := ""
	try _HomeRowKeyOf("*$a")
	catch ValueError as Err
		Told := Err.What . ": " . Err.Message . " " . Err.Extra
	AssertEqual("_HomeRowKeyOf: A home row hotkey must be named by its scan code. *$a", Told)
}
Test("home row input: a hotkey names its key by its scan code (home-row-hotkeys)", _THHI_HotkeyNames)

; What the user's file says wrong is told, and the rest of it applies.
_THHI_LoadsTheFile() {
	global _HomeRowSendSink
	Path := A_Temp . "\ergopti_thhi_" . A_ScriptHwnd . ".toml"
	SavedSink := _HomeRowSendSink
	Lines := []
	FileAppend("[home_row]`nenabled = true`nhold_ms = 5`n", Path, "UTF-8-RAW")
	try {
		_HomeRowSendSink := (Keys) => 0
		LoggerSetTestSink((Line) => Lines.Push(Line))
		HomeRowLoad(Path)
		AssertTrue(HomeRowIsOn(), "a wrong delay does not switch the home row off")
	} finally {
		LoggerClearTestSink()
		HomeRowInstall("")
		_HomeRowSendSink := SavedSink
		FileDelete(Path)
	}
	Warned := ""
	for Line in Lines
		if InStr(Line, "is not used")
			Warned := Line
	AssertContains(Warned, "'" . Path . "': home_row.hold_ms is not used: it must be a whole number of ms from 100 to 1000.")
}
Test("home row input: a wrong value of the file is told and left out (home-row-off)", _THHI_LoadsTheFile)

; A user who never wrote tap_hold.toml has no home row, and nothing is wrong to tell.
_THHI_NoFileIsNoFault() {
	Lines := []
	LoggerSetTestSink((Line) => Lines.Push(Line))
	try
		Sections := HomeRowReadFile(A_Temp . "\ergopti_thhi_absent_" . A_ScriptHwnd . ".toml")
	finally
		LoggerClearTestSink()
	AssertEqual(0, Sections.Count, "no file holds no home row table")
	Told := ""
	for Line in Lines
		if InStr(Line, "Cannot read the home row")
			Told := Line
	AssertEqual("", Told, "a missing file is no file that cannot be read")
}
Test("home row input: a missing file is an empty home row, told as no fault (home-row-off)", _THHI_NoFileIsNoFault)





; ==================================
; ==================================
; ======= 2/ Keys left alone =======
; ==================================
; ==================================

; Every key is itself while Ergopti stands down; each reason is enough alone.
_THHI_StandsDown() {
	global _THR_ON
	Body(World) {
		global CategoryEnabled, _GK_Game, _GCM
		Saved := [CategoryEnabled["TapHolds"], _GK_Game, _GCM]
		AssertTrue(HomeRowTakes("*$SC021"), "the home row takes its letter")
		_HomeRowState()["due"].Clear()
		try {
			CategoryEnabled["TapHolds"] := false
			AssertFalse(HomeRowTakes("*$SC021"), "the Tap-Holds switch is off")
			CategoryEnabled["TapHolds"] := true
			_GK_Game := Map("hwnd", WIGetForegroundHwnd(), "game", true, "settings", 0)
			AssertFalse(HomeRowTakes("*$SC021"), "a listed game is in front")
			_GK_Game := Saved[2]
			_GCM := Map("machine", Map("state", GameKeysName.ChatState.GAME))
			AssertFalse(HomeRowTakes("*$SC021"), "the game mode is on")
			_GCM := Saved[3]
			RecordingFieldSet("thhi", true)
			AssertFalse(HomeRowTakes("*$SC021"), "a field records a shortcut")
			RecordingFieldSet("thhi", false)
			AssertTrue(HomeRowTakes("*$SC021"), "and it is back after")
		} finally {
			CategoryEnabled["TapHolds"] := Saved[1], _GK_Game := Saved[2], _GCM := Saved[3]
			RecordingFieldSet("thhi", false)
		}
	}
	_THHI_With(_THR_ON, Body)
}
Test("home row input: every key is itself in a game, while recording or switched off (home-row-off)", _THHI_StandsDown)

_THHI_PausedTakesNothing() {
	global _THR_ON
	Body(World) {
		Suspend(true)
		try AssertFalse(HomeRowTakes("*$SC021"), "a paused driver takes no key")
		finally Suspend(false)
		AssertTrue(HomeRowTakes("*$SC021"))
	}
	_THHI_With(_THR_ON, Body)
}
Test("home row input: a pause takes no key (home-row-release)", _THHI_PausedTakesNothing)

; A key the home row leaves alone leaves no trace: the next one is not held back.
_THHI_KeysLeftAlone() {
	global _THR_ON
	Body(World) {
		global _HomeRowTickNow
		Reads := 0
		_HomeRowTickNow := () => (Reads += 1, World["now"])
		AssertFalse(HomeRowTakes("*$SC016"))
		AssertFalse(HomeRowTakes("*$SC013"), "the key before was not taken, so this one waits for nothing")
		HomeRowOnPointer()
		AssertEqual(0, Reads, "an ordinary key and a notch of the wheel cost no work while nothing waits")
		_THR_Play(World, ["down", 0, "SC021"])
		AssertFalse(HomeRowTakes("*$SC013 up"), "the release of a key struck before the letter that waits is the system's")
	}
	_THHI_With(_THR_ON, Body)
}
Test("home row input: a key left alone holds nothing back (home-row-hook)", _THHI_KeysLeftAlone)

; A taken key whose hotkey has not started holds the next ones, for a time.
_THHI_BacklogLimit() {
	global _THR_ON
	Limit := TimingsGet("tap_hold", "home_row_hotkey_backlog_ms")
	Body(World) {
		AssertTrue(HomeRowTakes("*$SC021"))
		World["now"] += Limit
		AssertTrue(HomeRowTakes("*$SC016"), "the last instant it can still start")
		_HomeRowState()["due"].Delete("22")
		World["now"] += 1
		AssertFalse(HomeRowTakes("*$SC016"), "past it, it never will")
		AssertEqual(0, _HomeRowState()["due"].Count, "and it is forgotten")
	}
	_THHI_With(_THR_ON, Body)
}
Test("home row input: a hotkey that never starts is waited for no longer than the backlog (home-row-hook)", _THHI_BacklogLimit)





; ================================================
; ================================================
; ======= 3/ What decides a letter at once =======
; ================================================
; ================================================

; A letter struck under something held elsewhere is a letter at once.
_THHI_HeldElsewhere() {
	global _THR_ON
	Body(World) {
		global _ALTGR_KANA_FIXUP
		Saved := _ALTGR_KANA_FIXUP, Roll := _TapHoldRollState()
		AssertEqual("", _THR_Play(World, ["down", 0, "SC021"]), "with nothing held it waits")
		_THR_Play(World, ["up", 50, "SC021"])
		World["held"]["RCtrl"] := true
		AssertEqual("SC021v", _THR_Play(World, ["down", 1000, "SC021"]), "a modifier of the hand")
		_THR_Play(World, ["up", 1050, "SC021"])
		World["held"].Delete("RCtrl")
		try {
			_ALTGR_KANA_FIXUP := true
			World["held"]["SC138"] := true
			AssertEqual("SC021v", _THR_Play(World, ["down", 2000, "SC021"]), "the AltGr of a Kana layout, no modifier for Windows")
		} finally _ALTGR_KANA_FIXUP := Saved
		World["held"].Delete("SC138")
		_THR_Play(World, ["up", 2050, "SC021"])
		Tapping := Roll["tapping"]
		try {
			Roll["tapping"] := "space"
			AssertEqual("SC021v", _THR_Play(World, ["down", 3000, "SC021"]), "a typing key still undecided")
		} finally Roll["tapping"] := Tapping
	}
	_THHI_With(_THR_ON, Body)
}
Test("home row input: a letter under something held is a letter at once (home-row-modifiers)", _THHI_HeldElsewhere)

_THHI_OneShotOnTheLayer() {
	Body(World) {
		global LayerEnabled := true
		AssertEqual("+LShift", _THR_Play(World, ["down", 0, "SC021"]), "on the layer the key is its modifier at once")
	}
	_THHI_With("[home_row]`nlayer_one_shots = true`n", Body)
}
Test("home row input: the layer makes the home row its modifiers (home-row-modifiers)", _THHI_OneShotOnTheLayer)

; What a key told from outside says of the typing.
_THHI_OtherKeys() {
	global _THR_ON
	Body(World) {
		World["now"] := 1000
		HomeRowOnOtherKey("tab")
		AssertEqual("", _THR_Play(World, ["down", 50, "SC021"]), "a Tab is no text: the letter waits")
		_THR_Play(World, ["up", 90, "SC021"])
		World["now"] := 3000
		HomeRowOnOtherKey("space")
		AssertEqual("SC021v", _THR_Play(World, ["down", 2050, "SC021"]), "a space is text, though a tap-hold took it")
		_THR_Play(World, ["up", 2090, "SC021"])
		_THR_Play(World, ["down", 4000, "SC021"], ["down", 4040, "SC016"], ["up", 4080, "SC016"])
		World["now"] := 5100
		HomeRowOnOtherKey("", 0x55, 0x016)
		_THR_Play(World, ["up", 4120, "SC021"])
		AssertEqual("", _THR_Play(World, ["down", 4160, "SC020"]), "a key struck under a held modifier is a shortcut, not typing")
	}
	_THHI_With(_THR_ON, Body)
}
Test("home row input: only a key of the text starts the flow of typing (home-row-typing)", _THHI_OtherKeys)
