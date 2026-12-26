; tests/unit/menu/engine/test_manifest_descriptions_behaviour.ahk

; ==============================================================================
; MODULE: Manifest Descriptions Behaviour Tests
; DESCRIPTION:
; Which locale key a manifest entry's label comes from, in which order, and what
; the menu shows when no key resolves. A private locale map stands in for the
; catalogue, so each case states exactly which keys exist.
; ==============================================================================

#Requires AutoHotkey v2.0

; Runs Body with the active locale reduced to Entries, then restores it.
_TMDB_WithLocale(Entries, Body) {
	global _I18nCache, _I18nCacheLoaded
	SavedCache := _I18nCache, SavedLoaded := _I18nCacheLoaded
	try {
		_I18nCache := Entries
		_I18nCacheLoaded := true
		Body.Call()
	} finally {
		_I18nCache := SavedCache
		_I18nCacheLoaded := SavedLoaded
	}
}

_TMDB_Label(Entries, DescKey, Path, Expected, What) {
	_TMDB_WithLocale(Entries, () => AssertEqual(Expected, TryMenuLabelFromDescriptionKey(DescKey, Path), What))
}

_TMDB_MenuPrefixedKey() {
	Desc := "menu.layout.base_row"
	_TMDB_Label(Map(Desc, "Direct", "layout.baserow", "Folded"), Desc, "", "Direct",
		"the manifest key itself wins over every derived one")
	_TMDB_Label(Map("layout.base_row", "NoMenu", "layout.baserow", "Folded"), Desc, "", "NoMenu",
		"the menu. prefix is dropped before underscores are folded")
	_TMDB_Label(Map("layout.baserow", "Folded"), Desc, "", "Folded", "the legacy folded form is found")
	_TMDB_Label(Map("x", "Short"), "menu.x", "", "Short", "a one-character key after menu. is still stripped")
	_TMDB_Label(Map("", "Empty", "u", "no"), "menu.", "", "", "a bare « menu. » has nothing to strip")
	_TMDB_Label(Map("other.base_row", "no"), Desc, "", "", "an unrelated key resolves nothing")
}
Test("manifest descriptions: the manifest key, then without menu., then without underscores",
	_TMDB_MenuPrefixedKey)

_TMDB_HotstringSegment() {
	Desc := "menu.hotstrings.rolls.h_c"
	_TMDB_Label(Map("hotstrings.rolls.h_c", "Full", "rolls.h_c", "Short"), Desc, "", "Full",
		"the hotstrings segment is kept while it resolves")
	_TMDB_Label(Map("rolls.h_c", "Short", "rolls.hc", "Folded"), Desc, "", "Short",
		"a category entry drops the hotstrings segment")
	_TMDB_Label(Map("rolls.hc", "Folded"), Desc, "", "Folded", "and folds its underscores")
}
Test("manifest descriptions: hotstring categories are found without the hotstrings segment",
	_TMDB_HotstringSegment)

_TMDB_PathCandidates() {
	_TMDB_Label(Map("hotstrings.rolls.h_c", "Raw"), "", "hotstrings.rolls.h_c", "Raw",
		"an entry without a key is looked up by its path")
	_TMDB_Label(Map("rolls.h_c", "Trimmed", "rolls.hc", "Folded"), "", "hotstrings.rolls.h_c", "Trimmed",
		"the path loses its hotstrings segment")
	_TMDB_Label(Map("rolls.hc", "Folded"), "", "hotstrings.rolls.h_c", "Folded", "then its underscores")
	_TMDB_Label(Map("layout.baserow", "Folded"), "menu.wrong_key", "layout.base_row", "Folded",
		"a non-canonical key falls back to the path")
	_TMDB_Label(Map("menu.layout.a", "Desc", "layout.a", "PathHit"), "menu.layout.a", "layout.a", "Desc",
		"the description key comes before the path")
}
Test("manifest descriptions: the v2 path is the second chain", _TMDB_PathCandidates)

_TMDB_DynamicFamily() {
	Path := "hotstrings.dynamic.date_long_fr"
	_TMDB_Label(Map("dynamichotstrings.date_long_fr", "Long"), "", Path, "Long",
		"the dynamic segment maps to the dynamichotstrings category")
	_TMDB_Label(Map("dynamichotstrings.datelongfr", "Folded"), "", Path, "Folded",
		"with its underscores folded")
	_TMDB_Label(Map("dynamichotstrings.date_long_fr", "Long"), "menu.hotstrings.dynamic.date_long_fr", "",
		"Long", "the manifest key bridges too")
	_TMDB_Label(Map("dynamichotstrings.x", "no"), "", "hotstrings.rolls.x", "",
		"another category never borrows a dynamic label")
}
Test("manifest descriptions: dynamic sections reach the dynamichotstrings keys", _TMDB_DynamicFamily)

_TMDB_Fallbacks() {
	_TMDB_WithLocale(Map(), () => _TMDB_AssertFallbacks())
}

_TMDB_AssertFallbacks() {
	AssertEqual("h_c", MenuLabelFromDescriptionKey("menu.x.y", "hotstrings.rolls.h_c"),
		"the last path segment names an unresolved row")
	AssertEqual("menu.x.y", MenuLabelFromDescriptionKey("menu.x.y", ""), "without a path, the raw key")
	AssertEqual("", MenuLabelFromDescriptionKey("", ""), "nothing at all gives an empty caption")
	Entry := Map("description_key", "menu.x.y", "path", "a.b")
	AssertEqual("b", MenuLabelFromManifestEntry(Entry))
	AssertEqual("", TryMenuLabelFromManifestEntry(Entry), "the Try form never invents a label")
	AssertEqual("menu.x.y", MenuLabelFromManifestEntry(Map("description_key", "menu.x.y")),
		"an entry without a path shows its key")
	AssertEqual("p", MenuLabelFromManifestEntry(Map("path", "p")), "an entry without a key shows its path")
	AssertEqual("", MenuLabelFromManifestEntry("not an entry"))
	AssertEqual("", TryMenuLabelFromManifestEntry(""))
}
Test("manifest descriptions: unresolved rows fall back to their path tail, never crash", _TMDB_Fallbacks)

_TMDB_EntryResolved() {
	_TMDB_WithLocale(Map("layout.baserow", "Base"), () => (
		AssertEqual("Base", MenuLabelFromManifestEntry(Map("description_key", "menu.layout.base_row",
			"path", "layout.base_row"))),
		AssertEqual("Base", TryMenuLabelFromManifestEntry(Map("path", "layout.base_row")))))
}
Test("manifest descriptions: a manifest entry resolves through its key and path", _TMDB_EntryResolved)
