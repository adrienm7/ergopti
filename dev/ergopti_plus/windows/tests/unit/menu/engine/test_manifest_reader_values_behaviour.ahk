; tests/unit/menu/engine/test_manifest_reader_values_behaviour.ahk

; ==============================================================================
; MODULE: Manifest Reader Value and Scope Tests
; DESCRIPTION:
; Path prefixes, scope collection, action-parameter ownership and dynamic
; recommendations of menu/engine/manifest_reader.ahk.
; ==============================================================================

#Requires AutoHotkey v2.0

_TMRV_Belongs() {
	AssertTrue(ManifestPathBelongs("a.b", "a.b"))
	AssertTrue(ManifestPathBelongs("a.b.c", "a.b"))
	AssertFalse(ManifestPathBelongs("a.bc", "a.b"), "a shared spelling is not a shared segment")
	AssertFalse(ManifestPathBelongs("a", "a.b"))
}
Test("manifest reader: a path belongs to a prefix by whole segments", _TMRV_Belongs)

_TMRV_WithScopes(Scopes, Body) {
	global FEATURES_MANIFEST
	Saved := FEATURES_MANIFEST
	try {
		FEATURES_MANIFEST := Map("scopes", Scopes)
		Body.Call()
	} finally FEATURES_MANIFEST := Saved
}

_TMRV_Scope(Prefix, Exclude := [], Includes := []) =>
	Map("prefixes", [Prefix], "restore_exclude", Exclude, "includes", Includes)

_TMRV_Collect() {
	Parent := _TMRV_Scope("p", ["p.keep"], ["child", "other"])
	Parent["clear_exclude"] := ["p.clear"]
	Parent["action_parameters"] := Map("restore", "remove", "domains", ["d1"])
	Parent["preset"] := "preset-owner"
	Scopes := Map("parent", Parent, "child", _TMRV_Scope("c", ["c.keep"]), "other", _TMRV_Scope("o"),
		"loop", _TMRV_Scope("l", [], ["loop"]), "badpolicy", _TMRV_Scope("x"), "badpreset", _TMRV_Scope("y"))
	Scopes["badpolicy"]["action_parameters"] := Map("restore", "keep", "domains", [])
	Scopes["badpreset"]["preset"] := ""
	_TMRV_WithScopes(Scopes, _TMRV_AssertCollect)
}

_TMRV_Join(List) {
	Text := ""
	for Item in List
		Text .= (A_Index > 1 ? "," : "") . Item
	return Text
}

_TMRV_AssertCollect() {
	Prefixes := [], Excluded := [], Kept := [], Presets := Map(), Domains := Map()
	ManifestCollectScope("parent", Prefixes, Excluded, Map(), Map(), Presets, Domains, Kept)
	AssertEqual("p,c,o", _TMRV_Join(Prefixes), "a scope, then its children in order")
	AssertEqual("p.keep,c.keep", _TMRV_Join(Excluded))
	AssertEqual("p.clear", _TMRV_Join(Kept))
	AssertEqual("preset-owner", Presets["parent"])
	AssertEqual(1, Presets.Count)
	AssertTrue(Domains.Has("d1"))
	Visiting := Map()
	ManifestCollectScope("other", [], [], Visiting)
	AssertEqual(0, Visiting.Count, "a finished scope may be visited again")
	AssertThrows(() => ManifestCollectScope("loop", [], [], Map()), "a cycle is refused")
	AssertThrows(() => ManifestCollectScope("absent", [], [], Map()), "an unknown scope is refused")
	AssertThrows(() => ManifestCollectScope("badpolicy", [], [], Map()), "only removal restores parameters")
	AssertThrows(() => ManifestCollectScope("badpreset", [], [], Map()), "an unnamed preset owner")
}
Test("manifest reader: a scope collects its own and its children's rules once", _TMRV_Collect)

_TMRV_Domain() {
	AssertEqual("", ManifestScopeParameterDomain("p", Map()), "no owner, no domain")
	Owners := Map("action_parameter_domain", (Path) => Path == "mine" ? "dom" : 0)
	AssertEqual("dom", ManifestScopeParameterDomain("mine", Owners))
	AssertEqual("", ManifestScopeParameterDomain("other", Owners), "zero means not mine")
	AssertThrows(() => ManifestScopeParameterDomain("p", []), "owners are a Map")
	AssertThrows(() => ManifestScopeParameterDomain("p", Map("action_parameter_domain", 5)), "owner must call")
	AssertThrows(() => ManifestScopeParameterDomain("p", Map("action_parameter_domain", (*) => 1)),
		"a truthy number is no domain")
}
Test("manifest reader: action-parameter ownership is asked, never guessed", _TMRV_Domain)

_TMRV_Recommendation() {
	global _MANIFEST_PATH_INDEX
	Saved := _MANIFEST_PATH_INDEX
	try {
		_MANIFEST_PATH_INDEX := Map("hotstrings.distances_reduction.qu", Map("recommended", Map("enabled", false)),
			"hotstrings.rolls.hc", Map("recommended", "plain"))
		Definition := Map("prefix", "hotstrings.modules", "recommended_from", "hotstrings", "recommended", "own")
		AssertEqual(false, ManifestDynamicRecommendation(Definition,
			"hotstrings.modules.distancesreduction.qu"), "a table row recommends its switch")
		AssertEqual("plain", ManifestDynamicRecommendation(Definition, "hotstrings.modules.rolls.hc"))
		AssertEqual("own", ManifestDynamicRecommendation(Definition, "hotstrings.modules.rolls.none"),
			"an unknown section keeps the definition's value")
		AssertEqual("own", ManifestDynamicRecommendation(Definition, "hotstrings.modules.Rolls.hc"),
			"group ids are compared with their case")
		AssertEqual("own", ManifestDynamicRecommendation(Map("recommended", "own"), "anything"))
	} finally _MANIFEST_PATH_INDEX := Saved
}
Test("manifest reader: a dynamic leaf recommends what its catalogue row recommends", _TMRV_Recommendation)

_TMRV_ConfigRow() {
	Row := ManifestConfigRow("a.b.c", "v")
	AssertEqual("a.b", Row.Section)
	AssertEqual("c", Row.Key)
	AssertEqual("v", Row.Value)
	AssertFalse(Row.HasOwnProp("Delete"))
	Gone := ManifestConfigRow("a.c", "v", true)
	AssertEqual(1, Gone.Delete)
	AssertFalse(Gone.HasOwnProp("Value"))
	AssertThrows(() => ManifestConfigRow("lonely", 1), "a path needs a section and a key")
	AssertThrows(() => ManifestConfigRow("a..b", 1), "an empty segment is refused")
}
Test("manifest reader: a configuration row splits its section from its key", _TMRV_ConfigRow)
