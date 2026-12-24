; tests/unit/keyboard/engine/tap_hold/test_copilot_chord.ahk

; ==============================================================================
; MODULE: The Copilot Key's Chord
; DESCRIPTION:
; The Copilot key has no scan code of its own: its firmware sends Left Win,
; Left Shift, then F23, and the low-level hook sees only those three keys. The
; driver reads F23 as the key while Win and Shift are physically down, and
; takes back the Win and Shift the press left logically down before its tap or
; hold runs (keyboard/engine/keys/copilot/copilot_chord.ahk).
;
; ROOT CAUSE ENCODED: the Tap-Holds menu said the key « cannot be a tap-hold »,
; and the driver left it to Windows. Remapping it naively (a hotkey on
; Win+Shift+F23 that sends another key) leaves Win and Shift logically down
; under the new key, so Enter tapped from it is Win+Shift+Enter, and Win's
; release opens Start. These cases pin the release payload (mask before Win's
; release, Shift released too, nothing sent for a key already up), the refusal
; when the release cannot be sent, the retraction of a Win or Left Shift hold,
; the recognition of the chord against a lone F23, and the report of a
; keyboard that releases the key at once (no hold can be read there).
; ==============================================================================

#Requires AutoHotkey v2.0





; ======================================
; ======================================
; ======= 1/ Recognition ===============
; ======================================
; ======================================

_COPC_Recognition() {
	Down := Map()
	IsDown := (Name) => Down.Get(Name, false)
	AssertFalse(CopilotChordIsHeld(IsDown), "a lone F23 is no Copilot press")
	Down["LWin"] := true
	AssertFalse(CopilotChordIsHeld(IsDown), "Win alone with F23 is no Copilot press")
	Down["LShift"] := true
	AssertTrue(CopilotChordIsHeld(IsDown), "Win and Shift held with F23 are the Copilot key")
	Down.Delete("LWin")
	AssertFalse(CopilotChordIsHeld(IsDown), "Shift alone with F23 is no Copilot press")
}
Test("tap-holds: F23 is the Copilot key only under the physical Win and Shift (copilot-key-chord)",
	_COPC_Recognition)





; ======================================
; ======================================
; ======= 2/ Swallowing ================
; ======================================
; ======================================

_COPC_ReleasePayload() {
	Both := (Name) => true
	Payload := CopilotChordReleasePayload(Both)
	Mask := "{" . A_MenuMaskKey . "}"
	MaskAt := InStr(Payload, Mask)
	WinAt := InStr(Payload, "{LWin up}")
	ShiftAt := InStr(Payload, "{LShift up}")
	Assert(InStr(Payload, "{Blind}") == 1, "the release keeps every other modifier the user holds")
	Assert(MaskAt > 0 && WinAt > MaskAt, "the menu mask goes out before Win's release, so Start stays closed")
	Assert(ShiftAt > 0, "Shift is released too")
	AssertFalse(InStr(Payload, "down}"), "the release presses nothing")
	OnlyShift := CopilotChordReleasePayload((Name) => Name == "LShift")
	AssertEqual("{Blind}" . Mask . "{LShift up}", OnlyShift, "a Win already up is not released again")
	AssertEqual("", CopilotChordReleasePayload((Name) => false), "nothing is sent when neither is down")
}
Test("tap-holds: the Copilot press releases its Win and Shift behind the menu mask (copilot-key-chord)",
	_COPC_ReleasePayload)

