; menu/ui/builder/submenus.ahk

; ==============================================================================
; MODULE: Tray Menu / Submenu Assembly
; DESCRIPTION:
; InitSubMenus and the dynamic-hotstrings submenu builder plus the per-category enabled/total counters that feed the menu title suffixes.
;
; Split out of menu/ui/tray_menu.ahk (the module split). tray_menu.ahk remains the module
; index: it declares the shared menu globals and #Include-s this file. Every
; function here is hoisted into the global namespace, so load order across the
; menu/*.ahk files is irrelevant.
; ==============================================================================




; Build every consumed SubMenus[X] entry explicitly. The legacy
; ``for Category, Items in Features`` loop that fell back to
; CreateSubMenusRecursive for any category not yet migrated is gone —
; every consumer of SubMenus (the hotstring rendering block in
; initMenu, the Shortcuts + TapHolds tray inserts) reads one of the
; entries built here. Gestures has its own builder (BuildGesturesMenu)
; called directly from initMenu and never touches SubMenus, so it is
; intentionally absent. Layout is built straight into A_TrayMenu by
; initMenu's manifest iteration and also doesn't need a SubMenus slot.
InitSubMenus() {
	global SubMenus, _FLAT_HOTSTRING_V1_CATS, _LegacyTopCategoryMap, _SharedDir
	_HS_PreScanPersonal()
	BootProfile_Mark("MENU/InitSub: prescan personal")
	SubMenus := Map()
	_perfReg := PerfStage_Begin()
	_HS_RegisterLanguageMenuCategories()
	PerfStage_End("Menu.register_language_categories", _perfReg)

	; Flat hotstring categories — order = sections_order from the TOML (which
	; includes "-" separators); falls back to manifest declaration order when
	; the TOML has no sections_order.
	; Fills one flat category. A nested function so a late open reads the live
	; tables of this module, and bound per loop pass: the loop variable is shared.
	BuildCategory(V1Cat, Target) {
		; Native section data keeps the file's order; the shared declaration adds
		; the explicit category commands and optional source-file row.
		TomlPath := HotstringsBundledTomlPath(V1Cat)
		V2Section := _LegacyTopCategoryMap.Has(V1Cat) ? _LegacyTopCategoryMap[V1Cat] : ""
		Rows := []
		_perfCat := PerfStage_Begin()
		if (V2Section != "") {
			Entries := ManifestFeaturesForSection(V2Section)
			; Build a map from the section-name part of the v2 path to its entry
			; so we can look up entries by TOML section name while iterating
			; sections_order (which preserves visual separators).
			EntryBySectionId := Map()
			for _, Entry in Entries {
				; path looks like "hotstrings.rolls.hc" — last segment is the id
				Parts := StrSplit(Entry["path"], ".")
				EntryBySectionId[Parts[Parts.Length]] := Entry
			}
			_perfOrder := PerfStage_Begin()
			SectionsOrder := ReadTomlSectionsOrder(V1Cat, TomlPath)
			PerfStage_End("Menu.cat.sections_order", _perfOrder, SectionsOrder.Length)
			if (SectionsOrder.Length > 0) {
				; Render following TOML sections_order, honouring "-" separators.
				; Extension-owned leaves, including the native replacement choice,
				; are listed under their supplying Hotstrings extension.
				_PrevWasSep := true ; Treat start as a virtual separator to suppress a leading "--"
				for _, SecId in SectionsOrder {
					if (SecId == "-") {
						if !_PrevWasSep {
							Rows.Push(_HS_DeclaredSectionBoundary())
							_PrevWasSep := true
						}
						continue
					}
					; A section an extension binds (Ergopti's repeat corrections) is
					; drawn in that extension's « Hotstrings <name> » submenu instead.
					if HotstringsBoundSections(V1Cat).Has(StrLower(SecId)) {
						continue
					}
					if EntryBySectionId.Has(SecId) {
						Row := MenuRowFromManifest(EntryBySectionId[SecId], V1Cat)
						if (Row != "") {
							Rows.Push(MenuRowEntry_Switch(Row, StrLower(SecId)))
							_PrevWasSep := false
						}
					}
				}
			} else {
				; No sections_order in TOML — fall back to manifest order.
				; Apply the same extension ownership rule when source order is absent.
				for _, Entry in Entries {
					Parts := StrSplit(Entry["path"], ".")
					if HotstringsBoundSections(V1Cat).Has(StrLower(Parts[Parts.Length])) {
						continue
					}
					Row := MenuRowFromManifest(Entry, V1Cat)
					if (Row != "") {
						Rows.Push(MenuRowEntry_Switch(Row, StrLower(Parts[Parts.Length])))
					}
				}
			}
		}
		; A boundary is drawn only between two sections; the last declared group
		; can end in sections an extension draws elsewhere.
		if Rows.Length && Rows[Rows.Length].Get("separator", false)
			Rows.Pop()
		PerfStage_End("Menu.cat.rows", _perfCat, Rows.Length)
		_perfRender := PerfStage_Begin()
		_HS_CategoryMenu(V1Cat, TomlPath, Rows, , Target)
		PerfStage_End("Menu.cat.render", _perfRender, Rows.Length)
	}
	for _, V1Cat in _FLAT_HOTSTRING_V1_CATS {
		SubMenus[V1Cat] := MenuDeferOrBuild(BuildCategory.Bind(V1Cat), "hotstring_category")
		; Per-category attribution. This loop is the largest post-ready boot
		; segment by a wide margin — 1094 ms of a 3406 ms warm boot on 2026-07-30,
		; four times the next one — and it is repaid in FULL on every live tray
		; rebuild via RebuildTrayMenu. Its cost is also wildly variable: 31 ms to
		; 1672 ms across boots that shared a commit, which is an I/O or scheduling
		; signature rather than a CPU one. One aggregate mark cannot tell which
		; category or which phase owns the second, so any optimisation chosen from
		; it would be a guess. Marking each category is the cheap step that turns
		; the next boot log into an answer.
		BootProfile_Mark("MENU/InitSub: flat cat " . V1Cat)
	}
	BootProfile_Mark("MENU/InitSub: flat hotstring submenus")

	; DynamicHotstrings — custom-ordered, with separator + injected editor.
	SubMenus["DynamicHotstrings"] := MenuDeferOrBuild((Target) => _BuildDynamicHotstringsSubmenu(, Target), "dynamic_hotstrings")
	BootProfile_Mark("MENU/InitSub: dynamic submenu")

	; Shortcuts — Accents + WrapTextIfSelected + Modifier combos + transitional Personal.
	SubMenus["Shortcuts"] := MenuDeferOrBuild((Target) => _BuildShortcutsSubmenu(Target), "shortcuts_menu")
	BootProfile_Mark("MENU/InitSub: shortcuts submenu")

	; TapHolds — built from the v2 variant tables in tap_hold_writer.ahk.
	SubMenus["TapHolds"] := MenuDeferOrBuild((Target) => _BuildTapHoldsSubmenu(Target), "tap_holds_menu")
	BootProfile_Mark("MENU/InitSub: tapholds submenu")
}

; Register declared native groups before language additions. A category can move
; from a language pack into a shipped extension while retaining its shared menu
; identity and feature paths. Rebuilds preserve already registered categories.
_HS_RegisterLanguageMenuCategories() {
	global _FLAT_HOTSTRING_V1_CATS, _V1CatToV2CatMap, _LegacyTopCategoryMap
	Groups := MenuManifest_LoadHotstringGroups(), CategoryGroups := _MG_LoadSubCategories()
	for Categories in [Groups.standard, Groups.ergopti] {
		for Category in Categories {
			if _V1CatToV2CatMap.Has(Category)
				continue
			Group := CategoryGroups[Category]
			_FLAT_HOTSTRING_V1_CATS.Push(Category)
			_V1CatToV2CatMap[Category] := Group
			_LegacyTopCategoryMap[Category] := "hotstrings." . Group
		}
	}
	for _, Pack in HotstringsLanguageCategories() {
		for _, Cat in Pack["categories"] {
			if _V1CatToV2CatMap.Has(Cat["v1"])
				continue
			_FLAT_HOTSTRING_V1_CATS.Push(Cat["v1"])
			_V1CatToV2CatMap[Cat["v1"]] := Cat["v2"]
			_LegacyTopCategoryMap[Cat["v1"]] := "hotstrings." . Cat["v2"]
		}
	}
}

; List provider: one row per language pack, labelled with the language's native
; name, opening a submenu with one « all sections » checkbox for the whole
; language followed by that language's category submenus (built by InitSubMenus
; exactly like the neutral categories).
_HS_LanguageRows() {
	global SubMenus
	Rows := []
	IsGated := IsCategoryGated("Hotstrings")
	for _, Pack in HotstringsLanguageCategories() {
		LanguageSwitch := _HS_LanguageSwitchRow(Pack)
		Categories := []
		LanguageTotal := 0
		for _, Cat in Pack["categories"] {
			V1Cat := Cat["v1"]
			if !SubMenus.Has(V1Cat)
				continue
			Total := _HS_GatedCount(IsGated and IsCategoryGated(V1Cat), _CountEnabledForCategory(V1Cat))
			LanguageTotal += Total
			; The family rule of the neutral categories (HS_FamilyChecked): the gate
			; alone drew « Autocorrection (0) » checked in a language whose every
			; section is off, as the English pack after a restore (hotstrings-restore-ticks).
			Categories.Push(MenuRowEntry_Mark(Map(
				"label",   GetCategoryTitle(V1Cat) . " (" . FmtCount(Total) . ")",
				"checked", HS_FamilyChecked(IsCategoryGated(V1Cat), Total),
				"submenu", SubMenus[V1Cat]), Cat["v2"]))
		}
		; The flag is an icon here, as in the language selector: Win32 menus
		; cannot render the flag emoji the Lua drivers put in the label.
		Items := MenuRenderer_TemplateRows("hotstring_language_frame", Map(), Map(), Map(
			"hotstring_language_switch", (*) => LanguageSwitch is Map ? [LanguageSwitch] : [],
			"hotstring_language_categories", (*) => Categories))
		if !(Items is Array) || !(LanguageSwitch is Map)
			continue
		Parents := MenuRenderer_TemplateRows("hotstring_language_parent_windows", Map(), Map(
			"hotstring_language_name", HotstringsLanguageName.Bind(Pack["locale"]),
			"hotstring_language_count", (*) => FmtCount(LanguageTotal),
			"hotstring_language_icon", I18nFlagMenuIcon.Bind(Pack["locale"])),
			Map("hotstring_language_children", Items))
		if Parents is Array
			for Parent in Parents
				Rows.Push(MenuRowEntry_Mark(Parent, Pack["id"]))
	}
	return Rows
}

; Build the DynamicHotstrings submenu directly from the manifest, honouring
; the curated render order in ``_DYNAMIC_HOTSTRINGS_ORDER`` and injecting
; the personal-info editor entry right after the text-expansion item.
_BuildDynamicHotstringsSubmenu(Options := unset, TargetMenu := unset) {
	if !IsSet(Options)
		Options := Map()
	global _LegacyDynamicHotstringsKeyMap, _DYNAMIC_HOTSTRINGS_ORDER
	; The tray module owns these declarations before it includes this builder.
	; A direct caller must supply the same initialized boot model, never an
	; invented order or a private copy of the manifest inventory.
	if !IsSet(_LegacyDynamicHotstringsKeyMap) || !(_LegacyDynamicHotstringsKeyMap is Map)
			|| !IsSet(_DYNAMIC_HOTSTRINGS_ORDER) || !(_DYNAMIC_HOTSTRINGS_ORDER is Array)
		throw Error("Dynamic hotstring menu requires its initialized tray boot model.")
	Rows := []
	for _, V1Id in _DYNAMIC_HOTSTRINGS_ORDER {
		if (V1Id == "-") {
			Rows.Push(_HS_DeclaredSectionBoundary())
			continue
		}
		if !_LegacyDynamicHotstringsKeyMap.Has(V1Id) {
			try LoggerWarn("Menu",
				"DynamicHotstrings: no v2 id for '{1}' — skipped.", V1Id)
			continue
		}
		V2Id := _LegacyDynamicHotstringsKeyMap[V1Id]
		if V2Id == ConfigLeaf.USER_CODE {
			for UserRow in _HS_ProgrammableHotstringRows()
				Rows.Push(UserRow)
			continue
		}
		Entry := ManifestFindEntryByPath("hotstrings.dynamic." . V2Id)
		if (Entry == false) {
			try LoggerWarn("Menu",
				"DynamicHotstrings: no manifest entry for '{1}' — skipped.", V1Id)
			continue
		}
		Row := MenuRowFromManifest(Entry, "DynamicHotstrings")
		if (Row != "")
			Rows.Push(MenuRowEntry_Switch(Row, V2Id))
		if (V1Id == "TextExpansionPersonalInformation") {
			Rows.Push(Map(
				"label",  t("menu.shortcuts.edit_personal_info"),
				"action", PersonalInformationEditor))
		}
	}
	return _HS_CategoryMenu("DynamicHotstrings", "", Rows,
		(_Targets, Enabled) => _HS_SelectionNotice(GetCategoryTitle("DynamicHotstrings"), Enabled,
			ToggleDynamicAllSections(Enabled, Options)), IsSet(TargetMenu) ? TargetMenu : unset)
}

/**
 * Reads the shared boundary before a detached hotstring tree is published.
 * @returns {Map} The admitted inert separator.
 */
_HS_DeclaredSectionBoundary() {
	Rows := MenuRenderer_TemplateRows("hotstrings_parameter_boundary", Map(), Map(), Map())
	if !(Rows is Array) || Rows.Length != 1 || !(Rows[1] is Map)
			|| !Rows[1].Get("separator", false) || Rows[1].Has("action") || Rows[1].Has("submenu")
		throw Error("Declared hotstring section boundary was refused.")
	return Rows[1]
}

; Sum hotstring entries for a flat category (Autocorrection, Rolls, …)
; counting only the sections whose feature toggle is enabled in Features.
; Uses CountTomlSection per v2 section id so disabled sections contribute 0.
_CountEnabledForCategory(V1Cat) {
	global Features, _V1CatToV2CatMap
	if !_V1CatToV2CatMap.Has(V1Cat) {
		return 0
	}
	V2Cat := _V1CatToV2CatMap[V1Cat]
	if !Features["hotstrings"].Has(V2Cat) {
		return 0
	}
	Total := 0
	for V2SecId, FNode in Features["hotstrings"][V2Cat] {
		if (IsObject(FNode) and FNode.Has("enabled") and FNode["enabled"]) {
			Total += CountTomlSection(V1Cat, V2SecId)
		}
	}
	return Total
}
