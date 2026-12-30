; tests/fixtures/keyboard/key_world_end_key.ahk

; ==============================================================================
; MODULE: The Hotstring Or The Correction An Enter Or A Tab Completes
; DESCRIPTION:
; Added to key_file_world.ahk for the two keys that end a hotstring or a word.
;
; SETUP: on=hotstring     the text before the key is a trigger
;        deny=expand      the expansion does not go out
;        on=correction    the word before a sending shortcut must be corrected first
; TRACE: expand(<key>)    the expansion the press asked for
;        passed(<key>)    the key goes on to the application: its press is told
;        corrects(<mod>)  the shortcut is sent after the correction
; ==============================================================================

#Requires AutoHotkey v2.0

KeyEndName(Char) {
	static Names := Map("`n", "Enter", "`t", "Tab")
	return Names[Char]
}

HotstringEndKeyClaim(Vk, Char) {
	static Codes := Map("Enter", 0x0D, "Tab", 0x09)
	if (Codes[KeyEndName(Char)] != Vk)
		throw Error("the key and its character differ")
	return KeyListed("on", "hotstring")
}

HotstringCompleteEndKey(Char) => KeyNote("expand(" . KeyEndName(Char) . ")")

HotstringEndKeyPassed(Vk) {
	static Keys := Map(0x0D, "Enter", 0x09, "Tab")
	KeyNote("passed(" . Keys[Vk] . ")")
}

HotstringSendChordClaim() => KeyListed("on", "correction")

HotstringSendAfterCorrection(Modifier) => KeyNote("corrects(" . Modifier . ")")
