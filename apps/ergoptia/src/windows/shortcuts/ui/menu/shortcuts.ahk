; shortcuts/ui/menu/shortcuts.ahk

; ==============================================================================
; MODULE: Tray Menu / Shortcuts Submenu
; DESCRIPTION:
; Builds the Shortcuts category: personal shortcuts, script-control entries, extension shortcuts, the edit action and the surrounding-symbols (wrap) editor with its custom-pair CRUD.
;
; Split out of menu/ui/tray_menu.ahk (the module split). tray_menu.ahk remains the module
; index: it declares the shared menu globals and #Include-s this file. Every
; function here is hoisted into the global namespace, so load order across the
; menu/*.ahk files is irrelevant.
; ==============================================================================

#Include %A_LineFile%\..\..\..\..\_generated\config_keys.ahk




; The key combinations are the manifest's ``key_combinations_group``: its own
; first-row switch, then one row per ordered pair of tap-hold keys, in two
; lists (the hand of the key held first) supplied as data by
; KeyCombinationRows (keyboard/engine/keys/combinations.ahk).

; Build the Shortcuts submenu from the manifest-driven renderer.
; Dynamic handlers supply the platform-specific blocks (personal shortcuts,
; script control, extensions, edit action) that cannot be described in JSON.
_BuildShortcutsSubmenu(TargetMenu := unset) {
	DynHandlers := Map()

	; The keyboard slots are a list, not a group: their rows are the user's own
	; assignments, so the manifest can name the section but not enumerate it. The
	; provider returns row DATA and the renderer draws it — which is also what
	; ended the Menu.Insert splice that used to duplicate the groups on every
	; updater-driven tray refresh
	ListProviders := Map(
		"keyboard_slots",             () => KeyboardSlotRows(),
		"shortcut_sequences_notices", () => ShortcutSequencesMeetLayoutSwitch()
			? MenuRenderer_TemplateRows("shortcut_sequences_layout_switch_rows", Map(), Map(), Map()) : [],
		; The number-row tap keys: labels read live from the layout in use.
		"tap_keys",                   () => TapKeyRows(),
		"wrap_symbols_menu",          () => _SC_WrapSymbolRows(),
		; extensions_shortcuts left DynHandlers on 2026-08-07: its manifest row is
		; `type = "list"` now, so the renderer draws the separator, the header and
		; one row per extension from this data.
		"extensions_shortcuts",       () => _SC_ExtensionRows(),
	)

	; `command` rows: a static label, a click, and the renderer builds the row.
	; The category switch is one of them: the Shortcuts master gate.
	Commands := _SC_ScopeCommands()
	Getters := _SC_Getters()

	GroupBuilders := _SC_GroupBuilders()

	return MenuRenderer_Build("shortcuts_menu", "Shortcuts", DynHandlers, GroupBuilders, ListProviders, Commands, Getters,
		IsSet(TargetMenu) ? TargetMenu : unset)
}

/**
 * The builders of the Shortcuts groups whose submenu is not a plain manifest
 * render, keyed by group id; named so a test can check the wiring by calling it.
 * @returns {Map} group id to a zero-argument builder returning a Menu.
 */
