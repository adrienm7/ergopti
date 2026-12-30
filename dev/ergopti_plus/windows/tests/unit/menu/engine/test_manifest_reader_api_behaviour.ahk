; tests/unit/menu/engine/test_manifest_reader_api_behaviour.ahk

; ==============================================================================
; MODULE: Manifest Reader Accessor and Operation Tests
; DESCRIPTION:
; Each accessor, value resolution, dynamic namespace, scope operation, inventory
; and the Features tree of menu/engine/manifest_reader.ahk, against a small
; synthetic manifest that stands for the generated one.
; ==============================================================================

#Requires AutoHotkey v2.0

_TMRA_Manifest() {
	Entry := (Path, Id, Section, Default, Recommended, Type := "bool") => Map("path", Path, "id", Id,
		"section", Section, "default", Default, "recommended", Recommended, "type", Type)
	Features := [
		Entry.Call("s.a", "a", "s", false, true),
		Entry.Call("s.b", "b", "s", Map("enabled", false, "delay", 1), Map("enabled", true, "delay", 2), "feature"),
		Entry.Call("s.sub.c", "c", "s.sub", 5, 5, "int"),
		Entry.Call("t.d", "d", "t", true, true),
		Entry.Call("s.keep", "keep", "s", false, true),
		Entry.Call("s.clear", "clear", "s", false, true),
		Entry.Call("s.on", "on", "s", true, true)]
	Features[7]["cleared"] := false
	Dynamic := Map("prefix", "s.dyn", "depth", 1, "default", false, "recommended", true)
	Deep := Map("prefix", "s.deep", "depth", 2, "suffix", "flag", "default", 0, "recommended", 1)
	Scopes := Map("all", Map("prefixes", ["s"], "restore_exclude", ["s.keep", "s.dyn.kept"],
			"clear_exclude", ["s.clear", "s.dyn.held"], "dynamic_defaults", [Dynamic, Deep],
			"action_parameters", Map("restore", "remove", "domains", ["mine"]), "preset", "p"),
		"other", Map("prefixes", ["t"], "restore_exclude", []))
	return Map("version", "9.9", "section_order", ["s", "t"], "sections", Map("s", "S"),
		"features", Features, "scopes", Scopes)
}

; Runs Body with the synthetic manifest and empty lookup indices.
_TMRA_With(Body) {
	global FEATURES_MANIFEST, _MANIFEST_PATH_INDEX, _MANIFEST_SECTION_INDEX
	Saved := [FEATURES_MANIFEST, _MANIFEST_PATH_INDEX, _MANIFEST_SECTION_INDEX]
	try {
		FEATURES_MANIFEST := _TMRA_Manifest()
		_MANIFEST_PATH_INDEX := Map(), _MANIFEST_SECTION_INDEX := Map()
		Body.Call()
	} finally {
		FEATURES_MANIFEST := Saved[1], _MANIFEST_PATH_INDEX := Saved[2], _MANIFEST_SECTION_INDEX := Saved[3]
	}
}

_TMRA_Accessors() {
	global FEATURES_MANIFEST
	AssertTrue(ManifestEnsureLoaded())
	AssertEqual("9.9", ManifestVersion())
	AssertEqual("t", ManifestSectionOrder()[2])
	AssertEqual("S", ManifestSections()["s"])
	AssertEqual(7, ManifestFeatures().Length)
	Section := ManifestFeaturesForSection("s")
	AssertEqual(5, Section.Length)
	AssertEqual("s.a", Section[1]["path"])
	AssertEqual("s.b", Section[2]["path"], "declared order")
	AssertEqual(0, ManifestFeaturesForSection("absent").Length)
	AssertEqual("d", ManifestFindEntryByPath("t.d")["id"])
	AssertEqual(false, ManifestFindEntryByPath("t.none"))
	ManifestEnsureLoaded()
	AssertEqual(5, ManifestFeaturesForSection("s").Length, "the index is built once")
}
Test("manifest reader api: each accessor answers from the loaded manifest", (*) => _TMRA_With(_TMRA_Accessors))

