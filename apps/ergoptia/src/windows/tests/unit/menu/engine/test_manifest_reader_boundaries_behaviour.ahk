; tests/unit/menu/engine/test_manifest_reader_boundaries_behaviour.ahk

; ==============================================================================
; MODULE: Manifest Reader Boundary Tests
; DESCRIPTION:
; The reason of each refusal of menu/engine/manifest_reader.ahk, how it cuts and
; quotes a configuration path, and the entries a scope leaves alone, against the
; small synthetic manifest of the accessor tests.
; ==============================================================================

#Requires AutoHotkey v2.0

_MRB_NotLoaded() {
	global FEATURES_MANIFEST
	ManifestEnsureLoaded()
	FEATURES_MANIFEST := unset
	AssertEqual(0, ManifestFeaturesForSection("s").Length, "an index left behind is not a manifest")
	AssertEqual(false, ManifestFindEntryByPath("s.a"))
	AssertEqual("Configuration manifest is unavailable.", _RRA_Message(() => ManifestValueFor("s.a", "default")))
}
Test("manifest reader: a manifest that is gone answers nothing (manifest-reader-boundaries)",
	(*) => _TMRA_With(_MRB_NotLoaded))

_MRB_UnknownPaths() {
	for Path in ["zz", "s.b.none", "s.a.child"]
		AssertEqual("Unknown configuration path: " . Path, _RRA_Message(ManifestValueFor.Bind(Path, "default")))
	AssertEqual("Unknown configuration path: a", _RRA_Message(() => ManifestConfigSparseOperation("", "a", true)),
		"a key without a section is read as it is")
	Strings := "Configuration rows require String section and key identities."
	AssertEqual(Strings, _RRA_Message(() => ManifestConfigSparseOperation(1, "a", true)))
	AssertEqual(Strings, _RRA_Message(() => ManifestConfigSparseOperation("s", 1, true)))
	AssertEqual("A TOML key contains a control character",
		_RRA_Message(() => ManifestConfigSparseOperation('s."a`tb"', "x", true)))
	AssertEqual("Configuration paths require a section and key.", _RRA_Message(() => ManifestConfigRow("alone", 1)))
	AssertEqual("Configuration paths require nonempty segments.", _RRA_Message(() => ManifestConfigRow("a..b", 1)))
	Row := ManifestConfigRow("a.b.", 1)
	AssertEqual("a.b|", Row.Section . "|" . Row.Key, "a path is cut at its last dot")
}
Test("manifest reader: an unknown or malformed path is refused by name (manifest-reader-boundaries)",
	(*) => _TMRA_With(_MRB_UnknownPaths))

_MRB_Dynamic() {
	global FEATURES_MANIFEST
	FEATURES_MANIFEST["features"].Push(Map("path", "s.ab.c", "id", "c", "section", "s.ab", "default", false,
		"recommended", true, "type", "bool"))
	FEATURES_MANIFEST["scopes"]["other"]["dynamic_defaults"] := [
		Map("prefix", "m.mod", "depth", 2, "recommended_from", "s", "default", false, "recommended", false),
		Map("prefix", "m.two", "depth", 2, "default", 0, "recommended", 0)]
	AssertEqual(true, ManifestValueFor("m.mod.a_b.c", "recommended"),
		"a dynamic leaf recommends what its row does, whatever the underscores")
	AssertEqual(false, ManifestValueFor("m.mod.other.c", "recommended"), "else what its namespace does")
	AssertEqual("m.two", ManifestDynamicEntry("m.two.x.y")["prefix"])
	AssertEqual(false, ManifestDynamicEntry("m.two.x."), "an empty last segment names no leaf")
}
Test("manifest reader: a dynamic leaf follows its declared row (manifest-reader-boundaries)",
	(*) => _TMRA_With(_MRB_Dynamic))

_MRB_PersonalRows() {
	Id := PersonalFileDescribe(["notes.toml"])["id"]
	Quoted := '"' . Id . '"'
	Group := ManifestConfigRow("hotstrings.groups." . Quoted, false)
	AssertEqual("hotstrings.groups", Group.Section)
	AssertEqual(Id, Group.Key, "the key is the file's own identity, without its quotes")
	AssertEqual(false, Group.Value)
	AssertFalse(Group.HasOwnProp("Delete"))
	Module := ManifestConfigRow("hotstrings.modules." . Quoted . ".greetings", , true)
	AssertEqual("hotstrings.modules." . Quoted, Module.Section, "a section name keeps its quotes")
	AssertEqual("greetings", Module.Key)
	AssertEqual(1, Module.Delete)
	AssertFalse(Module.HasOwnProp("Value"))
}
Test("manifest reader: the switch of a personal file is one row (manifest-reader-boundaries)", _MRB_PersonalRows)

