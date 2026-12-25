; tests/fixtures/core/locale_first_moments_body.ahk

; ==============================================================================
; MODULE: Locale First Moments Child
; DESCRIPTION:
; Asks for a text while the globals of the locale module do not exist yet, as a
; #HotIf criterion can while the driver starts, then loads the module and asks again.
; Arguments: the report file, then the shared folder that holds the catalogues.
; ==============================================================================

#Requires AutoHotkey v2.0
#SingleInstance Off
#NoTrayIcon
#Warn VarUnset, Off

LFM_Tell(Label, Keys*) {
	Line := Label . ":"
	for Key in Keys {
		try Line .= " <" . I18nLookup(Key) . "> <" . I18nProbe(Key) . "> <" . t(Key) . ">"
		catch as Err
			Line .= " raised " . Err.Message
	}
	FileAppend(Line . "`n", A_Args[1], "UTF-8-RAW")
}
MagicKeyMarker() => "★"
PerfCount(*) => true

_SharedDir := A_Args[2]
LFM_Tell("none", "own")
#Include ..\..\..\core\text\engine\json.ahk
#Include ..\..\..\core\i18n\engine\locale.ahk
_I18nLocale := "de"
LFM_Tell("module", "own", "english", "french")
ExitApp(0)
