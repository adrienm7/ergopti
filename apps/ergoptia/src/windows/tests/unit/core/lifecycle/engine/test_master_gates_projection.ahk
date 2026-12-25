; tests/unit/core/lifecycle/engine/test_master_gates_projection.ahk

; ==============================================================================
; MODULE: Master Gate Projection Tests
; DESCRIPTION:
; Which node of the runtime maps each master switch turns off and which it
; leaves, what the retained choices answer before and after boot, and how the
; category manifest is refused. Edits behind a disabled master are in
; settings/engine/persistence/test_master_gates.ahk, the emulated layouts in
; layouts/engine/registry/test_supersession.ahk.
; ==============================================================================

#Requires AutoHotkey v2.0

; What Body threw, "" when it returned.
_MGP_Thrown(Body) {
	try Body.Call()
	catch as Err
		return Err.Message
	return ""
}

; A value of the layout variant: 2 is the plain layout, 3 the extended one.
_MGP_Variant(Index) => ManifestFindEntryByPath(ConfigKey.LAYOUT_ERGOPTI_VARIANT)["enum_values"][Index]

; A gate callback: every category is on but the ones named.
_MGP_AllBut(Off*) {
	Closed := Map()
	for Name in Off
		Closed[Name] := true
	return (Name) => !Closed.Has(Name)
}

; A configuration with something on in every gated domain.
_MGP_Features() {
	return Map(
		"layout", Map(ConfigLeaf.ERGOPTI_VARIANT, _MGP_Variant(3), ConfigLeaf.ERGOPTI_BASE, true, ConfigLeaf.ERGOPTI_ALT_GR, true, "number_row_reorder_edges", true),
		"shortcuts", Map("a_grave", Map("letter", "q"), "chatgpt_url", "https://a.test",
			"personal", Map("mine", 1, "off", 0, "count", 5, "name", "x")),
		"hotstrings", Map("repeat_key_enabled", true, "trigger_char", "*",
			"dynamic", Map("enabled", true, "dates", Map("enabled", true, "format", "iso")),
			"rolls", Map("hc", Map("enabled", true, "time_activation_seconds", 0.5), "loose", 7)),
		"gestures", Map("enabled", true))
}

; The switches of a projection, one word each.
_MGP_On(Features) {
	Hot := Features["hotstrings"], Text := ""
	for Name, Value in Map("1base", Features["layout"][ConfigLeaf.ERGOPTI_BASE], "2altgr", Features["layout"][ConfigLeaf.ERGOPTI_ALT_GR],
			"3edges", Features["layout"]["number_row_reorder_edges"], "4accent", Features["shortcuts"]["a_grave"]["letter"] != "",
			"5personal", Features["shortcuts"]["personal"]["mine"], "6repeat", Hot["repeat_key_enabled"],
			"7dynamic", Hot["dynamic"]["enabled"], "8dates", Hot["dynamic"]["dates"]["enabled"], "9rolls", Hot["rolls"]["hc"]["enabled"])
		Text .= Value ? (Text == "" ? "" : " ") . SubStr(Name, 2) : ""
	return Text
}

_MGP_EachMasterHasItsDomain() {
	for Row in [
		[_MGP_AllBut(), "base altgr edges accent personal repeat dynamic dates rolls", 1],
		[_MGP_AllBut("Layout"), "accent personal repeat dynamic dates rolls", 1],
		[_MGP_AllBut("Shortcuts"), "base altgr edges repeat dynamic dates rolls", 1],
		[_MGP_AllBut("Hotstrings"), "base altgr edges accent personal", 1],
		[_MGP_AllBut("Rolls"), "base altgr edges accent personal repeat dynamic dates", 1],
		[_MGP_AllBut("TapHolds"), "base altgr edges accent personal repeat dynamic dates rolls", 0]
	] {
		Features := _MGP_Features(), TapHold := Map("keys", Map("space", Map("tap", "a")), "delay", 200)
		ApplyMasterGatesToFeatures(Features, TapHold, Row[1])
		AssertEqual(Row[2], _MGP_On(Features), "row " . A_Index)
		AssertEqual(Row[3], TapHold["keys"].Count, "row " . A_Index)
		AssertEqual(200, TapHold["delay"], "a parameter outlives its master")
		AssertEqual("*", Features["hotstrings"]["trigger_char"])
		AssertEqual(0.5, Features["hotstrings"]["rolls"]["hc"]["time_activation_seconds"])
		AssertEqual("https://a.test", Features["shortcuts"]["chatgpt_url"])
		AssertEqual(5, Features["shortcuts"]["personal"]["count"], "only 0 and 1 are a personal switch")
		AssertEqual("x", Features["shortcuts"]["personal"]["name"])
		AssertEqual(1, Features["gestures"]["enabled"], "a domain without a master is left alone")
	}
	Off := _MGP_Features()
	ApplyMasterGatesToFeatures(Off, Map(), _MGP_AllBut("Layout"))
	AssertEqual(_MGP_Variant(2), Off["layout"][ConfigLeaf.ERGOPTI_VARIANT], "the plain variant is the one that changes nothing")
	Empty := Map()
	ApplyMasterGatesToFeatures(Empty, Empty, (*) => false)
	AssertEqual(0, Empty.Count, "an absent domain is not created")
}
Test("master gates: each master turns off its own domain (master-gates-projection)", _MGP_EachMasterHasItsDomain)