_COPC_SwallowRetractsAndSends() {
	Sent := [], Retracted := []
	Send(Payload) {
		Sent.Push(Payload)
		return true
	}
	Retract(KeyId) {
		Retracted.Push(KeyId)
		return false
	}
	AssertTrue(CopilotSwallowChord(Send, Retract, (Name) => true), "a sent release lets the press run")
	AssertEqual(1, Sent.Length, "one release, before the tap or the hold")
	AssertEqual(CopilotChordReleasePayload((Name) => true), Sent[1])
	AssertEqual(2, Retracted.Length, "the Win and Left Shift owners give back any hold they took")
	AssertEqual("left_shift", Retracted[1])
	AssertEqual("win", Retracted[2])
	Sent := []
	AssertTrue(CopilotSwallowChord(Send, Retract, (Name) => false), "nothing down: nothing to release")
	AssertEqual(0, Sent.Length, "and nothing is sent")
}
Test("tap-holds: the Copilot press gives back the Win and Shift holds and sends one release (copilot-key-chord)",
	_COPC_SwallowRetractsAndSends)

_COPC_SwallowRefusesAFailedRelease() {
	AssertFalse(CopilotSwallowChord((Payload) => false, (KeyId) => false, (Name) => true),
		"a release that could not be sent runs nothing: Win and Shift would be under the action")
}
Test("tap-holds: a Copilot press whose release fails runs nothing (copilot-key-chord)",
	_COPC_SwallowRefusesAFailedRelease)





; ======================================
; ======================================
; ======= 3/ Hold and tap ==============
; ======================================
; ======================================

_COPC_InstantReleaseIsReported() {
	Warned := []
	Warn(Ms) {
		Warned.Push(Ms)
	}
	AssertTrue(CopilotReportRelease(Map("elapsed_ms", 2), Warn, 15),
		"a press released within the threshold is a keyboard that sends no hold")
	AssertEqual(1, Warned.Length, "and it is reported")
	AssertEqual(2, Warned[1])
	AssertFalse(CopilotReportRelease(Map("elapsed_ms", 15), Warn, 15), "a press held that long is a real press")
	AssertFalse(CopilotReportRelease(Map("elapsed_ms", 400), Warn, 15), "a long press is a hold")
	AssertEqual(1, Warned.Length, "a real press reports nothing")
	AssertThrows(() => CopilotReportRelease(Map(), Warn, 15), "a result without its duration is a broken owner")
	Registry := TimingsGet("tap_hold", "copilot_instant_release_ms")
	Assert(Registry is Integer && Registry > 0 && Registry < 50,
		"the threshold is the timing registry's, far below a human press")
}
Test("tap-holds: a Copilot key the keyboard releases at once is reported as tap-only (copilot-key-chord)",
	_COPC_InstantReleaseIsReported)

_COPC_NativeTapReplaysTheChord() {
	Pressed := []
	Press(Key, Mods) {
		Pressed.Push(Key)
		Pressed.Push(Mods)
		return true
	}
	AssertTrue(CopilotReplayChord(Press), "the native tap is sent")
	AssertEqual(2, Pressed.Length, "the key is pressed once")
	AssertEqual("F23", Pressed[1], "the key itself is F23 again")
	Mods := Pressed[2]
	AssertEqual(2, Mods.Length, "under exactly two modifiers")
	AssertEqual("Win", Mods[1], "Win, as the firmware sends it first")
	AssertEqual("Shift", Mods[2], "then Shift")
	AssertEqual("#+{F23}", _TextSenderKeystroke(Mods, "F23"), "the text sender presses LWin+LShift+F23")
}
Test("tap-holds: the Copilot key's native tap sends its chord again (copilot-key-chord)",
	_COPC_NativeTapReplaysTheChord)

_COPC_ScanCodeIsF23() {
	AssertEqual("copilot", TapHoldResolveKeyIdFromVkSc(0x86, 0x06E), "F23's scan code is the Copilot key's")
	AssertEqual("context_menu", TapHoldResolveKeyIdFromVkSc(0x5D, 0x15D), "the Menu key is its extended scan code")
	AssertEqual("F23", GetKeyName("SC06E"), "the prior-key guard reads F23 for the Copilot key")
}
Test("tap-holds: the Copilot key is F23's scan code and the Menu key SC15D (copilot-key-chord)",
	_COPC_ScanCodeIsF23)
