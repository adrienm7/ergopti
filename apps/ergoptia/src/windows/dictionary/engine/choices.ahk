; dictionary/engine/choices.ahk

; ==============================================================================
; MODULE: What The User Asked Of The Words (Windows)
; DESCRIPTION:
; What the settings of the dictionary group mean, as
; _shared/dictionary/engine/choices.lua says it for macOS and Linux: whether the
; words are needed at all, which ends of a word may correct it and what the
; bubble under the caret may offer. The settings are the phone's (manifest
; section hotstrings.dictionary).
;
; FEATURES & RATIONALE:
; 1. « correct » has three answers: auto corrects at the end of the word, offer
;    shows the correction in the bubble of the completions while the word is
;    typed, off leaves mistakes alone.
; 2. Enter and Tab leave the line, or send it: they correct only when
;    « correct_send » says so, before the key reaches the application.
; 3. One bubble: a correction asked for comes before the end of the word, and
;    the word after the last one is offered only when nothing is being typed.
; 4. A value the manifest does not admit is outdated configuration, read as its
;    default.
; ==============================================================================

#Requires AutoHotkey v2.0
#Include %A_LineFile%\..\..\..\_generated\config_keys.ahk

; End characters that join two parts of one word (« jusqu'à », « don't »): the
; text before them is not a finished word, so it is never corrected there.
global DICTIONARY_WORD_JOINERS := Chr(0x27) . Chr(0x2019)

; Enter and Tab submit a line or move the focus: the word before them is
; corrected before the key reaches the application, or not at all.
global DICTIONARY_SENDING_KEYS := "`r`n`t"

/**
 * The settings of the group as the user set them.
 * @returns {Object} { Correct, CorrectSend, Grammar, Completion, Learn, LearnTimes, LearnNext, WordsBold, WordsMild }
 */
DictionaryChoices_Read() {
	return {
		Correct: DictionaryChoices_Value(ConfigKey.HOTSTRINGS_DICTIONARY_CORRECT),
		CorrectSend: DictionaryChoices_Value(ConfigKey.HOTSTRINGS_DICTIONARY_CORRECT_SEND),
		Grammar: DictionaryChoices_Value(ConfigKey.HOTSTRINGS_DICTIONARY_GRAMMAR),
		Completion: DictionaryChoices_Value(ConfigKey.HOTSTRINGS_DICTIONARY_COMPLETION),
		Learn: DictionaryChoices_Value(ConfigKey.HOTSTRINGS_DICTIONARY_LEARN),
		LearnTimes: DictionaryChoices_Value(ConfigKey.HOTSTRINGS_DICTIONARY_LEARN_TIMES),
		LearnNext: DictionaryChoices_Value(ConfigKey.HOTSTRINGS_DICTIONARY_LEARN_NEXT),
		WordsBold: DictionaryChoices_Value(ConfigKey.HOTSTRINGS_DICTIONARY_WORDS_BOLD),
		WordsMild: DictionaryChoices_Value(ConfigKey.HOTSTRINGS_DICTIONARY_WORDS_MILD)
	}
}

/**
 * One setting of the group.
 * @param {String} Path Its path in the manifest.
 * @returns {String|Integer|Array}
 */
DictionaryChoices_Value(Path) {
	global Features
	Loc := IsSet(Features) ? FeatureDesiredLocateV2(Features, Path) : false
	if !(Loc is Map) || !Loc["v2_node"].Has(Loc["key"])
		throw Error("The setting " . Path . " is not in the feature tree.")
	Value := Loc["v2_node"][Loc["key"]]
	if DictionaryChoices_Admits(Path, Value)
		return Value
	LoggerWarn("Dictionary", "{1} holds a value it does not admit — read as its default.", Path)
	return ManifestDefaultFor(Path)
}

/**
 * Whether a setting of the group admits a value.
 * @param {String} Path Its path in the manifest.
 * @param {Any} Value
 * @returns {Boolean}
 */
DictionaryChoices_Admits(Path, Value) {
	Entry := ManifestFindEntryByPath(Path)
	switch Entry["type"] {
		case "boolean":
			return Value is Integer && (Value == 0 || Value == 1)
		case "enum":
			return Value is String && _Dictionary_Holds(Entry["enum_values"], Value)
		case "number":
			return ValueCheckValue(ValueCheckEntryFor(Path), Value)["ok"]
		case "array":
			if !(Value is Array)
				return false
			for Item in Value
				if !(Item is String) || Item == ""
					return false
			return true
	}
	throw ValueError("The setting " . Path . " has no type this layer reads.")
}

/**
 * Whether the words are needed at all.
 * @param {Object} Choices DictionaryChoices_Read's.
 * @returns {Boolean}
 */
DictionaryChoices_NeedsWords(Choices) {
	return Choices.Correct != "off" || Choices.Completion
}

/**
 * Whether the words typed are learned: while something uses them, as on the phone.
 * @param {Object} Choices DictionaryChoices_Read's.
 * @returns {Boolean}
 */
DictionaryChoices_Learns(Choices) {
	return Choices.Learn && DictionaryChoices_NeedsWords(Choices)
}

/**
 * Whether an end of word may correct it.
 * @param {Object} Choices
 * @param {String} Terminator The character that ends the word.
 * @returns {Boolean}
 */
DictionaryChoices_Corrects(Choices, Terminator) {
	return Choices.Correct == "auto" && !InStr(DICTIONARY_WORD_JOINERS, Terminator, true)
		&& (Choices.CorrectSend || !InStr(DICTIONARY_SENDING_KEYS, Terminator, true))
}

/**
 * Whether something can be offered in the bubble.
 * @param {Object} Choices
 * @returns {Boolean}
 */
DictionaryChoices_Offers(Choices) {
	return Choices.Completion || Choices.Correct == "offer"
}

/**
 * The text whose last word is judged at an end of word: the dots and colons that waited there are left out, since the
 * word before them is judged only now.
 * @param {String} Before The text before the cursor, without that end of word.
 * @returns {String}
 */
DictionaryChoices_Judged(Before) {
	return RegExReplace(Before, "([^\s.:])[.:]+$", "$1")
}
