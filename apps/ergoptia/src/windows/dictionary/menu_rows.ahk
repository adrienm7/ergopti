; dictionary/menu_rows.ahk

; ==============================================================================
; MODULE: Dictionary Menu Rows
; DESCRIPTION:
; The choices of the dictionary group (_shared/menu/data/menu.toml), and the
; data of the `hotstring_dictionary_languages` list row of
; _shared/menu/data/menu.toml, the rows macOS and Linux draw from
; _shared/dictionary/engine/menu_rows.lua: « Langues du dictionnaire » with a
; checkbox per language with words, the languages that wait for their words, then « Désactiver dans <application> » for
; the application a hotstring or a correction last fired in.
;
; FEATURES & RATIONALE:
; 1. Pure data: the menu renderer materialises the rows, the writes go through
;    the layer's single write path (DictionaryLayer_WriteSetting).
; 2. Every action is bound through a helper: a fat arrow made inside a loop
;    would share the loop variable.
; 3. The application is the one a hotstring last fired in, as « Je tape aussi
;    en » names it (menu/ui/builder/language_rows.ahk): the tray takes the
;    focus, so the window in front is the menu's own when it opens.
; ==============================================================================

#Requires AutoHotkey v2.0
#Include %A_LineFile%\..\..\_generated\config_keys.ahk

/**
 * A list with a value added or removed, sorted (menu_rows.lua toggled).
 * @param {Array} List
 * @param {String} Value
 * @returns {Array}
 */
DictionaryMenuToggled(List, Value) {
	Out := []
	for Item in List
		if Item !== Value
			Out.Push(Item)
	if !_Dictionary_Holds(List, Value)
		Out.Push(Value)
	return _Dictionary_Sorted(Out)
}

; Adds the row that says which languages do not answer yet, when there are some.
_DictionaryMenuPushWaiting(Rows, Key, Codes) {
	Names := ""
	for Code in Codes
		Names .= (Names == "" ? "" : ", ") . HotstringsLanguageName(Code)
	if Names != ""
		Rows.Push(Map("label", Format(t(Key), Names), "disabled", true))
}

/**
 * The rows of the dictionary list.
 * @param {Array} Available Sorted language codes with a dictionary; the shipped ones when omitted.
 * @param {Array} Languages The selected codes; the setting when omitted.
 * @param {String} App The application identity ("" for none); the last one a hotstring fired in when omitted.
 * @param {Array} DisabledApps The applications turned off; the setting when omitted.
 * @param {Func} WriteFn Port: WriteFn(Path, Value) persists one list, true once written.
 * @param {Object} Waiting { Coming, Missing } The languages without their words; those of the layer when omitted.
 * @returns {Array} The rows for the menu renderer.
 */
DictionaryMenuRows(Available := unset, Languages := unset, App := unset, DisabledApps := unset, WriteFn := 0,
		Waiting := unset) {
	global _SharedDir
	if !IsSet(Available)
		Available := Dictionary_AvailableLanguages(_SharedDir . "\dictionary\data")
	if !IsSet(Languages)
		Languages := DictionaryChoices_Value(ConfigKey.HOTSTRINGS_DICTIONARY_LANGUAGES)
	if !IsSet(App)
		App := LanguageConflicts_LastApp()
	if !IsSet(DisabledApps)
		DisabledApps := DictionaryChoices_Value(ConfigKey.HOTSTRINGS_DICTIONARY_DISABLED_APPS)
	if !HasMethod(WriteFn, "Call")
		WriteFn := DictionaryLayer_WriteSetting
	if !IsSet(Waiting)
		Waiting := DictionaryLayer_WordsWaiting()
	Write(Path, Value) => (*) => WriteFn.Call(Path, Value)
	Items := [], Names := ""
	for Code in Available {
		Checked := _Dictionary_Holds(Languages, Code)
		if Checked
			Names .= (Names == "" ? "" : ", ") . HotstringsLanguageName(Code)
		Items.Push(Map("label", HotstringsLanguageName(Code), "checked", Checked,
			"action", Write(ConfigKey.HOTSTRINGS_DICTIONARY_LANGUAGES, DictionaryMenuToggled(Languages, Code))))
	}
	Summary := Names != "" ? Names : t("menu.hotstrings.typed_languages_none")
	Rows := [Map("label", LabelValue(t("menu.hotstrings.dictionary.languages"), Summary), "items", Items)]
	_DictionaryMenuPushWaiting(Rows, "menu.hotstrings.dictionary.words_coming", Waiting.Coming)
	_DictionaryMenuPushWaiting(Rows, "menu.hotstrings.dictionary.words_missing", Waiting.Missing)
	if App != "" {
		; The row names the application, not its executable file (as the game keys do).
		Rows.Push(Map("label", Format(t("menu.hotstrings.dictionary.app_disable"), RegExReplace(App, "i)\.exe$")),
			"checked", _Dictionary_Holds(DisabledApps, App),
			"action", Write(ConfigKey.HOTSTRINGS_DICTIONARY_DISABLED_APPS, DictionaryMenuToggled(DisabledApps, App))))
	}
	return Rows
}

/**
 * The setting behind each choice row of the group, by the id of the row.
 * @returns {Map}
 */
_DictionaryMenuChoicePaths() {
	return Map(
		MenuCommand.DICTIONARY_CORRECT, ConfigKey.HOTSTRINGS_DICTIONARY_CORRECT,
		MenuCommand.DICTIONARY_LEARN_TIMES, ConfigKey.HOTSTRINGS_DICTIONARY_LEARN_TIMES,
		MenuCommand.DICTIONARY_WORDS_BOLD, ConfigKey.HOTSTRINGS_DICTIONARY_WORDS_BOLD)
}

/**
 * What the choice rows call with the value chosen, by the id of the row.
 * @param {Func} WriteFn Port: WriteFn(Path, Value) persists one setting.
 * @returns {Map}
 */
DictionaryMenuCommands(WriteFn := DictionaryLayer_WriteSetting) {
	Write(Path) => (Value, *) => WriteFn.Call(Path, Value)
	Commands := Map()
	for Id, Path in _DictionaryMenuChoicePaths()
		Commands[Id] := Write(Path)
	return Commands
}

/**
 * What the choice rows read, by the path of the setting.
 * @returns {Map}
 */
DictionaryMenuGetters() {
	Read(Path) => () => DictionaryChoices_Value(Path)
	Getters := Map()
	for _, Path in _DictionaryMenuChoicePaths()
		Getters[Path] := Read(Path)
	return Getters
}
