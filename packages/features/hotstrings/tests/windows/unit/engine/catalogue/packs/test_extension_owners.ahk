; tests/unit/hotstrings/engine/catalogue/packs/test_extension_owners.ahk

; ==============================================================================
; MODULE: Which Extension a Refusal Names
; DESCRIPTION:
; A refused switch names the broken extension it belongs to, never one whose name
; only starts alike. An extension that contradicts itself or an earlier one is
; left out at the start with its reason, and packs keep the order they were found.
; ==============================================================================

#Requires AutoHotkey v2.0
#Include %A_ScriptDir%/../hotstrings/engine/catalogue/extension_packs.ahk
#Include %A_ScriptDir%/../hotstrings/engine/catalogue/scope.ahk





; ===================================
; ===================================
; ======= 1/ Refused switches =======
; ===================================
; ===================================

; « named » and the file « worse » of « partial » are broken: « namedly » and
; « worser », which are gone, have nothing to do with them.
_XPB_AlikeNames() {
	_BXB_World(Body)
	Body(World) {
		Options := World.options
		Rows := [["The extension no longer owns this preference.", () => HotstringExtensions_SetEnabled("hotstrings.groups.ext:partial:worser", 1, Options)],
			["The extension no longer owns this preference.", () => HotstringExtensions_SetEnabled("hotstrings.modules.ext:namedly:words.near", 1, Options)],
			["Extension category selection refused: unknown-category", () => HotstringExtensions_SetCategoryEnabled("ext:partial:worser", 1, Options)],
			["Extension category selection refused: unknown-category", () => HotstringExtensions_SetCategoryEnabled("ext:namedly:words", 1, Options)],
			["The extension no longer owns this selection.", () => HotstringsExtensionScopeApply("namedly", 1, Options)]]
		for Row in Rows {
			Seen := World.Do(Row[2]), Says := _HUI_Join(World.told, "`n")
			AssertExact("refused 1", Seen.status . " " . Seen.kept, "click " . A_Index . " writes nothing")
			AssertContains(Says, Row[1], "click " . A_Index)
			AssertFalse(InStr(Says, "its stored choices stay"), "click " . A_Index . " blames no broken extension")
		}
	}
}
Test("extension owners: a name that only starts like a broken one is not called broken (extension-owners)", _XPB_AlikeNames)

; The one file of « solo » does not read: its extension has nothing left to switch.
_XPB_OnlyFileBroken() {
	global _BXB_WORDS
	_BXB_World(Body, Map("packs\solo\manifest.toml", "", "packs\solo\hotstrings\worse.toml", _BXB_WORDS, "packs\bare\manifest.toml", ""))
	Body(World) {
		for Id, Reason in Map("solo", "'packs\solo\hotstrings\worse.toml' cannot be read, its stored choices stay as they are: Extension hotstring read did not commit.",
			"bare", "Extension selection refused: empty-scope") {
			Seen := World.Do(HotstringsExtensionScopeApply.Bind(Id, 1, World.options))
			AssertExact("refused 1", Seen.status . " " . Seen.kept, Id . " writes nothing")
			AssertContains(_HUI_Join(World.told, "`n"), Reason, Id)
		}
	}
}
Test("extension owners: an extension whose only file is broken is refused by that file (extension-owners)", _XPB_OnlyFileBroken)





; ============================
; ============================
; ======= 2/ The start =======
; ============================
; ============================

_XPB_Bound(Stem, Category, Lines := "") => "[extension.hotstring_bindings." . Stem . ']`ncategory = "' . Category
	. '"`nfeature_section = "hotstrings.' . Category . '"`nsource = "common"`n' . Lines

