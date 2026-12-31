; tests/unit/layouts/test_layout_menu_choices_behaviour.ahk

; ==============================================================================
; MODULE: Layout Menu Stored Choices Behavior
; DESCRIPTION:
; The number-row order, its edge keys and the game keys as the menu stores them
; in a private config.toml: what is published, what is refused, and which
; Ergopti types right now.
; ==============================================================================

#Requires AutoHotkey v2.0





; ==========================
; ==========================
; ======= 1/ Helpers =======
; ==========================
; ==========================

; Runs Body over a fresh configuration file and feature tree of its own.
_LMCB_Run(Body) {
	global ConfigurationFile, Features, CategoryEnabled, _LayoutPollRetry
	Gates := MasterGateState()
	Saved := [ConfigurationFile, Features, CategoryEnabled, Gates.Clone()]
	Retry := IsSet(_LayoutPollRetry) ? _LayoutPollRetry : unset
	Directory := A_Temp . "\layout_choices_" . A_TickCount . "_" . Random(1000, 9999)
	DirCreate(Directory)
	try {
		ConfigurationFile := Directory . "\config.toml"
		ConfigMigrateBoot(ConfigurationFile)
		; The stored master agrees with the live one, or every capture reads as blocked.
		FileAppend("[category_enabled]`nlayout = true`n", ConfigurationFile, "UTF-8-RAW")
		Gates["initialized"] := false
		CategoryEnabled := Map("Layout", true)
		Features := ManifestBuildFeaturesMap()
		_LayoutPollRetry := Map()
		Body.Call()
	} finally {
		ConfigurationFile := Saved[1], Features := Saved[2], CategoryEnabled := Saved[3]
		_LayoutPollRetry := IsSet(Retry) ? Retry : unset
		for Key, Value in Saved[4]
			Gates[Key] := Value
		DirDelete(Directory, true)
	}
}

_LMCB_Stored() {
	global ConfigurationFile
	return FileExist(ConfigurationFile) ? FileRead(ConfigurationFile, "UTF-8") : ""
}





; ===================================
; ===================================
; ======= 2/ Number-row order =======
; ===================================
; ===================================

_LMCB_Order() {
	Refreshed := [], Writes := []
	Refresh := (*) => Refreshed.Push(1)
	Writer(Answer) {
		return (Path, Updates, Content, Presence) => (Writes.Push([Path, Updates.Length, Updates[1].Value,
			Content, Presence]), Answer)
	}
	Before := _LMCB_Stored()
	Expected := _LAY_NumberRowSnapshot()
	AssertEqual(false, !!Expected["blocked"], "a fresh configuration agrees with its live owners")
	Current := Expected["mode"]
	Other := Current == "digits" ? "native" : "digits"

	AssertEqual(false, _LAY_NumberRowCommit(Expected, Current, Writer(true), Refresh),
		"the order already in force is not written again")
	AssertEqual(false, _LAY_NumberRowCommit(Expected, "sideways", Writer(true), Refresh))
	Stale := Expected.Clone(), Stale["generation"] := Expected["generation"] + 1
	AssertEqual(false, _LAY_NumberRowCommit(Stale, "digits", Writer(true), Refresh), "a retired capture writes nothing")
	AssertEqual(0, Writes.Length)

	AssertEqual(false, _LAY_NumberRowCommit(Expected, "digits", Writer(false), Refresh, (*) => 0),
		"a refused write is not reported as done")
	AssertEqual(0, Refreshed.Length)
	AssertEqual(1, Writes.Length)
	AssertEqual(ConfigurationFile, Writes[1][1])
	AssertEqual(1, Writes[1][2])
	AssertEqual("digits", Writes[1][3])
	AssertEqual(Expected["content"], Writes[1][4], "the writer is fenced on the captured bytes")
	AssertEqual(Expected["presence"], Writes[1][5])
	AssertEqual(Before, _LMCB_Stored())

	AssertEqual(true, _LAY_NumberRowChoose(Expected, 0, Refresh, 0, "digits"))
	AssertEqual(1, Refreshed.Length, "the menu is redrawn once")
	AssertContains(_LMCB_Stored(), "digits")
	AssertEqual("digits", _LAY_NumberRowSnapshot()["mode"])
	AssertEqual(false, _LAY_NumberRowCommit(Expected, Other, Writer(true), Refresh),
		"the capture taken before the change is stale")
}
Test("layout menu choices: the number-row order is published only from a current capture",
	() => _LMCB_Run(_LMCB_Order))

