; tests/unit/menu/engine/test_manifest_loader_boundaries.ahk

; ==============================================================================
; MODULE: Menu Manifest Loader Boundary Tests
; DESCRIPTION:
; What menu/engine/manifest.ahk starts with, how it reads the file, and what it
; says and answers when the manifest cannot be read at all.
; ==============================================================================

#Requires AutoHotkey v2.0

; What a freshly started instance holds, read before any test can change it.
global _TMLX_AtStart := {Debug: _MM_DEBUG_MENU_CACHE}

; Runs Body with an empty shared folder of its own; File is where its manifest goes.
_TMLX_WithFolder(Body) {
	global _SharedDir
	Saved := _SharedDir
	Dir := A_Temp . "\menu_tmlx_" . A_ScriptHwnd . "_" . A_TickCount
	DirCreate(Dir . "\menu\_generated")
	try {
		_SharedDir := Dir
		_TMLB_WithRoot(false, () => Body.Call(Dir . "\menu\_generated\menu_manifest.json"))
	} finally {
		_SharedDir := Saved
		DirDelete(Dir, true)
	}
}

_TMLX_NoManifest(File) {
	global _TMLX_AtStart
	AssertEqual(false, _TMLX_AtStart.Debug, "a started instance has read no debug menu")
	Result := Map()
	Lines := _DRB_Logged(() => (Result["groups"] := MenuManifest_LoadHotstringGroups()))
	AssertEqual(1, _DRB_Count(Lines, "Loading hotstring groups from the shared manifest"))
	AssertEqual(1, _DRB_Count(Lines, "Hotstring groups fallback: manifest unavailable."))
	AssertEqual(6, Result["groups"].all.Length, "the built-in groups stand in")
	AssertEqual(20, MenuManifest_LoadDebugMenu().Length, "so does the built-in debug order")
	Lines := _DRB_Logged(() => AssertEqual(0, MenuManifest_LoadTopLevel().Length))
	AssertEqual(1, _DRB_Count(Lines, "menu_manifest.json unreadable"), "an empty tray is an error")
}
Test("menu manifest: without its file the built-in lists stand in, and it is said (menu-manifest-boundaries)",
	(*) => _TMLX_WithFolder(_TMLX_NoManifest))

_TMLX_Reading(File) {
	FileAppend('{"name":"é"}', File, "UTF-8-RAW")
	Held := FileOpen(File, "r-rwd")
	try Lines := _DRB_Logged(() => AssertEqual(false, _MM_GetManifestRoot()))
	finally Held.Close()
	AssertEqual(1, _DRB_Count(Lines, "is empty"), "a file another program holds gives no text")
	Known := []
	_MWT_Override(JsonKnownRoot, (Self, Text, Root) => Known.Push({Text: Text, Root: Root}), _MM_GetManifestRoot)
	Root := _MM_GetManifestRoot()
	AssertEqual("é", Root["name"], "the file is UTF-8, with or without its mark")
	AssertEqual(1, Known.Length, "the decoded text is told once")
	AssertTrue(Known[1].Root == Root && Known[1].Text == '{"name":"é"}')
}
Test("menu manifest: the file is read as UTF-8 and its decoding shared (menu-manifest-boundaries)",
	(*) => _TMLX_WithFolder(_TMLX_Reading))

_TMLX_Groups() {
	Keys := Map("a", "KeyA")
	Lines := _TMLE_Logged(Map("hotstring_category_keys", Keys, "hotstring_groups",
		Map("standard", ["a", 5], "ergopti", ["a", "no_e"], "dynamic", ["a", "no_d"])), MenuManifest_LoadHotstringGroups)
	AssertEqual(2, _DRB_Count(Lines, "No AHK key mapping"), "an id that is no text is not looked up")
	AssertEqual(1, _DRB_Count(Lines, "for id 'no_e' in group 'ergopti'."))
	AssertEqual(1, _DRB_Count(Lines, "for id 'no_d' in group 'dynamic'."))
	Lines := _TMLE_Logged(Map("hotstring_groups", Map()), MenuManifest_LoadHotstringGroups)
	AssertEqual(1, _DRB_Count(Lines, "Hotstring groups fallback: category-key block is missing."))
	Lines := _TMLE_Logged(Map("hotstring_category_keys", Keys), MenuManifest_LoadHotstringGroups)
	AssertEqual(1, _DRB_Count(Lines, "Hotstring groups fallback: group block is missing."))
}
Test("menu manifest: an unmapped id names its group and each load is closed (menu-manifest-boundaries)", _TMLX_Groups)
