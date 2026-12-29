; tests/fixtures/hotstrings/language_conflicts_manifest_body.ahk

; ==============================================================================
; MODULE: Language Conflicts Over A Stand-In Manifest
; DESCRIPTION:
; Reads the typed languages through language_conflicts.ahk alone, in a process
; that loads neither the manifest nor the matcher: a manifest that declares no
; usable enum is refused each time it is asked, a good one is asked once, a
; number never stands for a code, and publishing needs no matcher to advance.
; Argument: the report file.
; ==============================================================================

#Requires AutoHotkey v2.0
#SingleInstance Off
#NoTrayIcon
#Warn VarUnset, Off
#Include ..\core\stand_ins\stories.ahk

; What the stand-in manifest declares for the typed languages.
global Declared := 0
ManifestFindEntryByPath(Path) => Story.Ask("manifest", Declared, Path)
ManifestDefaultFor(Path) => []

#Include ..\..\..\hotstrings\engine\catalogue\language_conflicts.ahk

Show(List) => List is Array ? "[" . LanguageConflicts_Join(List, ",") . "]" : Type(List)

; Nothing is kept from a refused manifest, so each one is asked again.
for Name, Entry in Map("no entry", 0, "no enum", Map("default", []), "an enum of text", Map("enum_values", "de"), "an empty enum", Map("enum_values", []))
	Declared := Entry, Story.One("languages of " . Name, () => Show(LanguageConflicts_Languages()))
Declared := Map("enum_values", ["1", "de", "en"])
Story.One("languages", () => Show(LanguageConflicts_Languages()) . " " . Show(LanguageConflicts_Languages()))
Story.One("bits", () => LanguageConflicts_Bit("1") . " " . LanguageConflicts_Bit(1) . " " . LanguageConflicts_Bit(1.0) . " " . LanguageConflicts_Bit("en"))
Story.One("published without the matcher", () => (LanguageConflicts_Publish(Map("typed_languages", ["en"])), Show(LanguageConflicts_Settings()["languages"])))
