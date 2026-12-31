; tests/fixtures/platform_child_roll_keys.ahk

; ==============================================================================
; MODULE: Roll Hotkeys Fixture
; DESCRIPTION:
; Creates the hotkeys of roll_keys.ahk, which the suite never does since they
; hook the keyboard, and strikes keys through them. What takes a key is
; written down: the roll by the hotkey's name, or a hotkey created later, as the
; layout emulation's are, which also keeps every key from the focused window.
; ==============================================================================

#Include %A_LineFile%\..\platform_child_common.ahk

global LayerEnabled := false
global Undecided := true, KanaAltGr := false
; How many strikes a hotkey took, and how long the next one may take to.
global Taken := 0, STRIKE_TIMEOUT_MS := 3000

TapHoldRollUndecided() => Undecided
TapHoldKanaAltGrHeld() => KanaAltGr
TapHoldRollOtherKey(Name) => Take("roll " . Name)

Take(Text) {
	global Taken
	Out(Text)
	Taken += 1
}

#Include %A_LineFile%\..\..\..\platform\input\created_hotkeys.ahk
#Include %A_LineFile%\..\..\..\tap_hold\engine\roll_keys.ahk
RollKeysHotkeys()

; Presses and releases one key, above the level this script's hotkeys listen at.
; @param Prefix {String} The modifiers it is struck under, as Send writes them.
Strike(Name, Prefix := "") {
	Before := Taken, Started := A_TickCount
	SendLevel(CreatedHotkeys.LEVEL + 1)
	SendEvent("{Blind}" . Prefix . "{" . Name . "}")
	SendLevel(0)
	while (Taken == Before) {
		if (A_TickCount - Started > STRIKE_TIMEOUT_MS)
			throw Error("No hotkey took " . Prefix . Name . ".")
		Sleep(5)
	}
}

Later(Names*) {
	for Name in Names
		Hotkey("*" . Name, (Key) => Take("later " . Key))
}

; Every key the roll holds back, bare then under Shift.
Undecided_Keys() {
	Later("SC010", "SC035", "SC056", "SC001", "SC039", "SC153")
	for Name in ["SC010", "SC035", "SC056", "SC001", "SC039", "SC153"] {
		Strike(Name)
		Strike(Name, "+")
	}
}

; Under Ctrl the letters still wait; Space is the key itself, at once.
Under_Ctrl() {
	Later("SC010", "SC039")
	for Name in ["SC010", "SC039"] {
		Strike(Name, "^")
		Strike(Name, "^+")
	}
}

; The states in which the roll leaves the keys alone.
Stands_Down() {
	global Undecided, LayerEnabled, KanaAltGr
	Later("SC010", "SC039")
	Undecided := false
	Strike("SC010"), Strike("SC039")
	Undecided := true, LayerEnabled := true
	Strike("SC010"), Strike("SC039")
	LayerEnabled := false, KanaAltGr := true
	Strike("SC010"), Strike("SC039")
}

ChildMain(Map("undecided", Undecided_Keys, "ctrl", Under_Ctrl, "stands_down", Stands_Down))
