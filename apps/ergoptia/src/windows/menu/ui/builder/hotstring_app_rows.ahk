; menu/ui/builder/hotstring_app_rows.ahk

; ==============================================================================
; MODULE: Hotstring Application Rows
; DESCRIPTION:
; The data of the hotstrings menu's hotstring_disabled_apps and
; hotstring_personal_only_apps rows (catalog/common/menu/menu.toml): « Applications
; sans hotstrings » and « Applications limitées aux hotstrings personnels », one
; row each, counting the applications of its list and opening the shared
; application picker (apps/engine/picker.ahk), as the metrics exclusion does.
; GameChatMode_Refresh publishes both lists to the hotstring watcher
; (layouts/engine/keylayout/game_chat_mode.ahk); a game in game mode is off
; without being listed.
; ==============================================================================

#Requires AutoHotkey v2.0

/**
 * The applications of one hotstring list.
 * @param {String} Leaf ConfigLeaf.DISABLED_APPS or ConfigLeaf.PERSONAL_ONLY_APPS.
 * @param {Map} FeaturesSource Feature preferences; the live map when omitted.
 * @returns {Array}
 */
HotstringListedApps(Leaf, FeaturesSource := unset) {
	global Features
	if !IsSet(FeaturesSource)
		FeaturesSource := IsSet(Features) && Features is Map ? Features : Map()
	Section := FeaturesSource.Has("hotstrings") && (FeaturesSource["hotstrings"] is Map) ? FeaturesSource["hotstrings"] : Map()
	List := Section.Get(Leaf, [])
	return (List is Array) ? List : []
}

/**
 * « Applications sans hotstrings »: one row, counted once an application is listed.
 * @param {Array} Apps The list; hotstrings.disabled_apps when omitted.
 * @param {Func} OpenFn Port: the row's action, the application picker by default.
 * @returns {Array} One row.
 */
_HS_DisabledAppRows(Apps := unset, OpenFn := 0) {
	return [_HS_AppListRow(IsSet(Apps) ? Apps : HotstringListedApps(ConfigLeaf.DISABLED_APPS), OpenFn,
		ConfigLeaf.DISABLED_APPS, "menu.hotstrings.disabled_apps", "menu.metrics.disabled_in_label")]
}

/**
 * « Applications limitées aux hotstrings personnels »: the same row on
 * hotstrings.personal_only_apps.
 * @param {Array} Apps The list; the saved one when omitted.
 * @param {Func} OpenFn Port: the row's action, the application picker by default.
 * @returns {Array} One row.
 */
_HS_PersonalOnlyAppRows(Apps := unset, OpenFn := 0) {
	return [_HS_AppListRow(IsSet(Apps) ? Apps : HotstringListedApps(ConfigLeaf.PERSONAL_ONLY_APPS), OpenFn,
		ConfigLeaf.PERSONAL_ONLY_APPS, "menu.hotstrings.personal_only_apps", "menu.hotstrings.personal_only_in_label")]
}

; The row of one list: its title, or its count once an application is listed.
_HS_AppListRow(Apps, OpenFn, Leaf, TitleKey, CountedKey) {
	if !HasMethod(OpenFn, "Call")
		OpenFn := (*) => _HS_OpenAppListPicker(Leaf, TitleKey)
	Count := Apps.Length
	Label := Count > 0
		? StrReplace(StrReplace(t(CountedKey), "%d", Count), "%s", Count > 1 ? "s" : "")
		: t(TitleKey)
	return Map("label", Label, "action", OpenFn)
}

; Opens the shared application picker on one list.
_HS_OpenAppListPicker(Leaf, TitleKey) {
	AppPicker_Show(Map(
		"owner", "hotstrings:" . Leaf,
		"title", t(TitleKey),
		"initial", HotstringListedApps(Leaf),
		"on_save", (Selected, *) => _HS_AppListWrite(Leaf, Selected)))
}

/**
 * Persists one list, then publishes it to the watcher's gate and redraws the tray.
 * @param {String} Leaf ConfigLeaf.DISABLED_APPS or ConfigLeaf.PERSONAL_ONLY_APPS.
 * @param {Array} Selected The executables chosen.
 * @param {Func} WriteFn Port: WriteFn(Path, Value) persists the leaf, true once written.
 * @returns {Boolean} True once written.
 */
_HS_AppListWrite(Leaf, Selected, WriteFn := 0) {
	global Features
	if !(Selected is Array)
		throw TypeError("The applications of a hotstring list must be a list.")
	Path := (Leaf == ConfigLeaf.PERSONAL_ONLY_APPS) ? ConfigKey.HOTSTRINGS_PERSONAL_ONLY_APPS : ConfigKey.HOTSTRINGS_DISABLED_APPS
	List := []
	for App in Selected
		if (App is String) && Trim(App) != ""
			List.Push(StrLower(Trim(App)))
	if HasMethod(WriteFn, "Call")
		Written := WriteFn.Call(Path, List)
	else
		Written := WriteFeatureV2(Features, Path, List)
	if !(Written is Integer) || Written != true
		return false
	try LoggerInfo("Menu", "{1} updated ({2} applications).", Path, List.Length)
	GameChatMode_Refresh()
	if !HasMethod(WriteFn, "Call")
		RebuildTrayMenu()
	return true
}
