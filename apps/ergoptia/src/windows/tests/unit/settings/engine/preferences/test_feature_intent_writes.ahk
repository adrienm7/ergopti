; tests/unit/settings/engine/preferences/test_feature_intent_writes.ahk

; ==============================================================================
; MODULE: Feature Intent Writes
; DESCRIPTION:
; Which tree a feature write changes: the user's retained choices and the
; running driver for the live tree, the caller's own tree alone otherwise; and
; what the menu reads while the settings are not there yet.
; ==============================================================================

#Requires AutoHotkey v2.0





; =============================
; =============================
; ======= 1/ Whose tree =======
; =============================
; =============================

; A feature with a switch and a property, as a hotstring section has.
_FIW_Brands(Enabled := false) => Map("hotstrings", Map("autocorrection",
	Map("brands_consumer", Map("enabled", Enabled))))
_FIW_Entry := [Map("path", "hotstrings.autocorrection.brands_consumer", "value", true)]

_FIW_AssertSwitchRow(Written) {
	AssertEqual(1, Written.Length)
	AssertEqual(1, Written[1].Length)
	AssertEqual("hotstrings.autocorrection.brands_consumer", Written[1][1].Section)
	AssertEqual("enabled", Written[1][1].Key, "an entry without a property is the switch")
}

_FIW_LiveBatch() {
	global Features, _FIW_Entry
	State := MasterGateState(), Written := []
	Features := _FIW_Brands(), State["features"] := _FIW_Brands()
	AssertEqual(1, WriteFeatureBatchV2(Features, _FIW_Entry, _FLW_Writer.Bind(Written, 1), (*) => 0))
	_FIW_AssertSwitchRow(Written)
	Kept := State["features"]["hotstrings"]["autocorrection"]["brands_consumer"]
	AssertEqual(1, Kept["enabled"], "the choice of the user is retained")
	AssertEqual(1, Kept.Count)
}
Test("feature intent: a batch on the live tree is the user's retained choice",
	_FLW_DesiredWorld.Bind(_FIW_LiveBatch))

; The caller's own tree changes alone, whatever the driver keeps.
_FIW_DetachedBatch(Initialized) {
	global Features, _FIW_Entry
	State := MasterGateState(), Written := []
	State["initialized"] := Initialized
	Kept := State["features"], Tree := Initialized ? _FIW_Brands() : (Features := _FIW_Brands())
	Notices := []
	AssertEqual(1, WriteFeatureBatchV2(Tree, _FIW_Entry, _FLW_Writer.Bind(Written, 1),
		_FLW_Notify.Bind(Notices)))
	_FIW_AssertSwitchRow(Written)
	Node := Tree["hotstrings"]["autocorrection"]["brands_consumer"]
	AssertEqual(1, Node["enabled"])
	AssertEqual(1, Node.Count, "no other property appears")
	AssertTrue(State["features"] == Kept, "the retained choices are the same object")
	AssertEqual(0, Notices.Length)
}
Test("feature intent: a batch on another tree leaves the retained choices",
	_FLW_DesiredWorld.Bind(_FIW_DetachedBatch.Bind(true)))
Test("feature intent: a batch before the gates are ready retains nothing",
	_FLW_DesiredWorld.Bind(_FIW_DetachedBatch.Bind(false)))

_FIW_WhichTree() {
	global Features
	State := MasterGateState()
	AssertEqual(1, _FeatureUsesDesiredState(Features), "the live tree, once the gates are ready")
	AssertEqual(0, _FeatureUsesDesiredState(_FLW_Switches()), "a detached tree")
	State["initialized"] := false
	AssertEqual(0, _FeatureUsesDesiredState(Features), "before the gates are ready")
}
Test("feature intent: only the initialized live tree has retained choices",
	_FLW_DesiredWorld.Bind(_FIW_WhichTree))





; ================================
; ================================
; ======= 2/ Empty answers =======
; ================================
; ================================

_FIW_NothingToLocate() {
	AssertEqual(0, FeatureDesiredLocateV2("tree", "layout.ergopti_base"),
		"the retained choices do not stand in for a missing tree")
	AssertEqual(0, FeatureDesiredLocateV2(_FLW_Switches(), ""), "an empty path names no feature")
	AssertEqual(0, FeatureLocateV2(0, Map()), "without a tree the path is not even read")
	AssertEqual(0, _FeatureLocateParts(_FLW_Switches(), [], ""), "no segment, no feature")
	; The lowest integer: counting the segments from it would wrap round to a huge range.
	AssertEqual("", _FeatureJoin(["a", "b"], 2, -9223372036854775807 - 1), "a reversed range is empty")
}
Test("feature intent: a missing tree or path locates nothing",
	_FLW_DesiredWorld.Bind(_FIW_NothingToLocate))

_FIW_UnsetFeatures() {
	global Features
	Saved := Features
	try {
		Features := unset
		State := ReadFeatureStateV2("layout.ergopti_base")
	} finally Features := Saved
	AssertTrue(State is Map)
	AssertEqual(0, State.Count, "the menu draws no state before the boot loaded one")
}
Test("feature intent: the menu reads an empty state before the settings are loaded",
	_FLW_DesiredWorld.Bind(_FIW_UnsetFeatures))

; Only a true switch ticks a row: any other stored value reads as off.
_FIW_OddSwitch() {
	global Features
	State := MasterGateState()
	for Stored in ["yes", 2, ""] {
		State["features"] := _FIW_Brands(Stored)
		Read := ReadFeatureStateV2("hotstrings.autocorrection.brands_consumer")
		AssertEqual(1, Read.Count)
		AssertEqual("Integer", Type(Read["enabled"]))
		AssertEqual(0, Read["enabled"], "stored <" . Stored . ">")
	}
}
Test("feature intent: a switch that holds no Boolean is not ticked",
	_FLW_DesiredWorld.Bind(_FIW_OddSwitch))