_SC_GroupBuilders() {
	; The key-combination group is built at its own first open: its two pair lists
	; and their render were 62 ms of every Shortcuts build (startup smoke on the
	; maintainer's configuration, 2026-12-16), for a submenu few opens reach.
	return Map(
		"key_combinations",   () => MenuDeferOrBuild((Target) => _SC_KeyCombinationsSubmenu(, Target),
			"key_combinations_group"),
		"caps_word_auto_off", () => _SC_CapsWordAutoOffSubmenu(),
		; « Anti-veille », in the « Actions et automatisations » section since
		; 2026-12-20 (maintainer), built unchanged by shortcuts/engine/auto_click.ahk.
		"keep_awake",         _MI_BuildKeepAwakeMenu,
		"clipboard_history",  ClipboardHistory_BuildMenu,
		ConfigLeaf.SCRIPT_CONTROL,     () => _SC_ScriptControlSubmenu(),
		"personal_shortcuts", () => _SC_PersonalShortcutsSubmenu())
}

; « Raccourcis personnels », declared by personal_shortcuts_group: one switch per
; part personal_shortcuts.ahk registered, or the greyed hint when it registered
; none. « ↳ Éditer le fichier… » is its child row in the Shortcuts menu itself.
_SC_PersonalShortcutsSubmenu() {
	return MenuRenderer_Build("personal_shortcuts_group", "Shortcuts", "", "",
		Map("personal_shortcut_parts", () => _PersonalShortcutRows()), Map(), Map())
}

; The state getters of the Shortcuts submenu: its switch, the ticks of the
; key-combinations and script-control group titles, and the counts its
; submenus show in parentheses (caption_count_policy): the three of that group,
; « Anti-veille » (its presets) and « CapsWord » (its ticked rows).
_SC_Getters() {
	return Map(
		"shortcuts_enabled", () => IsCategoryGated("Shortcuts"),
		"key_combinations_enabled", () => IsCategoryGated("KeyCombinations"),
		"script_control_enabled", () => ScriptShortcutChordsAreOn(),
		"key_combinations_total", () => KeyCombinationAssignedCount(),
		"script_control_total", () => ScriptShortcutAssignedCount(),
		"personal_shortcuts_total", () => PersonalShortcutEnabledCount(),
		"keep_awake_total", () => AutoClickPresetRows().Length,
		"caps_word_auto_off_total", () => _SC_CapsWordAutoOffCount(),
		"shortcut_count_present", () => true)
}

; The « Combinaisons de touches » group: its own first-row switch (the
; KeyCombinations gate, independent of Shortcuts), then one submenu per first
; key listing the pairs it begins, all declared by key_combinations_group.
_SC_KeyCombinationsSubmenu(Options := unset, TargetMenu := unset) {
	Commands := _SC_KeyCombinationCommands(IsSet(Options) ? Options : Map())
	Getters := Map("key_combinations_enabled", () => IsCategoryGated("KeyCombinations"),
		MenuCommand.COMBO_SYMMETRIC, () => KeyCombinationChordCurrentSettings()[MenuCommand.COMBO_SYMMETRIC] ? true : false)
	ListProviders := Map(
		"combo_timings", KeyCombinationChordTimingRows,
		"key_combination_rows_left", () => KeyCombinationRows("left"),
		"key_combination_rows_right", () => KeyCombinationRows("right"))
	return MenuRenderer_Build("key_combinations_group", "Shortcuts", "", "", ListProviders, Commands, Getters,
		IsSet(TargetMenu) ? TargetMenu : unset)
}

; Shared group commands use the combination owner, not the whole Shortcuts scope.
_SC_KeyCombinationCommands(Options := unset) {
	OwnedOptions := IsSet(Options) ? Options : Map()
	return Map(
		MenuCommand.KEY_COMBINATIONS_TOGGLE, MenuRenderer_CategoryGateCommand("KeyCombinations"),
		MenuCommand.COMBO_SYMMETRIC, (*) => KeyCombinationChordToggleSymmetric(),
		MenuCommand.COPY_TAP_TO_COMBO, (*) => KeyCombinationCopyTapsToChords(),
		MenuCommand.SCOPE_RESTORE, (*) => KeyCombinationsApplyScope("recommended", OwnedOptions),
		MenuCommand.SCOPE_CLEAR, (*) => KeyCombinationsApplyScope("clear", OwnedOptions))
}

; « CapsWord : désactivation automatique », declared by caps_word_auto_off_group:
; the delay choice, one checkbox per delimiter of the hotstring catalogue, one
; per kind of key and one per pointer kind. Every row stores
; through CapsWordAutoOffStore, which re-arms an active CapsWord; no reload.
_SC_CapsWordAutoOffSubmenu() {
	Commands := Map(MenuCommand.CAPS_WORD_IDLE_TIMEOUT,
		(Seconds, *) => CapsWordAutoOffStore(ConfigKey.SHORTCUTS_CAPS_WORD_IDLE_TIMEOUT_SECONDS, Seconds))
	Getters := Map(ConfigKey.SHORTCUTS_CAPS_WORD_IDLE_TIMEOUT_SECONDS,
		() => CapsWordAutoOffValues()[ConfigLeaf.IDLE_TIMEOUT_SECONDS])
	ListProviders := Map(
		"caps_word_terminators", () => _SC_CapsWordTerminatorRows(),
		"caps_word_key_kinds", () => _SC_CapsWordSwitchRows("shortcuts.caps_word.keys", "key_kinds"),
		"caps_word_pointer_kinds", () => _SC_CapsWordSwitchRows("shortcuts.caps_word.pointer", "pointer"))
	return MenuRenderer_Build("caps_word_auto_off_group", "Shortcuts", "", "", ListProviders, Commands, Getters)
}

; How many rows of « CapsWord : désactivation automatique » are ticked: the
; delimiters and the kinds of key and pointer that end CapsWord now, counted in its title. It
; reads the submenu's own rows, so the count and the ticks cannot disagree.
_SC_CapsWordAutoOffCount() {
	Count := 0
	for Rows in [_SC_CapsWordTerminatorRows(),
			_SC_CapsWordSwitchRows("shortcuts.caps_word.keys", "key_kinds"),
			_SC_CapsWordSwitchRows("shortcuts.caps_word.pointer", "pointer")] {
		for Row in Rows {
			if (Row is Map) && Row.Get("checked", false)
				Count += 1
		}
	}
	return Count
}

; One checkbox per switch the manifest declares in a section, in its order.
; @param Section {String} The section of the kinds of key or of pointer.
; @param Values {String} Their name in CapsWordAutoOffValues.
_SC_CapsWordSwitchRows(Section, Values) {
	Switches := CapsWordAutoOffValues()[Values]
	Rows := []
	for Entry in ManifestFeaturesForSection(Section) {
		Rows.Push(Map(
			"label", t(Entry["description_key"]),
			"checked", Switches[Entry["id"]] == 1,
			"action", _SC_CapsWordSwitchToggle.Bind(Section, Values, Entry["id"])))
	}
	return Rows
}

_SC_CapsWordSwitchToggle(Section, Values, Kind, *) {
	return CapsWordAutoOffStore(Section . "." . Kind, CapsWordAutoOffValues()[Values][Kind] != 1)
}

; One checkbox per catalogue delimiter, in its order, with its separators and
; its translated label; a click stores the list with that delimiter flipped.
_SC_CapsWordTerminatorRows() {
	Current := CapsWordAutoOffValues()["terminators"]
	Checked := Map()
	for Key in Current
		Checked[Key] := true
	Rows := []
	for Row in CapsWordAutoOffTerminatorRows() {
		if Row.Has("separator") {
			Boundary := MenuRenderer_TemplateRows("hotstrings_parameter_boundary", Map(), Map(), Map())
			if !(Boundary is Array)
				return []
			for Separator in Boundary
				Rows.Push(Separator)
			continue
		}
		Rows.Push(Map(
			"label", t(Row["label_key"]),
			"checked", Checked.Has(Row["key"]),
			"action", _SC_CapsWordTerminatorToggle.Bind(Row["key"])))
	}
	return Rows
}

_SC_CapsWordTerminatorToggle(Key, *) {
	Current := CapsWordAutoOffValues()["terminators"]
	Wanted := 1
	for Existing in Current {
		if Existing == Key
			Wanted := 0
	}
	Next := CapsWordAutoOffWithTerminator(Current, Key, Wanted, &Reason)
	if !(Next is Array)
		throw ValueError("CapsWord delimiter '" . Key . "' refused: " . Reason)
	return CapsWordAutoOffStore("shortcuts.caps_word.terminators", Next)
}

; « Raccourcis de gestion du script », declared by script_control_group: its
; switch, the restore of its preset, the clear to the system's behaviour, then
; one row per slot. Its title in the Shortcuts submenu is ticked while the
; switch is on (checked_when), which only the switch row can change.
; @param Options {Map} Scope ports for tests; the real config otherwise.
_SC_ScriptControlSubmenu(Options := unset) {
	Getters := Map("script_control_enabled", () => ScriptShortcutChordsAreOn())
	ListProviders := Map("script_control_shortcuts", () => ScriptShortcutRows())
	return MenuRenderer_Build("script_control_group", "Shortcuts", "", "", ListProviders,
		_SC_ScriptControlCommands(IsSet(Options) ? Options : Map()), Getters)
}

; The commands of script_control_group's first rows. The restore and the clear
; apply at once, like every scope row: their owner backs up first. All three
; apply live, without a reload. Options are the test ports ("path", "stamp",
; "backup", "notify") plus "rebuild", the tray rebuild.
_SC_ScriptControlCommands(Options := unset) {
	OwnedOptions := IsSet(Options) ? Options : Map()
	return Map(
		MenuCommand.SCRIPT_CONTROL_TOGGLE, (*) => SetScriptShortcutChordsOn(!ScriptShortcutChordsAreOn(),
			OwnedOptions.Get("path", ""), OwnedOptions.Get("rebuild", 0)),
		MenuCommand.SCOPE_RESTORE, (*) => ScriptShortcutsApplyScope("recommended", OwnedOptions),
		MenuCommand.SCOPE_CLEAR, (*) => ScriptShortcutsApplyScope("clear", OwnedOptions))
}

; Dynamic handler: extensions shortcuts submenus.
; List provider: one row per installed extension that ships shortcuts/menu.ahk,
; behind its own separator and section header. `list` since 2026-08-07 — the row
; SHAPE is the renderer's now; the submenu hanging off each extension is still
; the native Menu its builder populates, handed over as `submenu`.
_SC_ExtensionRows() {
	global _ExtensionsDir
	ExtShortcutsBaseDir := _ExtensionsDir . "\"
	HasExtShortcuts := false
	if DirExist(ExtShortcutsBaseDir) {
		Loop Files ExtShortcutsBaseDir . "*", "D" {
			MenuAhkPath := A_LoopFileFullPath . "\shortcuts\menu.ahk"
			if FileExist(MenuAhkPath) {
				HasExtShortcuts := true
				break
			}
		}
	}
	Rows := []
	if !HasExtShortcuts {
		return Rows
	}
	BoundaryRows := MenuRenderer_TemplateRows("shortcut_extension_boundary", Map(), Map(), Map())
	if !(BoundaryRows is Array)
		return []
	for Row in BoundaryRows
		Rows.Push(Row)
	OwnedMenus := [], Completed := false
	try {
		Loop Files ExtShortcutsBaseDir . "*", "D" {
			ExtId       := A_LoopFileName
			ExtDir      := A_LoopFileFullPath
			MenuAhkPath := ExtDir . "\shortcuts\menu.ahk"
			if !FileExist(MenuAhkPath)
				continue
			ExtName      := ExtId
			ManifestPath := ExtDir . "\manifest.toml"
			if FileExist(ManifestPath) {
				try {
					MC := FileRead(ManifestPath, "UTF-8")
					if RegExMatch(MC, 'name\s*=\s*"([^"]+)"', &NM)
						ExtName := NM[1]
				}
			}
			ConstructorOwner := MenuRenderer_ConstructObservedMenu, ObserverOwner := _SC_ObserveExtensionMenu
			if !(ConstructorOwner is Func) || !(ObserverOwner is Func)
				|| Object.Prototype.HasOwnProp.Call(ConstructorOwner, "Call")
				|| Object.Prototype.HasOwnProp.Call(ObserverOwner, "Call")
				return []
			ExtMenu := ConstructorOwner.Call("shortcut_extension_construction_ahk", ExtId, ExtName, ObserverOwner, OwnedMenus)
			if !(ExtMenu is Menu)
				return []
			; « <extension> (n) »: the entries its menu file added, separators and
			; greyed rows aside (maintainer, 2026-12-21, as every Shortcuts submenu
			; counts). A failed, empty or missing builder left only its marker row,
			; and the title keeps the bare name: no driver counts such an extension.
			ExtLabel := ExtMenu.ObservedOutcome == "populated"
				? ExtName . " (" . FmtCount(_SC_ExtensionEntryCount(ExtMenu)) . ")" : ExtName
			Rows.Push(Map("label", ExtLabel, "submenu", ExtMenu))
		}
		Completed := true
	} finally {
		if !Completed
			_SC_ExtensionDisposeOwnedMenus(OwnedMenus)
	}
	return Rows
}


; These are exactly the top-level menus allocated above. External builders may
; attach borrowed children: their reachability is not an ownership receipt.
; Delete detaches them; the existing dispatcher preserves their live callbacks.
_SC_ExtensionDisposeOwnedMenus(OwnedMenus) {
	for OwnedMenu in OwnedMenus {
		try {
			OwnedMenu.Delete()
		} catch as CleanupError {
			try LoggerError("Extensions", "Owned extension menu cleanup failed: {1}.", CleanupError.Message)
		} finally {
			try MenuDispatcher_PruneMenu(OwnedMenu)
		}
	}
}

; How many entries an extension's menu holds, counted in its « (n) » title: its
; native items that are neither separators nor greyed, as the Lua drivers count.
_SC_ExtensionEntryCount(MenuObj) {
	static MF_GRAYED := 0x1, MF_DISABLED := 0x2, MF_SEPARATOR := 0x800
	Count := 0
	loop _ExtMenuItemCount(MenuObj) {
		State := TrayMenuHandleItemState(MenuObj.Handle, A_Index - 1)
		if !(State & (MF_SEPARATOR | MF_GRAYED | MF_DISABLED))
			Count += 1
	}
	return Count
}

; Returns how many items a Menu currently holds, via its native HMENU. Used to
; tell a builder that populated nothing from one that succeeded. Returns 0 if the
; handle is unavailable so the caller treats an inaccessible menu as empty (and
; thus shows the error marker) rather than silently passing it through.
_ExtMenuItemCount(MenuObj) {
	try {
		HMENU := MenuObj.Handle
		if (HMENU)
			return TrayMenuHandleItemCount(HMENU)
	}
	return 0
}

; Dynamic handler: wrap-symbols submenu (toggles per built-in symbol + custom pairs).
; Attached as an indented sub-item directly below the wrap_text_if_selected feature row.
; List provider: the wrap-symbol picker, as a ROW.
;
; The manifest called this row Windows-only until 2026-08-06 — and macOS and
; Linux had both been drawing it all along, in a different place each. It is one
; shared `list` row now; the tree behind it is still this driver's native Menu,
; handed over through the renderer's `submenu` field.
_SC_WrapSymbolRows() {
	; « ↳ Symboles encadrant la sélection (n) »: the frame's count policy reads
	; the symbols that wrap now, user-added ones included.
	Rows := MenuRenderer_TemplateRows("shortcut_wrap_frame", Map(), Map(
		"shortcut_wrap_total", () => WrapSymbols_EnabledCount(),
		"shortcut_count_present", () => true),
		Map("shortcut_wrap_symbols_ahk", _WS_BuildSymbolRows))
	return Rows is Array ? Rows : []
}

; The wrap-symbols tree, as row DATA.
;
; The manifest called this row Windows-only until 2026-08-06 — and macOS and
; Linux had both been drawing it all along, in a different place each. It became
; one shared `list` row then, but the tree behind it was still a native Menu
; handed over through the renderer's `submenu` field, so every level of it was
; assembled here. Since 2026-08-07 the renderer builds all of it: nested groups
; are `items`, and the driver supplies labels, ticks and callbacks.
_WS_BuildSymbolRows() {
	global _WS_BUILTIN_GROUPS, _WS_Custom
	Getters := Map("wrap_symbols_ready", (*) => true)
	Rows := MenuRenderer_TemplateRows("wrap_symbols_global_controls", Map(
		MenuCommand.WRAP_SYMBOLS_ENABLE_ALL, (*) => _WS_MenuSetAll(true),
		MenuCommand.WRAP_SYMBOLS_DISABLE_ALL, (*) => _WS_MenuSetAll(false),
		MenuCommand.WRAP_SYMBOLS_RESTORE, (*) => _WS_MenuReset()), Getters, Map())
	if !(Rows is Array)
		return []

	; ── Built-in symbols, one named nested group per family ──────────────────
	; Order and grouping come from _shared/keyboard/data/wrap_symbols/wrap_symbols.json.
	; Each group carries its own « check all / uncheck all » so a whole family can
	; be flipped at once, and the parent row ticks when every symbol in it is on.
	for _, Group in _WS_BUILTIN_GROUPS {
		GroupLefts := []
		for _, Pair in Group["pairs"] {
			GroupLefts.Push(Pair["left"])
		}
		GroupRows := MenuRenderer_TemplateRows("wrap_symbols_group_controls", Map(
			MenuCommand.WRAP_SYMBOLS_ENABLE_GROUP, _WS_ControlSetGroup.Bind(GroupLefts, true),
			MenuCommand.WRAP_SYMBOLS_DISABLE_GROUP, _WS_ControlSetGroup.Bind(GroupLefts, false)), Getters, Map())
		if !(GroupRows is Array)
			return []

		GroupAllOn := true, GroupOn := 0
		for _, Pair in Group["pairs"] {
			L := Pair["left"]
			R := Pair["right"]
			; Display label: "( … )" for asymmetric, "@" for symmetric
			Lbl := (L != R) ? (L . " … " . R) : L
			; The dashes look alike: the catalogue asks for their code point.
			if WrapSymbols_ShowsCodepoint(L)
				Lbl .= Format("  U+{:04X}", Ord(L))
			Enabled := WrapSymbols_IsEnabled(L)
			; Capture L in the closure so the lambda references the right char
			GroupRows.Push(MenuRowEntry_Switch(Map("label", Lbl, "checked", Enabled,
				"action", ((Ch) => (*) => _WS_MenuToggle(Ch))(L)), L))
			if Enabled
				GroupOn += 1
			else
				GroupAllOn := false
		}
		; The group's name with the count of its symbols switched on (maintainer,
		; 2026-12-21, as every Shortcuts submenu counts), then sample symbols
		; generated from its own pairs.
		GroupName := (Group["i18n"] != "") ? t(Group["i18n"]) : t("menu.shortcuts.wrap_symbols_title")
		GroupLabel := WrapSymbols_GroupLabel(GroupName . " (" . FmtCount(GroupOn) . ")", Group["pairs"])
		Rows.Push(MenuRowEntry_Mark(Map("label", GroupLabel, "checked", GroupAllOn, "items", GroupRows),
			Group["i18n"] != "" ? Group["i18n"] : "menu.shortcuts.wrap_symbols_title"))
	}

	; ── Custom symbols ───────────────────────────────────────────────────────
	; The section is always drawn: a separator, its title (the first add
	; control), each custom symbol as just itself, then the add row directly
	; under them.
	CustomSeparator := MenuRenderer_TemplateRows("wrap_symbols_custom_separator", Map(), Getters, Map())
	if !(CustomSeparator is Array)
		return []
	for _, Row in CustomSeparator
		Rows.Push(Row)
	CustomRows := []
	for Idx, Pair in _WS_Custom {
		L := Pair["left"]
		R := Pair["right"]
		Lbl := (L != R) ? (L . " … " . R) : L
		CustomControls := MenuRenderer_TemplateRows("wrap_symbols_custom_controls", Map(
			MenuCommand.WRAP_SYMBOLS_DELETE_CUSTOM, _WS_ControlRemoveCustom.Bind(Idx)), Getters, Map())
		if !(CustomControls is Array)
			return []
		CustomRows.Push(MenuRowEntry_Mark(Map("label", Lbl, "checked", true, "items", CustomControls), L))
	}

	; ── Add custom ───────────────────────────────────────────────────────────
	AddControls := MenuRenderer_TemplateRows("wrap_symbols_add_controls", Map(
		MenuCommand.WRAP_SYMBOLS_ADD_CUSTOM, (*) => _WS_MenuAddCustom()), Getters, Map())
	if !(AddControls is Array) || AddControls.Length < 2
		return []
	; The section title first, the custom rows under it, then the add row.
	Rows.Push(AddControls[1])
	for _, Row in CustomRows
		Rows.Push(Row)
	for Index, Row in AddControls
		if Index > 1
			Rows.Push(Row)

	return Rows
}