_MGP_TheDynamicMaster() {
	Features := _MGP_Features()
	Features["hotstrings"]["dynamic"]["enabled"] := false
	ApplyMasterGatesToFeatures(Features, Map(), _MGP_AllBut())
	AssertEqual("base altgr edges accent personal repeat rolls", _MGP_On(Features), "off, no dynamic family runs whatever its own switch")
	AssertEqual("iso", Features["hotstrings"]["dynamic"]["dates"]["format"])
	Without := _MGP_Features()
	Without["hotstrings"]["dynamic"].Delete("enabled")
	ApplyMasterGatesToFeatures(Without, Map(), _MGP_AllBut())
	AssertEqual(1, Without["hotstrings"]["dynamic"]["dates"]["enabled"], "a configuration without the switch keeps its families")
}
Test("master gates: the dynamic switch stops every dynamic family (master-gates-projection)", _MGP_TheDynamicMaster)

_MGP_AnUnknownGateIsNotAsked() {
	Asked := []
	Features := _MGP_Features(), Features["hotstrings"].Delete("dynamic")
	ApplyMasterGatesToFeatures(Features, Map(), (Name) => (Asked.Push(Name), true))
	Rolls := 0
	for Name in Asked {
		Rolls += Name == "Rolls"
		AssertFalse(Name == "Autocorrection", "a category this configuration lacks logs no unknown gate")
	}
	AssertEqual(1, Rolls)
}
Test("master gates: a category absent from the configuration is not asked (master-gates-projection)", _MGP_AnUnknownGateIsNotAsked)

_MGP_TheContract() {
	for Row in [[[0, Map(), (*) => true], "ApplyMasterGatesToFeatures requires a Features Map target."],
			[[Map(), 0, (*) => true], "ApplyMasterGatesToFeatures requires a TapHold Map target."],
			[[Map(), Map(), 0], "ApplyMasterGatesToFeatures requires a category-gate callback."]]
		AssertEqual(Row[2], _MGP_Thrown(ApplyMasterGatesToFeatures.Bind(Row[1]*)))
	Logged := []
	ApplyMasterGatesToFeatures(Map(), Map(), (*) => true, (Source, Text) => Logged.Push(Source . " " . Text))
	AssertEqual("MasterGates ApplyMasterGatesToFeatures done.", _RTP_Join(Logged))
	ApplyMasterGatesToFeatures(Map(), Map(), (*) => true, _MGP_Raise)
}
_MGP_Raise(*) {
	throw Error("no log")
}
Test("master gates: a projection needs its targets and survives its log (master-gates-projection)", _MGP_TheContract)

