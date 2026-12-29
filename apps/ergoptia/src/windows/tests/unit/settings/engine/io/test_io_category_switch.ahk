; tests/unit/settings/engine/io/test_io_category_switch.ahk

; ==============================================================================
; MODULE: One category switched as a whole
; DESCRIPTION:
; What a category switch hands to the running features, who then follows it
; live, when only a reload can, and what the log and the menu say of it.
; ==============================================================================

#Requires AutoHotkey v2.0





; =============================
; =============================
; ======= 1/ Gate names =======
; =============================
; =============================

_TICS_GateNames() {
	global CategoryEnabled
	AssertEqual("", _CategoryEnabledKey(""), "an unnamed category is stored under no name")
	AssertEqual(1, _ConfigCandidateCategoryEnabled(Map("Hotstrings", 1), "Personal"),
		"a category the Hotstrings master governs follows it")
	AssertEqual(0, _ConfigCandidateCategoryEnabled(Map("Hotstrings", 0, "Personal", 1), "Personal"))
	AssertEqual(ManifestDefaultFor("category_enabled.layout"), _ConfigCandidateCategoryEnabled(Map(), "Layout"),
		"a category nobody chose keeps the manifest's default")
	Saved := CategoryEnabled
	CategoryEnabled := Map("Shortcuts", false)
	try AssertEqual(0, IsCategoryAllEnabled(["Shortcuts"]), "one closed category is not all enabled")
	finally CategoryEnabled := Saved
}
Test("io category switch: every gate has one stored name and one default", _TICS_GateNames)





; ===========================
; ===========================
; ======= 2/ The plan =======
; ===========================
; ===========================

_TICS_Plan(Category, On) => _ConfigBuildCategoryIntentPlan(Category, On)

; Switches Category and publishes, as a commit does once the file is written.
_TICS_Publish(Category, On) {
	Plan := _TICS_Plan(Category, On)
	AssertEqual(1, Plan.updates.Length)
	Plan.publish.Call()
	return Plan.updates[1]
}

_TICS_PublishedRoots() {
	global Features, CategoryEnabled, TapHold
	CategoryEnabled["KeyCombinations"] := false
	AssertEqual("layout", _TICS_Publish("Layout", true).Key)
	AssertEqual(1, Features["layout"]["number_row_reorder_edges"], "the retained choice runs again")
	_TICS_Publish("Layout", false)
	AssertEqual(0, Features["layout"]["number_row_reorder_edges"], "a closed category runs nothing")
	AssertEqual("shortcuts", _TICS_Publish("Shortcuts", true).Key)
	Marker := Features["shortcuts"]
	AssertEqual("key_combinations", _TICS_Publish("KeyCombinations", true).Key)
	AssertFalse(Features["shortcuts"] == Marker, "the combinations live among the shortcuts")
	AssertEqual("https://old.test", Features["shortcuts"]["chatgpt_url"])
	AssertEqual("hotstrings", _TICS_Publish("Hotstrings", true).Key)
	AssertEqual(0, Features["hotstrings"]["rolls"]["hc"]["enabled"], "its own gate still closes one category")
	AssertEqual("rolls", _TICS_Publish("Rolls", true).Key)
	AssertEqual(1, Features["hotstrings"]["rolls"]["hc"]["enabled"])
	AssertEqual("tap_holds", _TICS_Publish("TapHolds", true).Key)
	AssertEqual("enter", TapHold["keys"]["caps_lock"]["tap_action"])
	_TICS_Publish("TapHolds", false)
	AssertEqual(0, TapHold["keys"].Count)
}
Test("io category switch: the running features follow the gate just published",
	_A1_WithDesiredFixture.Bind(_TICS_PublishedRoots))

_TICS_UnknownCategories() {
	global Features, CategoryEnabled
	_RCA_Refuses(() => _TICS_Plan("Bogus", 1), "Unknown category gate: Bogus")
	CategoryEnabled["Bogus"] := false, CategoryEnabled["KeyCombinations"] := false
	_RCA_Refuses(() => _TICS_Plan("Bogus", 1), "Unknown hotstring category state: Bogus")
	State := MasterGateState()
	State["features"] := Map()
	Features := Map()
	_RCA_Refuses(() => _TICS_Plan("Bogus", 1), "Unknown hotstring category state: Bogus")
	for Category in ["Layout", "KeyCombinations"]
		AssertEqual(1, _TICS_Plan(Category, 1).updates.Length, "a gate is saved before its features are known: " . Category)
}
Test("io category switch: a category nobody declared is refused by name",
	_A1_WithDesiredFixture.Bind(_TICS_UnknownCategories))





; ==============================
; ==============================
; ======= 3/ Live or not =======
; ==============================
; ==============================

