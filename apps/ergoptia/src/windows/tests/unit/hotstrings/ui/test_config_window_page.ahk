; tests/unit/hotstrings/ui/test_config_window_page.ahk

; ==============================================================================
; MODULE: Hotstring Settings Page Tests
; DESCRIPTION:
; What the page of the settings window receives and what its buttons do: the
; exact state it draws, the one write each control makes, the two buttons that
; change every category, and the refusals the user is told about.
; ==============================================================================

#Requires AutoHotkey v2.0





; ===========================
; ===========================
; ======= 1/ Controls =======
; ===========================
; ===========================

; Runs one page message over Entries and returns what it did, joined.
_HWP_Run(Message, Answer := 1, Entries := 0) {
	global _HCW_CATEGORY_LIST
	Saved := _HCW_CATEGORY_LIST
	Calls := []
	_HCW_CATEGORY_LIST := IsObject(Entries) ? Entries : [_HWV_Common(), _HWV_Personal(), _HWV_Extension()]
	Fakes := _HWV_Stores(Calls, Answer)
	Fakes.Push([_HCWWeb_PushState, _HUI_Note(Calls, "state")], [ConfigReportPersistenceFailure, _HUI_Note(Calls, "failed", false)],
		[_HCWWeb_Close, _HUI_Note(Calls, "close")], [_HCWWeb_EnableEntry, _HUI_Note(Calls, "enable", "enabled")],
		[_HCW_GetSections, (Entry) => [{ Name: "s" }]], [NotifierSend, (Text, Options) => Calls.Push("notice:" . Text . "|" . Options["title"])],
		[t, (Key) => Key])
	try Result := _HUI_With(Fakes, () => _HCWWeb_Dispatch(Message))
	finally _HCW_CATEGORY_LIST := Saved
	return _HUI_Join(Calls, ";") . " = " . Result
}

_HWP_Entry(Action, Extra*) => Map("action", Action, "category", "Rolls", "section", "s", Extra*)

_HWP_Controls() {
	for Row in [["set_delay", ["ms", 250], "set:Rolls|s|delay|0.25;rebuild:;state: = 1"], ["clear_delay", [], "clear:Rolls|s|delay;rebuild:;state: = 1"],
			["set_delay", ["ms", 2500], "set:Rolls|s|delay|2.5;rebuild:;state: = 1"],
			["set_delay", ["ms", 0], "set:Rolls|s|delay|0.0;rebuild:;state: = 1"],
			["set_color", ["hex", "#abcdef"], "set:Rolls|s|color|#abcdef;state: = 1"], ["clear_color", [], "clear:Rolls|s|color;state: = 1"],
			["set_priority", ["priority", 7], "set:Rolls|s|priority|7;rebuild:;state: = 1"], ["clear_priority", [], "clear:Rolls|s|priority;rebuild:;state: = 1"],
			["set_tooltip", ["show_tooltip", 1], "set:Rolls|s|show_tooltip|1;state: = 1"], ["set_tooltip", ["show_tooltip", 0], "set:Rolls|s|show_tooltip|0;state: = 1"],
			["clear_tooltip", [], "clear:Rolls|s|show_tooltip;state: = 1"]]
		AssertEqual(Row[3], _HWP_Run(_HWP_Entry(Row[1], Row[2]*)), Row[1])
	for Row in [["set_delay", []], ["set_delay", ["ms", "250"]], ["set_delay", ["ms", 1.5]], ["set_delay", ["ms", -5]], ["set_color", []],
			["set_color", ["hex", ""]], ["set_priority", []], ["set_tooltip", []], ["set_tooltip", ["show_tooltip", "yes"]]]
		AssertEqual(" = 0", _HWP_Run(_HWP_Entry(Row[1], Row[2]*)), Row[1] . " without its value, case " . A_Index)
	for Message in [_HWP_Entry("other"), Map(), Map("action", "clear_delay"), Map("action", "clear_delay", "category", "gone")]
		AssertEqual(" = ", _HWP_Run(Message), "an unknown request " . A_Index)
	Whole := Map("action", "clear_delay", "category", "Rolls")
	AssertEqual("clear:Rolls||delay;rebuild:;state: = 1", _HWP_Run(Whole), "without a section, the whole category")
	Whole["section"] := ""
	AssertEqual("clear:Rolls||delay;rebuild:;state: = 1", _HWP_Run(Whole))
	Whole["category"] := "ext:Pack:w"
	AssertEqual("clear:ext.Pack||delay;rebuild:;state: = 1", _HWP_Run(Whole))
}
Test("hotstring settings page: each control writes its one value (hotstring-settings-page)", _HWP_Controls)

