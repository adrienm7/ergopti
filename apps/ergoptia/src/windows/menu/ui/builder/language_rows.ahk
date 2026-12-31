; menu/ui/builder/language_rows.ahk

; ==============================================================================
; MODULE: Hotstring Language Menu Rows
; DESCRIPTION:
; The data of the hotstrings menu's hotstring_typed_languages and
; hotstring_disabled_entries rows (catalog/common/menu/menu.toml), the same rows
; macOS and Linux draw from common/hotstrings/engine/language_menu.lua:
; « Je tape aussi en » with the application a hotstring last fired in, then
; « Ne plus jamais corriger « … » » on the last correction and « Mots jamais
; corrigés », the entries to turn back on.
;
; FEATURES & RATIONALE:
; 1. Every row is computed when the menu is built and bound through a helper:
;    a fat arrow made inside a loop would share the loop variable.
; 2. A write persists one leaf, then publishes the three settings, so a language
;    applies at the next keystroke; a disabled entry re-registers the hotstrings
;    (the registrars skip it), which also redraws the tray.
; ==============================================================================

#Requires AutoHotkey v2.0

/**
 * « Je tape aussi en »: a checkbox per language for every application, then the
 * application a hotstring last fired in and its own list.
 * @param {Map} Settings LanguageConflicts_Resolve's result; the published one when omitted.
 * @param {String} App Its executable; the one a hotstring last fired in when omitted.
 * @param {Func} WriteFn Port: WriteFn(Path, Value) persists one leaf, true once written.
 * @returns {Array} One submenu row holding the choices.
 */
_HS_TypedLanguageRows(Settings := unset, App := unset, WriteFn := 0) {
	if !IsSet(Settings)
		Settings := LanguageConflicts_Settings()
	if !IsSet(App)
		App := LanguageConflicts_LastApp()
	if !HasMethod(WriteFn, "Call")
		WriteFn := _HS_LanguageWrite
	Write(Path, Value) => (*) => WriteFn.Call(Path, Value)
	Items := []
	for Code in LanguageConflicts_Languages()
		Items.Push(Map("label", HotstringsLanguageName(Code), "checked", _HS_LanguageHolds(Settings["languages"], Code),
			"action", Write(ConfigKey.HOTSTRINGS_TYPED_LANGUAGES, LanguageConflicts_Toggled(Settings["languages"], Code))))
	; No fixed-label row of its own (the manifest owns those): the application's
	; part appears once a hotstring fired in one, named by its own row.
	if App != "" {
		InForce := LanguageConflicts_LanguagesFor(Settings, "windows", App)
		Own := InForce["languages"], Overridden := InForce["overridden"]
		Default := t("menu.hotstrings.typed_languages_app_default")
		AppItems := [Map("label", Default, "checked", !Overridden, "action",
			Write(ConfigKey.HOTSTRINGS_TYPED_LANGUAGES_APPS, LanguageConflicts_AppsWith(Settings, "windows", App, "")))]
		; From « like the other applications », the first click starts from the global list.
		for Code in LanguageConflicts_Languages()
			AppItems.Push(Map("label", HotstringsLanguageName(Code), "checked", Overridden && _HS_LanguageHolds(Own, Code),
				"action", Write(ConfigKey.HOTSTRINGS_TYPED_LANGUAGES_APPS,
					LanguageConflicts_AppsWith(Settings, "windows", App, LanguageConflicts_Toggled(Own, Code)))))
		; The row names the application, not its executable file (as the game keys do).
		AppName := RegExReplace(App, "i)\.exe$")
		Items.Push(Map("label", LabelValue(Format(t("menu.hotstrings.typed_languages_app"), AppName),
			Overridden ? _HS_LanguagesShown(Own) : Default), "items", AppItems))
	}
	return [Map("label", LabelValue(t("menu.hotstrings.typed_languages"), _HS_LanguagesShown(Settings["languages"])),
		"items", Items)]
}

/**
 * « Ne plus jamais corriger « … » » on the last correction, then « Mots jamais
 * corrigés », each entry turned off with the row that turns it back on.
 * @param {Map} Settings LanguageConflicts_Resolve's result; the published one when omitted.
 * @param {Map|Integer} Last LanguageConflicts_LastEntry's result; read when omitted.
 * @param {Func} WriteFn Port: WriteFn(Path, Value) persists one leaf, true once written.
 * Each row appears only when it has something to act on: the command once a
 * bundled correction fired that is not already off, the list once an entry is
 * off. A row with nothing to say would be a fixed-label row, which the manifest
 * owns.
 * @returns {Array} Zero to two rows.
 */
