; tests/unit/core/text/toml/read_write_rules/test_config_value_rules.ahk

; ==============================================================================
; MODULE: Configuration Value Rules
; DESCRIPTION:
; At boot each saved setting is applied, left to the module that owns it, or
; named as unused or outdated. These cases pin that judgement, one setting at a
; time, then the figures a whole file reports.
; ==============================================================================

#Requires AutoHotkey v2.0
#Include %A_LineFile%\..\toml_rule_helpers.ahk

_TCLR_Paths() {
	_TLSB_Rows(TomlConfigSectionParts, [["[s:a|s:b]", "a.b"], ["[s:a|s:b.c|s:d.e]", " a . " . '"' . "b.c" . '"' . " . 'd.e' "], ["[s:a`tb]", '"a\tb"'], ["[s:]", '""'],
		["[s:a\tb]", "'a\tb'"], ["i:0", ""], ["i:0", "  "], ["i:0", "a."], ["i:0", "a. "], ["i:0", ".a"], ["i:0", "a..b"], ["i:0", "a b"], ["i:0", 'a"b"'],
		["i:0", '"a'], ["i:0", "é"], ["i:0", 5]])
	_TLSB_Rows(TomlConfigManifestPath, [["s:a.b", 'a."b"'], ["s:a", "a"], ["s:", 'a."b.c"'], ["s:", 'a.""'], ["s:", "a."]])
	_TLSB_Rows(TomlSectionIsDynamicPersonalNamespace, [["i:1", "hotstrings.personal.mine"], ["i:1", 'hotstrings.personal."a.b"'], ["i:1", "hotstrings.personal"],
		["i:0", "hotstrings"], ["i:0", "hotstrings.other.mine"], ["i:0", "Hotstrings.personal"], ["i:0", "x.personal"], ["i:0", "hotstrings.Personal.x"], ["i:0", "a."]])
}
Test("config rules: a section header decodes to its exact names", _TCLR_Paths)

_TCLR_SkippedSections() {
	_TLSB_Rows(TomlConfigSectionSkipKind, [["s:obsolete", "ahk"], ["s:obsolete", "ahk.layout"], ["s:", "ahkx"], ["s:", "x.ahk.y"], ["s:foreign", "_meta"], ["s:foreign", "_"],
		["s:", "a_b"], ["s:foreign", "updater"], ["s:", "updater.x"], ["s:foreign", "hotstrings.terminators"], ["s:foreign", 'hotstrings."terminators".x'],
		["s:foreign", "hotstrings.terminator_states"], ["s:foreign", "hotstrings.terminator_consume"], ["s:", "hotstrings.terminator"], ["s:", "x.terminators"],
		["s:", "hotstrings"], ["s:", "terminators"], ["s:", "script"], ["s:", ""]])
}
Test("config rules: metadata, updater and record sections are left to their own readers", _TCLR_SkippedSections)

; A settings tree with every node shape the walk can meet.
_TCLR_Tree() => Map("script", Map("locale", "x", "sub", Map("k", 1)), "obj", { in: { k: 1 } }, "flat", 5,
	"hotstrings", Map("personal", Map("scalar", 5)))

_TCLR_Unknown(Section, Key) {
	Kind := TomlConfigUnknownKind(_TCLR_Tree(), Section, Key, &Owner)
	return Kind . "/" . Owner
}

_TCLR_UnknownKeys() {
	_TLSB_Rows(_TCLR_Unknown, [["s:/", "script", "locale"], ["s:leaf/", "script", "zz"], ["s:/", "script.sub", "k"], ["s:leaf/", "script.sub", "z"],
		["s:section/", "zz", "x"], ["s:section/", "script.zz", "x"], ["s:/", "", "script"], ["s:leaf/", "", "zz"], ["s:/", "obj.in", "k"], ["s:leaf/", "obj.in", "z"],
		["s:/", "obj", "in"], ["s:section/", "obj.out", "z"], ["s:/", "flat", "x"], ["s:section/", "flat.x", "y"], ["s:section/", "a.", "x"],
		["s:/", "hotstrings.personal.mine", "any"], ["s:/", "shortcuts.sequences", "any"], ["s:/", "shortcuts.sequence_groups", "any"], ["s:section/", "shortcuts.other", "any"],
		["s:/FeatureState", "category_enabled", "rolls"], ["s:section/", "category_enabled", "zz"], ["s:/Gestures", "gestures", "auto_configure_on_next_start"]])
}
Test("config rules: an unknown key is told from an unknown section and from a foreign one", _TCLR_UnknownKeys)

