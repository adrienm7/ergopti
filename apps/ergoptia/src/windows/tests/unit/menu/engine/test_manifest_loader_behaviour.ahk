; tests/unit/menu/engine/test_manifest_loader_behaviour.ahk

; ==============================================================================
; MODULE: Menu Manifest Loader Behaviour Tests
; DESCRIPTION:
; menu/engine/manifest.ahk turns the shared manifest into the lists the tray
; uses. A synthetic parsed root, or a private manifest file, stands in for the
; shipped one so each filter and fallback is observable.
; ==============================================================================

#Requires AutoHotkey v2.0

; Runs Body with the parsed root and the derived caches replaced.
_TMLB_WithRoot(Root, Body) {
	global _MM_MANIFEST_ROOT_CACHE, _MM_MANIFEST_STAMP, _MM_HOTSTRING_GROUPS_CACHE, _MM_DEBUG_MENU_CACHE
	Saved := [_MM_MANIFEST_ROOT_CACHE, _MM_MANIFEST_STAMP, _MM_HOTSTRING_GROUPS_CACHE, _MM_DEBUG_MENU_CACHE]
	try {
		_MM_MANIFEST_ROOT_CACHE := Root
		_MM_HOTSTRING_GROUPS_CACHE := false
		_MM_DEBUG_MENU_CACHE := false
		Body.Call()
	} finally {
		_MM_MANIFEST_ROOT_CACHE := Saved[1], _MM_MANIFEST_STAMP := Saved[2]
		_MM_HOTSTRING_GROUPS_CACHE := Saved[3], _MM_DEBUG_MENU_CACHE := Saved[4]
	}
}

_TMLB_Join(List) {
	Text := ""
	for Item in List
		Text .= (A_Index > 1 ? "," : "") . Item
	return Text
}

_TMLB_Ids(Rows) {
	Ids := []
	for Row in Rows
		Ids.Push(Row["id"])
	return _TMLB_Join(Ids)
}

_TMLB_Groups() {
	Root := Map("hotstring_category_keys", Map("a", "KeyA", "b", "KeyB", "c", "KeyC", "d", "KeyD"),
		"hotstring_groups", Map("standard", ["a", "b", 5, "unmapped"], "ergopti", ["c"], "dynamic", ["d"]))
	_TMLB_WithRoot(Root, _TMLB_AssertGroups.Bind(Root))
}

_TMLB_AssertGroups(Root) {
	Groups := MenuManifest_LoadHotstringGroups()
	AssertEqual("KeyA,KeyB", _TMLB_Join(Groups.standard), "non-strings and unmapped ids are dropped, order kept")
	AssertEqual("KeyC", _TMLB_Join(Groups.ergopti))
	AssertEqual("KeyD", _TMLB_Join(Groups.dynamic))
	AssertEqual("KeyA,KeyB,KeyC,KeyD", _TMLB_Join(Groups.all), "all is standard, then ergopti, then dynamic")
	Root["hotstring_groups"]["ergopti"] := ["a"]
	AssertEqual("KeyC", _TMLB_Join(MenuManifest_LoadHotstringGroups().ergopti), "the derived lists are cached")
	MenuManifest_InvalidateCache()
	AssertEqual("KeyA", _TMLB_Join(MenuManifest_LoadHotstringGroups().ergopti),
		"invalidation re-reads the parsed root")
}
Test("menu manifest: hotstring groups resolve ids to feature keys and are cached until invalidated", _TMLB_Groups)

_TMLB_GroupFallbacks() {
	_TMLB_WithRoot(Map("hotstring_category_keys", Map("x", "X"),
		"hotstring_groups", Map("standard", [], "ergopti", ["nope"], "dynamic", "text")), _TMLB_AssertPerGroup)
	_TMLB_WithRoot(Map("hotstring_groups", Map()), _TMLB_AssertWholeFallback)
	_TMLB_WithRoot(Map("hotstring_category_keys", Map("x", "X")), _TMLB_AssertWholeFallback)
}

_TMLB_AssertPerGroup() {
	Groups := MenuManifest_LoadHotstringGroups()
	AssertEqual("DistancesReduction,Autocorrection,MagicKey", _TMLB_Join(Groups.standard), "an empty list")
	AssertEqual("SFBsReduction,Rolls", _TMLB_Join(Groups.ergopti), "a list resolving to nothing")
	AssertEqual("DynamicHotstrings", _TMLB_Join(Groups.dynamic), "a value that is not a list")
}

_TMLB_AssertWholeFallback() {
	global _MM_HOTSTRING_GROUPS_CACHE
	Groups := MenuManifest_LoadHotstringGroups()
	AssertEqual("DistancesReduction,Autocorrection,MagicKey,SFBsReduction,Rolls,DynamicHotstrings",
		_TMLB_Join(Groups.all), "a missing block gives the whole fallback")
	AssertEqual(false, _MM_HOTSTRING_GROUPS_CACHE, "a failure is not pinned for the session")
}
Test("menu manifest: each missing hotstring block or list has its own fallback", _TMLB_GroupFallbacks)

_TMLB_DebugMenu() {
	Root := Map("debug_menu", [Map("id", "everywhere"), Map("id", "mine", "platforms", ["hs", "ahk"]),
		Map("id", "theirs", "platforms", ["hs", "linux"]), Map("id", ""), Map("platforms", ["ahk"]),
		"not a map", Map("id", "---")])
	_TMLB_WithRoot(Root, _TMLB_AssertDebug.Bind(Root))
}

