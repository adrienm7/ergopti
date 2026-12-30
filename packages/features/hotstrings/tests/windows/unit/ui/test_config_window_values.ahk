; tests/unit/hotstrings/ui/test_config_window_values.ahk

; ==============================================================================
; MODULE: Hotstring Settings Window Values Tests
; DESCRIPTION:
; What the settings window shows for a category or a section (the value in use,
; the file's own value, the user's change) and what it writes: each change goes
; to the file that owns it, a refused one is reported, and the running
; hotstrings are rebuilt only for the values they were registered with.
; ==============================================================================

#Requires AutoHotkey v2.0





; =========================
; =========================
; ======= 1/ Values =======
; =========================
; =========================

_HWV_Common(Key := "Rolls") => { Key: Key, Path: "", IsPersonal: false, IsExtension: false, IsVirtual: false }
_HWV_Personal() => { Key: "personal:x", Path: "x.toml", IsPersonal: true, IsExtension: false }
_HWV_Extension() => { Key: "ext:Pack:w", Path: "w.toml", IsPersonal: false, IsExtension: true, ExtId: "Pack" }

; The four values of one level, on one line.
_HWV_Line(Values) {
	Text := ""
	for Name in ["Delay", "Color", "ShowTooltip", "Priority"]
		Text .= (A_Index == 1 ? "" : "|") . (Values.HasOwnProp(Name) ? Values.%Name% : "-")
	return Text
}

_HWV_Values(Delay, Color, Tooltip, Priority, Sections := 0) {
	Values := { Delay: Delay, Color: Color, ShowTooltip: Tooltip, Priority: Priority }
	if IsObject(Sections)
		Values.Sections := Sections
	return Values
}

; Runs Body while a file reads as Config, noting which file was asked for.
_HWV_WithFile(Config, Asked, Body) {
	return _HUI_With([[ParseTomlGroupConfig, (Name, Path := "-") => (Asked.Push(Name . "," . Path), Config)]], Body)
}

_HWV_Fallbacks() {
	global UI_LLM_TIMEOUT_SEC
	Saved := UI_LLM_TIMEOUT_SEC
	UI_LLM_TIMEOUT_SEC := 1.2346
	try _HUI_With([[HotstringsBaseDelay, () => 1.4567]], () => (
		AssertEqual(1235, _HCW_FallbackDelayMs(_HWV_Common("llm_prediction"))),
		AssertEqual(1457, _HCW_FallbackDelayMs(_HWV_Common()))))
	finally UI_LLM_TIMEOUT_SEC := Saved
	AssertEqual(HSE_PRIORITY_PERSONAL, _HCW_FallbackPriority(_HWV_Personal()))
	AssertEqual(HSE_PRIORITY_PACKAGE, _HCW_FallbackPriority(_HWV_Extension()))
	AssertEqual(HSE_PRIORITY_COMMON, _HCW_FallbackPriority(_HWV_Common()))
	AssertTrue(HSE_PRIORITY_PERSONAL > HSE_PRIORITY_PACKAGE && HSE_PRIORITY_PACKAGE > HSE_PRIORITY_COMMON)
}
Test("hotstring window values: without a choice, the driver's delay and the source's priority (hotstring-window-values)", _HWV_Fallbacks)