_TCLR_ForeignOwners() {
	_TLSB_Rows(TomlConfigForeignOwner, [
		["s:FeatureState", "category_enabled", "autocorrection"], ["s:FeatureState", "category_enabled", "distances_reduction"], ["s:FeatureState", "category_enabled", "magic_key"],
		["s:FeatureState", "category_enabled", "sfbs_reduction"], ["s:TerminatorRecords", "hotstrings", "terminators"], ["s:TerminatorRecords", "hotstrings", "terminator_states"],
		["s:TerminatorRecords", "hotstrings", "terminator_consume"], ["s:PersonalEditor", "personal_editor", "compact_view"], ["s:PersonalEditor", "personal_editor", "close_on_add"],
		["s:PersonalEditor", "personal_editor", "default_section"], ["s:LLMMenu", "llm", "api_entry_id"], ["s:LLMMenu", "llm", "ollama_port"],
		["s:LLMMenu", "llm.navigation", "nav_modifiers"], ["s:LLMMenu", "llm.trigger", "disabled_apps"], ["s:LLMMenu", 'llm."trigger"', "disabled_apps"], ["s:", "llm.trigger", "nav_modifiers"],
		["s:", "llm", "zz"], ["s:", "zz", "ollama_port"], ["s:Gestures", "action_parameters", "gesture__tap_4__open_url"], ["s:", "action_parameters", "gesture__tap_4__none"],
		["s:", "script", "gesture__tap_4__open_url"], ["s:ConfigIO", "shortcuts.keyboard", "meta_c"], ["s:", "shortcuts.keyboard", "meta_cc"], ["s:", "script", "meta_c"],
		["s:KeyCombinations", "shortcuts.key_combination_taps", "tab_then_space"], ["s:KeyCombinations", "shortcuts.key_combination_holds", "escape_then_delete"],
		["s:", "shortcuts.key_combination_taps", "tab_then_zz"], ["s:", "shortcuts.key_combination_taps", "zz_then_tab"], ["s:", "shortcuts.key_combination_taps", "tab_then_spacex"],
		["s:", "shortcuts.key_combination_holds", "xtab_then_space"], ["s:", "script", "tab_then_space"], ["s:KeyCombinations", "mod_combos.config.tab_then_space", "combo"],
		["s:", "mod_combos.config.tab_then_space", "tap"], ["s:", "mod_combos.config.tab_then_zz", "combo"], ["s:", "mod_combos.config.tab_then_space.x", "combo"], ["s:", "x.mod_combos.config.tab_then_space", "combo"]])
	for Pack in HotstringsLanguageCategories()
		for Category in Pack["categories"]
			AssertEqual("FeatureState", TomlConfigForeignOwner("category_enabled", Category["v2"]), "a language category gate is owned")
	AssertTrue(HotstringsLanguageCategories().Length > 0)
}
Test("config rules: each foreign setting names the module that reads it", _TCLR_ForeignOwners)

_TCLR_TableArrays() {
	_TLSB_Rows(TomlConfigTableArrayKind, [["s:outdated", _TCLR_Tree(), "script", "locale"], ["s:leaf", _TCLR_Tree(), "script", "zz"], ["s:section", _TCLR_Tree(), "zz", "x"],
		["s:leaf", _TCLR_Tree(), "", "zz"], ["s:outdated", _TCLR_Tree(), "", "flat"], ["s:skip", _TCLR_Tree(), "_meta", "x"], ["s:skip", _TCLR_Tree(), "ahk", "x"], ["s:skip", _TCLR_Tree(), "", "_x"],
		["s:skip", _TCLR_Tree(), "hotstrings", "terminators"], ["s:", _TCLR_Tree(), "hotstrings", "personal"], ["s:", _TCLR_Tree(), "hotstrings.personal", "mine"],
		["s:", _TCLR_Tree(), "gestures", "auto_configure_on_next_start"]])
}
Test("config rules: a table array is unknown, outdated or another module's", _TCLR_TableArrays)