; Native callbacks capture payloads with Bind and discard menu-event arguments.
_WS_ControlSetGroup(OpenChars, Enable, *) {
	return _WS_MenuSetGroup(OpenChars, Enable)
}

_WS_ControlRemoveCustom(Idx, *) {
	return _WS_MenuRemoveCustom(Idx)
}

; Rebuild only after a strictly acknowledged durable wrap-symbol commit. A
; refused writer, replace or final authorization must leave the visible tray
; projection unchanged instead of advertising a state that never committed.
_WS_MenuRebuildAfterCommit(Committed, RebuildFn := 0) {
	InheritedCritical := A_IsCritical
	if InheritedCritical {
		; A caller may wrap the menu callback itself. Tray construction can be
		; expensive and must remain interruptible even after persistence returns.
		Critical("Off")
		try return _WS_MenuRebuildAfterCommit(Committed, RebuildFn)
		finally Critical(InheritedCritical)
	}
	if !(Committed is Integer) || Committed != 1
		return false
	try Rebuilt := HasMethod(RebuildFn, "Call")
		? RebuildFn.Call() : RebuildTrayMenu()
	catch as Err {
		try LoggerError("WrapSymbols",
			"Could not rebuild the tray after the durable wrap-symbol commit: {1}.",
			Err.Message)
		return false
	}
	if !(Rebuilt is Integer) || Rebuilt != 1 {
		try LoggerError("WrapSymbols",
			"The tray rebuild refused the durable wrap-symbol projection.")
		return false
	}
	return 1
}