_HWV_Defaults() {
	global UI_LLM_TIMEOUT_SEC, HOTSTRINGS_CATEGORY_DEFAULT_COLORS
	Asked := []
	File := _HWV_Values(1, "#111111", true, 5, Map("full", _HWV_Values(2, "#222222", false, 6), "bare", _HWV_Values("", "", "", "")))
	Read(Entry, Section) => _HWV_WithFile(File, Asked, () => _HWV_Line(_HCW_TomlDefaults(Entry, Section)))
	AssertEqual("1|#111111|-|5", Read(_HWV_Common(), ""))
	AssertEqual("2|#222222|-|6", Read(_HWV_Personal(), "Full"))
	AssertEqual("1|#111111|-|5", Read(_HWV_Extension(), "bare"), "a section that says nothing follows its file")
	AssertEqual("1|#111111|-|5", Read(_HWV_Extension(), "gone"))
	AssertEqual("Rolls,-;__personal__,x.toml;__ext__,w.toml;__ext__,w.toml", _HUI_Join(Asked, ";"))
	File := { Delay: "", Color: "", Sections: Map("s", { Delay: 3, Color: "" }) }
	AssertEqual("3||-|", Read(_HWV_Common(), "s"), "a file without a priority")
	Saved := [UI_LLM_TIMEOUT_SEC, HOTSTRINGS_CATEGORY_DEFAULT_COLORS]
	try {
		UI_LLM_TIMEOUT_SEC := 7
		HOTSTRINGS_CATEGORY_DEFAULT_COLORS := Map("llm_prediction", "#abcdef")
		Virtual := { Key: "llm_prediction", IsVirtual: true, IsPersonal: false, IsExtension: false }
		AssertEqual("7|#abcdef|-|", Read(Virtual, ""), "the predictions have no file of their own")
		HOTSTRINGS_CATEGORY_DEFAULT_COLORS := Map()
		AssertEqual("7||-|", Read(Virtual, ""))
		Virtual.Key := "other"
		AssertEqual("||-|", Read(Virtual, ""))
		AssertEqual(5, Asked.Length, "no file was read for them")
	} finally UI_LLM_TIMEOUT_SEC := Saved[1], HOTSTRINGS_CATEGORY_DEFAULT_COLORS := Saved[2]
}
Test("hotstring window values: the default is the file's own value, a section's first (hotstring-window-values)", _HWV_Defaults)

