; tests/unit/settings/engine/test_io_script_shortcuts.ahk

; ==============================================================================
; MODULE: Script chords and keyboard slot persistence
; DESCRIPTION:
; What the script chord scope writes and leaves in memory, the file carrying
; the chords of pause time, and which keyboard slots are read and written.
; ==============================================================================

#Requires AutoHotkey v2.0





; ===========================
; ===========================
; ======= 1/ Fixtures =======
; ===========================
; ===========================

global _TIOS_SLOTS := ["script_altgr_enter", "script_altgr_backspace",
	"script_altgr_delete", "script_altgr_escape"]

_TIOS_Assignments(Value) {
	Assignments := Map()
	for Slot in _TIOS_SLOTS
		Assignments[Slot] := Value
	return Assignments
}

_TIOS_With(Body) {
	global ScriptShortcutAssignments, ScriptShortcutChordsOn, ScriptShortcutPausedChords, GestureActionParameters
	global SCRIPT_SHORTCUT_SLOTS
	Saved := IsSet(ScriptShortcutAssignments) ? ScriptShortcutAssignments : unset
	SavedOn := IsSet(ScriptShortcutChordsOn) ? ScriptShortcutChordsOn : unset
	SavedPaused := IsSet(ScriptShortcutPausedChords) ? ScriptShortcutPausedChords : unset
	SavedParameters := IsSet(GestureActionParameters) ? GestureActionParameters : unset
	SavedSlots := IsSet(SCRIPT_SHORTCUT_SLOTS) ? SCRIPT_SHORTCUT_SLOTS : unset
	try {
		SCRIPT_SHORTCUT_SLOTS := _TIOS_SLOTS
		ScriptShortcutAssignments := _TIOS_Assignments("none")
		ScriptShortcutChordsOn := true, ScriptShortcutPausedChords := 0
		GestureActionParameters := Map()
		Body.Call()
	} finally {
		ScriptShortcutAssignments := IsSet(Saved) ? Saved : unset
		ScriptShortcutChordsOn := IsSet(SavedOn) ? SavedOn : unset
		ScriptShortcutPausedChords := IsSet(SavedPaused) ? SavedPaused : unset
		GestureActionParameters := IsSet(SavedParameters) ? SavedParameters : unset
		SCRIPT_SHORTCUT_SLOTS := IsSet(SavedSlots) ? SavedSlots : unset
	}
}

_TIOS_Case(Name, Body) {
	Test("io script chords: " . Name, _TIOS_With.Bind(Body))
}





; ========================
; ========================
; ======= 2/ Scope =======
; ========================
; ========================

_TIOS_BadMode() {
	AssertThrows(() => ScriptShortcutScopeRows("reset"))
}
_TIOS_Case("an unknown scope mode is refused", _TIOS_BadMode)

_TIOS_ClearWritesNone() {
	Candidate := ScriptShortcutScopeCandidate(ScriptShortcutScopeRows("clear"))
	for Slot in _TIOS_SLOTS
		AssertEqual("none", Candidate["assignments"][Slot], Slot)
	AssertTrue(Candidate["on"], "clearing keeps the switch")
}
_TIOS_Case("clear leaves every slot without an action", _TIOS_ClearWritesNone)

_TIOS_Recommended() {
	global ScriptShortcutChordsOn, ScriptShortcutAssignments
	ScriptShortcutChordsOn := !ManifestRecommendedFor("shortcuts.script_control.chords_enabled")
	Candidate := ScriptShortcutScopeCandidate(ScriptShortcutScopeRows("recommended"))
	for Slot in _TIOS_SLOTS
		AssertEqual(ManifestRecommendedFor("shortcuts.script_control." . Slot), Candidate["assignments"][Slot], Slot)
	AssertEqual(ManifestRecommendedFor("shortcuts.script_control.chords_enabled") ? true : false, Candidate["on"])
	AssertEqual("none", ScriptShortcutAssignments["script_altgr_enter"], "the live map is not touched before the write")
}
_TIOS_Case("recommended restores the preset slots and switch", _TIOS_Recommended)

