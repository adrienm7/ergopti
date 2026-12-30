; tests/unit/keyboard/engine/tap_hold/test_roll_shared_list.ahk

; ==============================================================================
; MODULE: Which keys roll, and how a waiting key is sent again
; DESCRIPTION:
; The typing keys decided by the order of the releases come from the shared
; defaults. When that list cannot be read, no key rolls and the log names the
; file: a silent empty list would bring « wordA » back with no trace. A key that
; waited is sent again under the modifiers it was struck with, above the level
; of every hotkey of the driver, and never for a press the driver let go of.
; ==============================================================================

#Requires AutoHotkey v2.0

; Restores the globals these tests take away, whatever Body does.
_THRO_WithGlobals(Body) {
	global _SharedDir, TAPHOLD_ROLL_KEYS, TAPHOLD_ROLL_MODIFIER_BITS, _TapHoldModifierIsHeld, _LOGGER_TEST_SINK
	Saved := [_SharedDir, TAPHOLD_ROLL_KEYS, TAPHOLD_ROLL_MODIFIER_BITS, _TapHoldModifierIsHeld, _LOGGER_TEST_SINK]
	try Body.Call()
	finally {
		_SharedDir := Saved[1], TAPHOLD_ROLL_KEYS := Saved[2], TAPHOLD_ROLL_MODIFIER_BITS := Saved[3]
		_TapHoldModifierIsHeld := Saved[4], _LOGGER_TEST_SINK := Saved[5]
	}
}

; What the reader answers, as "keys | log line it wrote".
_THRO_ReadList(&Logged) {
	Lines := []
	LoggerSetTestSink((Line) => Lines.Push(Line))
	Keys := _TapHoldReadRollKeys()
	AssertTrue(Keys is Map, "the list is a Map even when it cannot be read")
	Text := ""
	for KeyId, Rolls in Keys {
		AssertTrue(Rolls, KeyId . " is in the list to roll")
		Text .= (Text == "" ? "" : ",") . KeyId
	}
	Logged := ""
	for Line in Lines
		Logged .= Line
	return Text
}

_THRO_ReadsTheSharedList() {
	_THRO_WithGlobals(_THRO_ReadsTheSharedListBody)
}
_THRO_ReadsTheSharedListBody() {
	global _SharedDir
	Root := A_Temp . "\ergopti_thro_list_" . DllCall("GetCurrentProcessId", "UInt")
	; Each case is a folder of its own: the parsed file is cached by its path.
	Cases := [["one", '[tap_hold.rollover]`nkeys = ["space"]`n', "space"],
		["two", '[tap_hold.rollover]`nkeys = ["enter", "space"]`n', "enter,space"],
		["none", '[tap_hold.rollover]`nkeys = []`n', ""],
		["text", '[tap_hold.rollover]`nkeys = "space"`n', ""],
		["no_keys", '[tap_hold.rollover]`nother = ["space"]`n', ""],
		["no_section", '[tap_hold]`nkeys = ["space"]`n', ""],
		["no_file", "", ""]]
	try {
		for Row in Cases {
			_SharedDir := Root . "\" . Row[1]
			Path := _SharedDir . "\tap_hold\data\defaults.toml"
			if (Row[2] != "") {
				DirCreate(_SharedDir . "\tap_hold\data")
				FileAppend(Row[2], Path, "UTF-8-RAW")
			}
			AssertEqual(Row[3], _THRO_ReadList(&Logged), Row[1])
			_THRO_AssertListLog(Row[3] == "" ? Path : "", Logged, Row[1])
		}
		; A driver whose shared folder is not known yet names what it looked for.
		_SharedDir := unset
		AssertEqual("", _THRO_ReadList(&Logged))
		_THRO_AssertListLog("\tap_hold\data\defaults.toml", Logged, "no shared folder")
	} finally {
		if DirExist(Root)
			DirDelete(Root, true)
	}
}
_THRO_AssertListLog(Path, Logged, Context) {
	if (Path == "") {
		AssertEqual("", Logged, Context . ": a list that was read says nothing")
		return
	}
	AssertContains(Logged, "The typing keys could not be read from '" . Path
		. "': [tap_hold.rollover] declares no keys. Every hold is taken at key-down.", Context)
	AssertContains(Logged, "TapHoldRoll", Context)
}
Test("tap-hold roll: the typing keys come from the shared defaults, and an unreadable list is told", _THRO_ReadsTheSharedList)

_THRO_OnlyListedKeysRoll() {
	global TapHold
	Saved := TapHold
	try {
		TapHold := Map("keys", Map("space", Map("hold_modifier", "shift"), "caps_lock", Map("hold_modifier", "ctrl")),
			"inherit_defaults", false)
		_THRO_WithGlobals(_THRO_OnlyListedKeysRollBody)
	} finally TapHold := Saved
}
_THRO_OnlyListedKeysRollBody() {
	global TAPHOLD_ROLL_KEYS
	AssertTrue(TapHoldKeyRolls("space"))
	AssertFalse(TapHoldKeyRolls("caps_lock"), "CapsLock that types itself is still no typing key")
	TAPHOLD_ROLL_KEYS := unset
	AssertFalse(TapHoldKeyRolls("space"), "before the list is read, a key keeps the hold it takes at key-down")
}
Test("tap-hold roll: a key outside the list, or struck before it is read, does not roll", _THRO_OnlyListedKeysRoll)