; Toggle a built-in symbol and refresh the tray after durable publication.
_WS_MenuToggle(OpenChar, WriterFn := 0, ReplaceFn := 0, DeleteFn := 0,
		RebuildFn := 0) {
	Committed := WrapSymbols_Toggle(OpenChar, WriterFn, ReplaceFn, DeleteFn)
	return _WS_MenuRebuildAfterCommit(Committed, RebuildFn)
}

; Enable or disable all built-in symbols, then refresh.
_WS_MenuSetAll(Enable, WriterFn := 0, ReplaceFn := 0, DeleteFn := 0,
		RebuildFn := 0) {
	if Enable {
		Committed := WrapSymbols_EnableAll(WriterFn, ReplaceFn, DeleteFn)
	} else {
		Committed := WrapSymbols_DisableAll(WriterFn, ReplaceFn, DeleteFn)
	}
	return _WS_MenuRebuildAfterCommit(Committed, RebuildFn)
}

; Enable or disable every symbol in one group at once, then refresh.
_WS_MenuSetGroup(OpenChars, Enable, WriterFn := 0, ReplaceFn := 0,
		DeleteFn := 0, RebuildFn := 0) {
	Committed := WrapSymbols_SetMany(OpenChars, Enable,
		WriterFn, ReplaceFn, DeleteFn)
	return _WS_MenuRebuildAfterCommit(Committed, RebuildFn)
}