_TIOS_CandidateRefusals() {
	global GestureActionParameters
	Section := ConfigKey.SHORTCUTS_SCRIPT_CONTROL
	AssertThrows(() => ScriptShortcutScopeCandidate("rows"))
	AssertThrows(() => ScriptShortcutScopeCandidate([{ Section: "gestures", Key: "a", Value: 1 }]))
	AssertThrows(() => ScriptShortcutScopeCandidate([{ Section: Section, Key: "script_altgr_tab", Value: "none" }]))
	AssertThrows(() => ScriptShortcutScopeCandidate([{ Section: "action_parameters", Key: "a", Value: 1 }]))
	GestureActionParameters := Map("gone", 1, "stays", 2)
	Candidate := ScriptShortcutScopeCandidate([{ Section: "action_parameters", Key: "gone", Delete: 1 },
		{ Section: "action_parameters", Key: "absent", Delete: 1 }])
	AssertFalse(Candidate["parameters"].Has("gone"))
	AssertEqual(2, Candidate["parameters"]["stays"])
	AssertTrue(GestureActionParameters.Has("gone"), "the live parameters wait for the write")
	_ScriptShortcutScopeSwap(Candidate)
	AssertFalse(GestureActionParameters.Has("gone"))
}
_TIOS_Case("a scope row may only set a script slot or drop a parameter", _TIOS_CandidateRefusals)

_TIOS_AssignedCount() {
	global ScriptShortcutAssignments
	AssertEqual(0, ScriptShortcutAssignedCount())
	ScriptShortcutAssignments["script_altgr_enter"] := "script_reload"
	ScriptShortcutAssignments["script_altgr_escape"] := "no_such_action"
	ScriptShortcutAssignments.Delete("script_altgr_delete")
	AssertEqual(1, ScriptShortcutAssignedCount())
	ScriptShortcutAssignments["script_altgr_backspace"] := "script_quit"
	AssertEqual(2, ScriptShortcutAssignedCount())
}
_TIOS_Case("the title counts the slots that run an action", _TIOS_AssignedCount)





; =======================================
; =======================================
; ======= 3/ Chords of pause time =======
; =======================================
; =======================================

_TIOS_PausedText() {
	Assignments := _TIOS_Assignments("none")
	Assignments["script_altgr_enter"] := "script_reload"
	Text := ScriptShortcutPausedChordsText(Map("assignments", Assignments, "on", false))
	AssertEqual("chords_enabled=0`nscript_altgr_enter=script_reload`nscript_altgr_backspace=none`n"
		. "script_altgr_delete=none`nscript_altgr_escape=none`n", Text)
	Parsed := ScriptShortcutPausedChordsParse(Text)
	AssertFalse(Parsed["on"])
	AssertEqual("script_reload", Parsed["assignments"]["script_altgr_enter"])
	for Bad in [StrReplace(Text, "chords_enabled=0", "chords_enabled=2"),
			StrReplace(Text, "script_altgr_escape=none`n", ""), Text . "noequals`n", Text . "=x`n", 5]
		AssertThrows(ScriptShortcutPausedChordsParse.Bind(Bad))
}
_TIOS_Case("the pause-time chords file has one exact form", _TIOS_PausedText)

_TIOS_Persist() {
	global ScriptShortcutPausedChords
	Written := []
	Write := (Path, Text) => (Written.Push(Text), true)
	AssertFalse(ScriptShortcutPausedChordsPersist("p", Write, (*) => ""), "no chords to carry")
	ScriptShortcutPausedChords := Map("assignments", _TIOS_Assignments("none"), "on", true)
	AssertFalse(ScriptShortcutPausedChordsPersist("", Write, (*) => ""))
	AssertEqual(0, Written.Length)
	AssertTrue(ScriptShortcutPausedChordsPersist("p", Write, (*) => Written[Written.Length]))
	AssertFalse(ScriptShortcutPausedChordsPersist("p", Write, (*) => "different"), "a read-back that differs")
	AssertFalse(ScriptShortcutPausedChordsPersist("p", (*) => false, (*) => Written[1]))
	AssertFalse(ScriptShortcutPausedChordsPersist("p", Write, _TIOC_Raise.Bind("gone")))
}
_TIOS_Case("carrying the chords succeeds only when they read back", _TIOS_Persist)

