; tests/unit/keyboard/engine/altgr/test_star_slot_start.ahk

; ==============================================================================
; MODULE: The Start Of The ★ Key Broker
; DESCRIPTION:
; At the start the broker finds the ★ key, decides whether Win+★ may answer,
; and takes one hotkey per physical key any owner wants, all or none. It does
; the same again when a slot or the layout changes. The registrar of hotkeys
; is answered by the test: nothing is bound and no layout is read.
; ==============================================================================

#Requires AutoHotkey v2.0





; ======================================
; ======================================
; ======= 1/ What starting takes =======
; ======================================
; ======================================

; A computer whose key Star types ★ ("" for none), on layout 77.
_SSTS_Source(Star) {
	Candidates := []
	for Row in [["KeyA", 0x1E, "a"], ["KeyC", 0x2E, "c"]]
		Candidates.Push(Map("code", Row[1], "native_code", Row[2], "identity", "win:" . Row[1],
			"text", Row[1] == Star ? "★" : Row[3], "direct", true, "dead", false))
	return Candidates
}

; Runs Body over that computer; Calls notes what the registrar is asked.
_SSTS_World(Star, Claim, Calls, Body) {
	Path := (Asked) => Asked == "shortcuts.keyboard.meta_star" ? "open_hotstrings_editor" : "unknown " . Asked
	Log(Level) => (Source, Text, Args*) => Calls.Push(Level . " " . _HUI_Join(Args))
	return _HUI_With([
		[KS_ResolveKeyboardLayout, () => 77], [_StarSlotSourceSignature, () => "azerty"],
		[StarSlotPhysicalCatalogue, (*) => _SSTA_Keyboard("KeyA", "SC01E", "KeyC", "SC02E")],
		[_StarSlotCurrentSource, (Generation, Keyboard, Hkl) =>
			Map("generation", Generation, "status", Hkl == 77 ? "ready" : "unavailable", "candidates", _SSTS_Source(Star))],
		[_StarSlotExplicitClaim, (Source, Hkl, Present) =>
			(Calls.Push("claims " . (Source is Map ? Source["code"] : Source) . " " . Hkl . " " . Type(Present)), Claim)],
		[_StarSlotAdmission, () => Map("master", true, "paused", false, "inhibited", false)],
		[ManifestDefaultFor, Path],
		[HotkeyRegistrarResolvedNativeDescriptor, (Spec) => Spec],
		[HotkeyRegistrarReservePhysicalBroker, (Chord, Callback, Owner, Native, Criterion) =>
			(Calls.Push("reserve " . Chord . " " . Native . " " . Owner), Calls.Bound := [Callback, Criterion], Chord)],
		[_HotkeyRegistrarActivate, (Handle) => (Calls.Push("on " . Handle), true)],
		[HotkeyRegistrarUnbind, (Handle) => (Calls.Push("unbind " . Handle), true)],
		[HotkeyRegistrarSetEnabled, (Handle, On) => (Calls.Push("enable " . Handle . " " . On), true)],
		[LoggerStart, Log("start")], [LoggerSuccess, Log("success")], [LoggerError, Log("error")]], Body)
}

_SSTS_WithSlots(Slots, Body) {
	global KeyboardShortcutAssignments
	Saved := IsSet(KeyboardShortcutAssignments) ? KeyboardShortcutAssignments : unset
	KeyboardShortcutAssignments := Slots
	try return Body.Call()
	finally KeyboardShortcutAssignments := IsSet(Saved) ? Saved : unset
}

; Starts the broker and returns what the registrar and the log were told.
_SSTS_Start(Star, Claim := 0, Slots := Map(), Present := unset) {
	Calls := []
	Calls.Count := _SSTS_WithSlots(Slots, () => _SSTS_World(Star, Claim, Calls,
		() => IsSet(Present) ? StarSlotStart(Present) : StarSlotStart()))
	return Calls
}

_SSTS_Wanted() => Map("configuration_generation", 6, "source_generation", 4,
	"layouts", Map("SC01E", []), "legacy", Map("SC020", 0),
	"ordinary_physical", Map("SC010", Map("slot", "meta_4", "action", "copy"), "SC011", Map("slot", "meta_5", "action", "none")))