; Reset to factory defaults, then refresh.
_WS_MenuReset(WriterFn := 0, ReplaceFn := 0, DeleteFn := 0,
		RebuildFn := 0) {
	Committed := WrapSymbols_Reset(WriterFn, ReplaceFn, DeleteFn)
	return _WS_MenuRebuildAfterCommit(Committed, RebuildFn)
}

; Remove a custom symbol pair (1-based index), then refresh.
_WS_MenuRemoveCustom(Idx, WriterFn := 0, ReplaceFn := 0, DeleteFn := 0,
		RebuildFn := 0) {
	Committed := WrapSymbols_RemoveCustom(Idx,
		WriterFn, ReplaceFn, DeleteFn)
	return _WS_MenuRebuildAfterCommit(Committed, RebuildFn)
}

; Open a two-step GUI dialog to add a custom wrap-symbol pair. Each dialog keeps
; OK disabled until its field is acceptable, and each answer is checked again
; here, so two characters never reach the add path.
; @param PromptFn Test seam: (Prompt, Title, AllowEmpty) -> {Result, Value}.
; @param AddFn Test seam: (LeftChar, RightChar) -> commit status.
; @param RefuseFn Test seam: (Message, Title) shows the refusal.
_WS_MenuAddCustom(PromptFn := 0, AddFn := 0, RefuseFn := 0) {
	PromptFn := PromptFn ? PromptFn : _WS_SymbolPrompt
	AddFn := AddFn ? AddFn : WrapSymbols_AddCustom
	RefuseFn := RefuseFn ? RefuseFn : (Message, Title) => Ui_MsgBox(Message, Title, "Icon!")
	; Step 1 — opening character
	IB1 := PromptFn(t("dialog.shortcuts.wrap_symbol_prompt"), t("dialog.shortcuts.wrap_symbol_title"), false)
	if (IB1.Result != "OK") {
		return
	}
	LeftChar := IB1.Value
	if !WrapSymbols_AcceptsInput(LeftChar, false) {
		RefuseFn(t("dialog.shortcuts.wrap_symbol_invalid"), t("dialog.shortcuts.wrap_symbol_title"))
		return false
	}

	; Step 2 — closing character (optional — empty means symmetric)
	IB2 := PromptFn(t("dialog.shortcuts.wrap_symbol_close_prompt"), t("dialog.shortcuts.wrap_symbol_close_title"), true)
	if (IB2.Result != "OK") {
		return
	}
	RightChar := IB2.Value
	if !WrapSymbols_AcceptsInput(RightChar, true) {
		RefuseFn(t("dialog.shortcuts.wrap_symbol_invalid"), t("dialog.shortcuts.wrap_symbol_close_title"))
		return false
	}
	if (RightChar == "") {
		RightChar := LeftChar
	}

	Committed := AddFn(LeftChar, RightChar)
	return _WS_MenuRebuildAfterCommit(Committed)
}

