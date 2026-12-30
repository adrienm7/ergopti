; platform/input/recording_field.ahk

; ==============================================================================
; MODULE: Recording Field Claim (Windows)
; DESCRIPTION:
; The app's own windows and fields type like any other application: the layout
; emulation and the hotstrings stay on in them. The one exception is a field
; that records a trigger, a key or a shortcut (the hotstring editor's trigger
; field): while it has the focus it receives the raw keys (maintainer decision
; of 2026-11-25, {docs.memory}/maintainer-decisions.md).
;
; FEATURES & RATIONALE:
; 1. One claim per field: each recording field holds and releases its own
;    owner name, so one field losing the focus never frees another's keys.
; 2. One cheap query (RecordingFieldHeld) gates Ergopti where the game mode
;    gate already sits: the layout rows, the emulation's dead keys, the number
;    row, and the hotstring watcher with its end keys.
; 3. A held claim never suspends the script: the AI servers, the menus and the
;    shortcuts keep running.
; ==============================================================================

#Requires AutoHotkey v2.0

/**
 * The recording fields that have the focus now (owner -> true). A function
 * static, not a global: a parse-time #HotIf reaches RecordingFieldHeld through
 * NumberRowEffectiveMode before any top-level assignment runs (a key pressed
 * during Bundle_Init's extraction), and the static exists from the first call.
 * @returns {Map}
 */
_RecordingFieldClaims() {
	static Claims := Map()
	return Claims
}

/**
 * Holds or releases one recording field's claim on the raw keys.
 * @param {String} Owner The recording field, e.g. "hotstring_editor".
 * @param {Boolean} Held Whether that field has the focus.
 */
RecordingFieldSet(Owner, Held) {
	Claims := _RecordingFieldClaims()
	if !(Owner is String) || Owner == ""
		throw ValueError("RecordingFieldSet: the owner must be a non-empty string.", -1)
	if !(Held == true || Held == false)
		throw ValueError("RecordingFieldSet: held must be a boolean.", -1)
	WasHeld := Claims.Count > 0
	if Held
		Claims[Owner] := true
	else if Claims.Has(Owner)
		Claims.Delete(Owner)
	if (WasHeld != (Claims.Count > 0))
		LoggerDebug("RecordingField", "Recording field {1}: emulation and hotstrings {2}.", Owner,
			Held ? "withheld" : "restored")
}

/**
 * Whether a recording field has the focus: the keys then reach it raw.
 * @returns {Boolean}
 */
RecordingFieldHeld() {
	return _RecordingFieldClaims().Count > 0
}
