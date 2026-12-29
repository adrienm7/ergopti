; menu/ui/builder/engine.ahk

; ==============================================================================
; MODULE: Tray Menu / Generic Engine
; DESCRIPTION:
; Generic menu-item builders (manifest-driven and label-driven), letter pickers, dynamic title resolution and the path-based toggle dispatcher shared by every menu category.
;
; Split out of menu/ui/tray_menu.ahk (the module split). tray_menu.ahk remains the module
; index: it declares the shared menu globals and #Include-s this file. Every
; function here is hoisted into the global namespace, so load order across the
; menu/*.ahk files is irrelevant.
; ==============================================================================

; The generated config-key constants; #Include skips a file the entry script
; already loaded, so a unit harness that loads this file alone still resolves them.
#Include %A_LineFile%\..\..\..\..\_generated\config_keys.ahk




; Add a clickable menu item driven entirely by a manifest feature entry —
; no Features v1 lookup. Used by the menu builder for categories that have
; been migrated to consume the manifest directly (Layout first).
;
; ``ManifestEntry`` is a Map from ``ManifestFeaturesForSection`` carrying
; ``path`` (canonical v2), ``id``, ``description_key``, etc. The toggle, state
; read and label are all driven by that v2 path through settings/engine/preferences/feature_io.ahk.
; ``V1CategoryPath`` is the PascalCase top-level category (``Layout``,
; ``Shortcuts``, ``Autocorrection``, …) carried by category builders.
MenuAddItemFromManifest(MenuParent, ManifestEntry, V1CategoryPath) {
	Row := MenuRowFromManifest(ManifestEntry, V1CategoryPath)
	if (Row == "") {
		return
	}
	MenuRenderer_AppendRows(MenuParent, "features", ManifestEntry["path"], [Row])
}

; The SAME feature item as row DATA — label, checkmark, greying and click — for a
; caller that hands its rows to the renderer instead of a Menu object.
;
; This is where the feature row is decided, and MenuAddItemFromManifest above is
; now a two-line wrapper over it. Splitting them is what let the hotstring
; category submenus become data: they were the last caller assembling a native
; Menu one manifest entry at a time, and the rule for a row's tick and its
; greying is far too subtle to be worth a second copy.
;
; Returns "" — never a partial row — when the feature does not resolve.
;
; ``ManifestEntry`` is a Map from ``ManifestFeaturesForSection`` carrying
; ``path`` (canonical v2), ``id``, ``description_key``, etc.
; ``V1CategoryPath`` identifies the owning PascalCase top-level category.
MenuRowFromManifest(ManifestEntry, V1CategoryPath) {
	global Features
	V2Path := ManifestEntry["path"]
	; Skip an item whose feature does not resolve in the live Features Map — it
	; could not be toggled. Features is manifest-derived, so this only trips on a
	; malformed or partial manifest entry.
	if (FeatureLocateV2(Features, V2Path) == false) {
		try LoggerWarn("Menu", "MenuRowFromManifest: '{1}' does not resolve in Features — skipping.", V2Path)
		return ""
	}
	MenuTitle := MenuLabelFromManifestEntry(ManifestEntry)
	; Apply the same runtime substitutions ``GetMenuTitleByPath`` does (count
	; suffix " (N)" for hotstring categories, the live ``{date}`` for dynamic
	; hotstrings entries) so the manifest-driven render is visually identical.
	MenuTitle := _ApplyMenuLabelDynamicSubstitutions(MenuTitle, V2Path)

	State := ReadFeatureStateV2(V2Path)
	Row := Map(
		"label",   MenuTitle,
		"action",  (*) => ToggleFeatureV2(V2Path, MenuTitle),
		"replay_id", _MR_ReplayIdentity("@feature", V2Path),
		"checked", (State.Has("enabled") and State["enabled"]) ? true : false,
		"checked_fn", MenuFeatureRowChecked.Bind(V2Path))

	; The master controls activation; its children remain configurable. Pause
	; greying remains owned by the shared menu renderer.
	; A feature an emulated registry layout replaces is off while one is emulated
	; (core/lifecycle/engine/master_gates.ahk): grey its row and say why, so the unticked box does
	; not read as a setting the user can turn back on.
	SupersededReason := LayoutSupersededReason(ManifestEntry)
	if (SupersededReason != "") {
		Row["disabled"] := true
		Row["label"] := MenuTitle . " (" . t(SupersededReason) . ")"
	}
	return Row
}

; Add a clickable menu item with a pre-resolved label and a canonical v2 path —
; bypasses the manifest+i18n lookup chain in GetMenuTitleByPath. Used by render
; paths that already hold the label string (e.g. personal hotstring sections
; whose descriptions come from the user's personal_hotstrings.toml, and personal
; shortcuts whose descriptions come from _PersonalShortcutsRegistry).
;
; ``V2Path`` is the canonical v2 path of the feature (e.g.
; "hotstrings.personal.<id>", "shortcuts.personal.<name>"); toggles and state
; reads go through settings/engine/preferences/feature_io.ahk. ``MasterCategory`` is the v1 PascalCase
; top-level category carried by the caller (``Hotstrings``,
; ``Shortcuts``).
MenuAddItemWithLabel(MenuParent, V2Path, MenuTitle, MasterCategory) {
	Row := MenuRowWithLabel(V2Path, MenuTitle, MasterCategory)
	if (Row == "") {
		return
	}
	MenuRenderer_AppendRows(MenuParent, "features", V2Path, [Row])
}

; The SAME pre-resolved-label item as row DATA. Twin of MenuRowFromManifest, and
; split from MenuAddItemWithLabel for the same reason: the personal-hotstrings
; sections are the one block whose labels come from the USER's TOML rather than
; the manifest, and they had to stay a hand-built Menu as long as the only way to
; get one of these items was to hand over a Menu to add it to.
;
; Returns "" — never a partial row — when the feature does not resolve.
MenuRowWithLabel(V2Path, MenuTitle, MasterCategory) {
	global Features
	; Mirror MenuRowFromManifest's guard: skip an item whose feature does not
	; resolve in the live Features Map instead of wiring a toggle/Check call that
	; can silently no-op forever (personal-hotstring-live-toggle-seed). This is a
	; defensive backstop — the normal path always seeds the Features node first
	; (see EnsurePersonalHotstringFeature / RegisterPersonalFeature).
	if (FeatureLocateV2(Features, V2Path) == false) {
		try LoggerWarn("Menu", "MenuRowWithLabel: '{1}' does not resolve in Features — skipping.", V2Path)
		return ""
	}
	State := ReadFeatureStateV2(V2Path)
	Row := Map(
		"label",   MenuTitle,
		"action",  (*) => ToggleFeatureV2(V2Path, MenuTitle),
		"replay_id", _MR_ReplayIdentity("@feature", V2Path),
		"checked", (State.Has("enabled") and State["enabled"]) ? true : false,
		"checked_fn", MenuFeatureRowChecked.Bind(V2Path))
	return Row
}

; The live tick of a feature row, read again when its click runs late so a
; delayed toggle never undoes an earlier one (menu-toggle-replay-double-flip).
MenuFeatureRowChecked(V2Path) {
	State := ReadFeatureStateV2(V2Path)
	return (State.Has("enabled") and State["enabled"]) ? true : false
}

; Reads master_gates.hotstring_sub_categories from menu_manifest.json (MG-3).
; Returns the hardcoded defaults when the manifest declares no such override.
_MG_LoadHotstringSubCategories() {
	Default := ["Autocorrection", "DistancesReduction", "SFBsReduction",
		"Rolls", "MagicKey", "DynamicHotstrings", "Personal"]
	; Reuse the menu subsystem's already-parsed, already-cached manifest root
	; instead of decoding the file again. _MasterCategoryFor calls this once per
	; menu item — around a hundred times per build — and a single decode of the
	; 12.5 KB manifest benches at ~44 ms, so this was ~4 s of pure redundant work
	; on every boot and every live menu rebuild.
	;
	; A failed load returns false and has ALREADY been logged as a WARNING by the
	; accessor itself, so the guard below doubles as the read-failure fallback
	; without swallowing the diagnostic. Failures are deliberately not cached
	; there, so a transient error stays retryable. Do NOT log here: this runs
	; ~100 times per build and would emit ~100 identical lines.
	Root := _MR_GetManifestRoot()
	if !(Root is Map) or !Root.Has("master_gates") {
		return Default
	}
	Gates := Root["master_gates"]
	if !(Gates is Map) or !Gates.Has("hotstring_sub_categories") {
		return Default
	}
	Arr := Gates["hotstring_sub_categories"]
	if !(Arr is Array) or Arr.Length == 0 {
		return Default
	}
	return Arr
}

; Resolve the master-toggle category for a given feature path. Sub-Maps
; under Shortcuts (AltGrLAlt / AltGrCapsLock / LAltCapsLock / Personal /
; ScriptControl) inherit the Shortcuts gate; every hotstrings sub-category
; (Autocorrection / DistancesReduction / SFBsReduction / Rolls / MagicKey /
; DynamicHotstrings / Personal) inherits the Hotstrings gate; everything
; else (Layout / TapHolds / ...) maps to its own first segment.
_MasterCategoryFor(FeatureCategoryPath) {
	First := StrSplit(FeatureCategoryPath, ".")[1]
	; Hotstrings master gates all hotstring sub-trees regardless of their
	; top-level Features key (which is the legacy v1 layout — v2 nests
	; everything under [hotstrings.*]).
	; **Category list is single-sourced from menu_manifest.json
	; master_gates.hotstring_sub_categories (MG-3).**
	for _, HotsCat in _MG_LoadHotstringSubCategories() {
		if (HotsCat == First) {
			return "Hotstrings"
		}
	}
	; ``Personal`` is overloaded — both Shortcuts.Personal and the
	; hotstring Personal extension share the name. By position the
	; tray-menu Personal MenuAddItem call comes from BuildPersonalSubmenu
	; which is under the Hotstrings tree, so default Personal to
	; Hotstrings here; Shortcuts.Personal items use the qualified path
	; "Shortcuts.Personal" and First = "Shortcuts" instead.
	if (First == "Personal") {
		return "Hotstrings"
	}
	return First
}

; Build a sub-submenu listing « Par défaut (disposition) » + a-z, with the
; current choice checked (maintainer decision of 2026-12-14). Picking a letter
; overrides the layout on every layout, emulated or not; the default row
; unsets it, so the chords follow the layout: the emulated Ergopti layout's own
; letter, shown on the row, or the accented key unchanged on an OS layout. The
; parent menu entry is checked while a letter is picked, and its label remains
; the canonical "<description><LETTER>" string built by GetMenuTitleByPath.
MenuAddLetterPicker(MenuParent, V2Path, MasterCategory) {
	global Features, _MenuPopulationBuilding
	; Everything — label, state read, letter writes — is driven by the canonical
	; v2 alpha path (e.g. "shortcuts.e_grave"). MasterCategory is the PascalCase
	; gate category used only for greying.
	if (FeatureLocateV2(Features, V2Path) == false) {
		try LoggerWarn("Menu", "MenuAddLetterPicker: '{1}' does not resolve in Features — skipping.", V2Path)
		return
	}
	MenuTitle := GetMenuTitleByPath(V2Path)
	Parts := StrSplit(V2Path, ".")
	CurrentLetter := AccentedShortcutTargetLetter(Parts[Parts.Length])
	IsEnabled := CurrentLetter != ""

	; The layout's own choice, with its letter while an Ergopti layout is emulated.
	LayoutLetter := AccentedShortcutEmulatedLayoutLetter(Parts[Parts.Length])
	DefaultLabel := LayoutLetter != ""
		? StrReplace(t("menu.shortcuts.accented_layout_default_letter"), "{1}", StrUpper(LayoutLetter))
		: t("menu.shortcuts.accented_layout_default")
	Rows := [Map("label", DefaultLabel, "checked", !IsEnabled,
		"action", ((p) => (*) => SetFeatureLetterDefault(p))(V2Path)), Map("separator", true)]

	; 26 letters a-z, displayed uppercase for menu legibility.
	; RegisterMenuItem (instead of LetterMenu.Add) installs the OnMessage
	; dispatcher bypass so clicks survive the AHK 2.0 menu-callback drop.
	loop 26 {
		L := Chr(Ord("a") + A_Index - 1)
		UpperL := StrUpper(L)
		Rows.Push(Map("label", UpperL, "checked", IsEnabled && CurrentLetter == L,
			"action", ((p, l) => (*) => SetFeatureLetter(p, l))(V2Path, L)))
	}
	if _MenuPopulationBuilding is MenuPopulation
		LetterMenu := _MenuPopulationBuilding.Create(Rows, V2Path, 1)
	else {
		LetterMenu := Menu()
		_MR_RenderRows(LetterMenu, Rows, V2Path, 1, 0)
	}

	MenuParent.Add(MenuTitle, LetterMenu)
	if IsEnabled {
		MenuParent.Check(MenuTitle)
	}

}

; Sets the letter that overrides the layout on a feature, live: the write
; publishes Features, and the accented key's chords read the letter at each
; press, with the emulation (RemapKey's press-time letter) or without it
; (AccentedShortcuts_Register's criterion). Before, each pick reloaded the
; driver (menu-live-apply-2026-12-09).
; @param V2Path  Canonical v2 alpha path (e.g. "shortcuts.e_grave").
; @param Letter  The letter its chords send.
; @param RebuildFn {Func} Replaces the tray rebuild in tests.
; @returns {Boolean} False when nothing was committed.
SetFeatureLetter(V2Path, Letter, RebuildFn := 0) {
	global Features
	if !WriteFeatureV2(Features, V2Path . ".letter", Letter)
		return ConfigReportPersistenceFailure("the feature-letter selection")
	LoggerInfo("Menu", "Shortcut '{1}' sends '{2}' from now on, without a reload.", V2Path, Letter)
	return _FeatureLetterFollow(V2Path, RebuildFn)
}

; Unsets a letter-picker feature, live as SetFeatureLetter: the chords then
; follow the layout (the emulated Ergopti layout's letter, or the accented key
; unchanged on an OS layout).
; @param V2Path  Canonical v2 alpha path (e.g. "shortcuts.e_grave").
; @param RebuildFn {Func} Replaces the tray rebuild in tests.
; @returns {Boolean} False when nothing was committed.
SetFeatureLetterDefault(V2Path, RebuildFn := 0) {
	global Features
	if !WriteFeatureV2(Features, V2Path . ".letter", "")
		return ConfigReportPersistenceFailure("the feature-letter reset")
	LoggerInfo("Menu", "Shortcut '{1}' follows the layout again, without a reload.", V2Path)
	return _FeatureLetterFollow(V2Path, RebuildFn)
}

; What a committed letter pick leaves to follow: the key's RemappedList entry,
; the row's cached title (it shows the letter) and the tray.
_FeatureLetterFollow(V2Path, RebuildFn) {
	global _TrayTitleCache
	Parts := StrSplit(V2Path, ".")
	ErgoptiShortcutLetterFollow(Parts[Parts.Length])
	if _TrayTitleCache.Has(V2Path)
		_TrayTitleCache.Delete(V2Path)
	return MenuFollowLiveChange("Menu", RebuildFn)
}

global _TrayTitleCache := Map()

; Forgets every cached title: a change of the emulated layout's shortcuts
; renames the accented letters' rows.
MenuTitlesForget() {
	global _TrayTitleCache
	_TrayTitleCache := Map()
}

; Retrieve a feature title by its canonical v2 path. The label is sourced from
; the manifest entry's ``description_key`` (resolved against the current i18n
; locale via ``TryMenuLabelFromManifestEntry``), with the live letter suffix
; appended for letter-remap features. Only the letter pickers call this now, so
; an unresolved path simply falls back to the path itself.
GetMenuTitleByPath(V2Path) {
	global _TrayTitleCache
	if _TrayTitleCache.Has(V2Path)
		return _TrayTitleCache[V2Path]

	Entry := ManifestFindEntryByPath(V2Path)
	if (Entry == false) {
		Entry := ManifestFindEntryByPath(V2Path . ".enabled")
	}
	if (Entry == false) {
		Entry := ManifestFindEntryByPath(V2Path . ".letter")
	}
	Label := ""
	if (Entry != false) {
		Label := TryMenuLabelFromManifestEntry(Entry)
		if (Label != "") {
			Label := _ApplyMenuLabelDynamicSubstitutions(Label, V2Path)
			if _ManifestEntryHasLetter(Entry) {
				; The picked letter, else the emulated layout's; none on an OS layout.
				Parts := StrSplit(V2Path, ".")
				Letter := AccentedShortcutTargetLetter(Parts[Parts.Length])
				if (Letter == "")
					Letter := AccentedShortcutEmulatedLayoutLetter(Parts[Parts.Length])
				Label := Label StrUpper(Letter)
			}
		}
	}

	if (Label == "")
		Label := V2Path

	_TrayTitleCache[V2Path] := Label
	return Label
}

; Detect whether a manifest entry corresponds to a letter-remap feature —
; used to decide whether to append the live letter suffix to the menu
; title. Two schemas to recognise:
;
;   - Bare-α (default is a Map carrying the ``letter`` key directly).
;   - Split-α / letter pickers (the entry IS the section's ``.letter``
;     child, or an ``.enabled`` child with a sibling ``.letter`` entry).
_ManifestEntryHasLetter(Entry) {
	if !(IsObject(Entry) and Entry.Has("default")) {
		return false
	}
	Def := Entry["default"]
	if (Type(Def) == "Map" and Def.Has("letter")) {
		return true
	}
	if (Entry.Has("section") and Entry["section"] != "") {
		Sibling := ManifestFindEntryByPath(Entry["section"] . ".letter")
		if (Sibling != false) {
			return true
		}
	}
	return false
}

; Apply runtime substitutions to a menu label fresh out of i18n, keyed by the
; canonical v2 manifest path (e.g. "hotstrings.dynamic.date_fr",
; "hotstrings.autocorrection.accents").
_ApplyMenuLabelDynamicSubstitutions(Label, V2Path) {
	; {date} substitution — only the three dynamic-date entries carry it.
	if (InStr(Label, "{date}")) {
		switch V2Path {
			case ConfigKey.HOTSTRINGS_DYNAMIC_DATE_FR:
				Label := StrReplace(Label, "{date}", FormatTime(, "dd/MM/yyyy"))
			case ConfigKey.HOTSTRINGS_DYNAMIC_DATE_LONG_FR:
				Label := StrReplace(Label, "{date}", _DateLongFr())
			case ConfigKey.HOTSTRINGS_DYNAMIC_DATE:
				Label := StrReplace(Label, "{date}", FormatTime(, "yyyy_MM_dd"))
		}
	}
	; Append hotstring entry counts. Bundled hotstring features are
	; "hotstrings.<cat>.<id>"; the TOML loader category drops the underscores
	; from the v2 category (distances_reduction -> distancesreduction).
	Parts := StrSplit(V2Path, ".")
	if (Parts.Length == 3 and Parts[1] == "hotstrings") {
		V2Cat := Parts[2]
		V2SecId := Parts[3]
		switch V2Cat {
			case "autocorrection", ConfigLeaf.DISTANCES_REDUCTION, ConfigLeaf.MAGIC_KEY, "rolls", ConfigLeaf.SFBS_REDUCTION:
				N := CountTomlSection(StrReplace(V2Cat, "_", ""), V2SecId)
				if (N > 0)
					Label := Label . " (" . N . ")"
			case "dynamic":
				N := CountDynamicSection(V2SecId)
				if (N > 0)
					Label := Label . " (" . N . ")"
			default:
				; Language-pack categories resolve their file through the same helper.
				if HotstringsIsLanguageGroup(V2Cat) {
					N := CountTomlSection(V2Cat, V2SecId)
					if (N > 0)
						Label := Label . " (" . N . ")"
				}
		}
	}
	return Label
}

; v2-native toggle dispatcher — driven by a canonical v2 manifest path. Mirrors the
; v1 dispatcher exactly: a live-eligible hotstring section flips its registration
; in-process (no Reload); everything else persists the flip and Reloads. Reads + writes go through settings/engine/preferences/feature_io.ahk, so
; no v1 PascalCase path or rename table is consulted.
; @param V2Path {String} Canonical v2 path of the switch.
; @param Label {String} The row's label for the notice; its manifest title when
;   a caller holds none.
; @param RebuildFn {Func} Replaces the tray rebuild of a live switch in tests.
; @param EmulationFn {Func} Replaces LayoutEmulationFollow in tests.
ToggleFeatureV2(V2Path, Label := "", RebuildFn := 0, EmulationFn := 0) {
	global Features
	if (Label == "")
		Label := GetMenuTitleByPath(V2Path)
	; Fast path: live hotstring section toggle, no Reload (see _HS_TryLiveToggleV2).
	LiveResult := _HS_TryLiveToggleV2(V2Path)
	if LiveResult.handled {
		; A pause refusal was told already: nothing failed to persist.
		if !LiveResult.ok && LiveResult.HasOwnProp("paused")
			return false
		if !LiveResult.ok
			return ConfigReportPersistenceFailure("the live feature toggle '" . V2Path . "'")
		; Every menu toggle is logged with its id and outcome: until now the only
		; trace of a click was a failure, so "I turned it off" could not be checked.
		LiveEnabled := ReadFeatureStateV2(V2Path).Get("enabled", false)
		try LoggerInfo("Menu", "Feature '{1}' toggled live to {2}.", V2Path, LiveEnabled ? "enabled" : "disabled")
		NotifyFeature(Label, LiveEnabled ? true : false)
		return true
	}

	CurrentState := ReadFeatureStateV2(V2Path)
	CurrentEnabled := CurrentState.Has("enabled") and CurrentState["enabled"]
	NewValue := !CurrentEnabled
	; The Ergopti emulation's hotkeys exist whatever its switch; their owner
	; turns them on or off with it (LayoutEmulationFollow).
	Emulation := V2Path == ConfigKey.LAYOUT_ERGOPTI_BASE
	Live := Emulation || FeatureSwitchIsReadAtPress(V2Path)
	try LoggerInfo("Menu", "Feature '{1}' toggled to {2}; {3}.", V2Path,
		NewValue ? "enabled" : "disabled", Live ? "applied live, without a reload" : "reloading to apply")

	Batch := [Map("path", V2Path, "value", NewValue)]
	if (WriteFeatureBatchV2(Features, Batch) != Batch.Length)
		return ConfigReportPersistenceFailure("the feature toggle '" . V2Path . "'")
	; Before a reload: its tray icon goes with the process.
	NotifyFeature(Label, NewValue)
	if Emulation && (HasMethod(EmulationFn, "Call") ? EmulationFn : LayoutEmulationFollow).Call() != true {
		; The refusal is logged by the owner; the boot reads the switch just written.
		try LoggerError("Menu", "Feature '{1}' could not follow live: reloading.", V2Path)
		return ReloadPreservingSuspend()
	}
	if Live
		return MenuFollowLiveChange("Menu", RebuildFn)
	; Still a reload: a switch outside the live hotstring rebuild and outside
	; FeatureSwitchIsReadAtPress (a personal shortcut) is read by hotkeys the
	; boot registers once from it.
	return ReloadPreservingSuspend()
}

; Whether every reader of a switch reads it at the press, so that the write,
; which publishes Features, is all it takes. The AltGr layer's hotkeys are
; registered whatever its switch (RegisterAltGrLayer) and ask it in their
; criteria; the emulated rows are asked by LayoutRowSwitches in every row
; criterion; the selection wrap is asked at each symbol and by its poll
; (census of 2026-12-09, menu-live-apply-2026-12-09). The Ergopti emulation
; itself is not: its hotkeys are turned on or off by their owner
; (LayoutEmulationFollow, ToggleFeatureV2).
; @param V2Path {String} Canonical v2 path of the switch.
; @returns {Boolean}
FeatureSwitchIsReadAtPress(V2Path) {
	static Live := Map(
		"layout." . ConfigLeaf.ERGOPTI_ALT_GR, true,
		ConfigKey.LAYOUT_EMULATE_NUMBER_ROW, true,
		ConfigKey.LAYOUT_EMULATE_TOP_ROW, true,
		ConfigKey.LAYOUT_EMULATE_HOME_ROW, true,
		ConfigKey.LAYOUT_EMULATE_BOTTOM_ROW, true,
		ConfigKey.SHORTCUTS_WRAP_TEXT_IF_SELECTED, true)
	return Live.Has(V2Path)
}

; v2-native live-toggle classifier + applier — the no-translation counterpart of
; _HS_TryLiveToggle. The structured result distinguishes a handled success or
; failure from a path that genuinely needs Reload. A persistence failure must not
; fall through to the caller's second TOML write. Bundled hotstring entries are
; bare "hotstrings.<cat>.<id>" (no ahk. prefix); personal sections never reach
; here (they keep the v1 MenuAddItemWithLabel path).
_HS_TryLiveToggleV2(V2Path) {
	global Features
	if V2Path == ConfigKey.HOTSTRINGS_DYNAMIC_USER_CODE
		return _HS_ToggleProgrammableHotstrings(V2Path)
	; The dictionary switches are no hotstring section: they load or release the
	; dictionaries (dictionary/engine/layer.ahk), live.
	if V2Path == ConfigKey.HOTSTRINGS_DICTIONARY_AUTOCORRECT || V2Path == ConfigKey.HOTSTRINGS_DICTIONARY_COMPLETION
			|| V2Path == ConfigKey.HOTSTRINGS_DICTIONARY_LEARN
		return DictionaryLayer_ToggleFeature(V2Path)
	; Nor are the typography ones (hotstrings/engine/dynamic/typography/layer.ahk).
	if InStr(V2Path, ConfigKey.HOTSTRINGS_TYPOGRAPHY . ".", true) == 1
		return TypographyLayer_ToggleFeature(V2Path)
	V2Parts := StrSplit(V2Path, ".")
	if (V2Parts.Length != 3 or V2Parts[1] != "hotstrings") {
		try LoggerDebug("Menu", "Live-toggle (v2): '{1}' is not a hotstring section → Reload.", V2Path)
		return {handled: false, ok: true}
	}
	State := ReadFeatureStateV2(V2Path)
	NewEnabled := !(State.Has("enabled") and State["enabled"])
	; WriteFeatureV2 mutates the in-memory Features node AND persists to disk, so
	; the rebuild below re-reads the new value with no Reload.
	;
	; A failed persist is handled here without rebuilding, then surfaced by the
	; caller. Returning the "not handled" result instead used to trigger a second
	; write and violate the abort-on-false transaction boundary.
	if !_HS_WriteHotstringFamily(V2Path, NewEnabled) {
		try LoggerError("Menu", "Live-toggle (v2) for '{1}' could not be persisted; the live state and registration remain unchanged.", V2Path)
		return {handled: true, ok: false}
	}
	RebuildHotstringsLive()
	return {handled: true, ok: true}
}

; Persists one hotstring section's switch. A dynamic family switched on while
; the dynamic master (hotstrings.dynamic.enabled) is off would stay silent, so
; the master is written on in the same transaction; switching a family off
; leaves the master alone.
; @param {String} V2Path Canonical path of the section's switch.
; @param {Integer} Enabled The new posture.
; @returns {Integer} True once persisted and applied.
_HS_WriteHotstringFamily(V2Path, Enabled) {
	global Features
	MasterPath := ConfigKey.HOTSTRINGS_DYNAMIC_ENABLED
	if !Enabled || V2Path == MasterPath || SubStr(V2Path, 1, StrLen("hotstrings.dynamic.")) != "hotstrings.dynamic."
		return WriteFeatureV2(Features, V2Path, Enabled)
	Master := FeatureDesiredLocateV2(Features, MasterPath)
	if (Master is Map) && Master["v2_node"].Get(Master["key"], false)
		return WriteFeatureV2(Features, V2Path, Enabled)
	Batch := [Map("path", V2Path, "value", true), Map("path", MasterPath, "value", true)]
	return WriteFeatureBatchV2(Features, Batch) == Batch.Length
}

; Cancellation must acknowledge ownership before the desired state is written.
; This avoids publishing disabled preferences while a factory still runs.
_HS_ToggleProgrammableHotstrings(V2Path) {
	global Features
	if A_IsSuspended {
		NotifyPausedRefusal("The programmable hotstrings switch")
		return {handled: true, ok: false, paused: true}
	}
	if !IsCategoryGated("Hotstrings")
		return {handled: true, ok: false}
	State := ReadFeatureStateV2(V2Path)
	WasEnabled := State.Has("enabled") && State["enabled"]
	if !UserHotstringsSetEnabled(false)
		return {handled: true, ok: false}
	if !_HS_WriteHotstringFamily(V2Path, !WasEnabled) {
		UserHotstringsSetEnabled(WasEnabled && IsCategoryGated("Hotstrings"))
		return {handled: true, ok: false}
	}
	; Source errors leave the persisted request visible but callback admission
	; closed; the source owner offers the translated repair action.
	UserHotstringsSetEnabled(!WasEnabled && IsCategoryGated("Hotstrings"))
	return {handled: true, ok: true}
}

GetCategoryTitle(Category) {
	switch Category {
		case "DistancesReduction":
			return t("category.distances_reduction")
		case "SFBsReduction":
			return t("category.sfbs_reduction")
		case "Rolls":
			return t("category.rolls")
		case "Autocorrection":
			return t("category.autocorrection")
		case "MagicKey":
			return t("category.magic_key")
		case "DynamicHotstrings":
			return t("category.dynamic_hotstrings")
		case "Personal":
			return t("category.personal")
		; The three top-level menus below read the SAME key the other two drivers
		; read. Each existed twice in all twenty-one locale files — `category.x`
		; here, `menu.x.title` on macOS and Linux — holding the same string, and
		; two copies of one label is one translator away from two menus.
		case "Shortcuts":
			return t("menu.shortcuts.title")
		case "TapHolds":
			return t("menu.tapholds.title")
		case "Gestures":
			return t("menu.gestures.title")
	}
	; A language-pack category carries the title of the neutral category its file
	; is named after: French « autocorrection.toml » is still « Autocorrection »,
	; shown inside the language's own submenu.
	for _, Pack in HotstringsLanguageCategories() {
		for _, Cat in Pack["categories"] {
			if (Cat["v1"] != Category)
				continue
			Stem := SubStr(Cat["v2"], StrLen(Pack["id"]) + 2)
			Title := _CategoryTitleOfNeutralStem(Stem)
			if (Title != "")
				return Title
		}
	}
	; A language category an extension supplies has no file in its language
	; pack (Ergopti+'s suffixes_a.toml is « french_distancesreduction »), so
	; the loop above misses it and its row read « (0) » with no name. The menu
	; manifest names its group, which carries the neutral stem the same way.
	for GateName, Group in _MG_LoadSubCategories() {
		if (GateName != Category)
			continue
		for _, Pack in HotstringsLanguagePacks() {
			Prefix := Pack["id"] . "_"
			if (SubStr(Group, 1, StrLen(Prefix)) != Prefix)
				continue
			Title := _CategoryTitleOfNeutralStem(SubStr(Group, StrLen(Prefix) + 1))
			if (Title != "")
				return Title
		}
	}
	; Never an empty row nor the id: a translated « no name » and one error
	; naming the category, as the Lua drivers do (menu.hotstrings.unnamed_entry).
	try LoggerError("Menu", "Hotstring category '{1}' has no title; the tray names it as unnamed.", Category)
	return t("menu.hotstrings.unnamed_entry")
}

; The title of the neutral category whose v2 id, without its underscores, is
; ``Stem`` (« distancesreduction » is « Réduction des distances »), or "".
_CategoryTitleOfNeutralStem(Stem) {
	global _V1CatToV2CatMap
	for NeutralV1, NeutralV2 in _V1CatToV2CatMap {
		if (StrReplace(NeutralV2, "_") == Stem)
			return GetCategoryTitle(NeutralV1)
	}
	return ""
}

; ===================================
; Gestures menu builder
; ===================================
