; tests/fixtures/hotstrings/before_shared_defaults_body.ahk

; ==============================================================================
; MODULE: Hotstring Defaults Before They Are Read
; DESCRIPTION:
; Loads the hotstring configuration and reads its values before the shared defaults are
; loaded, then gives it a magic key through the check the settings own, which the suite
; does not load. Argument: the report file.
; ==============================================================================

#Requires AutoHotkey v2.0
#SingleInstance Off
#NoTrayIcon
#Warn VarUnset, Off
; Before the source, whose own first lines can already fail.
OnError(Fail)
#Include ..\..\..\_generated\terminators.ahk
#Include ..\..\..\hotstrings\engine\catalogue\config.ahk

Say(Label, Text) => FileAppend(Label . ": " . Text . "`n", A_Args[1], "UTF-8-RAW")
Fail(Err, *) {
	Say("fault", Err.Message . " " . Err.Extra . " " . Err.File . " " . Err.Line)
	ExitApp(3)
}

; The settings' own check, which refuses more than one character.
_FeatureStateValidateTriggerChar(Value) {
	if StrLen(Value) != 1
		throw ValueError("refused")
	return "§"
}

; The key that ends a word and is erased, as the catalogue now has it.
MagicKey() {
	for Item in HSE_Terminators.all()
		if Item["key"] == "star"
			return Item["chars"][1]
}

Say("delay", "<" . GLOBAL_DEFAULT_DELAY . ">")
Say("color", "<" . GLOBAL_DEFAULT_COLOR . ">")
Say("dynamic delay", "<" . DYN_HOTSTRINGS_DEFAULT_DELAY . ">")
Say("glyph", "<" . HOTSTRINGS_DEFAULT_GLYPH . ">")
Say("glyph name", "<" . HOTSTRINGS_DEFAULT_GLYPH_NAME_KEY . ">")
Say("longest glyph", "<" . HOTSTRINGS_GLYPH_MAX_CODEPOINTS . ">")
Say("former word delimiters", "<" . _HotstringsLegacyDelimiters.Word . ">")
Say("former consumed delimiters", "<" . _HotstringsLegacyDelimiters.Consumed . ">")
HotstringsConfigApplyMagicKey("x")
Say("trigger", "checked " . MagicKey())
try HotstringsConfigApplyMagicKey("xy")
catch as Err
	Say("refused trigger", Type(Err) . ": " . Err.Message . ", magic key still checked " . MagicKey())
ExitApp(0)
