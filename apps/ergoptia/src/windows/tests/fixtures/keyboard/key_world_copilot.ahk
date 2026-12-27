; tests/fixtures/keyboard/key_world_copilot.ahk

; ==============================================================================
; MODULE: What The Copilot Key's Chord Reaches
; DESCRIPTION:
; Added to key_file_world.ahk for the Copilot key, with the real chord of
; copilot_chord.ahk: the Win and Shift it takes back, the threshold of a press
; released at once, and the action that sends the key again.
;
; SETUP: down=LWin,LShift    the two keys the firmware sends before F23
;        logical=LWin,…      those still down for the system
;        on=no_catalogue     the action catalogue lost its Copilot action
;        deny=send           the release cannot be sent
; PRESSES: « replay » sends the chord again and names a failure's owner.
; ==============================================================================

#Requires AutoHotkey v2.0
#Include %A_LineFile%\..\..\..\..\keyboard\engine\keys\copilot\copilot_chord.ahk

global _TapHoldModifierIsHeld := (Name) => KeyListed("logical", Name)

KeyFileVariant("replay", KeyFileAlways, KeyReplay)
KeyReplay(*) {
	try CopilotReplayChord()
	catch Error as Err
		KeyTrace(Err.What . ":" . Err.Message)
}

TapHoldRetractOwnedModifier(KeyId) => KeyNote("retract(" . KeyKnown(KeyId) . ")")
_TextSenderSendBatch(Keys, Operation := "batch send") {
	if KeyNote("send(" . Keys . ")")
		return true
	KeyTrace("failed:" . Operation)
	return false
}
TimingsGet(Section, Key) {
	static Values := Map("tap_hold.copilot_instant_release_ms", 15)
	return Values[Section . "." . Key]
}
GestureEmitActionsData() => KeyListed("on", "no_catalogue") ? Map() : Map("copilot", {Key: "F23", Mods: ["Win", "Shift"]})
