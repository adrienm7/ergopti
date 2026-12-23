; tests/unit/shortcuts/engine/sequences/test_sequences_listing.ahk

; ==============================================================================
; MODULE: Shortcut Sequence Listing (Windows)
; DESCRIPTION:
; Replays the shared listing corpus through the AutoHotkey port, and holds the
; runtime to the Shortcuts category: switched off, no sequence is bound and each
; stays listed, disabled.
; ==============================================================================

#Requires AutoHotkey v2.0

; One row of the corpus with every absent field written out, as canonical text.
_SEQL_Expected(Row, Running) {
	Steps := []
	for Step in Row["steps"]
		Steps.Push(Map("step", Step["step"], "modifiers", Step["modifiers"].Get("windows", []),
			"key", Step.Get("key", ""), "physical", Step.Get("physical", false)))
	Refused := Row.Get("refused", Row.Get("refused_on", Map()).Get("windows", false))
	return _SEQC_Canon(Map("id", Row["id"], "kind", Row.Get("kind", ""), "count", Row.Get("count", 0), "steps", Steps,
		"action", Row["action"], "scope", Row.Get("scope", "all"), "apps", Row.Get("apps", []), "refused", Refused,
		"other", Row.Get("other", ""), "enabled", Running && Refused == false))
}

_SEQL_Corpus() {
	Corpus := JsonParse(FileRead(_SharedDir . "\tests\corpus\shortcuts\sequence_listing_vectors.json", "UTF-8"))
	AssertTrue(Corpus["cases"].Length >= 5, "the corpus keeps its inventory")
	for Vector in Corpus["cases"] {
		Bindings := []
		for Given in Vector["bindings"] {
			Binding := Map("trigger", Given[1], "action", Given[2])
			if Given.Length > 2
				Binding["scope"] := Given[3], Binding["apps"] := Given[4]
			Bindings.Push(Binding)
		}
		Rows := ShortcutSequenceListing(Map("bindings", Bindings, "leader", Vector["leader"], "slots", Vector["slots"],
			"driver", "windows"), Vector["running"])
		AssertEqual(Vector["rows"].Length, Rows.Length, Vector["id"])
		for Index, Row in Vector["rows"]
			AssertEqual(_SEQL_Expected(Row, Vector["running"]), _SEQC_Canon(Rows[Index]), Vector["id"] . " row " . Index)
	}
}
Test("shortcut sequences: the shared listing corpus reads the same on Windows (sequence-listing)", _SEQL_Corpus)

; Starts the runtime with the shipped release alone and the category set.
_SEQL_FollowsCategory() {
	global SHORTCUT_SEQUENCES_RUNTIME, CategoryEnabled
	Saved := SHORTCUT_SEQUENCES_RUNTIME, SavedCategories := CategoryEnabled
	PRESSED_PARTNER := (*) => false
	try {
		for On in [false, true] {
			SHORTCUT_SEQUENCES_RUNTIME := ""
			CategoryEnabled := SavedCategories.Clone()
			CategoryEnabled["Shortcuts"] := On
			ShortcutSequencesStart(Map())
			Runtime := SHORTCUT_SEQUENCES_RUNTIME
			Label := On ? "on" : "off"
			AssertEqual(On ? 1 : 0, Runtime["engine"].ReleasePairs().Length, "the pair is bound only while on: " . Label)
			AssertEqual(On, IsObject(Runtime["watcher"]), "the keys are watched only while on: " . Label)
			AssertEqual(On, ShortcutSequencesUnderPartner("left_ctrl", PRESSED_PARTNER), "the tap-holds keep their tap: " . Label)
			Rows := ShortcutSequencesList()
			AssertEqual(1, Rows.Length, "the shipped shortcut stays listed: " . Label)
			AssertEqual(On, Rows[1]["enabled"], Label)
			ShortcutSequencesStop()
		}
	} finally {
		ShortcutSequencesStop()
		SHORTCUT_SEQUENCES_RUNTIME := Saved
		CategoryEnabled := SavedCategories
	}
}
Test("shortcut sequences: the Shortcuts switch stops them (sequences-category-switch)", _SEQL_FollowsCategory)