_TCLR_Shapes() {
	Shape := "s:it would change the shape of a table setting", Crosses := "s:its section crosses a setting that is not a table"
	Tree := _TCLR_Tree()
	_TLSB_Rows(TomlConfigShapeReason, [["s:", Tree, "script", "locale", 1], ["s:", Tree, "script", "zz", Map()], [Shape, Tree, "script", "sub", 1], [Shape, Tree, "script", "locale", Map()],
		["s:", Tree, "script", "sub", Map()], [Crosses, Tree, "zz", "x", 1], [Crosses, Tree, "script.zz", "x", 1], ["s:", Tree, "obj.in", "k", 1], ["s:its section is a setting, not a table", Tree, "flat", "x", 1],
		["s:", Tree, "hotstrings.personal.mine", "enabled", 1], [Crosses, Tree, "hotstrings.personal.scalar.x", "enabled", 1], ["s:", Tree, "a.", "x", 1]])
	AssertEqual("{k=i:1}", _TLSB_Show(Tree["script"]["sub"]), "the judgement never edits the tree")
	AssertFalse(Tree["hotstrings"]["personal"].Has("mine"))
	Typed := (Type) => "s:its '" . Type . "' setting no longer accepts this value"
	_TLSB_Rows(TomlConfigOutdatedReason, [[Typed("string"), Tree, "script", "locale", 1, "1"], [Typed("string"), Tree, "script", "locale", 1, "1", "Owner"], ["s:", Tree, "script", "locale", "fr", '"fr"'],
		[Crosses, Tree, "zz", "x", 1, "1"], ["s:", Tree, "zz", "x", 1, "1", "Owner"]])
}
Test("config rules: a value that no longer fits says why", _TCLR_Shapes)

; What a record keeps of the entries of its table: how many were applied, and the record.
_TCLR_Merged(Section, Seed, Typed) {
	Tree := _TCLR_Tree(), Tree["category_enabled"] := Map(), Raw := Map(), Unknown := 0, Names := "", Outdated := ""
	for Key, Child in Typed
		Raw[Key] := Child is Map ? Map("a", "1") : String(Child)
	Merged := TomlConfigMergeFeatureRecord(Tree, Section, Seed, Typed, Raw, &Applied, &Migrated, Map(), &Unknown, &Names, &Outdated)
	return (Applied > 0) . " " . _TLSB_Show(Merged) . Names
}

_TCLR_Records() {
	Mine := "hotstrings.personal.mine"
	_TLSB_Rows(_TCLR_Merged, [["s:1 {a=i:1|b=i:2}", Mine, Map("a", 1), Map("b", 2)], ["s:1 {b={a=i:1}}", Mine, Map(), Map("b", Map("a", 1))],
		["s:1 {b={a=i:1|c=i:3}}", Mine, Map("b", Map("c", 3)), Map("b", Map("a", 1))], ["s:0 {b={c=i:3}}", Mine, Map("b", Map("c", 3)), Map("b", Map())],
		["s:0 {rolls=i:7}", "category_enabled", Map("rolls", 7), Map("rolls", 1)], ["s:0 {}[category_enabled].zz", "category_enabled", Map(), Map("zz", 1)]])
}
Test("config rules: a record takes its own new entries and leaves those of another module", _TCLR_Records)

_TCLR_LogValues() {
	_TLSB_Rows(TomlConfigLogValue, [["s:<Array:2>", [1, 2]], ["s:<Map:1>", Map("a", 1)], ["s:<Object>", {}], ["s:<TOML_Bool>", TOML_Bool(1)], ["i:5", 5], ["s:x", "x"]])
}
Test("config rules: a structured value is logged by its size", _TCLR_LogValues)

