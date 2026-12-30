; tests/fixtures/core/locale_first_moments_body.ahk

; ==============================================================================
; MODULE: Locale First Moments Child
; DESCRIPTION:
; Asks for a text while the globals of the locale module do not exist yet, as a
; #HotIf criterion can while the driver starts, then loads the module and asks again.
; Last, it switches the language while the driver refuses to reload.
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
LocaleTableData() => []
; The configuration is being written: the reload is refused.
ReloadPreservingSuspend(*) => false
LoggerError(Source, Text, Args*) => FileAppend("[" . Source . "] " . Format(Text, Args*) . "`n", A_Args[1], "UTF-8-RAW")

; An error dialog would wait for a click nobody makes.
LFM_Failed(Err, *) {
	FileAppend("failed: " . Err.Message . "`n", A_Args[1], "UTF-8-RAW")
	ExitApp(1)
}
OnError(LFM_Failed)

_SharedDir := A_Args[2]
LFM_Tell("none", "own")
#Include ..\..\..\core\text\engine\json.ahk
#Include ..\..\..\core\i18n\engine\locale.ahk
#Include ..\..\..\core\i18n\engine\i18n.ahk
_I18nLocale := "de"
LFM_Tell("module", "own", "english", "french")
_I18nDoReload()
ExitApp(0)
