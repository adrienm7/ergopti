; tests/unit/settings/engine/preferences/test_personal_seeds.ahk

; ==============================================================================
; MODULE: Personal Seed Tests
; DESCRIPTION:
; What a personal shortcut or hotstring section found on disk adds to the
; settings: a neutral switch where the user made no choice, never a change of a
; choice already made; and the words of each refusal of a damaged inventory.
; ==============================================================================

#Requires AutoHotkey v2.0





; ============================
; ============================
; ======= 1/ Shortcuts =======
; ============================
; ============================

; Runs Body(State) with the gates ready and nothing retained for shortcuts.
_PSD_Gated(Body) {
	global CategoryEnabled
	State := MasterGateState(), Kept := State["features"]
	Saved := IsSet(CategoryEnabled) ? CategoryEnabled : unset
	try {
		State["initialized"] := true, State["features"] := Map("shortcuts", Map())
		CategoryEnabled := Map("Shortcuts", true)
		Body.Call(State)
	} finally {
		State["features"] := Kept
		CategoryEnabled := IsSet(Saved) ? Saved : unset
	}
}

_PSD_FirstRegistration(State) {
	global Features
	Neutral := ManifestDefaultFor("shortcuts.personal.alpha")
	RegisterPersonalFeature("alpha")
	AssertEqual(Neutral, State["features"]["shortcuts"]["personal"]["alpha"], "a neutral choice is retained")
	AssertEqual(Neutral, Features["shortcuts"]["personal"]["alpha"])
	AssertEqual(1, State["features"]["shortcuts"].Count)
	RegisterPersonalFeature("beta")
	AssertEqual(2, State["features"]["shortcuts"]["personal"].Count, "the first one stays")
}
Test("personal seeds: a new shortcut starts neutral in the retained choices",
	_PIA_Isolated.Bind(_PSD_Gated.Bind(_PSD_FirstRegistration)))

_PSD_RetainedChoice(State) {
	global Features, CategoryEnabled
	Retained := Map("alpha", true, "beta", true)
	State["features"]["shortcuts"]["personal"] := Retained
	RegisterPersonalFeature("alpha")
	AssertEqual(1, Retained["alpha"], "the choice of the user is kept")
	AssertEqual(1, Features["shortcuts"]["personal"]["alpha"], "and it runs")
	CategoryEnabled["Shortcuts"] := false
	RegisterPersonalFeature("beta")
	AssertEqual(1, Retained["beta"], "a closed gate changes no choice")
	AssertEqual(0, Features["shortcuts"]["personal"]["beta"], "but nothing runs behind it")
}
Test("personal seeds: a registration keeps the choice already made",
	_PIA_Isolated.Bind(_PSD_Gated.Bind(_PSD_RetainedChoice)))

_PSD_ListedOnce() {
	global _PersonalShortcutsRegistry
	_PersonalShortcutsRegistry := Map("__Order", ["first", "alpha", "last"])
	RegisterPersonalFeature("alpha", , "words")
	AssertEqual(3, _PersonalShortcutsRegistry["__Order"].Length, "a listed name is not listed twice")
	AssertEqual("words", _PersonalShortcutsRegistry["alpha"])
}
Test("personal seeds: a name the menu already lists is listed once", _PIA_Isolated.Bind(_PSD_ListedOnce))





; =============================
; =============================
; ======= 2/ Hotstrings =======
; =============================
; =============================

_PSD_Sections(Names*) {
	Personal := Map()
	for Name in Names
		Personal[Name] := Map("enabled", true)
	return Map("hotstrings", Map("personal", Personal))
}

_PSD_Section(State) {
	global Features
	Path := "hotstrings.personal.sales."
	Features := _PSD_Sections("mine"), State["features"] := _PSD_Sections("mine")
	EnsurePersonalHotstringFeature("Sales")
	EnsurePersonalHotstringFeature("Mine")
	for Tree in [Features, State["features"]] {
		Personal := Tree["hotstrings"]["personal"]
		AssertEqual(2, Personal.Count)
		AssertEqual(1, Personal["mine"]["enabled"], "the other sections keep their choices")
		AssertEqual(ManifestDefaultFor(Path . "enabled"), Personal["sales"]["enabled"])
		AssertEqual(ManifestDefaultFor(Path . "time_activation_seconds"),
			Personal["sales"]["time_activation_seconds"])
	}
}
Test("personal seeds: a new hotstring section leaves the others alone",
	_PIA_Isolated.Bind(_PSD_Gated.Bind(_PSD_Section)))

_PSD_SectionBeforeGates() {
	global Features
	State := MasterGateState(), Kept := State["features"]
	try {
		Features := Map("hotstrings", Map()), State["features"] := _PSD_Sections("mine")
		EnsurePersonalHotstringFeature("sales")
		AssertTrue(Features["hotstrings"]["personal"].Has("sales"))
		AssertEqual(1, State["features"]["hotstrings"]["personal"].Count,
			"nothing is retained before the gates are ready")
	} finally State["features"] := Kept
}
Test("personal seeds: a section found before the gates are ready is retained later",
	_PIA_Isolated.Bind(_PSD_SectionBeforeGates))

_PSD_NoHotstrings() {
	global Features
	Features := Map("layout", 1)
	EnsurePersonalHotstringFeature("sales")
	AssertEqual(1, Features.Count, "a tree without hotstrings gains none")
	AssertContains(_SCR_Message(EnsurePersonalHotstringFeature.Bind({})), "TypeError: ",
		"a section is named by text")
	Features := unset
	AssertEqual("", _SCR_Message(EnsurePersonalHotstringFeature.Bind("sales")),
		"nor does a driver whose settings are not loaded")
	AssertFalse(IsSet(Features))
}
Test("personal seeds: without hotstring settings nothing is added", _PIA_Isolated.Bind(_PSD_NoHotstrings))





; ============================
; ============================
; ======= 3/ Inventory =======
; ============================
; ============================

_PSD_StartsOpen() {
	AssertEqual(0, _PersonalShortcutsInventoryState()["sealed"],
		"saved switches are not judged before the shortcuts are registered")
}
Test("personal seeds: the inventory starts open", _PSD_StartsOpen)

_PSD_Refused(Fn, Message) {
	AssertEqual(Message, _SCR_Message(Fn))
}
_PSD_InventoryWords() {
	global _PersonalShortcutsRegistry
	_PersonalShortcutsInventoryState()["sealed"] := true
	_PersonalShortcutsRegistry := 0
	for Reader in [PersonalShortcutSavedNameKind.Bind("a"), PersonalShortcutScopePaths]
		_PSD_Refused(Reader, "Error: Personal shortcut inventory is unavailable.")
	_PersonalShortcutsRegistry := Map()
	_PSD_Refused(PersonalShortcutScopePaths, "TypeError: Personal shortcut order is unavailable.")
	_PersonalShortcutsRegistry := Map("__Order", [5])
	_PSD_Refused(PersonalShortcutScopePaths, "TypeError: Personal shortcut inventory must contain dense names.")
	_PersonalShortcutsRegistry := Map("__Order", ["ghost"])
	_PSD_Refused(PersonalShortcutScopePaths,
		"ValueError: Personal shortcut inventory contains an unregistered name.")
}
Test("personal seeds: a damaged inventory says what is wrong", _PIA_Isolated.Bind(_PSD_InventoryWords))