_SSTS_StartTakesEveryWantedKey(State) {
	Calls := _SSTS_Start("KeyC")
	AssertEqual(4, Calls.Count, "a shortcut without action wants no key")
	Expected := "start |claims KeyC 77 Integer"
	for Verb in ["reserve", "on"]
		for Scan in ["SC010", "SC01E", "SC020", "SC02E"]
			Expected .= Verb == "on" ? "|on Cmd+" . Scan : "|reserve Cmd+" . Scan . " #" . Scan . " keyboard-win-broker"
	AssertEqual(Expected . "|success 4|open_hotstrings_editor|", _HUI_Join(Calls), "all are reserved before any is on")
	AssertTrue(State["initialized"] == true)
	AssertEqual("77 5 azerty", State["hkl"] . " " . State["source_generation"] . " " . State["source_signature"])
	Decision := State["decision"]
	AssertEqual("1 KeyC 5 6", Decision["active"] . " " . Decision["source"]["code"] . " "
		. Decision["source_generation"] . " " . Decision["configuration_generation"], "Win+★ answers on that key")
	; What was bound last is the ★ key, for the slots and the layout of this start.
	Asked := []
	Answer(Scan) => (Asked.Push(Scan), Map("kind", "ordinary", "slot", "meta_c"))
	_HUI_With([[_StarSlotBrokerWinner, Answer], [RunKeyboardShortcutAction, (Slot) => Asked.Push(Slot)]], () => (
		AssertTrue(Calls.Bound[2].Call("#SC02E"), "the bound hotkey takes the press"), Calls.Bound[1].Call("#SC02E")))
	AssertEqual("SC02E|SC02E|meta_c", _HUI_Join(Asked))
	StarSlotConfigurationChanged()
	AssertFalse(Calls.Bound[2].Call("#SC02E"), "after a changed slot, this hotkey takes nothing")
}
Test("★ key start: one hotkey for each key an owner wants", _SSTA_With.Bind(_SSTS_Wanted(), _SSTS_StartTakesEveryWantedKey))

_SSTS_StartTakesOverTheUser(State) {
	State["ordinary_handles"] := Map("meta_c", "handle-c")
	Claim := Map("slot", "meta_c", "slots", ["meta_c", "meta_v"])
	Calls := _SSTS_Start("KeyC", Claim, , Map())
	AssertEqual("start |claims KeyC 77 Map|reserve Cmd+SC02E #SC02E keyboard-win-broker|enable handle-c 0|on Cmd+SC02E"
		. "|success 1|open_hotstrings_editor|, inactive: explicit_assignment", _HUI_Join(Calls),
		"the user's own hotkey is set aside, and Win+★ is told as taken")
	AssertTrue(State["ordinary_claim"] == Claim)
	AssertEqual(0, State["ordinary_restore"].Count, "nothing is left to give back")
	AssertEqual("Cmd+SC02E", State["native_handles"]["SC02E"])
}
Test("★ key start: the user's shortcut on the ★ key keeps it, through the broker",
	_SSTA_With.Bind(Map(), _SSTS_StartTakesOverTheUser))

_SSTS_StartWithAFeatureThere(State) {
	Calls := _SSTS_Start("KeyC")
	AssertEqual("explicit_assignment", State["decision"]["reason"], "a feature on the ★ key keeps it")
	AssertEqual(1, Calls.Count)
}
Test("★ key start: a feature on the ★ key keeps it",
	_SSTA_With.Bind(Map("legacy", Map("SC02E", 0)), _SSTS_StartWithAFeatureThere))

_SSTS_StartWithoutAStarKey(State) {
	Calls := _SSTS_Start("")
	AssertEqual("start |claims 0 77 Integer|reserve Cmd+SC01E #SC01E keyboard-win-broker|on Cmd+SC01E"
		. "|success 1|open_hotstrings_editor|, inactive: source_missing", _HUI_Join(Calls))
}
Test("★ key start: a layout without ★ still gets its own remaps",
	_SSTA_With.Bind(Map("layouts", Map("SC01E", [])), _SSTS_StartWithoutAStarKey))

_SSTS_StartReadsTheChosenAction(State) {
	_SSTS_Start("KeyC", 0, Map("meta_star", "copy"))
	AssertEqual("copy", State["decision"]["action"], "the user's action for Win+★")
	State["initialized"] := false, State["native_handles"].Clear()
	AssertContains(_SSTA_Refusal(() => _SSTS_Start("KeyC", 0, Map("meta_star", "no_such_action"))), "action is not owned")
	AssertFalse(State["initialized"], "a refused start started nothing")
}
Test("★ key start: Win+★ runs the user's action, and only one that exists",
	_SSTA_With.Bind(Map(), _SSTS_StartReadsTheChosenAction))

_SSTS_StartRefusals(State) {
	Unsettled := "still owns unsettled cohort compensation"
	State["native_handles"]["SC01E"] := "handle"
	_SSTA_ExpectRefusals(["a hotkey still bound", () => _SSTS_Start("KeyC"), Unsettled])
	State["native_handles"] := Map(), State["ordinary_restore"]["handle"] := true
	_SSTA_ExpectRefusals(["a hotkey still to give back", () => _SSTS_Start("KeyC"), Unsettled])
	State["ordinary_restore"] := Map(), State["initialized"] := true
	_SSTA_ExpectRefusals(["a second start", () => _SSTS_Start("KeyC"), "is already initialized"])
}
Test("★ key start: nothing starts twice or over what is unsettled", _SSTA_With.Bind(Map(), _SSTS_StartRefusals))
