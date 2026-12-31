; tests/unit/settings/engine/preferences/test_feature_locator_writes.ahk

; ==============================================================================
; MODULE: Feature Locator and Writer Answers
; DESCRIPTION:
; Where each feature path is stored, what a write records on disk and keeps in
; memory, and what the menu reads back.
; ==============================================================================

#Requires AutoHotkey v2.0





; ==========================
; ==========================
; ======= 1/ Locator =======
; ==========================
; ==========================

_FLW_Tree() {
	return Map(
		"layout", Map("plain", false),
		"shortcuts", Map("gpt", Map("enabled", false, "link", "a")),
		"hotstrings", Map("dynamic", Map("enabled", true,
			"date", Map("enabled", false)), "count", 3))
}

_FLW_Located(Loc, Section, Key, Alpha, Node) {
	AssertEqual(Section, Loc["section"])
	AssertEqual(Key, Loc["key"])
	AssertEqual(Alpha, Loc["is_alpha"])
	AssertTrue(Loc["v2_node"] == Node, "the node that holds " . Section . "." . Key)
}

_FLW_Resolution() {
	Tree := _FLW_Tree()
	Gpt := Tree["shortcuts"]["gpt"], Dynamic := Tree["hotstrings"]["dynamic"]
	_FLW_Located(FeatureLocateV2(Tree, "layout.plain"), "layout", "plain", 0, Tree["layout"])
	_FLW_Located(FeatureLocateV2(Tree, "shortcuts.gpt"), "shortcuts.gpt", "enabled", 1, Gpt)
	_FLW_Located(FeatureLocateV2(Tree, "shortcuts.gpt.link"), "shortcuts.gpt", "link", 1, Gpt)
	_FLW_Located(FeatureLocateV2(Tree, "shortcuts.gpt", "letter"),
		"shortcuts.gpt", "letter", 1, Gpt)
	_FLW_Located(FeatureLocateV2(Tree, "shortcuts.gpt.link", "letter"),
		"shortcuts.gpt", "letter", 1, Gpt)
	_FLW_Located(FeatureLocateV2(Tree, "hotstrings.dynamic"),
		"hotstrings.dynamic", "enabled", 1, Dynamic)
	_FLW_Located(FeatureLocateV2(Tree, "hotstrings.dynamic.date"),
		"hotstrings.dynamic.date", "enabled", 1, Dynamic["date"])
	_FLW_Located(FeatureLocateV2(Tree, "hotstrings.count"),
		"hotstrings", "count", 0, Tree["hotstrings"])
	for Path in ["", "nope", "layout.nope", "nope.plain", "layout.plain.more"]
		AssertEqual(0, FeatureLocateV2(Tree, Path), "'" . Path . "'")
	AssertEqual(0, FeatureLocateV2("tree", "layout.plain"))
	AssertEqual(0, FeatureDesiredLocateV2("tree", "layout.plain"))
	AssertEqual("a.b.c", _FeatureJoin(["a", "b", "c"], 1, 3))
	AssertEqual("b", _FeatureJoin(["a", "b", "c"], 2, 2))
	AssertEqual("", _FeatureJoin(["a"], 1, 0))
}
Test("feature locator: paths resolve to their section, key and node (feature-locate)",
	_FLW_Resolution)





; =========================
; =========================
; ======= 2/ Writes =======
; =========================
; =========================

; Runs a body against a private config owner, outside the master-gate state.
_FLW_WithConfig(Body) {
	global ConfigurationFile
	Saved := ConfigurationFile
	Fixture := _ScopeOwnerFixture()
	ConfigurationFile := Fixture.path
	try Body.Call()
	finally {
		ConfigurationFile := Saved
		_ScopeOwnerCleanup(Fixture)
	}
}

_FLW_Writer(Written, Answer, Path, Updates) {
	Written.Push(Updates)
	return Answer
}

_FLW_Notify(Notices, Args*) {
	Notices.Push(Args[1])
}

; Real manifest switches, since a write records only what differs from a default.
_FLW_Switches() {
	return Map("layout", Map("ergopti_base", false),
		"shortcuts", Map("wrap_text_if_selected", false))
}

_FLW_SingleWrite() {
	Tree := _FLW_Switches()
	Written := [], Notices := []
	Writer := _FLW_Writer.Bind(Written, 1), Notify := _FLW_Notify.Bind(Notices)
	AssertTrue(WriteFeatureV2(Tree, "layout.ergopti_base", true, "", Writer, Notify))
	AssertEqual(1, Tree["layout"]["ergopti_base"])
	AssertEqual(0, Tree["shortcuts"]["wrap_text_if_selected"], "only the edited leaf moves")
	AssertEqual(1, Written[1].Length)
	AssertEqual("layout", Written[1][1].Section)
	AssertEqual("ergopti_base", Written[1][1].Key)
	AssertEqual(1, Written[1][1].Delete, "the default removes the stored override")
	AssertTrue(WriteFeatureV2(Tree, "layout.ergopti_base", false, "", Writer, Notify))
	AssertEqual(0, Written[2][1].Value.Value, "a departure from the default is stored")
	AssertEqual(0, Tree["layout"]["ergopti_base"])
	Written.Pop()
	AssertFalse(WriteFeatureV2(Tree, "shortcuts.nope", true, "", Writer, Notify))
	AssertEqual(1, Written.Length, "an unknown path writes nothing")
	AssertFalse(WriteFeatureV2(Tree, "shortcuts.wrap_text_if_selected", true, "",
		_FLW_Writer.Bind(Written, 0), Notify))
	AssertEqual(0, Tree["shortcuts"]["wrap_text_if_selected"],
		"a refused write leaves memory as it was")
}
Test("feature writer: one leaf reaches disk then memory (feature-write-single)",
	_FLW_WithConfig.Bind(_FLW_SingleWrite))

