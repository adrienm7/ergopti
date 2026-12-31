; tests/unit/settings/engine/preferences/test_personal_inventory.ahk

; ==============================================================================
; MODULE: Personal Shortcut Inventory Answers
; DESCRIPTION:
; What registering a personal shortcut records, when a saved name counts as
; unused, and how a damaged inventory is refused.
; ==============================================================================

#Requires AutoHotkey v2.0





; ==========================
; ==========================
; ======= 1/ Fixture =======
; ==========================
; ==========================

; Runs a body with an empty inventory, an unsealed state and no master gates.
_PIA_Isolated(Body) {
	global _PersonalShortcutsRegistry, Features
	HadRegistry := IsSet(_PersonalShortcutsRegistry)
	SavedRegistry := HadRegistry ? _PersonalShortcutsRegistry : 0
	HadFeatures := IsSet(Features)
	SavedFeatures := HadFeatures ? Features : 0
	Seal := _PersonalShortcutsInventoryState()
	SavedSeal := Seal["sealed"]
	Gates := MasterGateState()
	SavedInitialized := Gates["initialized"]
	Gates["initialized"] := false
	Seal["sealed"] := false
	_PersonalShortcutsRegistry := Map("__Order", [])
	Features := Map("shortcuts", Map())
	try Body.Call()
	finally {
		Gates["initialized"] := SavedInitialized
		Seal["sealed"] := SavedSeal
		if HadRegistry
			_PersonalShortcutsRegistry := SavedRegistry
		if HadFeatures
			Features := SavedFeatures
	}
}

_PIA_Refusal(Fn) {
	try Fn.Call()
	catch as Err
		return Type(Err)
	return ""
}





; ==========================
; ==========================
; ======= 2/ Answers =======
; ==========================
; ==========================

_PIA_Registration() {
	global _PersonalShortcutsRegistry, Features
	RegisterPersonalFeature("Alpha", true, "first")
	RegisterPersonalFeature("beta")
	RegisterPersonalFeature("ALPHA", false, "second")
	AssertEqual("first", _PersonalShortcutsRegistry["alpha"], "the first description stays")
	AssertEqual("", _PersonalShortcutsRegistry["beta"])
	AssertEqual(2, _PersonalShortcutsRegistry["__Order"].Length)
	Paths := PersonalShortcutScopePaths()
	AssertEqual(2, Paths.Length)
	AssertEqual("shortcuts.personal.alpha", Paths[1])
	AssertEqual("shortcuts.personal.beta", Paths[2])
	Personal := Features["shortcuts"]["personal"]
	AssertEqual(ManifestDefaultFor("shortcuts.personal.alpha"), Personal["alpha"],
		"the retained default argument does not enable anything")
	AssertFalse(PersonalFeatureEnabled("Alpha"))
	Personal["alpha"] := 1
	RegisterPersonalFeature("alpha")
	AssertTrue(PersonalFeatureEnabled("ALPHA"), "a saved choice survives a second call")
	AssertFalse(PersonalFeatureEnabled("unknown"))
	Features := Map()
	AssertFalse(PersonalFeatureEnabled("alpha"))
	RegisterPersonalFeature("gamma")
	AssertEqual(0, Features.Count, "no shortcut tree, nothing seeded")
}
Test("personal inventory: registration keeps order, description and choice (personal-register)",
	_PIA_Isolated.Bind(_PIA_Registration))

_PIA_Sealing() {
	global Features
	RegisterPersonalFeature("kept")
	AssertEqual("", PersonalShortcutSavedNameKind("stale"), "registration is still pending")
	PersonalShortcutsInventorySeal(Map("shortcuts", Map("personal", Map("stale", 1))))
	AssertEqual("leaf", PersonalShortcutSavedNameKind("stale"))
	AssertEqual("", PersonalShortcutSavedNameKind("KEPT"))
	AssertEqual("Error", _PIA_Refusal(PersonalShortcutsInventorySeal.Bind(Map())),
		"the inventory seals once")
}
Test("personal inventory: a saved name is unused only once sealed (personal-seal)",
	_PIA_Isolated.Bind(_PIA_Sealing))

_PIA_SealShapes() {
	State := _PersonalShortcutsInventoryState()
	for Tree in ["x", Map(), Map("shortcuts", Map())] {
		State["sealed"] := false
		AssertEqual("", _PIA_Refusal(PersonalShortcutsInventorySeal.Bind(Tree)))
		AssertEqual(1, State["sealed"])
	}
}
Test("personal inventory: sealing tolerates a tree without personal switches (personal-seal-empty)",
	_PIA_Isolated.Bind(_PIA_SealShapes))

