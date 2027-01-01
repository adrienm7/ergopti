; hotstrings/engine/expander/answer_modes.ahk

; ==============================================================================
; MODULE: Answer Modes
; DESCRIPTION:
; What « = » does after a sum or a question, one setting of [hotstrings] per
; answerer: « offer », « write » or « off ». Included by feature_state.ahk (which
; loads them) and by the answers themselves (typed_sum.ahk).
; ==============================================================================

#Requires AutoHotkey v2.0
#Include %A_LineFile%\..\..\..\..\_generated\config_keys.ahk

; The settings, in the order their answerers are asked and shown: the LEAVES of
; common/hotstrings/engine/matcher/answers/door.lua.
; @returns {Array}
HSE_AnswerModeKeys() {
	return [ConfigLeaf.TYPED_SUMS, ConfigLeaf.QUICK_UNITS, ConfigLeaf.QUICK_CURRENCIES,
		ConfigLeaf.QUICK_TIMES, ConfigLeaf.QUICK_DATES, ConfigLeaf.QUICK_NUMBERS]
}

; The choices as the loader and the menu publish them. A key absent from the Map,
; or "", reads the manifest default.
global HSE_AnswerModes := Map()

; @param Key {String}
; @returns {Boolean} True for one of HSE_AnswerModeKeys().
HSE_AnswerModeIsKnown(Key) {
	for Known in HSE_AnswerModeKeys() {
		if (Known == Key)
			return true
	}
	return false
}

/**
 * What « = » does for one answerer: the published value, or the manifest default
 * before the loader ran. Throws on another key, so that a misspelled call never
 * silently reads the default.
 * @param {String} Key One of HSE_AnswerModeKeys().
 * @returns {String} "offer", "write" or "off".
 */
HSE_AnswerModeCurrent(Key) {
	global HSE_AnswerModes
	if !HSE_AnswerModeIsKnown(Key)
		throw ValueError("Unknown answer setting: " . Key)
	Mode := HSE_AnswerModes.Get(Key, "")
	return Mode == "" ? ManifestDefaultFor(ConfigKey.HOTSTRINGS . "." . Key) : Mode
}

; Publish one choice to the readers. Callers persist it first.
; @param Key {String} One of HSE_AnswerModeKeys().
; @param Value {String} One HSE_ValidAnswerMode accepts.
HSE_AnswerModePublish(Key, Value) {
	global HSE_AnswerModes
	if !HSE_AnswerModeIsKnown(Key)
		throw ValueError("Unknown answer setting: " . Key)
	HSE_AnswerModes[Key] := Value
}

/**
 * Whether a value is one these settings accept (the shared typed_sum.is_mode).
 * @param {Any} Value
 * @returns {Boolean}
 */
HSE_ValidAnswerMode(Value) {
	return Value is String && (Value == "offer" || Value == "write" || Value == "off")
}