_TIOS_LiveChords() {
	global ScriptShortcutPausedChords, ScriptShortcutChordsOn
	Paused := Map("assignments", _TIOS_Assignments("script_quit"), "on", false)
	ScriptShortcutPausedChords := Paused
	AssertTrue(ScriptShortcutLiveChords(true) == Paused)
	AssertTrue(ScriptShortcutLiveChords(false)["on"], "not paused: the configured chords")
	ScriptShortcutPausedChords := 0
	ScriptShortcutChordsOn := false
	AssertFalse(ScriptShortcutLiveChords(true)["on"])
	AssertFalse(ScriptShortcutChordsAreOn())
}
_TIOS_Case("pause-time chords answer only while paused", _TIOS_LiveChords)

_TIOS_EndForgetsPause() {
	global ScriptShortcutPausedChords
	Deleted := []
	ScriptShortcutPausedChords := Map()
	ScriptShortcutPausedChordsEnd("", (*) => true, (Path) => Deleted.Push(Path))
	AssertEqual(0, ScriptShortcutPausedChords)
	ScriptShortcutPausedChordsEnd("f", (*) => false, (Path) => (Deleted.Push(Path), true))
	AssertEqual(0, Deleted.Length, "an absent file is not deleted")
	ScriptShortcutPausedChordsEnd("f", (*) => true, (Path) => (Deleted.Push(Path), true))
	AssertEqual(1, Deleted.Length)
}
_TIOS_Case("resuming drops the carried chords and their file", _TIOS_EndForgetsPause)





; =================================
; =================================
; ======= 4/ Keyboard slots =======
; =================================
; =================================

_TIOS_KeyboardRows() {
	Updates := []
	CollectKeyboardShortcutUpdates(Updates,
		Map("primary_a", "none", "primary_b", "none", "primary_c", "none", "primary_d", "script_quit"),
		Map("primary_b", "none"), Map("primary_c", "script_reload"))
	Written := Map()
	for Row in Updates {
		AssertEqual(ConfigKey.SHORTCUTS_KEYBOARD, Row.Section)
		Written[Row.Key] := Row.Value
	}
	AssertEqual(3, Written.Count, "an untouched empty slot is not written")
	AssertEqual("none", Written["primary_b"], "an explicit none stays")
	AssertEqual("none", Written["primary_c"], "clearing a preset is written")
	AssertEqual("script_quit", Written["primary_d"])
}
Test("io keyboard slots: only choices are written", _TIOS_KeyboardRows)

_TIOS_Catalogued() {
	AssertEqual("SC03A", KeyboardSlotPhysicalScan("meta_sc03a"))
	AssertEqual("SC03A", KeyboardSlotPhysicalScan("META_SC03A"))
	for Bad in ["meta_sc03", "meta_sc03a0", "xmeta_sc03a", "primary_sc03a", "meta_scfff", 5]
		AssertEqual("", KeyboardSlotPhysicalScan(Bad), "no physical slot: " . Bad)
	AssertTrue(KeyboardSlotIsCatalogued("meta_sc03a"))
	AssertTrue(KeyboardSlotIsCatalogued("meta_a"))
	for Bad in ["", "primary_f1", "META_A", "no_such_slot", 5]
		AssertFalse(KeyboardSlotIsCatalogued(Bad), "not bound by this build: " . Bad)
}
Test("io keyboard slots: a slot is bound only when this build knows it", _TIOS_Catalogued)