; Switches Category with a writer that accepts. Answers [answer, log, reloads,
; tray rebuilds]; the tray refuses its rebuild when Refuse is true.
_TICS_Switch(Category, On := true, Refuse := false, Emulation := 0) {
	Told := { answer: "", rebuilds: 0 }
	Rebuild := () => (Told.rebuilds += 1, Refuse ? 0 : 1)
	Before := _MLA_ReloadCount()
	Log := _TIFW_Logged(() => Told.answer := ToggleCategoryAllFeatures(Category, On, (*) => 1, (*) => 0, 0,
		Rebuild, Emulation))
	return [Told.answer, Log, _MLA_ReloadCount() - Before, Told.rebuilds]
}

_TICS_AssertLive(Category, Emulation := 0) {
	for On in [true, false] {
		Told := _TICS_Switch(Category, On, true, Emulation)
		AssertEqual(1, Told[1], Category)
		AssertEqual(0, Told[3], Category . " needs no reload")
		AssertEqual(1, Told[4], Category . " rebuilds the tray")
		AssertContains(Told[2], "[Menu] Category " . Category . " switched " . (On ? "on" : "off")
			. " live, without a reload.")
		AssertContains(Told[2], (Category == "TapHolds" ? "[TapHoldMenu]" : "[Menu]")
			. " The setting changed live, but the tray rebuild was refused")
	}
	return Told[2]
}
_TICS_AssertReload(Told, Sentence) {
	AssertEqual(1, Told[1], "the reload was accepted")
	AssertEqual(1, Told[3], "reloads")
	AssertEqual(0, Told[4], "tray rebuilds")
	AssertContains(Told[2], Sentence)
}
_TICS_Yes(*) => { answer: 1 }

_TICS_LiveCategories() {
	global CategoryEnabled
	CategoryEnabled["KeyCombinations"] := false
	_TICS_AssertLive("KeyCombinations")
	_TICS_AssertLive("Layout", () => true)
	Log := _TICA_Watch(KeyboardShortcutsFollowBroker, _TICS_Yes, () => _TICS_AssertLive("TapHolds"))
	AssertContains(Log, "Tap-hold change 'category_switch' on key '' applied live, without a reload")
	_TICA_Watch(KeyboardShortcutsFollowCategory, _TICS_Yes, () =>
		_TICA_Watch(ShortcutSequencesFollowCategory, _TICS_Yes, () => _TICS_AssertLive("Shortcuts")))
}
Test("io category switch: a category its owner follows live never reloads",
	_A1_WithDesiredFixture.Bind(_TICS_LiveCategories))

_TICS_ReloadedCategories() {
	global Features, CategoryEnabled
	_TICS_AssertReload(_TICS_Switch("Layout", true, false, () => false),
		"Category Layout switched on, but the Ergopti emulation could not follow live: reloading.")
	CategoryEnabled["Orphan"] := false
	MasterGateState()["features"]["hotstrings"]["orphan"] := Map("one", Map("enabled", true))
	_TICS_AssertReload(_TICS_Switch("Orphan"), "Category Orphan switched on has no live owner: reloading.")
	_TICS_AssertReload(_TICS_Switch("Orphan", false), "Category Orphan switched off has no live owner: reloading.")
}
Test("io category switch: a category without a live owner reloads",
	_A1_WithDesiredFixture.Bind(_TICS_ReloadedCategories))

_TICS_LiveHotstrings() {
	Rebuilt := []
	Told := _TICA_Watch(RebuildHotstringsLive, (*) => (Rebuilt.Push(1), { answer: 1 }), () => _TICS_Switch("Rolls"))
	AssertEqual(1, Told[1])
	AssertEqual(1, Rebuilt.Length)
	AssertEqual(0, Told[3])
	AssertContains(Told[2], "Applying live category toggle for Rolls…")
	AssertContains(Told[2], "Live category toggle applied for Rolls.")
}
Test("io category switch: a hotstring category rebuilds the registry in place",
	_A1_WithDesiredFixture.Bind(_TICS_LiveHotstrings))

; Only the driver's own true opens a category, and a hotkey's Critical thread
; is released for the whole switch.
_TICS_ValueAndThread() {
	global CategoryEnabled
	Seen := []
	Apply := (*) => (Seen.Push(A_IsCritical), "applied")
	AssertEqual("applied", ToggleCategoryAllFeatures("Layout", true, (*) => 1, (*) => 0, Apply))
	AssertEqual(1, CategoryEnabled["Layout"])
	AssertEqual("applied", _TICA_Critical(() => ToggleCategoryAllFeatures("Layout", 2, (*) => 1, (*) => 0, Apply)))
	AssertEqual(0, CategoryEnabled["Layout"], "a value that is not true closes the category")
	AssertEqual(0, Seen[2], "the switch never freezes the input")
}
Test("io category switch: only true opens a category",
	_A1_WithDesiredFixture.Bind(_TICS_ValueAndThread))