_TMRA_Values() {
	AssertEqual(false, ManifestValueFor("s.a", "default"))
	AssertEqual(true, ManifestValueFor("s.a", "recommended"))
	AssertEqual(1, ManifestValueFor("s.b.delay", "default"), "a child of a table value")
	AssertEqual(2, ManifestValueFor("s.b.delay", "recommended"))
	Table := ManifestValueFor("s.b", "default")
	Table["delay"] := 99
	AssertEqual(1, ManifestValueFor("s.b.delay", "default"), "a returned table is detached")
	AssertThrows(() => ManifestValueFor("s.b.none", "default"), "an unknown child")
	AssertThrows(() => ManifestValueFor("s.a.child", "default"), "a scalar has no child")
	AssertThrows(() => ManifestValueFor("zz.a", "default"))
	AssertThrows(() => ManifestValueFor("zz", "default"))
	AssertEqual(false, ManifestValueFor("s.dyn.x", "default"))
	AssertEqual(true, ManifestValueFor("s.dyn.x", "recommended"))
	AssertEqual(1, ManifestValueFor("s.deep.x.flag", "recommended"))
	AssertEqual(false, ManifestDefaultFor("s.a"))
	AssertEqual(true, ManifestRecommendedFor("s.a"))
	AssertEqual(5, ManifestDefaultFor("s.sub.c"))
}
Test("manifest reader api: a value comes from its entry, its child or its namespace",
	(*) => _TMRA_With(_TMRA_Values))

_TMRA_Dynamic() {
	Found := ManifestDynamicEntry("s.dyn.x")
	AssertEqual("s.dyn", Found["prefix"])
	AssertEqual("s.deep", ManifestDynamicEntry("s.deep.x.flag")["prefix"])
	for Path in ["s.a", "s.b.delay", "s.dyn", "s.dyn.x.y", "s.deep.x.other", "s.deep.flag", "s.dynx.y",
			"s.dyn.", "s.deep..flag", "s.deep.x.", "s.deep..x.flag"]
		AssertEqual(false, ManifestDynamicEntry(Path), Path)
	AssertEqual("s.dyn", ManifestDynamicEntry("s.dyn.a.b", ["s", "dyn", "a.b"])["prefix"],
		"a literal dot inside one segment stays one segment")
	AssertEqual(false, ManifestDynamicEntry("s.dyn.a", ["s", "dyn"]))
	AssertEqual(false, ManifestDynamicEntry("s.dyn.a", ["s", "Dyn", "a"]), "segments compare with their case")
	AssertEqual("s.deep", ManifestDynamicEntry("s.deep.x.flag", ["s", "deep", "x", "flag"])["prefix"])
	AssertEqual(false, ManifestDynamicEntry("s.deep.x.flag", ["s", "deep", "x", "other"]))
}
Test("manifest reader api: a dynamic leaf matches its namespace's prefix, depth and suffix",
	(*) => _TMRA_With(_TMRA_Dynamic))

_TMRA_Equal() {
	AssertTrue(ManifestValuesEqual(1, 1))
	AssertFalse(ManifestValuesEqual(1, 2))
	AssertFalse(ManifestValuesEqual(1, "1"), "types differ")
	AssertFalse(ManifestValuesEqual(1, 1.0))
	AssertTrue(ManifestValuesEqual([1, [2]], [1, [2]]))
	AssertFalse(ManifestValuesEqual([1, 2], [1]))
	AssertFalse(ManifestValuesEqual([1], [1, 2]))
	AssertFalse(ManifestValuesEqual([1], [2]))
	AssertTrue(ManifestValuesEqual(Map("a", 1), Map("a", 1)))
	AssertFalse(ManifestValuesEqual(Map("a", 1), Map("b", 1)))
	AssertFalse(ManifestValuesEqual(Map("a", 1), Map("a", 2)))
	AssertFalse(ManifestValuesEqual(Map("a", 1), Map("a", 1, "b", 2)))
}
Test("manifest reader api: typed values compare in depth", _TMRA_Equal)