_TIOS_CatalogueIds() {
	Ids := Map()
	Ids.CaseSense := "On"
	for Id in KeyboardSlotCatalogueIds()
		Ids[Id] := true
	for Id in ["meta_a", "meta_SC03A", "meta_sc03a"]
		AssertTrue(Ids.Has(Id), Id)
	AssertFalse(Ids.Has("primary_f1"))
}
Test("io keyboard slots: the inventory lists both spellings of a physical slot", _TIOS_CatalogueIds)





; ====================================================
; ====================================================
; ======= 4/ The cases the three systems share =======
; ====================================================
; ====================================================

; The slot that toggles the pause now, "" when none does.
_TIOS_PauseSlot(Suspended) {
	Live := ScriptShortcutLiveChords(Suspended)
	for Slot in _TIOS_SLOTS
		if Live["on"] && (Live["assignments"][Slot] == "script_pause_toggle")
			return Slot
	return ""
}

; Changes the configuration as the menu does: a new map, saved at once.
_TIOS_Change(Changes) {
	global ScriptShortcutAssignments, ScriptShortcutChordsOn
	Assignments := ScriptShortcutAssignments.Clone()
	for Key, Value in Changes {
		if (Key == "chords_enabled")
			ScriptShortcutChordsOn := Value ? true : false
		else
			Assignments[Key] := Value
	}
	ScriptShortcutAssignments := Assignments
}

; One driver after another over one configuration and one disk (paused_chord_vectors.json).
_TIOS_SharedCase(Configured, Vector) {
	global ScriptShortcutPausedChords, _ScriptShortcutPausedChordsFromReload
	Disk := Map(), FromReload := false
	Exists := (Path) => Disk.Has(Path)
	Read := (Path) => Disk[Path]
	Write := (Path, Text) => (Disk[Path] := Text, true)
	Delete := (Path) => (Disk.Delete(Path), true)
	_TIOS_Change(Configured)
	for Index, Step in Vector["drivers"] {
		Label := Vector["name"] . ", driver " . Index
		ScriptShortcutPausedChords := 0
		AssertFalse(FromReload && Step.Has("before"), Label . ": ``before`` is an awake driver's")
		if Step.Has("before")
			_TIOS_Change(Step["before"])
		; The boot's marker restore sets this before it replays the pause.
		_ScriptShortcutPausedChordsFromReload := FromReload
		ScriptShortcutPausedChordsBegin("chords", Exists, Read, Delete)
		if Step.Has("during")
			_TIOS_Change(Step["during"])
		AssertEqual(Step["resumes"], _TIOS_PauseSlot(true), Label)
		End := Step.Has("end") ? Step["end"] : ""
		FromReload := End == "reload"
		if FromReload || (End == "refused_reload")
			AssertTrue(ScriptShortcutPausedChordsPersist("chords", Write, Read), Label)
		if !Step.Has("then")
			continue
		ScriptShortcutPausedChordsEnd("chords", Exists, Delete)
		Then_ := Step["then"]
		AssertEqual(Then_ is String ? Then_ : "", _TIOS_PauseSlot(false), Label . ", resumed")
		AssertEqual(0, Disk.Count, Label . ": no chords are left for a later pause")
	}
}

_TIOS_SharedText(Corpus) {
	_TIOS_Change(Corpus["configured"])
	AssertEqual(Corpus["carried_text"], ScriptShortcutPausedChordsText(ScriptShortcutLiveChords(false)))
}

_TIOS_RegisterShared() {
	Corpus := JsonParse(FileRead(_SharedDir . "\tests\corpus\control\paused_chord_vectors.json", "UTF-8"))
	_TIOS_Case("the chords travel as the text the three systems write", _TIOS_SharedText.Bind(Corpus))
	for Vector in Corpus["cases"]
		_TIOS_Case(Vector["name"], _TIOS_SharedCase.Bind(Corpus["configured"], Vector))
}
_TIOS_RegisterShared()
