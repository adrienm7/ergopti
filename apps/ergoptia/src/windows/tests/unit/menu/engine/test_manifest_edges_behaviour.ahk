; tests/unit/menu/engine/test_manifest_edges_behaviour.ahk

; ==============================================================================
; MODULE: Menu Manifest Loader Edge Tests
; DESCRIPTION:
; The lines menu/engine/manifest.ahk logs for each fallback, the built-in debug
; order and the rows the health dot skips.
; ==============================================================================

#Requires AutoHotkey v2.0

_TMLE_Logged(Root, Body) {
	Result := Map()
	_TMLB_WithRoot(Root, () => (Result["lines"] := _DRB_Logged(Body)))
	return Result["lines"]
}

_TMLE_GroupWarnings() {
	Lines := _TMLE_Logged(Map("hotstring_category_keys", Map("a", "KeyA"),
		"hotstring_groups", Map("standard", ["a", "nope"], "ergopti", ["a"], "dynamic", ["a"])),
		MenuManifest_LoadHotstringGroups)
	AssertEqual(1, _DRB_Count(Lines, "No AHK key mapping for id 'nope' in group 'standard'."))
	AssertEqual(1, _DRB_Count(Lines, "Hotstring groups loaded (1 std, 1 ergopti, 1 dynamic)."))
	Lines := _TMLE_Logged(Map("hotstring_groups", Map()), MenuManifest_LoadHotstringGroups)
	AssertEqual(1, _DRB_Count(Lines, "hotstring_category_keys block not found"))
	Lines := _TMLE_Logged(Map("hotstring_category_keys", Map()), MenuManifest_LoadHotstringGroups)
	AssertEqual(1, _DRB_Count(Lines, "hotstring_groups block not found"))
}
Test("menu manifest edges: every fallback and unmapped id is reported", _TMLE_GroupWarnings)

_TMLE_TopLevelErrors() {
	Lines := _TMLE_Logged(Map(), MenuManifest_LoadTopLevel)
	AssertEqual(1, _DRB_Count(Lines, "declares no top_level array"))
	Lines := _TMLE_Logged(Map("debug_menu", [Map("id", "one")]), MenuManifest_LoadDebugMenu)
	AssertEqual(1, _DRB_Count(Lines, "Debug menu order loaded (1 item(s))."))
}
Test("menu manifest edges: an unusable top level is an error", _TMLE_TopLevelErrors)

_TMLE_DebugOrder() {
	Order := ""
	for Row in _MM_DebugFallback()
		Order .= Row["id"] . ","
	Sep := "---,"
	Expected := MenuCommand.REPORT_BUG . "," . MenuCommand.SUGGEST_FEATURE . "," . Sep
		. MenuCommand.DETAILED_LOG . "," . MenuCommand.SHOW_ERROR_DIALOG . "," . Sep
	for Id in [MenuCommand.OPEN_TODAY_LOG, MenuCommand.OPEN_ERROR_LOG, MenuCommand.OPEN_LOGS,
			MenuCommand.EXPORT_LOGS]
		Expected .= Id . ","
	Expected .= Sep
	for Id in [MenuCommand.HEALTHCHECK, MenuCommand.FIELD_REPORT, MenuCommand.SEND_PROBE,
			MenuCommand.HOOK_PROBE, MenuCommand.COMPOSER_CHECK]
		Expected .= Id . ","
	Expected .= Sep . MenuCommand.WINDOW_SPY . "," . MenuCommand.LIST_VARS . "," . MenuCommand.KEY_HISTORY . ","
	AssertEqual(Expected, Order)
}
Test("menu manifest edges: the built-in debug order is the declared one", _TMLE_DebugOrder)

_TMLE_UnreadableFile() {
	global _SharedDir
	Saved := _SharedDir
	Dir := A_Temp . "\menu_tmle_" . A_TickCount
	DirCreate(Dir . "\menu\_generated")
	File := Dir . "\menu\_generated\menu_manifest.json"
	try {
		_SharedDir := Dir
		Lines := _TMLE_Logged(false, _MM_GetManifestRoot)
		AssertEqual(1, _DRB_Count(Lines, "manifest not found at"))
		FileAppend("", File)
		Lines := _TMLE_Logged(false, _MM_GetManifestRoot)
		AssertEqual(1, _DRB_Count(Lines, "is empty"))
		FileDelete(File)
		FileAppend("[1]", File, "UTF-8")
		Lines := _TMLE_Logged(false, _MM_GetManifestRoot)
		AssertEqual(1, _DRB_Count(Lines, "manifest root is not a JSON object"))
		FileDelete(File)
		FileAppend("{broken", File, "UTF-8")
		_TMLB_WithRoot(false, () => AssertEqual(false, _MM_GetManifestRoot(), "undecodable text is no root"))
	} finally {
		_SharedDir := Saved
		DirDelete(Dir, true)
	}
}
Test("menu manifest edges: each unreadable manifest says why", _TMLE_UnreadableFile)

_TMLE_Dot() {
	_TMLB_WithRoot(Map("top_level", ["---", Map("id", "a", "health_dot", "text"),
		Map("id", "llm", "health_dot", Map("ready", "G"))]),
		() => AssertEqual("G", MenuManifest_HealthDot("ready"), "a row that declares no table is skipped"))
}
Test("menu manifest edges: the health dot skips rows without a table", _TMLE_Dot)