_PIA_Damaged() {
	global _PersonalShortcutsRegistry
	_PersonalShortcutsInventoryState()["sealed"] := true
	_PersonalShortcutsRegistry := 0
	AssertEqual("Error", _PIA_Refusal(PersonalShortcutSavedNameKind.Bind("a")))
	AssertEqual("Error", _PIA_Refusal(PersonalShortcutScopePaths))
	_PersonalShortcutsRegistry := Map()
	AssertEqual("TypeError", _PIA_Refusal(PersonalShortcutScopePaths))
	for Order in [[5], [unset]] {
		_PersonalShortcutsRegistry := Map("__Order", Order)
		AssertEqual("TypeError", _PIA_Refusal(PersonalShortcutScopePaths))
	}
	for Order in [[""], ["ghost"]] {
		_PersonalShortcutsRegistry := Map("__Order", Order, "", "")
		AssertEqual("ValueError", _PIA_Refusal(PersonalShortcutScopePaths))
	}
	_PersonalShortcutsRegistry := Map("__Order", [])
	AssertEqual(0, PersonalShortcutScopePaths().Length)
}
Test("personal inventory: a damaged inventory is refused (personal-damaged)",
	_PIA_Isolated.Bind(_PIA_Damaged))

_PIA_SealReport() {
	Lines := []
	LoggerSetTestSink((Line) => Lines.Push(Line))
	try {
		RegisterPersonalFeature("kept")
		PersonalShortcutsInventorySeal(Map("shortcuts", Map("personal", Map("kept", 1))))
		for Line in Lines
			Assert(!InStr(Line, "saved personal shortcut switch"), "nothing is unused: " . Line)
		_PersonalShortcutsInventoryState()["sealed"] := false
		PersonalShortcutsInventorySeal(Map("shortcuts", Map("personal", Map("kept", 1, "stale", 1))))
	} finally LoggerClearTestSink()
	Reported := ""
	for Line in Lines
		if InStr(Line, "saved personal shortcut switch")
			Reported .= Line
	AssertContains(Reported, "Ignored 1 saved", "only the unregistered switch is counted")
	AssertContains(Reported, "(stale)")
}
Test("personal inventory: only unregistered saved switches are reported (personal-seal-report)",
	_PIA_Isolated.Bind(_PIA_SealReport))

_PIA_SealWording() {
	Lines := []
	_LoggerFlushRepeats(true)
	LoggerSetTestSink((Line) => Lines.Push(Line))
	try
		PersonalShortcutsInventorySeal(Map("shortcuts", Map("personal", Map("one", 1, "two", 1))))
	finally LoggerClearTestSink()
	Reported := ""
	for Line in Lines
		if InStr(Line, "saved personal shortcut switch")
			Reported .= Line
	AssertContains(Reported, "(one, two)", "the unused names are listed one by one")
	Message := ""
	try PersonalShortcutsInventorySeal(Map())
	catch Error as Err
		Message := Err.Message
	AssertContains(Message, "already sealed", "a second seal says why it is refused")
}
Test("personal inventory: the unused names and a second seal are worded (personal-seal-words)",
	_PIA_Isolated.Bind(_PIA_SealWording))

; A user's own switch met first by the inventory, then by the running driver.
_PIA_DesiredSeeds() {
	global _PersonalShortcutsRegistry, Features
	Gates := MasterGateState(), SavedFeatures := Gates["features"]
	try {
		_PersonalShortcutsRegistry := Map("__Order", ["listed"])
		RegisterPersonalFeature("Listed", false, "known")
		AssertEqual(1, _PersonalShortcutsRegistry["__Order"].Length, "a listed shortcut has one row")
		AssertEqual("known", _PersonalShortcutsRegistry["listed"])

		EnsurePersonalHotstringFeature("mine")
		AssertFalse(Features.Has("hotstrings"), "without hotstrings there is nothing to switch")

		Features := Map("shortcuts", Map(), "hotstrings", Map())
		Gates["features"] := Map("shortcuts", Map(), "hotstrings", Map()), Gates["initialized"] := true
		RegisterPersonalFeature("late")
		AssertExact(ManifestDefaultFor("shortcuts.personal.late"), Gates["features"]["shortcuts"]["personal"]["late"],
			"what the user wants is known even for the first shortcut of all")
		EnsurePersonalHotstringFeature("Mine")
		AssertTrue(Features["hotstrings"]["personal"].Has("mine"), "the section can be switched")
		AssertTrue(Gates["features"]["hotstrings"]["personal"].Has("mine"), "and its wish outlives a category switched off")
	} finally Gates["features"] := SavedFeatures
}
Test("personal inventory: a first personal switch reaches the wishes of the user (personal-desired)",
	_PIA_Isolated.Bind(_PIA_DesiredSeeds))