_MGP_OnlySwitchesAreTurnedOff() {
	; A feature's switch ends the walk below it, a group's switch does not.
	Node := Map("enabled", true, "delay", 1, "child", Map("enabled", true, "count", 1))
	_MG_DisableFeatureNode(Node, "hotstrings.rolls")
	AssertEqual(0, Node["enabled"])
	AssertEqual(0, Node["child"]["enabled"], "a group hides none of its members")
	AssertEqual(1, Node["delay"])
	AssertEqual(1, Node["child"]["count"])
	Root := Map("enabled", true)
	_MG_DisableFeatureNode(Root, "hotstrings")
	AssertEqual(1, Root["enabled"], "a domain's own root has no feature switch")
	AssertEqual(0, _MG_HasNestedFeature(Map("a", 1, "b", [1])))
	AssertEqual(1, _MG_HasNestedFeature(Map("a", 1, "b", Map())))
	Personal := Map("one", 1, "zero", 0, "two", 2, "text", "1")
	_MG_DisableFeatureNode(Personal, "shortcuts.personal")
	for Name, Expected in Map("one", 0, "zero", 0, "two", 2, "text", "1")
		AssertEqual(Expected, Personal[Name], "personal " . Name)
	Elsewhere := Map("one", 1)
	_MG_DisableFeatureNode(Elsewhere, "shortcuts.other")
	AssertEqual(1, Elsewhere["one"], "an undeclared value elsewhere is a parameter")
}
Test("master gates: a parameter is never taken for a switch (master-gates-projection)", _MGP_OnlySwitchesAreTurnedOff)

_MGP_TheChoicesAreKept() {
	State := MasterGateState(), Saved := State.Clone()
	State["initialized"] := false, State["features"] := Map(), State["tap_hold"] := Map()
	try {
		Live := _MGP_Features(), Keys := Map("keys", Map("space", Map("tap", "a")))
		AssertTrue(MasterGateDesiredFeatures(Live) == Live, "before boot the live maps are the choices")
		AssertTrue(MasterGateDesiredTapHold(Keys) == Keys)
		AssertEqual(1, MasterGateInitialize(Live, Keys, (*) => false))
		AssertEqual("", _MGP_On(Live))
		Desired := MasterGateDesiredFeatures(Live)
		AssertEqual("base altgr edges accent personal repeat dynamic dates rolls", _MGP_On(Desired), "the choices outlive their masters")
		AssertTrue(Desired["gestures"] == Live["gestures"], "a domain without a master has one owner")
		AssertFalse(Desired == Live)
		AssertEqual(1, MasterGateDesiredTapHold(Keys)["keys"].Count)
		AssertEqual(0, Keys["keys"].Count)
		AssertEqual("Master gate desired state is already initialized.", _MGP_Thrown(() => MasterGateInitialize(Live, Keys, (*) => true)))
		State["features"].Delete("layout")
		AssertTrue(MasterGateDesiredFeatures(Live)["layout"] == Live["layout"])
		; A boot that fails leaves nothing half recorded.
		State["initialized"] := false
		AssertEqual("ApplyMasterGatesToFeatures requires a category-gate callback.", _MGP_Thrown(() => MasterGateInitialize(Live, Keys, 0)))
		AssertEqual(0, State["initialized"])
	} finally {
		State.Clear()
		for Key, Value in Saved
			State[Key] := Value
	}
}
Test("master gates: the user's choices are kept apart from what runs (master-gates-projection)", _MGP_TheChoicesAreKept)

_MGP_LayersFollowTheSelection() {
	for Row in [["none", "", 2, "off off"], [_MGP_Variant(2), "", 0, "on on"], ["none", "ergol", 0, "on on"]] {
		Layout := Map(ConfigLeaf.ERGOPTI_VARIANT, Row[1], "emulated_layout", Row[2], ConfigLeaf.ERGOPTI_BASE, true, ConfigLeaf.ERGOPTI_ALT_GR, true)
		AssertEqual(Row[3], _MG_GateLayersOnSelection(Map("layout", Layout)))
		AssertEqual(Row[4], (Layout[ConfigLeaf.ERGOPTI_BASE] ? "on" : "off") . " " . (Layout[ConfigLeaf.ERGOPTI_ALT_GR] ? "on" : "off"))
	}
	AssertEqual(1, _MG_GateLayersOnSelection(Map("layout", Map(ConfigLeaf.ERGOPTI_VARIANT, "none", ConfigLeaf.ERGOPTI_BASE, false, ConfigLeaf.ERGOPTI_ALT_GR, true))),
		"a layer already off is not counted")
	AssertEqual(0, _MG_GateLayersOnSelection(Map()))
	AssertEqual(0, _MG_GateLayersOnSelection(Map("layout", 0)))
}
Test("master gates: without a layout no layer is emulated (master-gates-projection)", _MGP_LayersFollowTheSelection)