_MRB_Scopes() {
	global FEATURES_MANIFEST
	Scopes := FEATURES_MANIFEST["scopes"], Prefixes := []
	ManifestCollectScope("all", Prefixes, [], Map())
	AssertEqual("s", _TSCS_Join(Prefixes), "the caller asks only for what it reads")
	AssertEqual("Unknown or cyclic configuration scope: nowhere",
		_RRA_Message(() => ManifestCollectScope("nowhere", [], [], Map())))
	Scopes["other"]["preset"] := ""
	AssertEqual("Invalid configuration preset owner.", _RRA_Message(() => ManifestCollectScope("other", [], [], Map())))
	Scopes["other"]["action_parameters"] := Map("restore", "keep", "domains", [])
	AssertEqual("Unsupported action parameter restoration policy.",
		_RRA_Message(() => ManifestCollectScope("other", [], [], Map())))
	Clear := (Owned) => _RRA_Message(() => ManifestScopeOperations("all", "clear", Owned))
	AssertEqual("Owned scope paths must be an Array.", Clear.Call("s.dyn.x"))
	AssertEqual("Owned configuration paths must be strings.", Clear.Call([5]))
	AssertEqual("Dynamic scope path is not declared: nope.x", Clear.Call(["nope.x"]))
	AssertEqual("Invalid configuration scope operation.", _RRA_Message(() => ManifestScopeOperations("all", "reset")))
	AssertContains(_TMRA_Spell(ManifestScopeOperations("all", "clear")), "s.on=0;")
	Scopes["all"]["clear_exclude"].Push("s.on")
	AssertFalse(InStr(_TMRA_Spell(ManifestScopeOperations("all", "clear")), "s.on"),
		"a clear leaves alone an excluded setting, even one with a value of its own to clear to")
}
Test("manifest reader: a scope refuses by name and leaves its exclusions alone (manifest-reader-boundaries)",
	(*) => _TMRA_With(_MRB_Scopes))

_MRB_Inventory() {
	Ask := (Providers, Owners?) => _RRA_Message(() => ManifestScopeInventory("all", Providers, Owners?))
	AssertEqual("Scope inventory requires named runtime owners.", Ask.Call([]))
	AssertEqual("Invalid scope inventory owner.", Ask.Call(Map("", () => [])))
	AssertEqual("Runtime inventory is unavailable: x", Ask.Call(Map("x", () => "text")))
	Dense := "Runtime inventory requires a dense array of paths: x"
	AssertEqual(Dense, Ask.Call(Map("x", () => [5])))
	AssertEqual(Dense, Ask.Call(Map("x", () => ["s.a", , "s.on"])))
	One := Map("x", () => ["bind.mine"])
	AssertEqual("Scope parameter ownership requires a Map.", Ask.Call(One, 5))
	AssertEqual("Action parameter ownership is unavailable.", Ask.Call(One, Map("action_parameter_domain", 5)))
	AssertEqual("Invalid action parameter domain result.",
		Ask.Call(One, Map("action_parameter_domain", (Path) => 7)))
	Paths := ManifestScopeInventory("all", Map("x", () => ["s.dyn.a", "s.dyn.C", "s.dyn.b", "s.dyn.B"]))
	AssertEqual("s.dyn.B|s.dyn.C|s.dyn.a|s.dyn.b", _TSCS_Join(Paths), "identities are sorted by their exact text")
}
Test("manifest reader: an inventory refuses by name and is sorted by its text (manifest-reader-boundaries)",
	(*) => _TMRA_With(_MRB_Inventory))

_MRB_Tree() {
	global FEATURES_MANIFEST
	FEATURES_MANIFEST["features"].Push(Map("path", "root", "id", "root", "section", "", "default", 3,
		"recommended", 3, "type", "int"),
		Map("path", "s..far.x", "id", "x", "section", "s..far", "default", 4, "recommended", 4, "type", "int"))
	Tree := ManifestBuildFeaturesMap()
	AssertEqual(4, Tree["s"].Get("far", Map()).Get("x", "absent"), "an empty segment opens no level of its own")
	AssertEqual(3, Tree.Get("root", "absent"), "a setting without a section lies at the root")
	FEATURES_MANIFEST["scopes"]["all"]["dynamic_defaults"].Push(Map("prefix", "s.a", "depth", 1))
	AssertEqual("Dynamic namespace s.a crosses a setting that is not a table.",
		_RRA_Message(ManifestBuildFeaturesMap))
}
Test("manifest reader: the tree starts at the root and names a crossed setting (manifest-reader-boundaries)",
	(*) => _TMRA_With(_MRB_Tree))