; « twice » binds two of its own files to one section; « alpha » binds the whole
; category « zeta » already supplies.
_XPB_LeftOut() {
	Words := '[[repeat]]`n"a" = "b"`n', Near := 'sections = ["repeat"]`n'
	Files := Map("one\twice\manifest.toml", _XPB_Bound("words", "magic_key", Near) . _XPB_Bound("more", "magic_key", Near),
		"one\twice\hotstrings\words.toml", Words, "one\twice\hotstrings\more.toml", Words,
		"two\zeta\manifest.toml", _XPB_Bound("mine", "rolls"), "two\zeta\hotstrings\mine.toml", Words,
		"three\alpha\manifest.toml", _XPB_Bound("mine", "rolls"), "three\alpha\hotstrings\mine.toml", Words)
	_EXP_WithFiles(Files, Body)
	Body(Folder) {
		global _HotstringBoundSources
		Told := [], Saved := _HotstringBoundSources
		Say(Module, Said, Values*) => Told.Push(StrReplace(Format(Said, Values*), Folder))
		try {
			Packs := _HUI_With([[LoggerError, Say]],
				() => HotstringExtensions_Prepare(ManifestBuildFeaturesMap(), [Folder . "one", Folder . "two", Folder . "three"]))
			AssertExact("1 zeta", Packs.Length . " " . Packs[1].id, "the start goes on with the others")
			AssertExact("rolls", _JoinParts([_HotstringBoundSources*]), "nothing of the ones left out is routed")
			AssertExact("zeta", _HotstringBoundSources["rolls"]["extension"])
		} finally _HotstringBoundSources := Saved
		Skipped := " is skipped, the others still load: Two extensions bind the same historical hotstring source: "
		AssertExact("The extension 'twice' (one\twice)" . Skipped . "magic_key.repeat`n"
			. "The extension 'alpha' (three\alpha)" . Skipped . "rolls, which 'zeta' already supplies", _HUI_Join(Told, "`n"), "each with its reason")
	}
}
Test("extension owners: an extension that binds one section twice never stops the start (extension-owners)", _XPB_LeftOut)

_XPB_FoundOrder() {
	Files := Map("one\zeta\manifest.toml", "", "two\alpha\manifest.toml", "", "three\zeta\manifest.toml", "", "three\beta\manifest.toml", "")
	_EXP_WithFiles(Files, Body)
	Body(Folder) {
		Text := ""
		for Pack in HotstringExtensions_Scan([Folder . "one", Folder . "two", { pack: Folder . "three\zeta" }, { pack: Folder . "three\beta" }])
			Text .= Pack.found . " " . StrReplace(Pack.dir, Folder) . "`n"
		AssertExact("2 two\alpha`n3 three\beta`n1 three\zeta`n", Text, "a newer copy takes the rank of the one it replaces")
	}
}
Test("extension owners: packs are ranked from one in the order they are found (extension-owners)", _XPB_FoundOrder)





; ==========================================
; ==========================================
; ======= 3/ Bindings and live packs =======
; ==========================================
; ==========================================

; A field left out is refused like a wrong one.
_XPB_MissingField() {
	for Field in ["category", "feature_section", "source"] {
		Binding := _EXP_Binding()
		Binding.Delete(Field)
		AssertExact("ValueError: Invalid historical extension hotstring binding.",
			_EXP_Answer(() => HotstringExtensions_Bindings(Map("hotstring_bindings", Map("a", Binding)))), "without " . Field)
	}
}
Test("extension owners: a binding without its category, feature or source is refused (extension-owners)", _XPB_MissingField)

; Each bound category is one line; no bound category is no text at all.
_XPB_RouteLines() {
	AssertExact("", _HotstringExtensions_RouteText(Map()))
	AssertExact("rolls`trolls.toml`tone`n",
		_HotstringExtensions_RouteText(HotstringExtensions_RouteBound([_EXP_Bound(_EXP_Pack("one"), ["rolls.toml", "rolls"])])))
}
Test("extension owners: only bound categories describe the routes of a start (extension-owners)", _XPB_RouteLines)

; Trees that never held an extension get the switches of the first one installed.
_XPB_FirstLivePack() {
	Running := Map("hotstrings", Map()), Desired := Map("hotstrings", Map())
	AssertEqual(1, _EXS_Live(Running, Desired, 1).result)
	Expected := "ext:one:names=1 ext:one:words=1 ext:two:words=1 | ext:one:names near=1 | ext:one:words far=0 near=1 | ext:two:words near=1"
	AssertExact(Expected, _EXS_SwitchText(Desired))
	AssertExact(Expected, _EXS_SwitchText(Running))
}
Test("extension owners: the first pack installed live gets its switches (extension-owners)", _XPB_FirstLivePack)