_MGP_WhatALayoutSupersedes() {
	Target := Map("layout", Map("emulated_layout", "ergol", ConfigLeaf.ERGOPTI_VARIANT, _MGP_Variant(3), "direct_access_digits", "digits", "x", true),
		"a", Map("b", Map("c", true, "d", false)), "flat", 1)
	Entries := [Map("section", "layout", "id", ConfigLeaf.ERGOPTI_VARIANT), Map("section", "layout", "id", "direct_access_digits"),
		Map("section", "a.b", "id", "c"), Map("section", "a.b", "id", "d"), Map("section", "a.missing", "id", "c"),
		Map("section", "flat.deep", "id", "c"), Map("section", "a.b", "id", "absent")]
	AssertEqual(2, _MG_SupersedeForEmulatedLayout(Target, Entries), "the variant and the feature that was on")
	AssertEqual(_MGP_Variant(2), Target["layout"][ConfigLeaf.ERGOPTI_VARIANT])
	AssertEqual("digits", Target["layout"]["direct_access_digits"], "the digit row is independent of the layout")
	AssertEqual(0, Target["a"]["b"]["c"])
	AssertEqual(0, _MG_SupersedeForEmulatedLayout(Target, Entries), "what is off already is not counted")
	Entry := Map("section", "layout", "id", ConfigLeaf.ERGOPTI_VARIANT, "superseded_reason_key", "why")
	AssertEqual("why", LayoutSupersededReason(Entry, Target))
	AssertEqual("", LayoutSupersededReason(Entry, Map("layout", Map("emulated_layout", ""))))
	AssertEqual("", LayoutSupersededReason(Map("section", "layout", "id", ConfigLeaf.ERGOPTI_BASE, "superseded_reason_key", "why"), Target),
		"the layer switches drive a registry layout too")
	AssertEqual("why", LayoutSupersededReason(Map("section", "a", "id", ConfigLeaf.ERGOPTI_BASE, "superseded_reason_key", "why"), Target))
	AssertEqual("", LayoutSupersededReason(Map("section", "a", "id", "x"), Target))
}
Test("master gates: an emulated layout turns off what the manifest declares (master-gates-projection)", _MGP_WhatALayoutSupersedes)

_MGP_TheManifestIsRefused() {
	Folder := A_Temp . "\lifecycle_gate_manifest_" . A_ScriptHwnd . "_" . A_TickCount
	DirCreate(Folder)
	Path := Folder . "\menu.json"
	try {
		AssertEqual("Master gate manifest is missing: " . Path, _MGP_Thrown(() => _MG_LoadSubCategories(Path)))
		for Row in [["", "Master gate manifest is empty: " . Path], ["[]", "Master gate manifest lacks hotstring_category_keys."],
				["{}", "Master gate manifest lacks hotstring_category_keys."],
				['{"hotstring_category_keys":[]}', "Master gate manifest has invalid hotstring_category_keys."],
				['{"hotstring_category_keys":{}}', "Master gate manifest has no hotstring category keys."],
				['{"hotstring_category_keys":{"a":""}}', "Master gate manifest contains an invalid sub-category entry."],
				['{"hotstring_category_keys":{"a":5}}', "Master gate manifest contains an invalid sub-category entry."],
				['{"hotstring_category_keys":{"":"A"}}', "Master gate manifest contains an invalid sub-category entry."]] {
			FileOpen(Path, "w", "UTF-8-RAW").Write(Row[1])
			AssertEqual(Row[2], _MGP_Thrown(() => _MG_LoadSubCategories(Path)), Row[1])
		}
		FileOpen(Path, "w", "UTF-8-RAW").Write("{")
		AssertEqual(1, InStr(_MGP_Thrown(() => _MG_LoadSubCategories(Path)), "Master gate manifest is invalid JSON: "))
		FileOpen(Path, "w", "UTF-8").Write('{"hotstring_category_keys":{"rolls":"Rolls","dynamic":"Dyn"}}')
		Gates := _MG_LoadSubCategories(Path)
		AssertEqual(2, Gates.Count, "a byte order mark is no error")
		AssertEqual("rolls", Gates["Rolls"], "the gate names its feature group")
		AssertEqual("dynamic", Gates["Dyn"])
	} finally DirDelete(Folder, true)
}
Test("master gates: a manifest that is not usable says why (master-gates-projection)", _MGP_TheManifestIsRefused)