; A section's name is any word the user chose: none is taken for « no section »,
; « mutated » (the mutation tests' stand-in text) included.
_HWV_DefaultsOfAnySection() {
	Asked := []
	Read(File, Section) => _HWV_WithFile(File, Asked, () => _HWV_Line(_HCW_TomlDefaults(_HWV_Common(), Section)))
	for Name in ["s", "mutated", "my-words"]
		AssertEqual("2|#222222|-|6", Read(_HWV_Values(1, "#111111", true, 5, Map(Name, _HWV_Values(2, "#222222", false, 6))), StrUpper(Name)), Name)
}
Test("hotstring window values: a section of any name has its own default (hotstring-window-values)", _HWV_DefaultsOfAnySection)

_HWV_Overrides() {
	global _HotstringsOverrides
	Asked := []
	File := _HWV_Values(1, "#111111", true, 5, Map("s", _HWV_Values(2, "#222222", false, 6)))
	Read(Entry, Section) => _HWV_WithFile(File, Asked, () => _HWV_Line(_HCW_UserOverride(Entry, Section)))
	Saved := _HotstringsOverrides
	try {
		_HotstringsOverrides := Map("rolls", _HWV_Values(3, "#333333", 1, 7, Map("s", _HWV_Values(4, "#444444", 0, 8))),
			"ext.Pack", _HWV_Values(5, "#555555", 0, 9, Map("s", _HWV_Values(6, "#666666", 1, 10))),
			"old", { Delay: 1, Color: "", ShowTooltip: "", Sections: Map("s", { Delay: 2, Color: "", ShowTooltip: "" }) })
		AssertEqual("1|#111111|1|5", Read(_HWV_Personal(), ""), "in a file of the user's, what it holds is the choice")
		AssertEqual("2|#222222|0|6", Read(_HWV_Personal(), "S"))
		AssertEqual("|||", Read(_HWV_Personal(), "gone"))
		AssertEqual("__personal__,x.toml", Asked[1])
		AssertEqual("3|#333333|1|7", Read(_HWV_Common(), ""))
		AssertEqual("4|#444444|0|8", Read(_HWV_Common(), "S"))
		AssertEqual("|||", Read(_HWV_Common(), "gone"))
		AssertEqual("|||", Read(_HWV_Common("untouched"), ""))
		AssertEqual("5|#555555|0|9", Read(_HWV_Extension(), ""))
		AssertEqual("6|#666666|1|10", Read(_HWV_Extension(), "s"))
		AssertEqual("1|||", Read(_HWV_Common("old"), ""), "a choice saved before priorities")
		AssertEqual("2|||", Read(_HWV_Common("old"), "s"))
		AssertEqual(3, Asked.Length, "no file is read for the others")
		File := { Delay: 1, Color: "", ShowTooltip: "", Sections: Map("s", { Delay: 2, Color: "", ShowTooltip: "" }) }
		AssertEqual("1|||", Read(_HWV_Personal(), ""))
		AssertEqual("2|||", Read(_HWV_Personal(), "s"))
	} finally _HotstringsOverrides := Saved
}
Test("hotstring window values: the user's own choice is told from the default (hotstring-window-values)", _HWV_Overrides)

_HWV_Resolved() {
	Asked := []
	File := _HWV_Values(1, "#111111", false, 5, Map("full", _HWV_Values(2, "#222222", true, 6), "bare", _HWV_Values("", "", "", "")))
	Read(Section) => _HWV_WithFile(File, Asked, () => _HWV_Line(_HCW_Resolve(_HWV_Personal(), Section)))
	AssertEqual("1|#111111|0|5", Read(""))
	AssertEqual("2|#222222|1|6", Read("FULL"))
	AssertEqual("1|#111111|0|5", Read("bare"))
	AssertEqual("1|#111111|0|5", Read("gone"))
	AssertEqual("__personal__,x.toml", Asked[1])
	File := { Delay: "", Color: "", ShowTooltip: "", Sections: Map("s", { Delay: "", Color: "", ShowTooltip: "" }) }
	AssertEqual("||1|", Read(""), "the bubble is shown unless the file says no")
	AssertEqual("||1|", Read("s"))
	Extension := _HWV_Values(3, "#333333", 0, 7)
	Calls := []
	Body() {
		AssertEqual("3|#333333|0|7", _HWV_Line(_HCW_Resolve(_HWV_Extension(), "s")))
		AssertEqual("Pack|w.toml|s", Calls[1])
		Extension.DeleteProp("Priority")
		AssertEqual("3|#333333|0|", _HWV_Line(_HCW_Resolve(_HWV_Extension(), "")))
		AssertEqual("resolved", _HCW_Resolve(_HWV_Common(), "s"))
		AssertEqual("Rolls|s", Calls[3])
	}
	_HUI_With([[HotstringsResolveExt, (Args*) => (Calls.Push(_HUI_Join(Args)), Extension)],
		[HotstringsResolve, (Args*) => (Calls.Push(_HUI_Join(Args)), "resolved")]], Body)
}
Test("hotstring window values: the value in use comes from its own source (hotstring-window-values)", _HWV_Resolved)

; In a file of the user's too, a section of any name, « mutated » (the mutation
; tests' stand-in text) included, gives its own values.
_HWV_ResolvedOfAnySection() {
	Asked := []
	Read(File, Section) => _HWV_WithFile(File, Asked, () => _HWV_Line(_HCW_Resolve(_HWV_Personal(), Section)))
	for Name in ["s", "mutated", "my-words"]
		AssertEqual("2|#222222|1|6", Read(_HWV_Values(1, "#111111", false, 5, Map(Name, _HWV_Values(2, "#222222", true, 6))), StrUpper(Name)), Name)
}
Test("hotstring window values: a section of any name in the user's file has its own values (hotstring-window-values)", _HWV_ResolvedOfAnySection)





; ==========================
; ==========================
; ======= 2/ Changes =======
; ==========================
; ==========================

; Notes each write and rebuild; Answer is what every store says.
_HWV_Stores(Calls, Answer) {
	return [[HotstringsSetOverride, _HUI_Note(Calls, "set", Answer)], [HotstringsClearOverride, _HUI_Note(Calls, "clear", Answer)],
		[_HCW_PatchTomlMeta, _HUI_Note(Calls, "patch", Answer)], [RebuildHotstringsLive, _HUI_Note(Calls, "rebuild")],
		[LoggerError, (*) => Calls.Push("error")]]
}

_HWV_Writes() {
	Run(Fn, Args, Answer := 1) {
		Calls := []
		Result := _HUI_With(_HWV_Stores(Calls, Answer), () => Fn.Call(Args*))
		return _HUI_Join(Calls, ";") . " = " . (Result == true ? "yes" : Result == false ? "no" : "?")
	}
	AssertEqual("set:Rolls|s|delay|0.5;rebuild: = yes", Run(_HCW_SetOverride, [_HWV_Common(), "s", "delay", 0.5]))
	AssertEqual("set:ext.Pack||priority|7;rebuild: = yes", Run(_HCW_SetOverride, [_HWV_Extension(), "", "priority", 7]))
	AssertEqual("patch:x.toml|s|color|#abc = yes", Run(_HCW_SetOverride, [_HWV_Personal(), "s", "color", "#abc"]),
		"a color is read as the bubble is drawn: no rebuild")
	AssertEqual("set:Rolls||show_tooltip|0 = yes", Run(_HCW_SetOverride, [_HWV_Common(), "", "show_tooltip", 0]))
	AssertEqual("clear:Rolls|s|delay;rebuild: = yes", Run(_HCW_ClearOverride, [_HWV_Common(), "s", "delay"]))
	AssertEqual("clear:ext.Pack|s|color = yes", Run(_HCW_ClearOverride, [_HWV_Extension(), "s", "color"]))
	AssertEqual("patch:x.toml|s|priority|;rebuild: = yes", Run(_HCW_ClearOverride, [_HWV_Personal(), "s", "priority"]))
	for Refused in [0, "1", ""] {
		AssertEqual("set:Rolls||delay|1 = no", Run(_HCW_SetOverride, [_HWV_Common(), "", "delay", 1], Refused), "a write that failed changes nothing")
		AssertEqual("clear:Rolls||delay = no", Run(_HCW_ClearOverride, [_HWV_Common(), "", "delay"], Refused))
	}
	for Pair in [["glyph", "x"], ["Delay", 1], ["priority", 101], ["priority", "x"], ["show_tooltip", "true"], ["show_tooltip", 2],
			["color", "red"], ["color", "#12345"]]
		AssertEqual("error = no", Run(_HCW_SetOverride, [_HWV_Common(), "", Pair*]), Pair[1] . " " . Pair[2] . " is refused")
	AssertEqual("error = no", Run(_HCW_ClearOverride, [_HWV_Common(), "", "glyph"]))
	AssertEqual("set:Rolls||priority|100;rebuild: = yes", Run(_HCW_SetOverride, [_HWV_Common(), "", "priority", 100]))
}
Test("hotstring window values: a change goes to its own store and is refused when wrong (hotstring-window-values)", _HWV_Writes)

_HWV_RebuildFails() {
	Calls := []
	Fails(*) {
		throw Error("rebuild")
	}
	Fakes := _HWV_Stores(Calls, 1)
	Fakes[4] := [RebuildHotstringsLive, Fails]
	AssertTrue(_HUI_With(Fakes, () => _HCW_SetOverride(_HWV_Common(), "", "delay", 1)) == true, "the change is saved all the same")
	AssertEqual("set:Rolls||delay|1;error", _HUI_Join(Calls, ";"), "and the failure is logged")
}
Test("hotstring window values: a failed rebuild does not lose the change (hotstring-window-values)", _HWV_RebuildFails)

_HWV_Batch() {
	Fails(*) {
		throw Error("writer")
	}
	Calls := []
	Note(Name) => (Outcome) => Calls.Push(Name . " " . Outcome["succeeded"] . "/" . Outcome["attempted"])
	Run(Writes, Callbacks*) => _HUI_With([[LoggerError, (*) => Calls.Push("error")]], () => _HCW_RunWriteBatch(Writes, Callbacks*))
	Outcome := Run([() => 1, () => 0, Fails, () => "1", () => 2, "no function", () => true], Note("reconcile"), Note("success"), Note("failure"))
	AssertEqual("error|reconcile 2/7|failure 2/7", _HUI_Join(Calls), "one outcome is told, after the window was refreshed")
	AssertTrue(Outcome["ok"] == false && Outcome["failure_reported"] == false)
	AssertEqual("7 2 5", Outcome["attempted"] . " " . Outcome["succeeded"] . " " . Outcome["failed"])
	AssertEqual("2|3|4|5|6", _HUI_Join(Outcome["failed_indices"]))
	Calls := []
	Outcome := Run([() => 1], Note("reconcile"), Note("success"), Note("failure"))
	AssertEqual("reconcile 1/1|success 1/1", _HUI_Join(Calls))
	AssertTrue(Outcome["ok"] == true)
	AssertEqual(0, Outcome["failed"])
	Calls := []
	AssertTrue(Run([() => 1], Fails, Fails)["ok"] == true, "a window that is gone does not undo the write")
	AssertEqual("error|error", _HUI_Join(Calls))
	AssertTrue(Run([])["ok"] == true)
	Logged := []
	Outcome := _HUI_With([[LoggerError, (Tag, Message, Args*) => Logged.Push(_HUI_Join(Args))]],
		() => (_HCW_RunWriteBatch([() => 1], Fails, Fails), _HCW_RunWriteBatch([() => 1, Fails], 0, 0, Fails)))
	AssertEqual("reconciliation|writer;success|writer;2|writer;failure|writer", _HUI_Join(Logged, ";"), "the log names what failed")
	AssertEqual("1 1", Outcome["succeeded"] . " " . Outcome["failed"], "a write that broke after a good one is a failure")
	AssertTrue(_HCW_RunOutcomeCallback(0, Outcome, "x") == true)
	AssertTrue(_HCW_RunOutcomeCallback((*) => 0, Outcome, "x") == true)
	_HUI_With([[LoggerError, (*) => 0]], () => AssertTrue(_HCW_RunOutcomeCallback(Fails, Outcome, "x") == false))
}
Test("hotstring window values: a batch of writes has one outcome (hotstring-window-values)", _HWV_Batch)

_HWV_Reports() {
	Calls := []
	Body() {
		Outcome := Map("succeeded", 0, "failure_reported", false)
		AssertEqual("told", _HCW_ReportWriteFailure(Outcome))
		AssertTrue(Outcome["failure_reported"] == true)
		Outcome["succeeded"] := 1
		_HCW_ReportWriteFailure(Outcome)
		_HCW_ReportWriteFailure(Map())
		_HCW_ReportWriteFailure("nothing")
	}
	_HUI_With([[ConfigReportPersistenceFailure, _HUI_Note(Calls, "report", "told")]], Body)
	Whole := "report:the hotstrings configuration change|0||1", Partial := "report:the hotstrings configuration change|0||0"
	AssertEqual(_HUI_Join([Whole, Partial, Whole, Whole], ";"), _HUI_Join(Calls, ";"), "only a change saved in part says so")
}
Test("hotstring window values: the user is told whether part of the change was saved (hotstring-window-values)", _HWV_Reports)

_HWV_ResetPlan() {
	Entries := [_HWV_Common(), _HWV_Extension(), _HWV_Personal()]
	Sections := (Entry) => Entry.IsExtension ? [] : [{ Name: "s" }]
	Text := ""
	for Item in _HCW_BuildResetAllPlan(Entries, Sections, ["delay", "color"])
		Text .= Item.Kind . ":" . (Item.HasOwnProp("Category") ? Item.Category : Item.Path) . "|" . Item.Sec . "|" . Item.Field . ";"
	AssertEqual("override:Rolls||;override:Rolls|s|;override:ext.Pack||;personal:x.toml||delay;personal:x.toml||color;"
		. "personal:x.toml|s|delay;personal:x.toml|s|color;", Text)
	Calls := []
	Fakes := _HWV_Stores(Calls, 1)
	Fakes.Push([_HCW_GetSections, Sections])
	Body() {
		Writes := _HCW_BuildResetAllWrites(Entries)
		AssertEqual(0, Calls.Length, "nothing is written while it is prepared")
		for Write in Writes
			Write.Call()
	}
	_HUI_With(Fakes, Body)
	Expected := "clear:Rolls||;clear:Rolls|s|;clear:ext.Pack||"
	for Section in ["", "s"]
		for Field in ["delay", "color", "priority", "show_tooltip"]
			Expected .= ";patch:x.toml|" . Section . "|" . Field . "|"
	AssertEqual(Expected, _HUI_Join(Calls, ";"), "every field of the user's files is cleared")
}
Test("hotstring window values: « reset all » clears every category and section (hotstring-window-values)", _HWV_ResetPlan)





; ===================================
; ===================================
; ======= 3/ The user's files =======
; ===================================
; ===================================

_HWV_Patch() {
	Patch(Section, Field, Value, Text) => _HCW_BuildTomlMetaPatch(Section, Field, Value, Text)
	AssertEqual('[_meta]`ndelay = 0.500`n[[s]]`n"a" = "b"`n', Patch("", "delay", 0.5, '[_meta]`ndelay = 1`ndelay = 2`n[[s]]`n"a" = "b"`n'),
		"the value is replaced, once")
	AssertEqual('[_meta]`npriority = 3`ndelay = 0.500`n[[s]]`ndelay = 1', Patch("", "delay", 0.5, '[_meta]`npriority = 3`n[[s]]`ndelay = 1'),
		"or added at the end of its table, the others kept")
	AssertEqual('[_meta]`npriority = 3`ndelay = 0.500', Patch("", "delay", 0.5, '[_meta]`npriority = 3'), "also in the last table")
	AssertEqual('[_meta]`ndelay = 0.500', Patch("", "delay", 0.5, '[_meta]`ndelay = 1'))
	AssertEqual('[[my-words]]`n`n[_meta.sections.my-words]`ncolor = "#abc"', Patch("my-words", "color", "#abc", "[[my-words]]"), "a name with a hyphen, as the loader reads it")
	AssertEqual('[[s]]`n`n[_meta.sections.s]`ncolor = "#abc"', Patch("s", "color", "#abc", '[[s]]'), "a missing table is added")
	AssertEqual('[_meta]`ncolor = "#111"`n[_meta.sections.s]`ncolor = "#abc"`n[_meta.sections.t]`ncolor = "#222"',
		Patch("s", "color", "#abc", '[_meta]`ncolor = "#111"`n[_meta.sections.s]`ncolor = "#000"`n[_meta.sections.t]`ncolor = "#222"'),
		"only the section asked for changes")
	AssertEqual('[_meta]`n[[s]]', Patch("", "color", "", '[_meta]`ncolor  = "#111"`n[[s]]'), "an empty value removes the line")
	AssertEqual('[_meta]`npriority = 3`n[[s]]', Patch("", "color", "", '[_meta]`npriority = 3`n[[s]]'))
	AssertEqual('[_meta]`npriority = 3', Patch("", "color", "", '[_meta]`npriority = 3'))
	AssertEqual('[[s]]', Patch("s", "color", "", '[[s]]'), "nothing to remove, nothing added")
	AssertEqual('[_meta]`ncolor_name = 1`nshow_tooltip = false', Patch("", "show_tooltip", 0, '[_meta]`ncolor_name = 1`n  show_tooltip = true'))
	AssertEqual('[_meta]`ndelay = 0.500`npriority = 3', Patch("", "delay", 0.5, '[_meta]`ndelay = 1`npriority = 3'), "the line keeps its place")
	AssertEqual("[_meta]`r`ndelay = 0.500`r`n[[s]]`r`n", Patch("", "delay", 0.5, "[_meta]`r`ndelay = 1`r`n[[s]]`r`n"), "and the file its line breaks")
	AssertEqual('[_meta]`ndescription = "color = red"`ncolor_name = 1`n[[s]]', Patch("", "color", "",
		'[_meta]`ndescription = "color = red"`ncolor_name = 1`ncolor = "#111"`n[[s]]'), "a line that only mentions the setting stays")
	for Row in [["S", "color"], ["a.b", "color"], ["s", "glyph"], [1, "color"], ["", ""]] {
		Refusal := ""
		try Patch(Row[1], Row[2], "", "")
		catch ValueError as Err
			Refusal := Err.Message
		AssertEqual("Invalid personal TOML section or field identifier.", Refusal, "a name that is not one cannot reach the file")
	}
}
Test("hotstring window values: one line of the user's file changes, the rest stays (hotstring-window-values)", _HWV_Patch)

; A second header of the same name would make the whole file unreadable.
_HWV_PatchCommentedHeader() {
	AssertEqual("[_meta] # mine`ndelay = 0.500", _HCW_BuildTomlMetaPatch("", "delay", 0.5, "[_meta] # mine`ndelay = 1"))
	AssertEqual("[_meta.sections.s]  # mine`npriority = 3`ndelay = 0.500`n[[s]]",
		_HCW_BuildTomlMetaPatch("s", "delay", 0.5, "[_meta.sections.s]  # mine`npriority = 3`n[[s]]"))
}
Test("hotstring window values: a table whose header carries a comment is the one changed (commented-table-header)", _HWV_PatchCommentedHeader)

; A table the file repeats is still the target after its first block: each
; block gets the value once, and none loses it.
_HWV_PatchRepeatedHeader() {
	AssertEqual("[_meta]`ndelay = 0.500`n[_meta]`ndelay = 0.500`n[[s]]",
		_HCW_BuildTomlMetaPatch("", "delay", 0.5, "[_meta]`ndelay = 1`n[_meta]`ndelay = 2`n[[s]]"))
	AssertEqual("[_meta]`ndelay = 0.500`n[_meta]`npriority = 3`ndelay = 0.500",
		_HCW_BuildTomlMetaPatch("", "delay", 0.5, "[_meta]`ndelay = 1`n[_meta]`npriority = 3"))
}
Test("hotstring window values: a repeated table keeps the value in each block (hotstring-window-values)", _HWV_PatchRepeatedHeader)

_HWV_PatchFile() {
	Calls := []
	Commit(Path, Build) {
		Calls.Push("file")
		Calls.Push(Path . "=" . Build.Call("[_meta]"))
		return "stored"
	}
	Fails(*) {
		throw Error("locked")
	}
	Errors := [LoggerError, (*) => Calls.Push("error")]
	_HUI_With([[_PersonalTomlCommitPatch, Commit], Errors], () => (
		AssertEqual("stored", _HCW_PatchTomlMeta("x.toml", "s", "priority", 7)),
		AssertTrue(_HCW_PatchTomlMeta("x.toml", "a.b", "priority", 7) == false, "refused before the file is touched")))
	AssertEqual("file;x.toml=[_meta]`n`n[_meta.sections.s]`npriority = 7;error", _HUI_Join(Calls, ";"))
	Calls := []
	_HUI_With([[_PersonalTomlCommitPatch, Fails], Errors], () => AssertTrue(_HCW_PatchTomlMeta("x.toml", "", "priority", 7) == false))
	AssertEqual("error", _HUI_Join(Calls), "a file that cannot be written is reported")
}
Test("hotstring window values: the user's file is written through its owner (hotstring-window-values)", _HWV_PatchFile)

_HWV_Literals() {
	AssertEqual("0.250", _HCW_TomlValue("delay", 0.25))
	AssertTrue(_HCW_TomlValue("show_tooltip", 1) == "true")
	AssertTrue(_HCW_TomlValue("show_tooltip", 0) == "false")
	AssertEqual("7", _HCW_TomlValue("priority", 7))
	AssertEqual('"#aBc"', _HCW_TomlValue("color", "#aBc"))
	Refusal(Field, Value) {
		try _HCW_TomlValue(Field, Value)
		catch as Err
			return Type(Err) . ": " . Err.Message
		return "written"
	}
	AssertEqual("TypeError: show_tooltip must be a Boolean.", Refusal("show_tooltip", "yes"))
	AssertEqual("ValueError: Priority must be an integer from 0 through 100.", Refusal("priority", 101))
	AssertEqual("TypeError: Color must be a String.", Refusal("color", 5))
}
Test("hotstring window values: each kind of value is written in its own form (hotstring-window-values)", _HWV_Literals)