_TCLR_Coercions() {
	Primitives := () => [["i:1", "true"], ["i:0", " FALSE`t"], ["i:5", "5"], ["f:1.5", "1.5"], ["s:a`tb", '"a\tb"'], ["s:", '""'], ['s:"', '"'], ['s:"a', '"a'], ['s:a"', 'a"'],
		["s:a b", " a b "], ["s:", ""]]
	_TLSB_Rows(TomlCoerceValue, Primitives())
	_TLSB_Rows(TomlCoerceValueExt, Primitives())
	_TLSB_Rows(TomlCoerceValueExt, [["s:a\t", "'a\t'"], ["s:'", "'"], ["s:'a", "'a"], ["[s:a, b|[i:1]|i:1]", ' [ "a, b", [1], true ] '], ["[]", "[]"], ["s:[", "["], ["s:[1", "[1"], ["s:1]", "1]"],
		["{a=[i:1]|b={c=i:0}}", "{a = [1], b.c = false}"], ["ValueError: Unterminated TOML inline table", "{a = 1"]])
}
Test("config rules: scalars, arrays and inline tables decode alike in both readers", _TCLR_Coercions)

_TCLR_ExpectedTypes() {
	Expected := (Section, Key) => TomlConfigExpectedType(Section, Key, &Entry) . "/" . (Entry is Map ? "entry" : _TLSB_Show(Entry))
	_TLSB_Rows(Expected, [["s:boolean/i:0", "hotstrings.personal.mine", "enabled"], ["s:non-negative number/i:0", "hotstrings.personal.mine", "time_activation_seconds"], ["s:/i:0", "hotstrings.personal.mine", "other"],
		["s:boolean/i:0", 'hotstrings.personal."a.b"', "enabled"], ["s:boolean/i:0", "shortcuts.personal", "any name"], ["s:string/entry", "script", "locale"], ["s:enum/entry", "script", "log_level"],
		["s:string/entry", '"script"', "locale"], ["s:boolean/entry", "script", "confirm_quit"], ["s:number/entry", "hotstrings", "expansion_delay"], ["s:array/entry", "metrics", "disabled_apps"],
		["s:action/entry", "gestures", "swipe_3_up"], ["s:feature/entry", "hotstrings.french_autocorrection", "circumflex"], ["s:boolean/entry", "hotstrings.french_autocorrection.circumflex", "enabled"],
		["s:non-negative number/entry", "hotstrings.french_autocorrection.circumflex", "time_activation_seconds"], ["s:/entry", "hotstrings.french_autocorrection.circumflex", "pattern_max_length"]])
	_TLSB_Rows((Section, Key) => TomlConfigExpectedType(Section, Key, &Entry), [["s:", "script", "zz"], ["s:", "zz", "enabled"], ["s:", "script.locale", "enabled"]])
}
Test("config rules: each setting has one expected type", _TCLR_ExpectedTypes)

_TCLR_Accepted(Section, Key, Value, Raw := unset) => TomlConfigValueMatchesManifest(Section, Key, Value, &ExpectedType, Raw?)