_FLW_BatchWrite() {
	Tree := _FLW_Switches()
	Written := [], Notices := []
	Writer := _FLW_Writer.Bind(Written, 1), Notify := _FLW_Notify.Bind(Notices)
	Entries := [
		Map("path", "layout.ergopti_base", "value", true),
		Map("path", "layout.unknown", "value", true),
		Map("path", "shortcuts.wrap_text_if_selected", "value", true)]
	AssertEqual(2, WriteFeatureBatchV2(Tree, Entries, Writer, Notify),
		"the unresolved entry is not counted")
	AssertEqual(1, Written.Length, "one read-modify-write")
	AssertEqual(2, Written[1].Length)
	AssertEqual("ergopti_base", Written[1][1].Key)
	AssertEqual("wrap_text_if_selected", Written[1][2].Key)
	AssertEqual(1, Tree["layout"]["ergopti_base"])
	AssertEqual(1, Tree["shortcuts"]["wrap_text_if_selected"])
	AssertEqual(0, WriteFeatureBatchV2(Tree, [Map("path", "x.y", "value", 1)],
		Writer, Notify))
	AssertEqual(1, Written.Length, "nothing resolved, nothing written")
	AssertEqual(0, WriteFeatureBatchV2(Tree,
		[Map("path", "layout.ergopti_base", "value", false)],
		_FLW_Writer.Bind(Written, 0), Notify))
	AssertEqual(1, Tree["layout"]["ergopti_base"])
}
Test("feature writer: a batch counts and publishes what it saved (feature-write-batch)",
	_FLW_WithConfig.Bind(_FLW_BatchWrite))

_FLW_ReadState() {
	global Features
	Had := IsSet(Features)
	Saved := Had ? Features : 0
	State := MasterGateState()
	WasInitialized := State["initialized"]
	State["initialized"] := false
	try {
		Features := _FLW_Tree()
		Gpt := Features["shortcuts"]["gpt"]
		Gpt["enabled"] := 1, Gpt["letter"] := "k", Gpt["dated_notes"] := 2
		Gpt["search_engine"] := "se", Gpt["search_engine_url_query"] := "q"
		Gpt["destination_folder"] := "d", Gpt["ignored"] := "z"
		Read := ReadFeatureStateV2("shortcuts.gpt")
		AssertEqual(7, Read.Count)
		AssertEqual(1, Read["enabled"])
		AssertEqual(0, Read["dated_notes"], "only a true flag reads as on")
		AssertEqual("k", Read["letter"])
		AssertEqual("a", Read["link"])
		AssertEqual("se", Read["search_engine"])
		AssertEqual("q", Read["search_engine_url_query"])
		AssertEqual("d", Read["destination_folder"])
		Plain := ReadFeatureStateV2("hotstrings.count")
		AssertEqual(1, Plain.Count)
		AssertEqual(0, Plain["enabled"])
		Features["layout"]["plain"] := 1
		AssertEqual(1, ReadFeatureStateV2("layout.plain")["enabled"])
		AssertEqual(0, ReadFeatureStateV2("layout.nope").Count)
		Features := "broken"
		AssertEqual(0, ReadFeatureStateV2("layout.plain").Count)
	} finally {
		State["initialized"] := WasInitialized
		if Had
			Features := Saved
	}
}
Test("feature reader: the menu sees the stored properties (feature-read)", _FLW_ReadState)

_FLW_DesiredWorld(Body) {
	global Features
	Had := IsSet(Features)
	Saved := Had ? Features : 0
	State := MasterGateState()
	Kept := State.Clone()
	try {
		Features := _FLW_Switches()
		State["initialized"] := true, State["features"] := _FLW_Switches()
		_FLW_WithConfig(Body)
	} finally {
		for Key, Value in Kept
			State[Key] := Value
		if Had
			Features := Saved
	}
}

_FLW_DesiredEmptyBatch() {
	global Features
	Written := [], Notices := []
	AssertEqual(0, WriteFeatureBatchV2(Features, [], _FLW_Writer.Bind(Written, 1),
		_FLW_Notify.Bind(Notices)))
	AssertEqual(0, Written.Length, "an empty batch writes nothing")
	AssertEqual(0, Notices.Length)
}
Test("feature writer: an empty batch on the live tree writes nothing (feature-write-empty)",
	_FLW_DesiredWorld.Bind(_FLW_DesiredEmptyBatch))

; A path only one of the two trees has is refused by name, before any write.
_FLW_DesiredHalfResolved() {
	global Features
	Features["layout"]["only_live"] := false
	Message := ""
	try _FeatureBuildDesiredPlan(Features, [Map("path", "layout.only_live", "value", true)],
		{ applied: 0 })
	catch Error as Err
		Message := Err.Message
	AssertContains(Message, "layout.only_live", "the refusal names the path")
}
Test("feature writer: a path the desired tree lacks is refused by name (feature-write-half)",
	_FLW_DesiredWorld.Bind(_FLW_DesiredHalfResolved))

_FLW_NoPath() {
	AssertFalse(FeatureDesiredLocateV2(Map("layout", Map()), ""), "an empty path names no setting")
}
Test("feature locator: an empty path names nothing (feature-locate-empty)", _FLW_NoPath)