_TMRA_Clone() {
	Insensitive := Map()
	Insensitive.CaseSense := false
	Insensitive["K"] := [Map("x", 1)]
	Copy := ManifestCloneValue(Insensitive)
	AssertTrue(Copy.Has("k"))
	Copy["k"][1]["x"] := 2
	AssertEqual(1, Insensitive["K"][1]["x"])
	Switch_ := TOML_Bool(true)
	Cloned := ManifestCloneValue(Switch_)
	AssertTrue(Cloned is TOML_Bool && Cloned != Switch_)
	AssertEqual(Switch_.Value, Cloned.Value)
	AssertEqual("s", ManifestCloneValue("s"))
}
Test("manifest reader api: a cloned value shares nothing mutable", _TMRA_Clone)

_TMRA_Rows() {
	Kept := ManifestSparseOperation("s.a", true)
	AssertEqual(true, Kept.Value)
	AssertFalse(Kept.HasOwnProp("Delete"))
	AssertEqual(1, ManifestSparseOperation("s.a", false).Delete, "the neutral value is not stored")
	Stored := ManifestConfigSparseOperation("s", "a", true)
	AssertEqual("s", Stored.Section)
	AssertEqual("a", Stored.Key)
	AssertEqual(true, Stored.Value)
	AssertEqual(1, ManifestConfigSparseOperation("s", "a", false).Delete)
	Dynamic := ManifestConfigSparseOperation("s.dyn", "x.y", true)
	AssertEqual("x.y", Dynamic.Key, "a literal dot stays in its key")
	AssertEqual(true, Dynamic.Value)
	AssertEqual(1, ManifestConfigSparseOperation("s.dyn", "x", false).Delete)
	AssertThrows(() => ManifestConfigSparseOperation(1, "a", true))
	AssertThrows(() => ManifestConfigSparseOperation("s", 1, true))
	AssertThrows(() => ManifestConfigSparseOperation("", "a", true))
}
Test("manifest reader api: only a difference from the neutral value is stored", (*) => _TMRA_With(_TMRA_Rows))

_TMRA_Spell(Rows) {
	Text := ""
	for Row in Rows
		Text .= Row.Section . "." . Row.Key . (Row.HasOwnProp("Delete") ? "-" : "=" . Row.Value) . ";"
	return Text
}

_TMRA_Operations() {
	Owners := Map("action_parameter_domain", (Path) => Path == "bind.mine" ? "mine"
		: Path == "bind.theirs" ? "theirs" : 0)
	Owned := ["s.dyn.x", "s.dyn.kept", "s.dyn.held", "s.dyn.x", "bind.mine", "bind.mine", "bind.theirs"]
	AssertEqual("s.a=1;s.b.delay=2;s.b.enabled=1;s.sub.c-;s.clear=1;s.on-;s.dyn.x=1;s.dyn.held=1;bind.mine-;",
		_TMRA_Spell(ManifestScopeOperations("all", "recommended", Owned, Owners)))
	AssertEqual("s.a-;s.b.delay-;s.b.enabled-;s.sub.c-;s.keep-;s.on=0;s.dyn.x-;s.dyn.kept-;bind.mine-;",
		_TMRA_Spell(ManifestScopeOperations("all", "clear", Owned, Owners)))
	AssertEqual("t.d-;", _TMRA_Spell(ManifestScopeOperations("other", "clear")))
	AssertEqual("t.d-;", _TMRA_Spell(ManifestScopeOperations("other", "clear", ["s.dyn.x"])),
		"another scope's dynamic leaf is left alone")
	AssertThrows(() => ManifestScopeOperations("all", "reset"), "an unknown mode")
	AssertThrows(() => ManifestScopeOperations("all", "clear", "s.dyn.x"), "owned paths are an Array")
	AssertThrows(() => ManifestScopeOperations("all", "clear", [5]))
	AssertThrows(() => ManifestScopeOperations("all", "clear", ["nope.x"]), "an undeclared path")
}
Test("manifest reader api: a scope operation selects, excludes and clears its own paths",
	(*) => _TMRA_With(_TMRA_Operations))

_TMRA_Plan() {
	Plan := ManifestScopePlan("all", "clear", ["s.dyn.x"])
	AssertEqual("all", Plan.scope)
	AssertEqual("clear", Plan.mode)
	AssertEqual("s.dyn", Plan.operations[Plan.operations.Length].Section)
	AssertEqual(1, Plan.presets.Length)
	AssertEqual("all", Plan.presets[1].scope)
	AssertEqual("p", Plan.presets[1].preset)
	AssertEqual("clear", Plan.presets[1].mode)
	AssertEqual(0, ManifestScopePlan("other", "clear").presets.Length)
}
Test("manifest reader api: a plan names its operations and the presets it needs", (*) => _TMRA_With(_TMRA_Plan))