_TCLR_ValueDomains() {
	Circumflex := "hotstrings.french_autocorrection.circumflex", Delay := "time_activation_seconds"
	_TLSB_Rows(_TCLR_Accepted, [
		["i:1", "script", "confirm_quit", 1], ["i:1", "script", "confirm_quit", 0], ["i:0", "script", "confirm_quit", 2], ["i:0", "script", "confirm_quit", -1], ["i:0", "script", "confirm_quit", "1"], ["i:0", "script", "confirm_quit", 1.0],
		["i:1", "script", "confirm_quit", 1, "true"], ["i:1", "script", "confirm_quit", 1, " 1 "], ["i:1", "script", "confirm_quit", 0, "0"], ["i:0", "script", "confirm_quit", 0, "00"], ["i:0", "script", "confirm_quit", 1, '"1"'], ["i:0", "script", "confirm_quit", 0, "-0"],
		["i:1", "hotstrings", "expansion_delay", 1], ["i:1", "hotstrings", "expansion_delay", -1.5, "-1.5"], ["i:0", "hotstrings", "expansion_delay", "1"], ["i:0", "hotstrings", "expansion_delay", 1, "true"],
		["i:1", Circumflex, Delay, 0], ["i:1", Circumflex, Delay, 0.5, "0.5"], ["i:0", Circumflex, Delay, -1], ["i:0", Circumflex, Delay, -0.1, "-0.1"], ["i:0", Circumflex, Delay, "1"], ["i:0", Circumflex, Delay, 1, "true"],
		["i:1", Circumflex, Delay, 4294967], ["i:0", Circumflex, Delay, 4294968],
		["i:1", "script", "locale", "fr"], ["i:1", "script", "locale", "fr", "'fr'"], ["i:0", "script", "locale", "fr", "fr"], ["i:0", "script", "locale", 1], ["i:0", "script", "locale", 1, "1"],
		["i:1", "gestures", "swipe_3_up", "none", '"none"'], ["i:0", "gestures", "swipe_3_up", 1], ["i:0", "gestures", "swipe_3_up", "none", "none"],
		["i:1", "metrics", "disabled_apps", ["a"]], ["i:1", "metrics", "disabled_apps", [], "[]"], ["i:0", "metrics", "disabled_apps", [1]], ["i:0", "metrics", "disabled_apps", "a"], ["i:0", "metrics", "disabled_apps", [], '"x"'],
		["i:1", "hotstrings", "disabled_apps", [1], "[1]"], ["i:1", "hotstrings.french_autocorrection", "circumflex", Map()], ["i:0", "hotstrings.french_autocorrection", "circumflex", 1], ["i:0", "hotstrings.french_autocorrection", "circumflex", []],
		["i:1", "script", "log_level", "DEBUG"], ["i:1", "script", "log_level", "ERROR", '"ERROR"'], ["i:0", "script", "log_level", "DEBUG", "DEBUG"], ["i:0", "script", "log_level", "LOUD"], ["i:0", "script", "log_level", 1],
		["i:1", "script", "alt_gr_is_kana_remap", "auto", '"auto"'], ["i:1", "script", "alt_gr_is_kana_remap", 1], ["i:1", "script", "alt_gr_is_kana_remap", 0, "false"], ["i:0", "script", "alt_gr_is_kana_remap", 1, "1"], ["i:0", "script", "alt_gr_is_kana_remap", 2],
		["i:1", "script", "zz", "anything", "anything"]])
}
Test("config rules: a value is accepted by type, literal form and domain", _TCLR_ValueDomains)

_TCLR_EnumLiterals() {
	Uses := (Values) => TomlConfigEnumUsesBooleanLiterals(Map("enum_values", Values))
	_TLSB_Rows(Uses, [["i:1", ["auto", true, false]], ["i:1", [0, 1]], ["i:0", [0]], ["i:0", [1]], ["i:0", ["0", "1"]], ["i:0", [0, 2]], ["i:0", [1, 2]], ["i:0", [0.0, 1.0]], ["i:0", []]])
	AssertEqual(false, TomlConfigEnumUsesBooleanLiterals(Map()))
}
Test("config rules: an enum takes Boolean literals only when it lists both", _TCLR_EnumLiterals)

_TCLR_DisabledApps() {
	_TLSB_Rows(TomlConfigMetricsDisabledApps, [["{code.exe=i:1|foo.exe=i:1}", [" Foo.EXE ", "", "  ", "code.exe", "FOO.exe"]], ["{}", []],
		["TypeError: metrics.disabled_apps must be a TOML array", "a"], ["TypeError: metrics.disabled_apps items must be TOML strings", ["a", 1]]])
}
Test("config rules: excluded applications are trimmed, folded and typed", _TCLR_DisabledApps)