_HWP_Refused() {
	Failure := "failed:the hotstrings configuration change|0||1"
	AssertEqual("clear:Rolls|s|delay;state:;" . Failure . " = 0", _HWP_Run(_HWP_Entry("clear_delay"), 0), "the page shows the old value again, and the user is told")
	AssertEqual("close: = ", _HWP_Run(Map("action", "close")))
	AssertEqual("enable:a/b/c;state: = enabled", _HWP_Run(Map("action", "enable_entry", "key", "a/b/c")))
	AssertEqual("enable:;state: = enabled", _HWP_Run(Map("action", "enable_entry")))
	One := [_HWV_Common()]
	AssertEqual("clear:Rolls||;clear:Rolls|s|;rebuild:;state:;notice:hs_config.notify_reset_all|hs_config.btn_reset_all = 1",
		_HWP_Run(Map("action", "reset_all"), 1, One))
	AssertEqual("clear:Rolls||;clear:Rolls|s|;state:;" . Failure . " = 0", _HWP_Run(Map("action", "reset_all"), 0, One),
		"nothing was cleared: nothing to rebuild, no good news")
	AssertEqual("set:Rolls||color|#a;state:;" . Failure . " = 0", StrReplace(StrReplace(_HWP_Run(Map("action", "set_all_grey"), 0, One),
		";clear:Rolls|s|color"), HCWWEB_GREY, "#a"))
}
Test("hotstring settings page: a change that failed is told once (hotstring-settings-page)", _HWP_Refused)

_HWP_PartlyReset() {
	Calls := []
	Fakes := [[_HCW_RepublishIfBakedField, _HUI_Note(Calls, "rebuild")], [_HCWWeb_PushState, _HUI_Note(Calls, "state")]]
	_HUI_With(Fakes, () => (_HCWWeb_ReconcileReset(Map("succeeded", 1)), _HCWWeb_ReconcileReset(Map("succeeded", 0))))
	AssertEqual("rebuild:delay;state:;state:", _HUI_Join(Calls, ";"), "one value put back is enough for the hotstrings to be rebuilt")
}
Test("hotstring settings page: a reset that half worked still reaches the hotstrings (hotstring-settings-page)", _HWP_PartlyReset)

_HWP_Grey() {
	AssertEqual(_HCW_PaletteHex("gray"), HCWWEB_GREY)
	AssertEqual("set:Rolls||color|G;clear:Rolls|s|color;patch:x.toml||color|G;patch:x.toml|s|color|;set:ext.Pack||color|G;clear:ext.Pack|s|color;state: = 1",
		StrReplace(_HWP_Run(Map("action", "set_all_grey")), HCWWEB_GREY, "G"), "each category turns grey and its sections follow it")
}
Test("hotstring settings page: « all grey » reaches every category and section (hotstring-settings-page)", _HWP_Grey)

_HWP_Entries() {
	Calls := []
	Settings := Map("disabled_set", Map("a/b/c", true), "disabled", ["a/b/c"])
	Fakes := [[LanguageConflicts_Settings, () => Settings], [LoggerWarn, (*) => Calls.Push("warned")],
		[LanguageConflicts_DisabledWith, (Given, Key, Off) => Given == Settings ? Key . " " . Off : "other"],
		[_HS_LanguageWrite, _HUI_Note(Calls, "menu", true)]]
	Body() {
		AssertTrue(_HCWWeb_EnableEntry("a/b/c") == true)
		AssertEqual("menu:" . ConfigKey.HOTSTRINGS_DISABLED_ENTRIES . "|a/b/c 0", Calls[1], "the tray menu's own write")
		AssertTrue(_HCWWeb_EnableEntry("a/b/c", (*) => false) == false)
		AssertTrue(_HCWWeb_EnableEntry("a/b/d") == false && _HCWWeb_EnableEntry(5) == false)
		AssertEqual("warned|warned", Calls[2] . "|" . Calls[3])
		AssertEqual(3, Calls.Length)
	}
	_HUI_With(Fakes, Body)
	Labels := [[_HS_DisabledLabels, (List) => Map("k1", "one", "k2", 'two"')], [t, (Key) => InStr(Key, "enable") ? "on {1}" : Key]]
	AssertEqual('{"title":"menu.hotstrings.disabled_entries","none":"menu.hotstrings.disabled_entries_none","entries":'
		. '[{"key":"k1","label":"on one"},{"key":"k2","label":"on two\""}]}', _HUI_With(Labels, () => _HCWWeb_DisabledEntriesJson(Map("disabled", ["k1", "k2"]))))
}
Test("hotstring settings page: a hotstring turned off comes back by its key (hotstring-settings-page)", _HWP_Entries)





; ========================
; ========================
; ======= 2/ State =======
; ========================
; ========================

