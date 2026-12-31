; tests/unit/menu/engine/manifest/test_manifest_menu_entry_rows_behaviour.ahk

; ==============================================================================
; MODULE: Manifest Menu Entry Row Behavior Tests
; DESCRIPTION:
; The native rows each declared entry type leaves in a built menu: feature
; toggles and their section submenus, letter pickers, the separators around
; every type, and the log line that names each entry nothing can draw. The menu
; fixture is the row data file's, the logger capture the diagnostics file's.
; ==============================================================================

#Requires AutoHotkey v2.0





; =====================================
; =====================================
; ======= 1/ Features & Pickers =======
; =====================================
; =====================================

_MMEN_Feature(Fixture) {
	global _MM_MANIFEST_ROOT_CACHE
	Saved := _MM_MANIFEST_ROOT_CACHE
	Path := "layout.emulate_number_row"
	Entries := ManifestFeaturesForSection("hotstrings.typography")
	Assert(Entries.Length > 1, "the section used by this test holds several features")
	Root := Map("m", [Map("type", "feature", "path", Path), Map("type", "---"),
		Map("type", "feature", "path", "hotstrings.typography", "group_label", "Family"), Map("type", "---"),
		Map("type", "feature", "path", ""), Map("type", "feature", "path", "no.such.feature")])
	Built := 0
	try {
		_MM_MANIFEST_ROOT_CACHE := Root
		Text := _MMDG_Lines(() => Built := MenuRenderer_Build("m", "Layout", Map()))
		AssertEqual(3, TrayMenuItemCount(Built), "one feature row, a line and the section submenu")
		AssertEqual(MenuRowFromManifest(ManifestFindEntryByPath(Path), "Layout")["label"],
			TrayMenuItemCaption(Built, 0))
		AssertTrue(TrayMenuIsSeparatorAt(Built, 1))
		AssertEqual("Family", TrayMenuItemCaption(Built, 2))
		Child := TrayMenuSubmenuHandle(Built.Handle, 2)
		AssertEqual(Entries.Length, TrayMenuHandleItemCount(Child), "every feature of the section")
		AssertContains(Text, "feature item has no path")
		AssertContains(Text, "feature path 'no.such.feature' not in manifest")
	} finally {
		_MM_MANIFEST_ROOT_CACHE := Saved
		if Built
			MenuDispatcher_PruneMenu(Built)
	}
}
Test("manifest entries: a feature row, and a labeled section as one submenu", _TMER_Live.Bind(_MMEN_Feature))

_MMEN_Pickers(Fixture) {
	global _MM_MANIFEST_ROOT_CACHE, _TrayTitleCache
	Saved := _MM_MANIFEST_ROOT_CACHE
	Root := Map("m", [Map("type", "letter_picker", "id", "e_grave"), Map("type", "---"),
			Map("type", "group", "id", "accented_letters", "i18n", "mmen.accented"), Map("type", "---"),
			Map("type", "letter_picker"), Map("type", "group", "id", "mystery", "i18n", "mmen.mystery")],
		"accented_letters_group", [Map("type", "letter_picker", "id", "e_grave"),
			Map("type", "letter_picker", "id", ""),
			Map("type", "letter_picker", "id", "e_circ", "platforms", ["hs"])])
	Built := 0
	try {
		_MM_MANIFEST_ROOT_CACHE := Root
		_TrayTitleCache := Map()
		Text := _MMDG_Lines(() => Built := MenuRenderer_Build("m", "Shortcuts", Map()))
		AssertEqual(3, TrayMenuItemCount(Built), "a picker, a line and the accented letters")
		AssertEqual(GetMenuTitleByPath("shortcuts.e_grave"), TrayMenuItemCaption(Built, 0))
		AssertEqual(28, TrayMenuHandleItemCount(TrayMenuSubmenuHandle(Built.Handle, 0)))
		AssertTrue(TrayMenuIsSeparatorAt(Built, 1))
		AssertEqual(t("mmen.accented"), TrayMenuItemCaption(Built, 2))
		Letters := TrayMenuSubmenuHandle(Built.Handle, 2)
		AssertEqual(1, TrayMenuHandleItemCount(Letters), "unnamed and other-platform letters are left out")
		AssertEqual(GetMenuTitleByPath("shortcuts.e_grave"), TrayMenuHandleItemText(Letters, 0))
		AssertContains(Text, "letter_picker item missing id")
		AssertContains(Text, "Unknown built-in group 'mystery'")
	} finally {
		_MM_MANIFEST_ROOT_CACHE := Saved
		if Built
			MenuDispatcher_PruneMenu(Built)
	}
}
Test("manifest entries: letter pickers, alone and grouped as accented letters", _TMER_Live.Bind(_MMEN_Pickers))

_MMEN_Gate(Fixture) {
	global CategoryEnabled
	Saved := CategoryEnabled.Clone()
	Command := MenuRenderer_CategoryGateCommand("KeyCombinations")
	try {
		Before := IsCategoryGated("KeyCombinations")
		Command.Call("native", 1)
		AssertEqual(!Before, IsCategoryGated("KeyCombinations"), "a click flips the category")
		Command.Call()
		AssertEqual(Before, IsCategoryGated("KeyCombinations"), "the state is read at each click")
	} finally CategoryEnabled := Saved
}
_MMEN_GateLive() {
	Rebuilt := 0
	; The real redraw loads the AI menu, which every later full save then writes too.
	UpdaterDoubles_With([[RebuildTrayMenu, (*) => (Rebuilt += 1, true)]], () => _HSCS_WithLiveConfig("",
		Map("Hotstrings", true, "KeyCombinations", true), (Fixture, *) => _MMEN_Gate(Fixture)))
	AssertEqual(2, Rebuilt, "each click redraws the menu")
}
Test("manifest entries: a category switch command flips the live gate", _MMEN_GateLive)