/**
 * Asks for one wrap symbol and waits for the answer.
 * @param {String} Prompt Already-translated question.
 * @param {String} Title Already-translated, brandless caption.
 * @param {Integer} AllowEmpty True when an empty answer is accepted.
 * @returns {Object} {Result: "OK" or "Cancel", Value: the text typed}.
 */
_WS_SymbolPrompt(Prompt, Title, AllowEmpty) {
	static OpenBox := 0, OpenHwnd := 0
	; A second request brings the open dialog forward: Show on a live Gui
	; activates it. OpenBox is cleared as soon as the wait below ends.
	if OpenBox {
		OpenBox.Show()
		return {Result: "Cancel", Value: ""}
	}
	Answer := {Result: "Cancel", Value: ""}
	; The shared factory composes the caption and refuses a topmost window.
	Box := Gui_Create("-MinimizeBox", Title)
	Gui_SetFont(Box, "s10")
	Box.AddText("w320", Prompt)
	Field := Box.AddEdit("w320")
	OkButton := Box.AddButton("w100 Default Disabled", t("button.ok"))
	CancelButton := Box.AddButton("x+10 w100", t("button.cancel"))
	; A disabled default button also ignores Enter, so a refused field cannot
	; close the dialog with OK.
	Refresh(*) {
		OkButton.Enabled := WrapSymbols_AcceptsInput(Field.Value, AllowEmpty)
	}
	Accept(*) {
		if !WrapSymbols_AcceptsInput(Field.Value, AllowEmpty)
			return
		Answer.Result := "OK", Answer.Value := Field.Value
		Box.Destroy()
	}
	Dismiss(*) {
		Box.Destroy()
	}
	Field.OnEvent("Change", Refresh)
	OkButton.OnEvent("Click", Accept)
	CancelButton.OnEvent("Click", Dismiss)
	Box.OnEvent("Close", Dismiss)
	Box.OnEvent("Escape", Dismiss)
	Refresh()
	OpenBox := Box
	try {
		OpenHwnd := Box.Hwnd
		Box.Show("AutoSize Center")
		; Windows can deliver a Close or Escape before Show returns: the box and
		; its controls are then already destroyed.
		if GuiFromHwnd(OpenHwnd) {
			Field.Focus()
			WinWaitClose("ahk_id " . OpenHwnd)
		}
	} finally {
		OpenBox := 0, OpenHwnd := 0
	}
	return Answer
}

; Bind real inventories at click time, inside the admitted configuration builder.
_SC_ScopeCommands(Options := unset) {
	OwnedOptions := IsSet(Options) ? Options : Map()
	return Map(
		MenuCommand.SHORTCUTS_TOGGLE, MenuRenderer_CategoryGateCommand("Shortcuts"),
		MenuCommand.EDIT_SHORTCUTS, OpenPersonalShortcuts,
		MenuCommand.USER_WORKFLOWS_EDITOR, WorkflowsEditorOpen,
		MenuCommand.SHORTCUT_SEQUENCES_OPEN, (*) => ShortcutSequencesEditor_Open(),
		MenuCommand.SCOPE_RESTORE, (*) => _SC_ApplyScope("recommended", OwnedOptions),
		MenuCommand.SCOPE_CLEAR, (*) => _SC_ApplyScope("clear", OwnedOptions))
}