_HWP_State() {
	global _HCW_CATEGORY_LIST, _HCW_GROUP_LIST, _HCW_COLOR_PRESETS
	Saved := [_HCW_CATEGORY_LIST, _HCW_GROUP_LIST, _HCW_COLOR_PRESETS]
	Common := _HWV_Common("rolls"), Personal := _HWV_Personal()
	Common.Group := "common", Common.Label := 'Ro"lls'
	Personal.Group := "personal", Personal.Label := "x", Personal.Path := "C:\a\x.toml", Personal.ExtId := "id"
	Fakes := [[_HCW_GetSections, (Entry) => Entry.IsPersonal ? [] : [{ Name: "a", Title: 'A"' }, { Name: "b", Title: "B" }]],
		[_HCWWeb_FieldsJson, (Entry, Section) => '"f":"' . Entry.Key . "/" . Section . '"'], [HotstringsBaseDelay, () => 1.7506],
		[LanguageConflicts_Settings, () => "settings"], [_HCWWeb_DisabledEntriesJson, (Settings) => '"' . Settings . '"']]
	try {
		_HCW_CATEGORY_LIST := [Common, Personal]
		_HCW_GROUP_LIST := [{ Key: "common", Label: 'C"' }, { Key: "ext:a", Label: "E" }]
		_HCW_COLOR_PRESETS := [Map("Label", "Inherit", "Hex", ""), Map("Label", 'Re"d', "Hex", "#f00"), Map("Label", "Blue", "Hex", "#00f")]
		AssertEqual('{"categories":[{"name":"rolls","group":"common","title":"Ro\"lls","personal_path":"","ext_id":"","f":"rolls/","sections":['
			. '{"name":"a","title":"A\"","f":"rolls/a"},{"name":"b","title":"B","f":"rolls/b"}]},'
			. '{"name":"personal:x","group":"personal","title":"x","personal_path":"C:/a/x.toml","ext_id":"id","f":"personal:x/","sections":[]}],'
			. '"groups":[{"key":"common","label":"C\""},{"key":"ext:a","label":"E"}],'
			. '"presets":[{"label":"Re\"d","hex":"#f00"},{"label":"Blue","hex":"#00f"}],"global_default_delay_ms":1751,"disabled_entries":"settings"}',
			_HUI_With(Fakes, _HCWWeb_BuildStateJson))
	} finally _HCW_CATEGORY_LIST := Saved[1], _HCW_GROUP_LIST := Saved[2], _HCW_COLOR_PRESETS := Saved[3]
}
Test("hotstring settings page: the page receives its categories, groups and colours (hotstring-settings-page)", _HWP_State)

_HWP_Fields() {
	Read(Resolved, Defaults, Override) => _HUI_With([[_HCW_Resolve, (Entry, Section) => Resolved], [_HCW_TomlDefaults, (Entry, Section) => Defaults],
		[_HCW_UserOverride, (Entry, Section) => Override], [_HCW_FallbackDelayMs, (Entry) => 900], [_HCW_FallbackPriority, (Entry) => 10]],
		() => _HCWWeb_FieldsJson(_HWV_Common(), "s"))
	Nothing := _HWV_Values("", "", "", "")
	AssertEqual('"delay_ms":2251,"delay_default_ms":500,"delay_overridden":true,"color":"#1","color_default":"#2","color_overridden":true,'
		. '"show_tooltip":false,"show_tooltip_overridden":true,"priority":7,"priority_default":8,"priority_overridden":true',
		Read(_HWV_Values(2.2506, "#1", 0, 7), _HWV_Values(0.5, "#2", "", 8), _HWV_Values(0, "#3", 0, 0)))
	AssertEqual('"delay_ms":900,"delay_default_ms":900,"delay_overridden":false,"color":"","color_default":"","color_overridden":false,'
		. '"show_tooltip":true,"show_tooltip_overridden":false,"priority":10,"priority_default":10,"priority_overridden":false',
		Read({ Delay: "", Color: "" }, { Delay: "", Color: "" }, Nothing), "nothing chosen: the driver's own values")
	AssertTrue(InStr(Read(_HWV_Values(0, "", 1, ""), _HWV_Values(0, "", "", 8), Nothing), '"delay_ms":0,"delay_default_ms":0,') == 1, "no limit stays no limit")
	AssertTrue(InStr(Read(_HWV_Values(0, "", 1, ""), _HWV_Values(0, "", "", 8), Nothing), '"priority":8,"priority_default":8,') > 0)
	AssertTrue(InStr(Read(_HWV_Values(0, "", 1, ""), _HWV_Values(0, "", "", ""), Nothing), '"priority":10,"priority_default":10,') > 0,
		"a file that gives no priority leaves the source's own")
	AssertEqual("null", _HCWWeb_Num(""))
	AssertEqual(0, _HCWWeb_Num(0))
}
Test("hotstring settings page: each value comes with its default and whether it was changed (hotstring-settings-page)", _HWP_Fields)