; Runs Callback while the script chords and the tap keys publish two slots each.
_TCLR_WithPublications(Callback) {
	global _ScriptShortcutBindingPublication, SCRIPT_SHORTCUT_SLOTS, _TapKeyBindingPublication, TAP_KEY_ORDER, TAP_KEY_SCANCODES
	ScriptSlots := IsSet(SCRIPT_SHORTCUT_SLOTS) ? SCRIPT_SHORTCUT_SLOTS : unset
	Script := IsSet(_ScriptShortcutBindingPublication) ? _ScriptShortcutBindingPublication : unset
	Order := IsSet(TAP_KEY_ORDER) ? TAP_KEY_ORDER : unset, Scans := IsSet(TAP_KEY_SCANCODES) ? TAP_KEY_SCANCODES : unset
	Tap := IsSet(_TapKeyBindingPublication) ? _TapKeyBindingPublication : unset
	try {
		SCRIPT_SHORTCUT_SLOTS := ["enter", "escape"]
		_ScriptShortcutBindingPublication := ConfigBindingIdentityScriptPublication(SCRIPT_SHORTCUT_SLOTS)
		TAP_KEY_ORDER := ["left", "right"], TAP_KEY_SCANCODES := Map("left", 41, "right", 12)
		_TapKeyBindingPublication := ConfigBindingIdentityTapPublication(TAP_KEY_ORDER, TAP_KEY_SCANCODES)
		Callback()
	} finally {
		SCRIPT_SHORTCUT_SLOTS := IsSet(ScriptSlots) ? ScriptSlots : unset
		_ScriptShortcutBindingPublication := IsSet(Script) ? Script : unset
		TAP_KEY_ORDER := IsSet(Order) ? Order : unset, TAP_KEY_SCANCODES := IsSet(Scans) ? Scans : unset
		_TapKeyBindingPublication := IsSet(Tap) ? Tap : unset
	}
}

_TCLR_Parameters() {
	_TLSB_Rows(TomlConfigActionParameterIsOwned, [["i:1", "gesture__tap_4__open_url"], ["i:1", "tap_hold__caps_lock__open_url"], ["i:1", "combination__caps_lock_then_space__send_text"], ["i:0", "gesture__removed_slot__open_url"],
		["i:0", "gesture__TAP_4__open_url"], ["i:0", "tap_hold__Caps_lock__open_url"], ["i:0", "gesture__tap_4__none"], ["i:0", "gesture__tap_4__missing"], ["i:0", "bogus__tap_4__open_url"], ["i:0", "gesture____open_url"], ["i:0", "xgesture__tap_4__open_url"],
		["i:0", "tap_4__open_url"], ["i:0", 5], ["i:0", ""]])
	_TLSB_Rows(TomlConfigActionParameterBindingStatus, [["s:current", "gesture__tap_4__open_url"], ["s:retired", "gesture__removed_slot__open_url"], ["s:unjudged", "tap_hold__x__open_url"], ["s:unjudged", "gesture__tap_4__none"], ["s:unjudged", "gesture__tap_4"],
		["s:unjudged", "open_url"], ["s:unjudged", 5], ["s:current", "script__enter__open_url"], ["s:retired", "script__gone__open_url"], ["s:retired", "tap_key__gone__open_url"], ["s:current", "tap_key__left__open_url"], ["s:retired", "keyboard__gone__open_url"], ["s:current", "keyboard__meta_c__open_url"],
		["s:current", "gesture__only__open_url", Map("prefix", "gesture__", "slots", Map("only", true))]])
}
Test("config rules: an action parameter belongs to a published binding", () => _TCLR_WithPublications(_TCLR_Parameters))

_TCLR_RetiredReports() {
	static Sequence := 0
	Sequence += 1
	File := "C:\retired-report-" . A_ScriptHwnd . "-" . A_TickCount . "-" . Sequence . ".toml"
	Report(Key, Path := File) {
		Answer := ""
		Run() {
			Answer := _TLSB_Show(TomlConfigReportRetiredGestureParameter(Path, Key))
		}
		Lines := _TFRB_Logged("TomlConfigLoader", Run)
		return Answer . " " . (Lines.Length ? RegExReplace(Lines[1], "^.*ignored \((.*)\);.*$", "$1") : "silent")
	}
	Contract := "ValueError: A retired gesture parameter requires its configuration file and key."
	_TLSB_Rows(Report, [["s:i:1 no gesture slot of this build has this name", "gesture__gone__open_url"], ["s:i:0 silent", "gesture__gone__open_url"], ["s:i:1 no gesture slot of this build has this name", "gesture__GONE__open_url"],
		["s:i:1 no gesture slot of this build has this name", "gesture__gone__open_url", File . "2"], ["s:i:1 no script chord slot of this build has this name", "script__gone__open_url"],
		["s:i:1 no number-row tap key of this build has this name", "tap_key__gone__open_url"], ["s:i:1 no keyboard shortcut slot of this build has this name", "keyboard__gone__open_url"],
		[Contract, ""], [Contract, 5], [Contract, "x", ""], [Contract, "x", 5]])
}
Test("config rules: a retired parameter is reported once per file and key", _TCLR_RetiredReports)