; The scope settles its journal in this process through the "live" option
; (ShortcutsScopeLiveState), then the keyboard slots follow their new actions
; and the category gate (ShortcutsScopeFollow); every other shortcut layer
; (personal shortcuts, accented chords, tap keys, key combinations, script
; chords, CapsWord) reads the published state at the press. Until 2026-12-12 it
; reloaded the driver, about ten seconds. Options "follow" replaces
; ShortcutsScopeFollow, and "live" set to 0 keeps the reloading transaction for
; the cohort tests shared with the other scopes.
_SC_ApplyScope(Mode, Options) {
	CandidateOptions := Options.Clone()
	CandidateOptions["supplement"] := ConfigIOShortcutScopeOperations
	Providers := Map("personal", PersonalShortcutScopePaths, "parameters", ConfigScopeActionParameterPaths)
	return ShortcutsScopeRunLive(Mode, CandidateOptions,
		(Owned) => ConfigScopeApply("shortcuts", Mode, Providers, Owned))
}

/**
 * Runs a Shortcuts scope transaction live: the "live" option names the state it
 * leaves, and a committed receipt is followed by ShortcutsScopeFollow.
 * @param {String} Mode "recommended" or "clear".
 * @param {Map} Options The scope options, already the caller's own copy.
 * @param {Func} RunFn (Options) -> receipt: the scope transaction.
 * @returns {Map} The scope receipt.
 */
ShortcutsScopeRunLive(Mode, Options, RunFn) {
	global ConfigurationFile
	Changes := Map()
	if !Options.Has("live")
		Options["live"] := ShortcutsScopeLiveState.Bind(Options.Get("path", ConfigurationFile), Changes)
	Receipt := RunFn.Call(Options)
	if Receipt["status"] == "committed" {
		try LoggerInfo("Shortcuts", "Shortcuts scope '{1}' applied live, without a reload.", Mode)
		Options.Get("follow", ShortcutsScopeFollow).Call(Changes)
	}
	return Receipt
}

/**
 * The state a Shortcuts scope leaves in memory, built before any backup, as the
 * boot reads it from the rewritten config.toml: the Features rows with their
 * category gates and action parameters, the keyboard and script slots, the tap
 * keys, the key combinations and the CapsWord auto-off settings. A row that names
 * no setting any of them reads refuses the scope before it is written.
 * @param {String} ConfigPath The config.toml the scope rewrites.
 * @param {Map} ChangesOut Receives the keyboard slots whose action changes, by slot.
 * @param {Array} Rows The committed config.toml rows.
 * @param {Array} Images The rewritten files, {path, image}.
 * @returns {Func} The memory swap.
 */
ShortcutsScopeLiveState(ConfigPath, ChangesOut, Rows, Images) {
	global Features, KeyboardShortcutAssignments, ScriptShortcutAssignments, ScriptShortcutChordsOn
	global KEY_COMBINATION_TAP_SECTION, KEY_COMBINATION_HOLD_SECTION
	Content := ""
	for Candidate in Images {
		if StrCompare(Candidate.path, ConfigPath, false) == 0
			Content := Candidate.image["content"]
	}
	if !(Content is String) || Content == ""
		throw Error("The Shortcuts scope rendered no config.toml image.")
	Snapshot := ConfigTomlDecodeSnapshot(Content)
	Desired := MasterGateDesiredFeatures(Features)
	; A slot or pair the manifest does not declare has no Features leaf: its own
	; reader takes it from the image below.
	ClaimOwned(Row) {
		Section := Row.Section
		if !(Section == ConfigKey.SHORTCUTS_KEYBOARD || Section == KEY_COMBINATION_TAP_SECTION
				|| Section == KEY_COMBINATION_HOLD_SECTION || Section == ConfigLeaf.MOD_COMBOS
				|| SubStr(Section, 1, StrLen(ConfigLeaf.MOD_COMBOS) + 1) == ConfigLeaf.MOD_COMBOS . ".")
			return false
		return !_SC_ScopeRowNamesFeature(Desired, Row)
	}
	Combinations := _KeyCombinationScopeState(Snapshot, Rows)
	Swap := ConfigScopeDesiredStateSwap(Rows, ClaimOwned)
	Keyboard := _SC_ScopeKeyboardCandidate(Rows, ChangesOut)
	ScriptRows := []
	for Row in Rows {
		if Row.Section == ConfigKey.SHORTCUTS_SCRIPT_CONTROL
			ScriptRows.Push(Row)
	}
	Script := ScriptShortcutScopeCandidate(ScriptRows)
	TapKeys := TapKeysReadAssignments(Snapshot.Cache)
	CapsValues := CapsWordAutoOffReadValues(Snapshot.Cache)
	CapsPolicy := _CapsWordAutoOffCompileValues(CapsValues)
	Publish() {
		global KeyboardShortcutAssignments, ScriptShortcutAssignments, ScriptShortcutChordsOn, TapKeyAssignments
		; The combinations publish their gate and parameters first: the desired
		; state's swap then publishes the scope's own, rows included.
		Combinations.Call()
		Swap.Call()
		KeyboardShortcutAssignments := Keyboard
		ScriptShortcutAssignments := Script["assignments"]
		ScriptShortcutChordsOn := Script["on"]
		TapKeyAssignments := TapKeys
		_CapsWordAutoOffPublish(CapsValues, CapsPolicy, "restored")
		return true
	}
	return Publish
}

; Whether a scope row names a leaf of the desired Features tree.
; @param {Map} Desired The desired Features tree.
; @param {Object} Row A scope row.
; @returns {Boolean}
_SC_ScopeRowNamesFeature(Desired, Row) {
	Node := Desired
	for Part in TOML_ParseKeyPath(Row.Section, true) {
		if !(Node is Map) || !Node.Has(Part)
			return false
		Node := Node[Part]
	}
	return (Node is Map) && Node.Has(Row.Key)
}

