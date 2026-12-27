; tests/unit/settings/engine/preferences/test_feature_write_reports.ahk

; ==============================================================================
; MODULE: Feature Write Reports and Properties
; DESCRIPTION:
; Which property of a feature a write stores, and what the log and the user are
; told when a feature path or a save is refused.
; ==============================================================================

#Requires AutoHotkey v2.0





; =============================
; =============================
; ======= 1/ Properties =======
; =============================
; =============================

_FWR_Letters() => Map("shortcuts", Map("a_grave", Map("enabled", false, "letter", "a")))

_FWR_AssertLetterRow(Written, Letter) {
	AssertEqual(1, Written.Length)
	AssertEqual(1, Written[1].Length)
	Row := Written[1][1]
	AssertEqual("shortcuts.a_grave", Row.Section)
	AssertEqual("letter", Row.Key, "the property is written, not the switch")
	AssertEqual(Letter, Row.Value)
}

_FWR_BatchOfDetachedTree() {
	Tree := _FWR_Letters(), Written := []
	AssertEqual(1, WriteFeatureBatchV2(Tree,
		[Map("path", "shortcuts.a_grave", "value", "k", "prop", "letter")],
		_FLW_Writer.Bind(Written, 1), (*) => 0))
	_FWR_AssertLetterRow(Written, "k")
	AssertEqual("k", Tree["shortcuts"]["a_grave"]["letter"])
	AssertEqual(0, Tree["shortcuts"]["a_grave"]["enabled"])
}
Test("feature writer: a batch entry can name a property",
	_FLW_WithConfig.Bind(_FWR_BatchOfDetachedTree))

_FWR_LiveTree() {
	global Features
	State := MasterGateState()
	Features["shortcuts"] := _FWR_Letters()["shortcuts"]
	State["features"]["shortcuts"] := _FWR_Letters()["shortcuts"]
	Written := []
	AssertEqual(1, WriteFeatureV2(Features, "shortcuts.a_grave", "k", "letter",
		_FLW_Writer.Bind(Written, 1), (*) => 0))
	_FWR_AssertLetterRow(Written, "k")
	AssertEqual("k", State["features"]["shortcuts"]["a_grave"]["letter"], "the wish follows")
	AssertEqual("k", Features["shortcuts"]["a_grave"]["letter"], "so does the running driver")
	Written := []
	AssertEqual(1, WriteFeatureBatchV2(Features,
		[Map("path", "shortcuts.a_grave", "value", "z", "prop", "letter")],
		_FLW_Writer.Bind(Written, 1), (*) => 0))
	_FWR_AssertLetterRow(Written, "z")
	AssertEqual(0, Features["shortcuts"]["a_grave"]["enabled"])
}
Test("feature writer: a property of the live tree is written alone",
	_FLW_DesiredWorld.Bind(_FWR_LiveTree))





; ===========================
; ===========================
; ======= 2/ Refusals =======
; ===========================
; ===========================

_FWR_UnknownPaths() {
	Tree := _FLW_Switches(), Written := [], Notices := []
	Writer := _FLW_Writer.Bind(Written, 1), Notify := _FLW_Notify.Bind(Notices)
	Log := _TIOC_Logged(() => AssertEqual(0, WriteFeatureV2(Tree, "layout.lost", true, "", Writer, Notify)))
	AssertContains(Log, "[WARNING]")
	AssertContains(Log, "WriteFeatureV2: unresolved v2 path 'layout.lost'")
	AssertContains(Log, "Could not persist feature 'layout.lost': candidate construction was refused.")
	AssertEqual(1, Notices.Length, "the user is told once")
	Log := _TIOC_Logged(() => AssertEqual(0, WriteFeatureBatchV2(Tree,
		[Map("path", "layout.gone", "value", true)], Writer, Notify)))
	AssertContains(Log, "WriteFeatureBatchV2: unresolved v2 path 'layout.gone'")
	AssertEqual(1, Notices.Length, "a batch with nothing left to write is no failure")
	AssertEqual(0, Written.Length)
	AssertEqual(false, _FeatureBuildCandidate(Tree, "layout.lost", true, "", "case"))
	AssertEqual(false, _FeatureBuildSinglePlan(Tree, "layout.lost", true, ""))
}
Test("feature writer: an unknown path is named and written nowhere",
	_FLW_WithConfig.Bind(_FWR_UnknownPaths))

_FWR_RefusedBatch() {
	Tree := _FLW_Switches()
	Log := _TIOC_Logged(() => AssertEqual(0, WriteFeatureBatchV2(Tree,
		[Map("path", "layout.ergopti_base", "value", true)], (*) => 0, (*) => 0)))
	AssertContains(Log, "Could not persist the feature batch: ")
}
Test("feature writer: a refused batch says what was not saved",
	_FLW_WithConfig.Bind(_FWR_RefusedBatch))

_FWR_LostLivePath() {
	global Features
	Log := _TIOC_Logged(() => AssertEqual(0, WriteFeatureV2(Features, "layout.lost", true, "",
		(*) => 1, (*) => 0)))
	AssertContains(Log, "A desired feature path could not resolve: layout.lost")
}
Test("feature writer: a live path nothing knows is refused by its name",
	_FLW_DesiredWorld.Bind(_FWR_LostLivePath))