_LMCB_Writer() {
	global ConfigurationFile
	Writes := []
	Writer := (Path, Updates, Content, Presence) => (Writes.Push(Path), true)
	Expected := _LAY_NumberRowSnapshot()
	Good := {Section: "layout", Key: ConfigLeaf.DIRECT_ACCESS_DIGITS, Value: "digits"}
	Write(Snapshot, Value, Updates, Path := unset) =>
		_LAY_NumberRowWrite(Snapshot, Value, Writer, IsSet(Path) ? Path : ConfigurationFile, Updates)

	AssertEqual(true, Write(Expected, "digits", [Good]))
	AssertEqual(1, Writes.Length)
	AssertEqual(false, Write(Expected, "digits", [Good], ConfigurationFile . ".other"), "another file is refused")
	Changed := Expected.Clone(), Changed["content"] := Expected["content"] . "`n# edited"
	AssertEqual(false, Write(Changed, "digits", [Good]), "bytes edited since the capture are refused")
	Absent := Expected.Clone(), Absent["presence"] := !Expected["presence"]
	AssertEqual(false, Write(Absent, "digits", [Good]))
	AssertEqual(false, Write(Expected, "digits", []))
	AssertEqual(false, Write(Expected, "digits", [Good, Good]), "one leaf only")
	AssertEqual(false, Write(Expected, "digits", [{Section: "shortcuts", Key: Good.Key, Value: "digits"}]))
	AssertEqual(false, Write(Expected, "digits", [{Section: "layout", Key: "other", Value: "digits"}]))
	AssertEqual(false, Write(Expected, "digits", [{Section: "layout", Key: Good.Key, Value: "native"}]),
		"the written value is the chosen one")
	AssertEqual(false, Write(Expected, "digits", [{Section: "layout", Key: Good.Key, Value: 1}]))
	AssertEqual(false, Write(Expected, "digits", [{Section: "layout", Key: Good.Key}]))
	Default := ManifestDefaultFor(ConfigKey.LAYOUT_DIRECT_ACCESS_DIGITS)
	NotDefault := Default == "digits" ? "native" : "digits"
	Removal := {Section: "layout", Key: Good.Key, Delete: true}
	AssertEqual(true, Write(Expected, Default, [Removal]), "going back to the default removes the leaf")
	AssertEqual(false, Write(Expected, NotDefault, [Removal]), "another value is never written as a removal")
	Kept := {Section: "layout", Key: Good.Key, Delete: false, Value: "digits"}
	AssertEqual(true, Write(Expected, "digits", [Kept]))
	AssertEqual(3, Writes.Length)
}
Test("layout menu choices: the number-row writer accepts only the leaf that was chosen",
	() => _LMCB_Run(_LMCB_Writer))





; ======================================
; ======================================
; ======= 3/ Edges and game keys =======
; ======================================
; ======================================

_LMCB_Edges() {
	global Features
	Refreshed := []
	Refresh := (*) => Refreshed.Push(1)
	AssertEqual(false, _LAY_NumberRowEdgesStoredChoice())
	AssertEqual(true, _LAY_NumberRowEdgesToggle(true, Refresh))
	AssertEqual(1, Refreshed.Length)
	AssertContains(_LMCB_Stored(), ConfigLeaf.NUMBER_ROW_REORDER_EDGES)
	AssertEqual(true, _LAY_NumberRowEdgesStoredChoice())
	AssertEqual(1, _LAY_LayoutFeatureBaseRows().Length, "the base layer has its one declared row")
}
Test("layout menu choices: the edge keys are stored and the menu redrawn", () => _LMCB_Run(_LMCB_Edges))

_LMCB_GameKeys() {
	global Features
	Redrawn := 0
	; The real redraw loads the AI menu, which every later full save then writes too.
	UpdaterDoubles_With([[RebuildTrayMenu, (*) => (Redrawn += 1, true)]],
		() => AssertEqual(true, _LAY_GameKeysWrite(ConfigKey.LAYOUT_GAME_KEYS, "letters")))
	AssertEqual(1, Redrawn, "the menu shows the choice")
	AssertContains(_LMCB_Stored(), ConfigLeaf.GAME_KEYS)
	AssertEqual("letters", MasterGateDesiredFeatures(Features)["layout"][ConfigLeaf.GAME_KEYS])
}
Test("layout menu choices: a game keys leaf is persisted", () => _LMCB_Run(_LMCB_GameKeys))

_LMCB_Mode() {
	global Features, KLE_Model, LayerEnabled
	Saved := [KLE_Model, LayerEnabled]
	try {
		KLE_Model := 0, LayerEnabled := false
		Features["layout"][ConfigLeaf.ERGOPTI_BASE] := false
		Active := KLS_ActiveId()
		AssertTrue(Active != "", "the foreground layout has an id")
		AssertEqual("system", _LAY_GameKeysMode(""))
		AssertEqual("system", _LAY_GameKeysMode(Active . "x"), "another installed layout is in front")
		AssertEqual("installed", _LAY_GameKeysMode(Active))
		KLE_Model := Map()
		AssertEqual("emulation", _LAY_GameKeysMode(Active), "the emulation outranks the installed copy")
	} finally {
		KLE_Model := Saved[1], LayerEnabled := Saved[2]
	}
}
Test("layout menu choices: the game keys follow whichever Ergopti types", () => _LMCB_Run(_LMCB_Mode))
