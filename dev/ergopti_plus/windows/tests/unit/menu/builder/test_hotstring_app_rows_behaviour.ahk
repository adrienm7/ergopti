; tests/unit/menu/builder/test_hotstring_app_rows_behaviour.ahk

; ==============================================================================
; MODULE: Hotstring Application Rows Behaviour Tests
; DESCRIPTION:
; The two application lists of the hotstrings menu: what each row counts, what a
; click opens and exactly what a picker save writes.
; ==============================================================================

#Requires AutoHotkey v2.0

_THAR_WithLocale(Body) {
	global _I18nCache, _I18nCacheLoaded
	SavedCache := _I18nCache, SavedLoaded := _I18nCacheLoaded
	try {
		_I18nCache := Map("menu.hotstrings.disabled_apps", "Without", "menu.metrics.disabled_in_label", "%d app%s off",
			"menu.hotstrings.personal_only_apps", "Personal only", "menu.hotstrings.personal_only_in_label",
			"%d limited%s")
		_I18nCacheLoaded := true
		Body.Call()
	} finally {
		_I18nCache := SavedCache
		_I18nCacheLoaded := SavedLoaded
	}
}

_THAR_Labels() {
	Open := (*) => "opened"
	Rows := _HS_DisabledAppRows([], Open)
	AssertEqual(1, Rows.Length)
	AssertEqual("Without", Rows[1]["label"], "an empty list is the title")
	AssertEqual("opened", Rows[1]["action"].Call())
	AssertEqual("1 app off", _HS_DisabledAppRows(["a"], Open)[1]["label"])
	AssertEqual("2 apps off", _HS_DisabledAppRows(["a", "b"], Open)[1]["label"])
	AssertEqual("Personal only", _HS_PersonalOnlyAppRows([], Open)[1]["label"])
	AssertEqual("1 limited", _HS_PersonalOnlyAppRows(["a"], Open)[1]["label"])
	AssertEqual("3 limiteds", _HS_PersonalOnlyAppRows(["a", "b", "c"], Open)[1]["label"])
	AssertTrue(HasMethod(_HS_DisabledAppRows([])[1]["action"], "Call"), "the default action is a callable")
}
Test("hotstring app rows: each row is its title, or its count with the plural",
	(*) => _THAR_WithLocale(_THAR_Labels))

_THAR_Listed() {
	Source := Map("hotstrings", Map(ConfigLeaf.DISABLED_APPS, ["x.exe"], ConfigLeaf.PERSONAL_ONLY_APPS, "bad"))
	Apps := HotstringListedApps(ConfigLeaf.DISABLED_APPS, Source)
	AssertEqual(1, Apps.Length)
	AssertEqual("x.exe", Apps[1])
	AssertEqual(0, HotstringListedApps(ConfigLeaf.PERSONAL_ONLY_APPS, Source).Length, "a non-list reads empty")
	AssertEqual(0, HotstringListedApps(ConfigLeaf.DISABLED_APPS, Map()).Length)
	AssertEqual(0, HotstringListedApps(ConfigLeaf.DISABLED_APPS, Map("hotstrings", "x")).Length)
}
Test("hotstring app rows: the listed applications of one leaf", _THAR_Listed)

_THAR_Write() {
	Writes := []
	Writer := (Path, Value) => (Writes.Push([Path, Value]), true)
	AssertEqual(true, _HS_AppListWrite(ConfigLeaf.DISABLED_APPS, ["  Code.EXE ", "", "   ", 5, "b.exe"], Writer))
	AssertEqual(ConfigKey.HOTSTRINGS_DISABLED_APPS, Writes[1][1])
	AssertEqual(2, Writes[1][2].Length, "blanks and non-strings are dropped")
	AssertEqual("code.exe", Writes[1][2][1], "names are trimmed and lowercased")
	AssertEqual("b.exe", Writes[1][2][2])
	AssertEqual(true, _HS_AppListWrite(ConfigLeaf.PERSONAL_ONLY_APPS, [], Writer))
	AssertEqual(ConfigKey.HOTSTRINGS_PERSONAL_ONLY_APPS, Writes[2][1])
	AssertEqual(0, Writes[2][2].Length)
}
Test("hotstring app rows: a picker save writes the cleaned list to its own leaf", _THAR_Write)

_THAR_WriteRefused() {
	AssertEqual(false, _HS_AppListWrite(ConfigLeaf.DISABLED_APPS, ["a"], (*) => false))
	AssertEqual(false, _HS_AppListWrite(ConfigLeaf.DISABLED_APPS, ["a"], (*) => 2), "only a plain true is a write")
	AssertEqual(false, _HS_AppListWrite(ConfigLeaf.DISABLED_APPS, ["a"], (*) => "1"), "a string is no receipt")
	Calls := []
	AssertThrows(() => _HS_AppListWrite(ConfigLeaf.DISABLED_APPS, "a.exe", (*) => Calls.Push(1)),
		"a list is required")
	AssertEqual(0, Calls.Length)
}
Test("hotstring app rows: a refused write is reported, never assumed", _THAR_WriteRefused)