; =======================================
; =======================================
; ======= 2/ Separators & Refusal =======
; =======================================
; =======================================

; Each entry type, followed by a line and a command: the line survives only when
; the renderer counted the rows that entry drew.
_MMEN_Counted(Root) {
	Commands := Map("c", (*) => 0, "sw", (*) => 0, "pick", (*) => 0, "ck", (*) => 0)
	Getters := Map("p", () => "a", "on", () => 0)
	Child := Menu(), Child.Add("inside", (*) => 0)
	Builders := Map("g", () => Child)
	for Entry in [Map("type", "toggle", "id", "sw", "i18n", "k.a", "checked_when", ["on"]),
			Map("type", "choice", "id", "pick", "i18n", "k.a", "path", "p", "choices", [Map("value", "a", "i18n", "k.b")]),
			Map("type", "section_header", "i18n", "k.head"), Map("type", "group", "id", "g", "i18n", "k.a"),
			Map("type", "list", "id", "rows"), Map("type", "action", "id", "act"),
			Map("type", "check", "id", "ck", "i18n", "k.a", "checked_when", ["on"]),
			Map("type", "command", "id", "gone", "i18n", "k.a", "platforms", ["hs"], "unavailable", "grey",
				"reason_key", "k.why")] {
		Root["m"] := [Entry, Map("type", "---"), Map("type", "command", "id", "c", "i18n", "k.title")]
		Built := MenuRenderer_Build("m", "Cat", Map("act", (Target, *) => Target.Add("acted", (*) => 0)), Builders,
			Map("rows", () => [Map("label", "One")]), Commands, Getters)
		try {
			AssertEqual(3, TrayMenuItemCount(Built), "row, line, command after a " . Entry["type"])
			AssertTrue(TrayMenuIsSeparatorAt(Built, 1), "the line stays after a " . Entry["type"])
		} finally MenuDispatcher_PruneMenu(Built)
	}
}
Test("manifest entries: a declared line follows every entry type that drew a row",
	() => _MMFX_With(Map(), _MMFX_Strings(), _MMEN_Counted))

_MMEN_Logs(Root) {
	Root["m"] := [Map("type", "command", "id", "bad", "i18n", "k.a", "label_prefix", "a`tb"),
		Map("type", "command", "id", "hidden", "i18n", "k.a", "platforms", ["hs"]),
		Map("type", "action", "id", "lost"), Map("type", "list", "id", "none"), Map("type", "mystery"), Map(),
		Map("type", "section_header"),
		Map("type", "command", "id", "half", "i18n", "k.a", "platforms", ["hs"], "unavailable", "grey"),
		Map("type", "command", "id", "go", "i18n", "k.title")]
	Commands := Map("go", (*) => 0, "bad", (*) => 0)
	Built := ""
	Text := _MMDG_Lines(() => Built := _MMFX_Native(MenuRenderer_Build("m", "Cat", Map("hidden", (*) => 0), , ,
		Commands)))
	AssertEqual("Title|", Built)
	AssertContains(Text, "Invalid literal command prefix")
	AssertContains(Text, "Item 'hidden' in 'm' is platform-filtered out but a handler is registered for it")
	AssertContains(Text, "No handler for action item 'lost' in 'm'")
	AssertContains(Text, "No provider for list item 'none' in 'm'")
	AssertContains(Text, "Unknown item type 'mystery' in 'm'")
	AssertContains(Text, "Unknown item type '' in 'm'")
	AssertContains(Text, "Grayed row 'half' in 'm' lacks its label or reason")
	Text := _MMDG_Lines(() => MenuRenderer_Build("nowhere", "Cat", Map()))
	AssertContains(Text, "menu key 'nowhere' not found in manifest")
	Root["scalar"] := "text"
	AssertEqual(0, _MR_GetMenuDef("scalar").Length, "a key that is no list declares no row")
}
Test("manifest entries: every entry nothing can draw is named in the log",
	() => _MMFX_With(Map(), _MMFX_Strings(), _MMEN_Logs))

_MMEN_Refusals(Root) {
	Item := Map("type", "group", "id", "g", "i18n", "k.a"), Root["m"] := [Item]
	Message := ""
	try MenuRenderer_Build("m", "Cat", Map(), Map("g", () => false), , , , , Map("g", 0))
	catch as Failure
		Message := Failure.Message
	AssertEqual("Declared native group 'g' was refused.", Message)
	AssertEqual(0, TrayMenuItemCount(MenuRenderer_Build("m", "Cat", Map(), Map("g", () => false))),
		"without a graying fact the group is just left out")

	Root["m"] := [Map("type", "list", "id", "slot")]
	Binding := Map("manifest_key", "frame", "children_id", "kids", "provider", (*) => 0)
	Refused(Frames, Handlers, Providers) {
		Message := ""
		try MenuRenderer_Build("m", "Cat", Handlers, , Providers, , , , , Frames)
		catch as Failure
			Message := Failure.Message
		return Message
	}
	Owned := Map(), Owned.Extra := 1
	AssertEqual("Declared frame DATA registrations must be plain", Refused(Map("slot", Binding), Owned, Map()))
	AssertEqual("Declared frame DATA registrations must be plain", Refused(Map("slot", Binding), Map(), Owned))
	Competing := "Declared frame DATA registration has competing owners"
	AssertEqual(Competing, Refused(Map("away", Binding), Map(), Map("away", (*) => 0)))
	AssertEqual(Competing, Refused(Map("away", Binding), Map("away", (*) => 0), Map()))
}
Test("manifest entries: a refused group or frame registration fails the build",
	() => _MMFX_With(Map(), _MMFX_Strings(), _MMEN_Refusals))