_TMRA_Inventory() {
	Owners := Map("action_parameter_domain", (Path) => Path == "bind.mine" ? "mine"
		: Path == "bind.theirs" ? "theirs" : 0)
	Providers := Map("one", () => ["s.dyn.z", "t.d", "bind.theirs", "bind.mine"],
		"two", () => ["s.dyn.a", "s.dyn.z", "s.dyn.m", "s.a"])
	Text := ""
	for Path in ManifestScopeInventory("all", Providers, Owners)
		Text .= Path . ";"
	AssertEqual("bind.mine;s.dyn.a;s.dyn.m;s.dyn.z;", Text, "only this scope's identities, sorted once each")
	AssertThrows(() => ManifestScopeInventory("all", []), "providers are named")
	AssertThrows(() => ManifestScopeInventory("all", Map("", () => [])))
	AssertThrows(() => ManifestScopeInventory("all", Map(5, () => [])))
	AssertThrows(() => ManifestScopeInventory("all", Map("x", 5)))
	AssertThrows(() => ManifestScopeInventory("all", Map("x", () => "text")), "an unavailable inventory")
	AssertThrows(() => ManifestScopeInventory("all", Map("x", () => [5])))
	AssertThrows(() => ManifestScopeInventory("all", Map("x", () => ["s.a", , "s.on"])), "a sparse inventory")
	AssertThrows(() => ManifestScopeInventory("all", Map("x", () => ["unknown.path"])),
		"an unknown owner output never passes")
}
Test("manifest reader api: an inventory keeps the scope's identities and refuses the unknown",
	(*) => _TMRA_With(_TMRA_Inventory))

_TMRA_Tree() {
	global FEATURES_MANIFEST
	Tree := ManifestBuildFeaturesMap()
	AssertEqual("t", Tree["section_order"][2])
	AssertEqual(false, Tree["s"]["a"])
	AssertEqual(5, Tree["s"]["sub"]["c"])
	AssertEqual(1, Tree["s"]["b"]["delay"])
	Tree["s"]["b"]["delay"] := 9
	AssertEqual(1, ManifestDefaultFor("s.b.delay"), "the tree shares no default")
	AssertEqual(0, Tree["s"]["dyn"].Count, "a declared namespace is a table even when empty")
	AssertEqual(0, Tree["s"]["deep"].Count)
	FEATURES_MANIFEST["scopes"]["all"]["dynamic_defaults"].Push(Map("prefix", "s.a", "depth", 1))
	AssertThrows(() => ManifestBuildFeaturesMap(), "a namespace cannot cross a setting")
}
Test("manifest reader api: the Features tree nests every section and declared namespace",
	(*) => _TMRA_With(_TMRA_Tree))

_TMRA_NotLoaded() {
	global FEATURES_MANIFEST
	FEATURES_MANIFEST := unset
	Result := Map()
	Lines := _DRB_Logged(() => (Result["loaded"] := ManifestEnsureLoaded()))
	AssertFalse(Result["loaded"])
	AssertEqual(1, _DRB_Count(Lines, "FEATURES_MANIFEST not loaded"))
	AssertEqual("", ManifestVersion())
	AssertEqual(0, ManifestSectionOrder().Length)
	AssertEqual(0, ManifestSections().Count)
	AssertEqual(0, ManifestFeatures().Length)
	AssertEqual(0, ManifestFeaturesForSection("s").Length)
	AssertEqual(false, ManifestFindEntryByPath("s.a"))
	AssertEqual(0, ManifestBuildFeaturesMap().Count)
	AssertThrows(() => ManifestValueFor("s.a", "default"))
	AssertThrows(() => ManifestScopeOperations("all", "clear"))
	AssertThrows(() => ManifestScopeInventory("all", Map()))
}
Test("manifest reader api: without a manifest every accessor answers empty or refuses",
	(*) => _TMRA_With(_TMRA_NotLoaded))