_TMLB_AssertDebug(Root) {
	Rows := MenuManifest_LoadDebugMenu()
	AssertEqual("everywhere,mine,---", _TMLB_Ids(Rows),
		"rows of other platforms and rows without an id are dropped")
	Root["debug_menu"] := [Map("id", "later")]
	AssertEqual("everywhere,mine,---", _TMLB_Ids(MenuManifest_LoadDebugMenu()), "cached")
	MenuManifest_InvalidateCache()
	AssertEqual("later", _TMLB_Ids(MenuManifest_LoadDebugMenu()))
}
Test("menu manifest: the debug menu keeps only the rows this platform draws", _TMLB_DebugMenu)

_TMLB_DebugFallbackFor(Root) {
	_TMLB_WithRoot(Root, _TMLB_AssertDebugFallback)
}

_TMLB_AssertDebugFallback() {
	Rows := MenuManifest_LoadDebugMenu()
	AssertEqual(20, Rows.Length)
	AssertEqual(MenuCommand.REPORT_BUG, Rows[1]["id"])
	AssertEqual(MenuCommand.KEY_HISTORY, Rows[Rows.Length]["id"])
}

_TMLB_DebugFallbacks() {
	_TMLB_DebugFallbackFor(Map())
	_TMLB_DebugFallbackFor(Map("debug_menu", []))
	_TMLB_DebugFallbackFor(Map("debug_menu", "text"))
	_TMLB_DebugFallbackFor(Map("debug_menu", [Map("id", "x", "platforms", ["hs"])]))
	AssertEqual(20, _MM_DebugFallback().Length, "the built-in order has every row")
}
Test("menu manifest: an unusable debug_menu array falls back to the built-in order", _TMLB_DebugFallbacks)

_TMLB_Dot() {
	_TMLB_WithRoot(Map("top_level", ["---", Map("id", "other"),
		Map("id", "llm", "health_dot", Map("ready", "G", "warming", "Y"))]), _TMLB_AssertDot)
	_TMLB_WithRoot(Map("top_level", [Map("id", "llm")]), () => AssertEqual("", MenuManifest_HealthDot("ready"),
		"no declared table gives no glyph"))
}

_TMLB_AssertDot() {
	AssertEqual("G", MenuManifest_HealthDot("ready"))
	AssertEqual("Y", MenuManifest_HealthDot("warming"))
	AssertEqual("", MenuManifest_HealthDot("unreachable"), "an undeclared status has no glyph")
}
Test("menu manifest: the health dot comes from the top-level table", _TMLB_Dot)

_TMLB_TopLevel() {
	Rows := [Map("id", "a"), Map("id", "b")]
	_TMLB_WithRoot(Map("top_level", Rows), () => AssertTrue(MenuManifest_LoadTopLevel() == Rows,
		"the whole array, separators and platforms untouched"))
	_TMLB_WithRoot(Map("top_level", "x"), () => AssertEqual(0, MenuManifest_LoadTopLevel().Length))
	_TMLB_WithRoot(Map(), () => AssertEqual(0, MenuManifest_LoadTopLevel().Length))
}
Test("menu manifest: the top level is the declared array or nothing", _TMLB_TopLevel)

; A private shared folder: the real accessor reads it, so the failure paths run.
_TMLB_FromFile() {
	global _SharedDir
	Saved := _SharedDir
	Dir := A_Temp . "\menu_tmlb_" . A_TickCount
	DirCreate(Dir . "\menu\_generated")
	File := Dir . "\menu\_generated\menu_manifest.json"
	try {
		_SharedDir := Dir
		_TMLB_WithRoot(false, _TMLB_AssertFile.Bind(File))
	} finally {
		_SharedDir := Saved
		DirDelete(Dir, true)
	}
}

_TMLB_AssertFile(File) {
	AssertEqual(false, _MM_GetManifestRoot(), "a missing manifest is no root")
	AssertEqual("", MenuManifest_SourceStamp(), "and has no stamp")
	AssertEqual(0, MenuManifest_LoadTopLevel().Length)
	FileAppend("", File)
	AssertEqual(false, _MM_GetManifestRoot(), "an empty manifest is no root")
	FileDelete(File)
	FileAppend("[1]", File, "UTF-8")
	AssertEqual(false, _MM_GetManifestRoot(), "a root that is not an object is refused")
	FileDelete(File)
	FileAppend('{"first":1}', File, "UTF-8")
	Root := _MM_GetManifestRoot()
	AssertTrue(Root is Map, "a failure was not cached: the repaired file is read")
	AssertEqual(1, Root["first"])
	AssertEqual(FileGetTime(File, "M"), MenuManifest_SourceStamp())
	FileDelete(File)
	FileAppend('{"first":2}', File, "UTF-8")
	AssertEqual(1, _MM_GetManifestRoot()["first"], "a successful decode is kept for the process")
}
Test("menu manifest: the file is read once, and a failure is retried", _TMLB_FromFile)

_TMLB_MapGet() {
	AssertEqual(1, _MM_MapGet(Map("k", 1), "k", 9))
	AssertEqual(9, _MM_MapGet(Map("k", 1), "z", 9))
	AssertEqual(9, _MM_MapGet("text", "k", 9))
	AssertEqual("", _MM_MapGet(Map(), "k"))
}
Test("menu manifest: a safe read returns the default for a missing key or a non-map", _TMLB_MapGet)