_TCLR_Publications() {
	global _ScriptShortcutBindingPublication, SCRIPT_SHORTCUT_SLOTS, _TapKeyBindingPublication, TAP_KEY_ORDER, TAP_KEY_SCANCODES
	Script := _ScriptShortcutBindingPublication, Tap := _TapKeyBindingPublication
	Slots(Ids, Rule := "On") {
		Result := Map()
		Result.CaseSense := Rule
		for Id in Ids
			Result[Id] := true
		return Result
	}
	Renamed(Ids) {
		Result := Ids.Clone()
		Result[1] := "renamed"
		return Result
	}
	Shorter(Ids) {
		Result := Ids.Clone()
		Result.Pop()
		return Result
	}
	ScriptWith(Publication) {
		global _ScriptShortcutBindingPublication := Publication
		Result := TomlConfigScriptSlotCatalogue()
		return Result is Map ? Result["prefix"] . Result["slots"].Count : Result
	}
	TapWith(Publication) {
		global _TapKeyBindingPublication := Publication
		Result := TomlConfigTapSlotCatalogue()
		return Result is Map ? Result["prefix"] . Result["slots"].Count : Result
	}
	ScriptOf(Prefix, Ids, Rule := "On") => { Source: SCRIPT_SHORTCUT_SLOTS, Catalogue: Map("prefix", Prefix, "slots", Slots(Ids, Rule)) }
	TapOf(Ids, Scans, Rule := "On") => { Source: TAP_KEY_ORDER, ScanSource: TAP_KEY_SCANCODES, Scans: Scans, Catalogue: Map("prefix", "tap_key__", "slots", Slots(Ids, Rule)) }
	Moved := Tap.Scans.Clone(), Fewer := Tap.Scans.Clone(), Folded := Map()
	Moved[TAP_KEY_ORDER[1]] := 9999
	Fewer.Delete(TAP_KEY_ORDER[1])
	Folded.CaseSense := "Off"
	for Slot, Scan in Tap.Scans
		Folded[Slot] := Scan
	ScriptError := "ValueError: script chords: invalid publication receipt", TapError := "ValueError: tap keys: invalid publication receipt"
	Copy := TomlConfigScriptSlotCatalogue(), TapCopy := TomlConfigTapSlotCatalogue()
	Copy["slots"].Clear(), TapCopy["slots"].Clear()
	AssertEqual(2, TomlConfigScriptSlotCatalogue()["slots"].Count, "a caller gets its own slot set")
	AssertEqual(2, TomlConfigTapSlotCatalogue()["slots"].Count)
	try {
		_TLSB_Rows(ScriptWith, [["s:script__2", Script], ["i:0", { Source: [], Catalogue: Script.Catalogue }], ["i:0", ScriptOf("script__", Shorter(SCRIPT_SHORTCUT_SLOTS))],
			["i:0", ScriptOf("script__", Renamed(SCRIPT_SHORTCUT_SLOTS))], [ScriptError, 0], [ScriptError, { Source: SCRIPT_SHORTCUT_SLOTS }], [ScriptError, { Catalogue: Script.Catalogue }],
			[ScriptError, { Source: SCRIPT_SHORTCUT_SLOTS, Catalogue: 0 }], [ScriptError, ScriptOf("Script__", SCRIPT_SHORTCUT_SLOTS)], [ScriptError, ScriptOf("script__", SCRIPT_SHORTCUT_SLOTS, "Off")],
			[ScriptError, { Source: SCRIPT_SHORTCUT_SLOTS, Catalogue: Map("prefix", "script__") }]])
		_TLSB_Rows(TapWith, [["s:tap_key__2", Tap], ["i:0", { Source: [], ScanSource: TAP_KEY_SCANCODES, Catalogue: Tap.Catalogue, Scans: Tap.Scans }],
			["i:0", { Source: TAP_KEY_ORDER, ScanSource: Map(), Catalogue: Tap.Catalogue, Scans: Tap.Scans }], ["i:0", TapOf(Shorter(TAP_KEY_ORDER), Tap.Scans)], ["i:0", TapOf(Renamed(TAP_KEY_ORDER), Tap.Scans)],
			["i:0", TapOf(TAP_KEY_ORDER, Moved)], ["i:0", TapOf(TAP_KEY_ORDER, Fewer)], [TapError, 0], [TapError, { Source: TAP_KEY_ORDER, ScanSource: TAP_KEY_SCANCODES, Catalogue: Tap.Catalogue }],
			[TapError, TapOf(TAP_KEY_ORDER, Tap.Scans, "Off")], [TapError, TapOf(TAP_KEY_ORDER, 0)], [TapError, TapOf(TAP_KEY_ORDER, Folded)]])
	} finally _ScriptShortcutBindingPublication := Script, _TapKeyBindingPublication := Tap
}
Test("config rules: a slot publication is trusted only while it matches its declaration", () => _TCLR_WithPublications(_TCLR_Publications))