; The keyboard slots a scope's rows leave, as ReadKeyboardShortcutsConfig reads
; them: a written slot takes its action, a deleted one its shipped default, or
; none. An action the catalogue does not know refuses the scope.
; @param {Array} Rows The committed rows.
; @param {Map} ChangesOut Receives each slot whose action changes, by slot.
; @returns {Map} The new assignments.
_SC_ScopeKeyboardCandidate(Rows, ChangesOut) {
	global KeyboardShortcutAssignments, KEYBOARD_SHORTCUT_DEFAULTS, GESTURE_ACTIONS
	Assignments := KeyboardShortcutAssignments.Clone()
	for Row in Rows {
		if Row.Section != ConfigKey.SHORTCUTS_KEYBOARD
			continue
		Slot := Row.Key
		Before := Assignments.Get(Slot, "none")
		if Row.HasOwnProp("Delete") && Row.Delete {
			Action := KEYBOARD_SHORTCUT_DEFAULTS.Get(Slot, "none")
			if Action == "none" && !KEYBOARD_SHORTCUT_DEFAULTS.Has(Slot) && Assignments.Has(Slot)
				Assignments.Delete(Slot)
			else
				Assignments[Slot] := Action
		} else {
			Action := _ConfigScopeRowValue(Row)
			if !(Action is String) || !(Action == "none" || GESTURE_ACTIONS.Has(Action))
				throw ValueError("A Shortcuts scope row names no keyboard action.", -1, Slot)
			Assignments[Slot] := Action
		}
		if Action != Before
			ChangesOut[Slot] := Action
	}
	return Assignments
}

/**
 * Follows a settled Shortcuts scope like the boot binds its state: each keyboard
 * slot whose action changed follows it (KeyboardShortcutApplyLive), every slot
 * follows the category gate and the Win broker is acquired again
 * (KeyboardShortcutsFollowCategory), an active CapsWord takes its new policy, and
 * the tray is rebuilt. A slot that cannot follow leaves the reload, which reads
 * the settled files, as the only owner of a coherent state; it is logged.
 * @param {Map} Changes The keyboard slots whose action changed, by slot.
 * @param {Func} RebuildFn Replaces the tray rebuild in tests.
 * @returns {Boolean} True once followed live.
 */
ShortcutsScopeFollow(Changes, RebuildFn := 0) {
	StarSlotConfigurationChanged()
	Settled := true
	for Slot, Action in Changes {
		if KeyboardShortcutApplyLive(Slot, Action) != true
			Settled := false
	}
	if KeyboardShortcutsFollowCategory() != true
		Settled := false
	; config.toml is the only store of the double taps and sequences.
	try ShortcutSequencesReload(ParseConfigTomlFile(ConfigurationFile))
	catch as Err {
		Settled := false
		LoggerError("Shortcuts", "The shortcut sequences could not take the restored settings: {1}.", Err.Message)
	}
	try _CapsWordAutoOffRearmActive()
	catch as Err {
		Settled := false
		LoggerError("Shortcuts", "CapsWord could not take the restored auto-off settings: {1}.", Err.Message)
	}
	; The clipboard section is of this scope: its history takes its limits at once.
	try ClipboardHistory_Follow()
	catch as Err {
		Settled := false
		LoggerError("Shortcuts", "The clipboard history could not take the restored settings: {1}.", Err.Message)
	}
	if !Settled {
		LoggerError("Shortcuts", "The Shortcuts scope is written, but its keyboard slots could not follow live: reloading.")
		return ReloadPreservingSuspend()
	}
	return MenuFollowLiveChange("Shortcuts", RebuildFn)
}


/**
 * Observes the original native builder without selecting or placing presentation.
 * @param {String} ExtId Exact physical extension identity.
 * @param {String} ExtName Original manifest-derived display name.
 * @param {Menu} ExtMenu The exact owned native Menu passed to the external builder.
 * @returns {String} Original failed, empty, missing or populated observation.
 */
_SC_ObserveExtensionMenu(ExtId, ExtName, ExtMenu) {
	MarkerOutcome := "populated"
	BuilderFn := "BuildExtMenu_" . StrReplace(ExtId, "-", "_")
	if IsSet(%BuilderFn%) and HasMethod(%BuilderFn%) {
		BuildFailed := false
		try {
			%BuilderFn%(ExtMenu, ExtName)
		} catch as Err {
			; A broken bundled extension is user-actionable, so fail LOUD:
			; ERROR (not a Warn the user never reads) plus a visible disabled
			; row in the submenu so a crashed builder is not indistinguishable
			; from an absent one.
			LoggerError("Extensions", "BuildExtMenu for '{1}' threw: {2}.", ExtId, Err.Message)
			BuildFailed := true
		}
		; Even a builder that returns without throwing may have populated
		; nothing (bad TOML, missing global) — an empty submenu is just as
		; opaque, so surface the same marker.
		if (BuildFailed or _ExtMenuItemCount(ExtMenu) == 0) {
			if !BuildFailed
				LoggerError("Extensions", "BuildExtMenu for '{1}' added no items — extension menu is empty.", ExtId)
			; A label and nothing else: the renderer draws it inert and greyed,
			; which is exactly what a marker is.
			MarkerOutcome := BuildFailed ? "failed" : "empty"
		}
	} else {
		LoggerWarn("Extensions", "No BuildExtMenu_{1} function found — menu.ahk not loaded?", StrReplace(ExtId, "-", "_"))
		MarkerOutcome := "missing"
	}
	; The title of the submenu reads it: only a populated menu is counted.
	ExtMenu.ObservedOutcome := MarkerOutcome
	return MarkerOutcome
}