_HS_DisabledEntryRows(Settings := unset, Last := unset, WriteFn := 0) {
	if !IsSet(Settings)
		Settings := LanguageConflicts_Settings()
	if !IsSet(Last)
		Last := LanguageConflicts_LastEntry()
	if !HasMethod(WriteFn, "Call")
		WriteFn := _HS_LanguageWrite
	Write(Value) => (*) => WriteFn.Call(ConfigKey.HOTSTRINGS_DISABLED_ENTRIES, Value)
	Rows := []
	if (Last is Map) && !Settings["disabled_set"].Has(Last["key"])
		Rows.Push(Map("label", Format(t("menu.hotstrings.disable_last_entry"), Last["trigger"]),
			"action", Write(LanguageConflicts_DisabledWith(Settings, Last["key"], true))))
	if Settings["disabled"].Length {
		Labels := _HS_DisabledLabels(Settings["disabled"])
		Items := []
		for Key in Settings["disabled"]
			Items.Push(Map("label", Format(t("menu.hotstrings.disabled_entry_enable"), Labels[Key]),
				"action", Write(LanguageConflicts_DisabledWith(Settings, Key, false))))
		Rows.Push(Map("label", Format("{1} ({2})", t("menu.hotstrings.disabled_entries"), Settings["disabled"].Length),
			"items", Items))
	}
	return Rows
}

/**
 * The label of each disabled entry: its trigger, with its category and section
 * when another disabled entry has the same trigger (a Win32 menu keys its
 * items by label, so two equal labels would be one item).
 * @param {Array} Keys Sorted disabled-entry keys.
 * @returns {Map} Key -> shown text.
 */
_HS_DisabledLabels(Keys) {
	Count := Map()
	for Key in Keys {
		Trigger := LanguageConflicts_ParseEntryKey(Key)["trigger"]
		Count[Trigger] := Count.Get(Trigger, 0) + 1
	}
	Labels := Map()
	for Key in Keys {
		Parts := LanguageConflicts_ParseEntryKey(Key)
		Labels[Key] := Count[Parts["trigger"]] > 1
			? Parts["trigger"] . " (" . Parts["group"] . "/" . Parts["section"] . ")" : Parts["trigger"]
	}
	return Labels
}

; Whether a sorted language list holds a code.
_HS_LanguageHolds(List, Code) {
	for Value in List
		if Value == Code
			return true
	return false
}

; The value a summary row shows: the language names, or « aucune autre langue ».
_HS_LanguagesShown(List) {
	if !List.Length
		return t("menu.hotstrings.typed_languages_none")
	Names := ""
	for Code in List
		Names .= (Names == "" ? "" : ", ") . HotstringsLanguageName(Code)
	return Names
}

/**
 * Persists one of the three leaves, publishes the settings, then redraws the
 * tray; a disabled-entry change re-registers the hotstrings first.
 * @param {String} Path ConfigKey.HOTSTRINGS_TYPED_LANGUAGES, _TYPED_LANGUAGES_APPS or _DISABLED_ENTRIES.
 * @param {Array|Map} Value The new value.
 * @returns {Boolean} True once written and published.
 */
_HS_LanguageWrite(Path, Value) {
	global Features
	static Leaves := Map(ConfigKey.HOTSTRINGS_TYPED_LANGUAGES, ConfigLeaf.TYPED_LANGUAGES,
		ConfigKey.HOTSTRINGS_TYPED_LANGUAGES_APPS, ConfigLeaf.TYPED_LANGUAGES_APPS,
		ConfigKey.HOTSTRINGS_DISABLED_ENTRIES, ConfigLeaf.DISABLED_ENTRIES)
	if !Leaves.Has(Path)
		throw ValueError("Not a hotstring language setting: " . Path)
	Written := WriteFeatureV2(Features, Path, Value)
	if !(Written is Integer) || Written != true
		return false
	Settings := LanguageConflicts_Settings()
	Section := Map(ConfigLeaf.TYPED_LANGUAGES, Settings["languages"],
		ConfigLeaf.TYPED_LANGUAGES_APPS, Settings["apps"], ConfigLeaf.DISABLED_ENTRIES, Settings["disabled"])
	Section[Leaves[Path]] := Value
	LanguageConflicts_Publish(Section)
	try LoggerInfo("Menu", "{1} updated.", Path)
	if Path == ConfigKey.HOTSTRINGS_DISABLED_ENTRIES
		return RebuildHotstringsLive() == true
	RebuildTrayMenu()
	return true
}
