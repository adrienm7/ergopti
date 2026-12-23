; shortcuts/engine/sequences/listing.ahk

; ==============================================================================
; MODULE: Shortcut Sequence Listing (Windows)
; DESCRIPTION:
; Lists the double taps, sequences and releases for a window that draws them:
; what each is pressed with, what it runs, whether it runs now and why not. Port
; of _shared/shortcuts/engine/sequences/listing.lua; the corpus
; _shared/tests/corpus/shortcuts/sequence_listing_vectors.json replays the three.
;
; FEATURES & RATIONALE:
; 1. Computed on demand from the options the runtime was built with: nothing is
;    kept up to date, and nothing costs while nobody asks.
; 2. A refused binding stays in the list with the check's own reason.
; 3. A key is a slot's key id: the character the layout types, or a name such as
;    "space", never a position. Only the keys of a release are physical.
; ==============================================================================

#Requires AutoHotkey v2.0

; The reason of a binding whose modifier this keyboard has not.
class ShortcutSequenceListingConst {
	static UNAVAILABLE := "unavailable"
}

; One step as it is pressed: Map("step", "modifiers", "key", "physical"), and
; "available" false when this keyboard lacks a modifier of it.
_ShortcutSequenceListedStep(Step, Kind, &Available) {
	Available := true
	if Kind == "release"
		return Map("step", Step, "modifiers", [], "key", Step, "physical", true)
	Part := ShortcutSequenceParseStep(Step)
	Row := Map("step", Step, "modifiers", [], "key", Part.Get("key", ""), "physical", false)
	if Part["kind"] == "slot" || Part["kind"] == "modifier" {
		; A lone role has no slot of its own: any key resolves its modifiers.
		Native := SlotRoleNative(Part["kind"] == "slot" ? Step : Step . "_a")
		if Native.Has("modifiers")
			Row["modifiers"] := Native["modifiers"]
		else
			Available := false
	}
	return Row
}

/**
 * Lists every binding, in the order the check reads them: the user's own by
 * trigger, then the shipped ones.
 * @param {Map} Options The engine options (_ShortcutSequencesOptions).
 * @param {Boolean} Running Whether the driver runs its shortcuts now.
 * @returns {Array} Maps with "id" (the trigger), "kind" ("taps", "sequence",
 *   "release", or "" when it is invalid), "count" (taps, else 0), "steps", "action",
 *   "scope" ("all", "only" or "except"), "apps", "enabled", "refused" (false or the
 *   reason) and "other" (the slot or trigger that takes its place, or "").
 */
ShortcutSequenceListing(Options, Running) {
	Refusals := Map()
	for Problem in ShortcutSequenceCheck(Options["bindings"], Options)["problems"] {
		; A chord the system reserves is only a warning: its binding runs.
		if Problem["kind"] != "os_reserved"
			Refusals[Problem["trigger"]] := Problem
	}
	Leader := ShortcutSequenceLeader(Options.Get("leader", ""))["leader"]
	Rows := []
	for Binding in Options["bindings"] {
		Parsed := ShortcutSequenceParse(Binding["trigger"])
		Refusal := Refusals.Get(Binding["trigger"], Map())
		Kind := Parsed.Get("kind", "")
		Row := Map("id", Binding["trigger"], "kind", Kind, "count", Parsed.Get("count", 0), "steps", [],
			"action", Binding["action"], "scope", Binding.Get("scope", "all"), "apps", Binding.Get("apps", []),
			"refused", Refusal.Get("kind", false), "other", Refusal.Get("other", ""))
		for Step in Parsed.Get("steps", []) {
			if Step == ShortcutSequencesData().LeaderToken && Leader != ""
				Step := Leader
			Row["steps"].Push(_ShortcutSequenceListedStep(Step, Kind, &Available))
			if !Available && Row["refused"] == false
				Row["refused"] := ShortcutSequenceListingConst.UNAVAILABLE
		}
		Row["enabled"] := Running && Row["refused"] == false
		Rows.Push(Row)
	}
	return Rows
}
