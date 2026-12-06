; hotstrings/ui/menu/switches.ahk

; ==============================================================================
; MODULE: Hotstring Scope Menu Bindings
; DESCRIPTION:
; Standard category submenus bind the shared explicit commands to the category
; selection owner. A language checkbox switches its categories' gates and
; sections together; the Hotstrings menu has no whole-tree control. Native providers supply source files and section data;
; the shared declaration and renderer own category row labels and ordering.
; ==============================================================================

#Include %A_LineFile%\..\..\..\..\_generated\config_keys.ahk
#Include %A_LineFile%\..\order.ahk





; ========================================
; ========================================
; ======= 1/ What « all on » means =======
; ========================================
; ========================================

; The v2 feature paths the manifest declares under one hotstring section: the
; set its batched « all sections » writers switch.
_HS_SectionPaths(V2Section) {
	Paths := []
	for _, Entry in ManifestFeaturesForSection(V2Section)
		Paths.Push(Entry["path"])
	return Paths
}

; True when every path is enabled. An empty list is not « all on »: there is
; nothing the checkbox could have switched on.
_HS_PathsAllEnabled(Paths) {
	if (Paths.Length == 0)
		return false
	for _, V2Path in Paths {
		State := ReadFeatureStateV2(V2Path)
		if !(State.Has("enabled") and State["enabled"])
			return false
	}
	return true
}

; Section selection remains independent of the scope's runtime master.
_HS_ScopeAllOn(Gates, Paths) {
	if (Gates.Length == 0)
		return false
	return _HS_PathsAllEnabled(Paths)
}

; A language switch sets its category gates with its sections, so it reads
; ticked only when both are on, as the Lua drivers' language switch does: a pack
; whose sections were ticked behind closed gates showed 0 and a ticked switch
; whose click switched everything off.
_HS_LanguageAllOn(Gates, Paths) {
	if !_HS_ScopeAllOn(Gates, Paths)
		return false
	for Gate in Gates
		if !IsCategoryGated(Gate)
			return false
	return true
}





; ===========================
; ===========================
; ======= 2/ The rows =======
; ===========================
; ===========================

/**
 * Builds the declared file command through its existing native opening owner.
 * @param {String} TomlPath Captured category source.
 * @param {Func|Integer} OpenFn Native opening callback, or 0 for Run.
 * @returns {Map} Shared command provider data.
 */
_HS_CategoryFileRow(TomlPath, OpenFn := 0) {
	if OpenFn is Integer && OpenFn == 0
		OpenFn := _MakeOpenFileFn(TomlPath)
	if !HasMethod(OpenFn, "Call")
		return false
	return MenuRenderer_CommandRow("hotstring_file_commands", MenuCommand.HOTSTRING_FILE_OPEN,
		Map(MenuCommand.HOTSTRING_FILE_OPEN, OpenFn),
		Map("hotstring_file_ready", (*) => FileExist(TomlPath) != ""))
}

; The « all sections » checkbox of one scope. A click switches everything to the
; other side through ``Apply(Bool)``, the scope's batched writer. Every write
; rebuilds the tray, so the state captured here is the one the click acts on.
_HS_AllSectionsRow(AllOn, Apply) {
	return MenuRenderer_CheckRow("hotstring_scope_checkbox", MenuCommand.HOTSTRING_SCOPE_ALL_SECTIONS,
		Map(MenuCommand.HOTSTRING_SCOPE_ALL_SECTIONS, (*) => Apply(!AllOn)),
		Map("hotstring_scope_all_on", (*) => AllOn ? true : false))
}

; Announces a committed « all sections » switch; a refused one stays silent, the
; writer having reported it.
; @param Label {String} Display name of the scope.
; @param Enabled {Boolean} The asked state.
; @param Applied {Integer} What the scope's writer answered.
; @returns {Integer} Applied, for the row's caller.
_HS_SelectionNotice(Label, Enabled, Applied) {
	if Applied
		NotifyFeature(Label, Enabled)
	return Applied
}

; A bundled category's « check all » / « uncheck all »: its own sections and gate.
_HS_CategorySelectionApply(Targets, Enabled) {
	if Targets.Length != 1
		throw ValueError("A category submenu selects exactly its own category.")
	Applied := ToggleCategoryAllSections(Targets[1], Enabled)
	if Applied
		NotifyFeature(GetCategoryTitle(Targets[1]), Enabled)
	return Applied
}

/**
 * Builds one category through the shared command and provider declaration.
 * @param {String} V1Cat Native category id.
 * @param {String} TomlPath The category's resolved bundled source.
 * @param {Array} Sections Native section rows, in source order.
 * @param {Func} Apply The submenu's selection transaction (Targets, Enabled).
 * @param {Menu} TargetMenu Optional empty native menu held by repaint callbacks.
 * @returns {Menu} The rendered category submenu.
 */
_HS_CategoryMenu(V1Cat, TomlPath, Sections, Apply := _HS_CategorySelectionApply, TargetMenu := unset) {
	Commands := Map(
		MenuCommand.HOTSTRING_CATEGORY_ENABLE_ALL, (*) => Apply([V1Cat], true),
		MenuCommand.HOTSTRING_CATEGORY_DISABLE_ALL, (*) => Apply([V1Cat], false))
	Providers := Map(
		"hotstring_category_file", (*) => FileExist(TomlPath)
			? [_HS_CategoryFileRow(TomlPath)] : [],
		"hotstring_category_sections", (*) => Sections)
	return MenuRenderer_Build("hotstring_category_menu", "Hotstrings", "", "", Providers, Commands, "",
		IsSet(TargetMenu) ? TargetMenu : unset)
}

; The « all sections » checkbox that opens a language submenu, for every section
; of every category of the pack — the scope ToggleLanguageAllSections switches.
_HS_LanguageSwitchRow(Pack) {
	Gates := []
	Paths := []
	for _, Cat in Pack["categories"] {
		Gates.Push(Cat["v1"])
		for _, V2Path in _HS_SectionPaths("hotstrings." . Cat["v2"])
			Paths.Push(V2Path)
	}
	return _HS_AllSectionsRow(_HS_LanguageAllOn(Gates, Paths),
		((p) => (Bool) => _HS_SelectionNotice(HotstringsLanguageName(p["locale"]), Bool,
			ToggleLanguageAllSections(p, Bool)))(Pack))
}
