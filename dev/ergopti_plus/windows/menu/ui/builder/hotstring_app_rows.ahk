; menu/ui/builder/hotstring_app_rows.ahk

; ==============================================================================
; MODULE: Hotstring Application Rows
; DESCRIPTION:
; The data of the hotstrings menu's hotstring_disabled_apps row
; (_shared/menu/data/menu.toml), « Applications sans hotstrings »: one row
; counting the applications of hotstrings.disabled_apps that opens the shared
; application picker (apps/engine/picker.ahk), as the metrics exclusion does.
; The hotstring watcher reads the list through GameChatMode_HotstringsOn
; (modules/keymap/keylayout/game_chat_mode.ahk), which a game in game mode
; also turns off without being listed.
; ==============================================================================

#Requires AutoHotkey v2.0

/**
 * The applications of hotstrings.disabled_apps.
 * @param {Map} FeaturesSource Feature preferences; the live map when omitted.
 * @returns {Array}
 */
HotstringDisabledApps(FeaturesSource := unset) {
	global Features
	if !IsSet(FeaturesSource)
		FeaturesSource := IsSet(Features) && Features is Map ? Features : Map()
	Section := FeaturesSource.Has("hotstrings") && (FeaturesSource["hotstrings"] is Map) ? FeaturesSource["hotstrings"] : Map()
	List := Section.Get(ConfigLeaf.DISABLED_APPS, [])
	return (List is Array) ? List : []
}

/**
 * « Applications sans hotstrings »: one row, counted once an application is listed.
 * @param {Array} Apps The list; hotstrings.disabled_apps when omitted.
 * @param {Func} OpenFn Port: the row's action, the application picker by default.
 * @returns {Array} One row.
 */
_HS_DisabledAppRows(Apps := unset, OpenFn := 0) {
	if !IsSet(Apps)
		Apps := HotstringDisabledApps()
	if !HasMethod(OpenFn, "Call")
		OpenFn := (*) => _HS_OpenDisabledAppPicker()
	Count := Apps.Length
	Label := Count > 0
		? StrReplace(StrReplace(t("menu.metrics.disabled_in_label"), "%d", Count), "%s", Count > 1 ? "s" : "")
		: t("menu.hotstrings.disabled_apps")
	return [Map("label", Label, "action", OpenFn)]
}

; Opens the shared application picker on hotstrings.disabled_apps.
_HS_OpenDisabledAppPicker() {
	AppPicker_Show(Map(
		"owner", "hotstrings:disabled_apps",
		"title", t("menu.hotstrings.disabled_apps"),
		"initial", HotstringDisabledApps(),
		"on_save", (Selected, *) => _HS_DisabledAppsWrite(Selected)))
}

/**
 * Persists hotstrings.disabled_apps, then publishes it to the watcher's gate
 * and redraws the tray.
 * @param {Array} Selected The executables chosen.
 * @param {Func} WriteFn Port: WriteFn(Path, Value) persists the leaf, true once written.
 * @returns {Boolean} True once written.
 */
_HS_DisabledAppsWrite(Selected, WriteFn := 0) {
	global Features
	if !(Selected is Array)
		throw TypeError("The applications without hotstrings must be a list.")
	List := []
	for App in Selected
		if (App is String) && Trim(App) != ""
			List.Push(StrLower(Trim(App)))
	if HasMethod(WriteFn, "Call")
		Written := WriteFn.Call(ConfigKey.HOTSTRINGS_DISABLED_APPS, List)
	else
		Written := WriteFeatureV2(Features, ConfigKey.HOTSTRINGS_DISABLED_APPS, List)
	if !(Written is Integer) || Written != true
		return false
	try LoggerInfo("Menu", "{1} updated ({2} applications).", ConfigKey.HOTSTRINGS_DISABLED_APPS, List.Length)
	GameChatMode_Refresh()
	if !HasMethod(WriteFn, "Call")
		RebuildTrayMenu()
	return true
}