; Each modifier held at the strike, and what the waiting letter is sent again as.
_THRO_EveryModifierIsCarried() {
	for Held, Keys in Map("Ctrl", "{Blind}^{SC010}", "Alt", "{Blind}!{SC010}", "LWin", "{Blind}#{SC010}",
			"RWin", "{Blind}#{SC010}", "Shift", "{Blind}+{SC010}", "Ctrl Alt LWin RWin Shift", "{Blind}^!#+{SC010}",
			"", "{Blind}{SC010}") {
		Names := Held
		Bits := TapHoldRollHeldModifiers((Name) => InStr(" " . Names . " ", " " . Name . " ") > 0)
		AssertEqual(Keys, TapHoldRollReplayKeys(0x10 | Bits), "held: " . Held)
	}
	AssertEqual("{Blind}#{SC153}", TapHoldRollReplayKeys(0x153 | TapHoldRollHotkeyModifiers("#SC153")))
	; A hotkey's « # » names no side: one Win is pressed again, the left one.
	AssertEqual(TapHoldRollHeldModifiers((Name) => Name == "LWin"), TapHoldRollHotkeyModifiers("#SC010"))
	AssertEqual(TapHoldRollHeldModifiers((Name) => Name == "Alt"), TapHoldRollHotkeyModifiers("!SC010"))
}
Test("tap-hold roll: a waiting key carries each modifier it was struck under", _THRO_EveryModifierIsCarried)

; A #HotIf criterion can ask before the driver's globals are assigned.
_THRO_ModifiersBeforeBoot() {
	_THRO_WithGlobals(_THRO_ModifiersBeforeBootBody)
}
_THRO_ModifiersBeforeBootBody() {
	global TAPHOLD_ROLL_MODIFIER_BITS, _TapHoldModifierIsHeld
	Bits := TAPHOLD_ROLL_MODIFIER_BITS
	TAPHOLD_ROLL_MODIFIER_BITS := unset
	AssertEqual(0, TapHoldRollHeldModifiers((Name) => true), "no table yet")
	TAPHOLD_ROLL_MODIFIER_BITS := Bits
	_TapHoldModifierIsHeld := unset
	AssertEqual(0, TapHoldRollHeldModifiers(), "no reader yet")
	_TapHoldModifierIsHeld := (Name) => Name == "Shift"
	AssertEqual("{Blind}+{SC010}", TapHoldRollReplayKeys(0x10 | TapHoldRollHeldModifiers()), "the driver's own reader once it is there")
}
Test("tap-hold roll: modifiers asked for during the boot are none", _THRO_ModifiersBeforeBoot)

_THRO_ErrorOf(Fn) {
	try Fn.Call()
	catch as Err
		return Type(Err) . "|" . Err.Message . "|" . Err.What . "|" . Err.Extra
	return "no error"
}

_THRO_BadHotkeyNameIsRefused() {
	Reason := "ValueError|A typing-key roll hotkey must be named by its scan code.|"
	AssertEqual(Reason . "TapHoldRollHotkeyModifiers|^a", _THRO_ErrorOf(() => TapHoldRollHotkeyModifiers("^a")))
	AssertEqual(Reason . "TapHoldRollOtherKey|^a", _THRO_ErrorOf(() => TapHoldRollOtherKey("^a", Map("modifiers", () => 0))))
}
Test("tap-hold roll: a hotkey not named by its scan code is refused by name", _THRO_BadHotkeyNameIsRefused)

; Keys to send again that remember when they were looked at.
class _THRO_Keys extends Array {
	Looks := 0
	__Enum(Count) {
		this.Looks += 1
		return super.__Enum(Count)
	}
}

; An owner whose press the driver let go of: a pause, a lock, a shutdown.
_THRO_StaleOwner() {
	Owner := TapHoldNewOwner()
	Owner.Epoch -= 1
	return Owner
}

_THRO_ReplayLevelAndRefusals() {
	Before := A_SendLevel
	Sent := []
	Send := (Text) => Sent.Push(Text . "@" . A_SendLevel)
	_TapHoldRollReplay([0x10, 0x11], Send, TapHoldNewOwner())
	AssertEqual(2, Sent.Length)
	; The emulation's Alt chords listen at 3: one above is what every hotkey sees.
	AssertEqual("{Blind}{SC010}@4", Sent[1])
	AssertEqual("{Blind}{SC011}@4", Sent[2])
	AssertEqual(Before, A_SendLevel, "the thread gets its own level back")

	Sent.Length := 0
	Keys := _THRO_Keys(0x10)
	_TapHoldRollReplay(Keys, Send, _THRO_StaleOwner())
	AssertEqual(0, Sent.Length + Keys.Looks, "a press the driver let go of sends nothing, nor begins to")
	WasSuspended := A_IsSuspended
	try {
		Suspend(true)
		_TapHoldRollReplay(Keys, Send, TapHoldNewOwner())
	} finally Suspend(WasSuspended)
	AssertEqual(0, Sent.Length + Keys.Looks, "nor does a paused driver")
}
Test("tap-hold roll: waiting keys go above every hotkey's level, and never for a dropped press", _THRO_ReplayLevelAndRefusals)
