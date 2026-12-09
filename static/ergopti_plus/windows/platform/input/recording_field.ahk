; platform/input/recording_field.ahk

; ==============================================================================
; MODULE: Recording Field Claim (Windows)
; DESCRIPTION:
; Ergopti's own windows and fields type like any other application: the layout
; emulation and the hotstrings stay on in them. The one exception is a field
; that records a trigger, a key or a shortcut (the hotstring editor's trigger
; field): while it has the focus it receives the raw keys (maintainer decision
; of 2026-11-25, docs/memory/maintainer-decisions.md).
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

; Recording fields that have the focus now (owner -> true).
global _RecordingFields := Map()

/**
 * Holds or releases one recording field's claim on the raw keys.
 * @param {String} Owner The recording field, e.g. "hotstring_editor".
 * @param {Boolean} Held Whether that field has the focus.
 */
RecordingFieldSet(Owner, Held) {
	global _RecordingFields
	if !(Owner is String) || Owner == ""
		throw ValueError("RecordingFieldSet: the owner must be a non-empty string.", -1)
	if !(Held == true || Held == false)
		throw ValueError("RecordingFieldSet: held must be a boolean.", -1)
	WasHeld := _RecordingFields.Count > 0
	if Held
		_RecordingFields[Owner] := true
	else if _RecordingFields.Has(Owner)
		_RecordingFields.Delete(Owner)
	if (WasHeld != (_RecordingFields.Count > 0))
		LoggerDebug("RecordingField", "Recording field {1}: emulation and hotstrings {2}.", Owner,
			Held ? "withheld" : "restored")
}

/**
 * Whether a recording field has the focus: the keys then reach it raw.
 * @returns {Boolean}
 */
RecordingFieldHeld() {
	global _RecordingFields
	; A parse-time #HotIf reaches this through NumberRowEffectiveMode before the
	; declaration above runs (a key pressed during Bundle_Init's extraction):
	; no field can hold a claim then, so an unset map means none is held.
	return IsSet(_RecordingFields) && _RecordingFields.Count > 0
}