_TCLR_WholeFile() {
	Source := 'stray = 1`n[script]`nlocale = "en"`nconfirm_quit = 1`nlog_level = "LOUD"`nzz = 1`n[ahk.layout]`nx = 1`ny = 1`n[updater]`nx = 1`n'
		. '[gestures]`nauto_configure_on_next_start = true`n[[zz_list]]`na = 1`n[[hotstrings.disabled_apps]]`nname = "x"`n'
		. '[hotstrings.autocorrection]`nbrands_consumer = { enabled = 1, zz = 1, time_activation_seconds = "x" }`n'
	Saved := _FM_BeginIsolated(), Path := ""
	try {
		Path := _FM_WriteFixture("value_rules", Source)
		Delay := Features["hotstrings"]["autocorrection"]["brands_consumer"]["time_activation_seconds"]
		Features["hotstrings"]["autocorrection"]["brands_consumer"]["enabled"] := false
		Results := 0
		Run() {
			Applied := ApplyConfigToml(Features, Path, &Rejected, &Migrated, &Outdated, &Admitted)
			Results := { Applied: Applied, Rejected: Rejected, Migrated: Migrated, Outdated: Outdated, Admitted: Admitted }
		}
		Lines := _TFRB_Logged("TomlConfigLoader", Run)
		AssertEqual("3 0 2", Results.Applied . " " . Results.Rejected . " " . Results.Migrated)
		AssertEqual("{hotstrings`ndisabled_apps=s:this build reads no table array at this path|"
			. "hotstrings.autocorrection.brands_consumer`ntime_activation_seconds=s:its 'non-negative number' setting no longer accepts this value|"
			. "script`nlog_level=s:its 'enum' setting no longer accepts this value}", _TLSB_Show(Results.Outdated))
		AssertTrue(Results.Admitted.Present)
		AssertEqual("s:en i:1", _TLSB_Show(Features["script"]["locale"]) . " " . _TLSB_Show(Features["script"]["confirm_quit"]))
		Record := Features["hotstrings"]["autocorrection"]["brands_consumer"]
		AssertEqual(1, Record["enabled"])
		AssertEqual(Delay, Record["time_activation_seconds"], "an outdated child keeps the shipped value")
		AssertFalse(Record.Has("zz"))
		Text := ""
		for Line in Lines
			Text .= Line . "`n"
		AssertContains(Text, "3 applied, 0 rejected, 4 unknown key(s) ignored, 1 owned by another module, 5 key(s) in skipped sections, 1 obsolete section(s), 3 outdated value(s) ignored.")
		AssertContains(Text, "Ignored 4 unused configuration key(s) in '" . Path . "' ([].stray, [script].zz, [hotstrings.autocorrection.brands_consumer].zz, [].zz_list)")
		AssertContains(Text, "([script].log_level, [hotstrings.autocorrection.brands_consumer].time_activation_seconds, [hotstrings].disabled_apps)")
		AssertContains(Text, "Ignored 1 obsolete [ahk.*] section(s)")
		AssertContains(Text, "applied 2 legacy 0/1 boolean(s)")
	} finally {
		if Path != ""
			FileDelete(Path)
		_FM_EndIsolated(Saved)
	}
}
Test("config rules: a whole file reports what it applied, skipped and refused", _TCLR_WholeFile)
