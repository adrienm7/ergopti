; tests/fixtures/core/ui/reading_seed_unread_body.ahk

; ==============================================================================
; MODULE: Reading Seed Before The Boot
; DESCRIPTION:
; A page opened before the boot read the reading choices (a test host, a fatal
; startup report) can come before the features manifest too: its seed must be
; the empty object, so that a11y_prefs.js keeps its defaults, and never a
; question to the manifest. Argument: the report file.
; ==============================================================================

#Requires AutoHotkey v2.0
#SingleInstance Off
#NoTrayIcon
#Warn VarUnset, Off

class ConfigLeaf {
	static READING_FONT := "reading_font", READING_SPACING := "reading_spacing"
}
global Asked := 0
; The manifest is not loaded yet: it knows no entry.
ManifestFindEntryByPath(Path) {
	global Asked
	Asked += 1
	return 0
}
#Include ..\..\..\..\core\ui\engine\webview\reading_preferences.ahk

try Seed := ReadingPrefs_SeedScript()
catch as Err
	Seed := "raised " . Type(Err) . " " . Err.Message
FileAppend("seed: " . Seed . "`n" . "manifest asked: " . Asked . "`n", A_Args[1], "UTF-8")
ExitApp(0)
