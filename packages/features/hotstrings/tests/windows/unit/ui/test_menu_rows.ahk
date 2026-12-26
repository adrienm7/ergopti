; tests/unit/hotstrings/ui/test_menu_rows.ahk

; ==============================================================================
; MODULE: Hotstring Menu Rows Tests
; DESCRIPTION:
; The rows the Hotstrings menu offers for its settings: the delays, the preview
; bubbles, the word expanders and the user's own code. Each row is read as the
; menu shows it, and each click is followed to what it changes. A row whose
; declaration is refused never leaves a half-drawn list.
; ==============================================================================

#Requires AutoHotkey v2.0





; ==========================
; ==========================
; ======= 1/ Reading =======
; ==========================
; ==========================

; Rows as text: one line each, two spaces a level, « [x] » ticked, « [ ] » not,
; « (grey) » disabled, « > » before a native submenu.
_HMR_Text(Rows, Margin := "`n") {
	Text := ""
	for Row in Rows {
		Text .= Margin . (Row.Has("separator") ? "--" : (Row.Has("checked") ? (Row["checked"] ? "[x] " : "[ ] ") : "") . Row["label"]
			. (Row.Has("disabled") && Row["disabled"] ? " (grey" . (Row.Has("disabled_reason_key") ? ": " . Row["disabled_reason_key"] : "") . ")" : ""))
		if Row.Has("items")
			Text .= _HMR_Text(Row["items"], Margin . "  ")
		if Row.Has("submenu") && Row["submenu"] is Menu
			Text .= _HMR_Menu(Row["submenu"], Margin . "> ")
	}
	return Text
}

; The same of a menu as Windows holds it.
_HMR_Menu(Target, Margin := "`n") {
	Text := ""
	loop TrayMenuItemCount(Target) {
		Label := _CTC_LabelAt(Target, A_Index - 1), Child := TrayMenuSubmenuHandle(Target.Handle, A_Index - 1)
		State := DllCall("GetMenuState", "ptr", Target.Handle, "uint", A_Index - 1, "uint", 0x400, "uint")
		Text .= Margin . (Label == "" ? "--" : (State & 0x8 ? "[x] " : "") . Label . (!Child && State & 0x3 ? " (grey)" : ""))
		if Child
			Text .= _HMR_Menu(MenuFromHandle(Child), Margin . "  ")
	}
	return Text
}

; Clicks the row a path of labels leads to, in rows or in a native menu.
_HMR_Click(Rows, Path*) {
	global _MenuDispatchCallbacks
	Label := Path.RemoveAt(1)
	if Rows is Menu {
		loop TrayMenuItemCount(Rows) {
			if _CTC_LabelAt(Rows, A_Index - 1) !== Label
				continue
			if Path.Length
				return _HMR_Click(MenuFromHandle(TrayMenuSubmenuHandle(Rows.Handle, A_Index - 1)), Path*)
			return _MenuDispatchCallbacks[DllCall("GetMenuItemID", "ptr", Rows.Handle, "int", A_Index - 1, "uint")].Call()
		}
	} else {
		for Row in Rows
			if Row.Get("label", "") == Label
				return Path.Length ? _HMR_Click(Row.Has("items") ? Row["items"] : Row["submenu"], Path*) : Row["action"].Call()
	}
	throw Error("No row « " . Label . " ».")
}

; A driver function as it is, below the stand-in that answers for it.
_HMR_Real(Fn, Args*) => (Func.Prototype.Call)(Fn, Args*)

; Builds with one after the other of the calls to Fns refused: Build must
; answer Refusal each time, and its whole answer again afterwards.
_HMR_EachRefused(Fns, Build, Check, Extra := []) {
	Calls := 0, Refused := 0, Fakes := Extra.Clone()
	Wrap(Fn) => (Args*) => (++Calls == Refused ? false : _HMR_Real(Fn, Args*))
	for Fn in Fns
		Fakes.Push([Fn, Wrap(Fn)])
	Whole := _HUI_With(Fakes, Build)
	_HMP_Release(Whole is Array ? Whole : [Whole])
	Total := Calls
	AssertTrue(Total > 0)
	loop Total {
		Calls := 0, Refused := A_Index
		Check(_HUI_With(Fakes, Build), A_Index)
	}
}

_HMR_Empty(Answer, Index) => AssertTrue(Answer is Array && Answer.Length == 0, "refusal " . Index)





; ===========================
; ===========================
; ======= 2/ Settings =======
; ===========================
; ===========================

_HMR_Delays() {
	global UI_LLM_TIMEOUT_SEC, DYN_HOTSTRINGS_DEFAULT_DELAY, GLOBAL_DEFAULT_DELAY
	Saved := [UI_LLM_TIMEOUT_SEC, DYN_HOTSTRINGS_DEFAULT_DELAY, GLOBAL_DEFAULT_DELAY], Calls := []
	Delays := Map("magickey", 2, "autocorrection", 0.5, "llm_prediction", 9, "dynamichotstrings", 8)
	Fakes := [[t, (Key, *) => Key], [HotstringsBaseDelay, () => 0.75], [HotstringsResolve, (Name, *) => { HasOverride: Name == "autocorrection", Delay: Delays[Name] }],
		[_HS_PromptDefaultDelay, _HUI_Note(Calls, "default")], [_HS_PromptCategoryDelay, _HUI_Note(Calls, "delay")], [OpenHotstringsConfigWindow, _HUI_Note(Calls, "window")]]
	Body() {
		Rows := _HS_DelaysColorsRows(_HUI_Note(Calls, "open"))
		AssertExact("`n"
			. "menu.hotstrings.delays_colors`n"
			. "  menu.hotstrings.config_item`n"
			. "  --`n"
			. "  menu.hotstrings.tooltip_default: 750 msmenu.settings.default_indicator`n"
			. "  menu.hotstrings.delay_magic_key: 2000 msmenu.settings.default_indicator`n"
			. "  menu.hotstrings.delay_autocorrection: 500 ms`n"
			. "  --`n"
			. "  menu.hotstrings.tooltip_ai_acceptance: 3000 msmenu.settings.default_indicator`n"
			. "  menu.hotstrings.tooltip_autocompletion: 4000 msmenu.settings.default_indicator", _HMR_Text(Rows))
		for Row in Rows[1]["items"]
			if Row.Has("action")
				Row["action"].Call()
		AssertExact("open:;default:;delay:magickey|menu.hotstrings.delay_magic_key;delay:autocorrection|menu.hotstrings.delay_autocorrection;"
			. "delay:llm_prediction|menu.hotstrings.tooltip_ai_acceptance|3;delay:dynamichotstrings|menu.hotstrings.tooltip_autocompletion|4", _HUI_Join(Calls, ";"))
		_HMR_EachRefused([_HS_ParameterDelayCaptions, MenuRenderer_TemplateRows], _HS_DelaysColorsRows, _HMR_Empty)
	}
	UI_LLM_TIMEOUT_SEC := 3, DYN_HOTSTRINGS_DEFAULT_DELAY := 4, GLOBAL_DEFAULT_DELAY := 0.75
	try _HUI_With(Fakes, Body)
	finally UI_LLM_TIMEOUT_SEC := Saved[1], DYN_HOTSTRINGS_DEFAULT_DELAY := Saved[2], GLOBAL_DEFAULT_DELAY := Saved[3]
}
Test("hotstring menu rows: the delays are shown and each opens its own prompt (hotstring-menu-rows)", _HMR_Delays)

; A delay saved but not applied is named in the log.
_HMR_DelayLog() {
	Told := []
	Fails(*) {
		throw Error("busy")
	}
	Body() {
		for Rebuild in [Fails, (*) => 0]
			_HS_CommitBaseDelay(0.5, (*) => 1, Rebuild), _HS_CommitDelayOverride("rolls", 0.5, (*) => 1, Rebuild), _HS_ClearDelayOverride("sfb", (*) => 1, Rebuild)
	}
	_HUI_With([[LoggerError, (Module, Text, Values*) => Told.Push(StrReplace(Format(Text, Values*), "Delay change of "))]], Body)
	Raised := " was persisted but live rebuild failed: busy.", Refused := " was persisted but live rebuild was refused."
	Names := ["the base expansion delay", "the 'rolls' delay override", "the 'sfb' delay override"]
	loop 6
		AssertExact(Names[Mod(A_Index - 1, 3) + 1] . (A_Index < 4 ? Raised : Refused), Told[A_Index])
}
Test("hotstring menu rows: the log names the delay that was not applied (hotstring-menu-rows)", _HMR_DelayLog)

_HMR_Captions() {
	Five := Map("default", "a", ConfigLeaf.MAGIC_KEY, "b", "autocorrection", "c", "ai_acceptance", "d", "autocompletion", "e")
	Read(Root) => _HUI_With([[_MR_GetManifestRoot, () => Root]], _HS_ParameterDelayCaptions)
	AssertTrue(Read(Map("hotstrings_delay_captions", Five)) == Five)
	Changed(Name, Value := unset) {
		Copy := Five.Clone()
		if IsSet(Value)
			Copy[Name] := Value
		else
			Copy.Delete(Name)
		return Copy
	}
	Renamed := Changed("default"), Renamed["other"] := "a"
	for Captions in [Changed("other", "f"), Changed("default"), Renamed, Changed("default", ""), Changed("default", 5), Changed("autocompletion", Map()), "text", 0]
		AssertTrue(Read(Map("hotstrings_delay_captions", Captions)) == false && Type(Read(Map("hotstrings_delay_captions", Captions))) == "Integer", "captions " . A_Index)
	for Root in [Map(), 0]
		AssertExact(0, Read(Root))
}
Test("hotstring menu rows: the delays need all their captions (hotstring-menu-rows)", _HMR_Captions)

_HMR_Preview() {
	Calls := [], Off := ConfigLeaf.PREVIEW_COLORED_TOOLTIPS
	Body() {
		Rows := _HS_PreviewBubbleRows(_HUI_Note(Calls, "switch"))
		AssertExact("`n"
			. "menu.hotstrings.preview_bubbles`n"
			. "  [x] menu.hotstrings.tooltip_magic`n"
			. "  [x] menu.hotstrings.tooltip_autocorrect`n"
			. "  [x] menu.hotstrings.tooltip_ai`n"
			. "  --`n"
			. "  [ ] menu.hotstrings.tooltip_colored`n"
			. "  [x] menu.hotstrings.tooltip_glyphs`n"
			. "  --`n"
			. "  [x] menu.hotstrings.tooltip_announcements", _HMR_Text(Rows))
		for Row in Rows[1]["items"]
			if Row.Has("action")
				Row["action"].Call()
		AssertExact("switch:preview_star_enabled;switch:preview_autocorrect_enabled;switch:preview_ai_enabled;switch:preview_colored_tooltips;"
			. "switch:preview_category_glyphs;switch:preview_announcements", _HUI_Join(Calls, ";"))
		_HMR_EachRefused([MenuRenderer_CheckRow, MenuRenderer_TemplateRows], _HS_PreviewBubbleRows, _HMR_Empty)
		Root := _MR_GetManifestRoot(), Presence := Root["preview_presence_controls"]
		; Without its list, the switches of the bubbles are not offered by halves.
		try for Broken in ["text", 0] {
			Root["preview_presence_controls"] := Broken
			AssertEqual(0, _HS_PreviewBubbleRows().Length)
		} finally Root["preview_presence_controls"] := Presence
		Root.Delete("preview_presence_controls")
		try AssertEqual(0, _HS_PreviewBubbleRows().Length)
		finally Root["preview_presence_controls"] := Presence
	}
	_HUI_With([[t, (Key, *) => Key], [HSE_PreviewSwitchCurrent, (Name) => Name != Off]], Body)
}
Test("hotstring menu rows: each preview switch shows its state and turns alone (hotstring-menu-rows)", _HMR_Preview)

; Three built-in delimiters and two of the user's own.
_HMR_WithDelimiters(Body) {
	global HSE_Terminators, _HotstringsTerminatorRecords
	Saved := [HSE_Terminators, _HotstringsTerminatorRecords]
	Entry(Key, Enabled, Consume) => Map("key", Key, "label_key", "l." . Key, "default_enabled", Enabled, "consume", Consume)
	Catalogue := {}
	Dot := Entry("dot", false, false), Dot["type"] := "character"
	Catalogue.DefineProp("all", { Call: (*) => [Entry("space", true, true), Map("type", "separator"), Dot, Entry("comma", true, false)] })
	HSE_Terminators := Catalogue
	_HotstringsTerminatorRecords := { Builtin: Map("dot", { Enabled: 1, Consume: 1 }), Records: [{ Label: "x", Consume: 1, Enabled: 0 }, { Label: "y", Consume: 0, Enabled: 1 }] }
	try return Body.Call()
	finally HSE_Terminators := Saved[1], _HotstringsTerminatorRecords := Saved[2]
}

_HMR_Expanders() {
	Calls := []
	Fakes := [[t, (Key, *) => Key], [HotstringsTerminatorRecordCapture, (Record) => "<" . Record.Label . ">"]]
	for Fn in [_HS_DelimToggleEntry, _HS_DelimToggleConsume, _HS_DelimRecordRowClick, _HS_DelimRemoveRecord, _HS_DelimAddCustom, _HS_DelimSetAll, _HS_DelimReset]
		Fakes.Push([Fn, _HUI_Note(Calls, Fn.Name, "answer")])
	Body() {
		global _HotstringsTerminatorRecords
		Rows := _HS_WordExpanderRows()
		try {
			AssertExact("`nmenu.hotstrings.word_expanders`n"
				. "> menu.hotstrings.check_all`n"
				. "> menu.hotstrings.uncheck_all`n"
				. "> common.restore_recommended`n"
				. "> --`n"
				. "> [x] l.space menu.hotstrings.consumed_suffix`n"
				. "> --`n"
				. "> [x] l.dot menu.hotstrings.consumed_suffix`n"
				. "> [x] l.comma`n"
				. "> menu.hotstrings.consumed_delimiters`n"
				. ">   [x] l.space`n"
				. ">   [x] l.dot`n"
				. ">   l.comma`n"
				. "> --`n"
				. "> x menu.hotstrings.consumed_suffix`n"
				. ">   x`n"
				. ">   menu.hotstrings.delete_delimiter`n"
				. "> [x] y`n"
				. ">   [x] y`n"
				. ">   menu.hotstrings.delete_delimiter`n"
				. "> menu.hotstrings.add_delimiter", _HMR_Text(Rows))
			AssertFalse(Rows[1].Has("items"), "the menu that is built is the one shown")
			Built := Rows[1]["submenu"]
			for Path in [["menu.hotstrings.check_all"], ["menu.hotstrings.uncheck_all"], ["common.restore_recommended"], ["l.space menu.hotstrings.consumed_suffix"], ["l.comma"],
					["menu.hotstrings.consumed_delimiters", "l.dot"], ["x menu.hotstrings.consumed_suffix", "x"], ["y", "y"], ["y", "menu.hotstrings.delete_delimiter"], ["menu.hotstrings.add_delimiter"]]
				_HMR_Click(Built, Path*)
			AssertExact("_HS_DelimSetAll:1;_HS_DelimSetAll:0;_HS_DelimReset:;_HS_DelimToggleEntry:space|0|0|l.space menu.hotstrings.consumed_suffix;_HS_DelimToggleEntry:comma|0|0|l.comma;"
				. "_HS_DelimToggleConsume:dot|l.dot;_HS_DelimRecordRowClick:<x>|1|x;_HS_DelimRecordRowClick:<y>|0|y;_HS_DelimRemoveRecord:<y>;_HS_DelimAddCustom:", _HUI_Join(Calls, ";"))
		} finally _HS_PersonalReleaseMenus([Rows[1]["submenu"]])
		Own := _HS_WordExpanderRows(Map(MenuCommand.WORD_EXPANDERS_ENABLE_ALL, _HUI_Note(Calls, "own"), MenuCommand.WORD_EXPANDERS_DISABLE_ALL, _HUI_Note(Calls, "own off"),
			MenuCommand.WORD_EXPANDERS_RESTORE, _HUI_Note(Calls, "own back")))
		try {
			_HMR_Click(Own[1]["submenu"], "menu.hotstrings.check_all")
			AssertExact("own:", Calls[Calls.Length], "the commands the caller gives")
		} finally _HS_PersonalReleaseMenus([Own[1]["submenu"]])
		_HMR_EachRefused([MenuRenderer_TemplateRows], _HS_WordExpanderRows, _HMR_Empty)
		_HotstringsTerminatorRecords := 0
		Rows := _HS_WordExpanderRows()
		try AssertExact("`nmenu.hotstrings.word_expanders`n"
			. "> menu.hotstrings.check_all`n"
			. "> menu.hotstrings.uncheck_all`n"
			. "> common.restore_recommended`n"
			. "> --`n"
			. "> [x] l.space menu.hotstrings.consumed_suffix`n"
			. "> --`n"
			. "> l.dot`n"
			. "> [x] l.comma`n"
			. "> menu.hotstrings.consumed_delimiters`n"
			. ">   [x] l.space`n"
			. ">   l.dot`n"
			. ">   l.comma`n"
			. "> --`n"
			. "> menu.hotstrings.add_delimiter", _HMR_Text(Rows), "before the user's delimiters are read, those of the driver")
		finally _HS_PersonalReleaseMenus([Rows[1]["submenu"]])
	}
	_HUI_With(Fakes, () => _HMR_WithDelimiters(Body))
}
Test("hotstring menu rows: the word expanders list every delimiter and what it does (hotstring-menu-rows)", _HMR_Expanders)

_HMR_ExpanderCommand() {
	Ran := []
	Command := () => (Ran.Push("ran"), "answer")
	AssertExact("answer", _HS_WordExpanderCommand(Command, () => true, "item", 1))
	AssertExact(0, _HS_WordExpanderCommand(Command, () => false))
	AssertEqual(1, Ran.Length, "a menu left open after its state changed does nothing")
}
Test("hotstring menu rows: an expander command runs only while it is offered (hotstring-menu-rows)", _HMR_ExpanderCommand)





; =============================
; =============================
; ======= 3/ Delimiters =======
; =============================
; =============================

; What one change of the delimiters does, one word a step.
_HMR_CommitSteps(Ask, Stored := 1, Notice := 0, Redraw := 0) {
	Calls := []
	Fails(*) {
		throw Error("busy")
	}
	Note(Name, Fault) => (Args*) => (Calls.Push(Name . ":" . _HUI_Join(Args) . (A_IsCritical ? " held" : "")), Fault ? Fails() : 0)
	Store(Name) => (Args*) => (Calls.Push(Name . ":" . _HMR_Args(Args) . (A_IsCritical ? " held" : "")), Stored == "fails" ? Fails() : Stored)
	Fakes := [[t, (Key, *) => Key == "notify.word_expander_prefix" ? "<%s>" : Key], [LoggerError, (Module, Text, Reason) => Calls.Push("error " . Module . " " . Reason . " " . SubStr(Text, 1, 40))],
		[NotifierSend, Note("say", Notice)], [NotifyFeature, Note("notice", Notice)], [RebuildTrayMenu, Note("redraw", Redraw)]]
	for Fn in [HotstringsTerminatorToggle, HotstringsTerminatorSetAll, HotstringsTerminatorRestoreBuiltin, HotstringsTerminatorBuiltinCommit]
		Fakes.Push([Fn, Store(SubStr(Fn.Name, 21))])
	Answer := _HUI_With(Fakes, () => _HMR_WithDelimiters(Ask))
	return _HUI_Join(Calls, ";") . " = " . Answer
}

; The arguments of a store; a change of one delimiter as « key.field=value ».
_HMR_Args(Args) {
	Texts := []
	for Value in Args {
		if !(Value is Map) {
			Texts.Push(IsObject(Value) ? "<fn>" : Value)
			continue
		}
		for Key, Change in Value
			for Field, State in Change
				Texts.Push(Key . "." . Field . "=" . State)
	}
	return _HUI_Join(Texts)
}

_HMR_DelimiterChanges() {
	Entry := () => _HS_DelimToggleEntry("dot", 0, 0, "Dot"), Saved := "say:hs_config.notify_delimiters_saved|0;redraw: = 1"
	AssertExact("Toggle:dot|0;notice:<Dot>|1|0;redraw: = 1", _HMR_CommitSteps(Entry), "the notice names the delimiter")
	AssertExact("Toggle:dot|0;" . Saved, _HMR_CommitSteps(() => _HS_DelimToggleEntry("dot")), "without a name, the settings are saved")
	AssertExact("SetAll:1|0;" . Saved, _HMR_CommitSteps(() => _HS_DelimSetAll(true)))
	AssertExact("SetAll:0|0;" . Saved, _HMR_CommitSteps(() => _HS_DelimSetAll(false)))
	AssertExact("RestoreBuiltin:0;" . Saved, _HMR_CommitSteps(() => _HS_DelimReset()))
	AssertExact("BuiltinCommit:dot.consume=0|0;notice:<Dot menu.hotstrings.consumed_suffix>|0|0;redraw: = 1", _HMR_CommitSteps(() => _HS_DelimToggleConsume("dot", "Dot")))
	Kept() {
		global _HotstringsTerminatorRecords
		_HotstringsTerminatorRecords.Builtin["dot"].Consume := 0
		return _HS_DelimToggleConsume("dot", "Dot")
	}
	AssertExact("BuiltinCommit:dot.consume=1|0;notice:<Dot menu.hotstrings.consumed_suffix>|1|0;redraw: = 1", _HMR_CommitSteps(Kept))
	AssertExact(" = 0", _HMR_CommitSteps(() => _HS_DelimToggleConsume("gone", "Gone")), "a delimiter that is not there")
	Unread() {
		global _HotstringsTerminatorRecords := 0
		return _HS_DelimToggleConsume("dot", "Dot")
	}
	AssertExact(" = 0", _HMR_CommitSteps(Unread))
	for Stored in [0, "1", 2, ""]
		AssertExact("Toggle:dot|0 = 0", _HMR_CommitSteps(Entry, Stored), "a change that was not saved is not announced")
	AssertExact("Toggle:dot|0;error HotstringsMenu busy Delimiter transaction raised before publ = 0", _HMR_CommitSteps(Entry, "fails"))
	AssertExact("Toggle:dot|0;notice:<Dot>|1|0;error HotstringsMenu busy Delimiter settings were saved but the su;redraw: = 1", _HMR_CommitSteps(Entry, , true), "saved all the same")
	AssertExact("Toggle:dot|0;notice:<Dot>|1|0;redraw:;error HotstringsMenu busy Delimiter settings were saved but the tr = 1", _HMR_CommitSteps(Entry, , , true))
	; Called while the driver holds its threads, neither the file nor the notice is held.
	Held() {
		Critical(40)
		Answer := Entry(), After := A_IsCritical
		Critical("Off")
		AssertEqual(40, After, "the hold is given back")
		return Answer
	}
	AssertExact("Toggle:dot|0;notice:<Dot>|1|0;redraw: = 1", _HMR_CommitSteps(Held))
}
Test("hotstring menu delimiters: a change is saved, announced, then shown (hotstring-menu-rows)", _HMR_DelimiterChanges)

_HMR_DelimiterSeams() {
	Calls := []
	Notify := _HUI_Note(Calls, "told"), Redraw := _HUI_Note(Calls, "drawn")
	Body() {
		AssertTrue(_HS_DelimCommit(() => 1, Notify) == true)
		AssertExact("told:hs_config.notify_delimiters_saved||Iconi Mute", _HUI_Join(Calls, ";"), "a caller with its own notice has no tray to redraw")
		Calls.Length := 0
		_HS_DelimCommit(() => 1, Notify, 0, Redraw), _HS_DelimCommit(() => 1, 0, _HUI_Note(Calls, "own"), Redraw)
		AssertExact("told:hs_config.notify_delimiters_saved||Iconi Mute;drawn:;own:;drawn:", _HUI_Join(Calls, ";"))
	}
	_HUI_With([[t, (Key, *) => Key], [RebuildTrayMenu, _HUI_Note(Calls, "tray")]], Body)
}
Test("hotstring menu delimiters: a caller may tell and draw by itself (hotstring-menu-rows)", _HMR_DelimiterSeams)

_HMR_DelimiterRecords() {
	Calls := [], Fresh := [], Answer := "Yes", Admission := { Key: "custom_A4" }
	Edit(Change, Options := "none") {
		Calls.Push(Change["mode"] . " " . Change["key"] . " " . (Change["admission"] == Admission) . " " . (IsObject(Options) ? "options" : Options))
		return Calls.Length > 1 ? Map("status", "pending") : "removed"
	}
	Confirm(Args*) => (Calls.Push("ask " . _HUI_Join(Args)), Answer)
	Read(Body) => _HUI_With([[t, (Key, *) => Key == "notify.word_expander_prefix" ? "<%s>" : Key], [HotstringsTerminatorRecordsEdit, Edit], [Ui_MsgBox, Confirm],
		[HotstringsTerminatorRecordCurrent, (Given) => Given == Admission && Fresh.RemoveAt(1)]], Body)
	Question := "ask dialog.hotstrings.delete_delimiter_body|dialog.hotstrings.delete_delimiter_title|YesNo"
	Fresh := [true, true]
	Read(() => _HS_DelimRemoveRecord(Admission))
	AssertExact(Question . ";remove custom_A4 1 none", _HUI_Join(Calls, ";"))
	Answer := "No", Calls := [], Fresh := [true, true]
	AssertExact(0, Read(() => _HS_DelimRemoveRecord(Admission)))
	AssertExact(Question, _HUI_Join(Calls, ";"))
	Answer := "Yes", Calls := [], Fresh := [false]
	AssertExact(0, Read(() => _HS_DelimRemoveRecord(Admission)))
	AssertEqual(0, Calls.Length, "a row of an older menu asks nothing")
	Fresh := [true, false]
	AssertExact(0, Read(() => _HS_DelimRemoveRecord(Admission)))
	AssertExact(Question, _HUI_Join(Calls, ";"), "changed while the question was open: nothing is deleted")
	Calls := [], Fresh := [true, true]
	Read(() => _HS_DelimRemoveRecord(Admission, Map("confirm", (*) => "Yes")))
	AssertExact("remove custom_A4 1 options", _HUI_Join(Calls, ";"))
	Refused(Options) {
		Fresh := [true]
		return Read(() => _EXP_Answer(() => _HS_DelimRemoveRecord(Admission, Options)))
	}
	AssertExact("TypeError: Removing a terminator requires explicit owner options.", Refused("text"))
	AssertExact("TypeError: Removing a terminator requires a callable confirmation owner.", Refused(Map("confirm", "Yes")))
}
Test("hotstring menu delimiters: one of the user's is deleted after a question (hotstring-menu-rows)", _HMR_DelimiterRecords)

_HMR_RecordClick() {
	Calls := []
	Click(Receipt, Enabled) {
		Calls := []
		Answer := _HUI_With([[t, (Key, *) => "<%s>"], [NotifyFeature, _HUI_Note(Calls, "notice")], [_HS_DelimRecordState, (Args*) => (Calls.Push("state " . _HUI_Join(Args)), Receipt)]],
			() => _HS_DelimRecordRowClick("row", Enabled, "X", "options", "send"))
		AssertTrue(Answer == Receipt)
		return _HUI_Join(Calls, ";")
	}
	AssertExact("state row|1|options;notice:<X>|1|send", Click(Map("status", "pending"), true))
	AssertExact("state row|0|options;notice:<X>|0|send", Click(Map("status", "committed"), false))
	for Receipt in [false, Map("status", "refused")]
		AssertExact("state row|1|options", Click(Receipt, true), "a click that changed nothing says nothing")
	Calls := []
	_HUI_With([[t, (Key, *) => "%s"], [NotifyFeature, _HUI_Note(Calls, "notice")], [_HS_DelimRecordState, (Args*) => Map("status", "pending")]], () => _HS_DelimRecordRowClick("row", 1, "X"))
	AssertExact("notice:X|1|0", Calls[1])
}
Test("hotstring menu delimiters: a click on one of the user's says its new state (hotstring-menu-rows)", _HMR_RecordClick)





; ==================================
; ==================================
; ======= 4/ The user's code =======
; ==================================
; ==================================

_HMR_Code() {
	Calls := [], Problem := "", Declared := [Map("type", "feature", "i18n", "own.code", "path", "dyn.code"), "text", Map("type", "separator"),
		Map("type", "command", "id", MenuCommand.OPEN_USER_HOTSTRING_SOURCE), Map("type", "command", "id", MenuCommand.RELOAD_USER_HOTSTRING_SOURCE),
		Map("type", "command", "id", MenuCommand.CREATE_USER_HOTSTRING_EXAMPLE), Map("i18n", "untyped"), Map("type", "command", "id", "unknown"), Map("type", "feature", "i18n", "gone", "path", "gone")]
	Row(Menu, Id, Commands) => Id == "unknown" ? 0 : Map("label", Menu . "/" . Id, "action", Commands[Id])
	Fakes := [[t, (Key, *) => Key], [UserHotstringsProblem, () => Problem], [_MR_GetMenuDef, (Name) => Name == "programmable_hotstrings" ? Declared : []], [MenuRenderer_CommandRow, Row],
		[_ApplyMenuLabelDynamicSubstitutions, (Label, Path) => Label . "@" . Path], [MenuRowWithLabel, (Path, Label, Gate) => Path == "gone" ? "" : Map("label", Label . "@" . Path . "@" . Gate, "checked", true)],
		[UserHotstringsOpenSource, _HUI_Note(Calls, "open")], [UserHotstringsReload, _HUI_Note(Calls, "reload")], [UserHotstringsRepairWithExample, _HUI_Note(Calls, "example")]]
	Read(Now) {
		Problem := Now
		return _HUI_With(Fakes, _HS_ProgrammableHotstringRows)
	}
	Commands := (Grey) => "`nprogrammable_hotstrings/" . MenuCommand.OPEN_USER_HOTSTRING_SOURCE . Grey . "`nprogrammable_hotstrings/" . MenuCommand.RELOAD_USER_HOTSTRING_SOURCE
		. "`nprogrammable_hotstrings/" . MenuCommand.CREATE_USER_HOTSTRING_EXAMPLE
	Rows := Read("")
	AssertExact("`n[x] own.code@dyn.code@dyn.code@DynamicHotstrings" . Commands(""), _HMR_Text(Rows))
	_HUI_With(Fakes, () => (Rows[2]["action"].Call(), Rows[3]["action"].Call(), Rows[4]["action"].Call()))
	AssertExact("open:;reload:;example:", _HUI_Join(Calls, ";"))
	AssertExact("`n[x] own.code@dyn.code — menu.hotstrings.user_code.problem_failed@dyn.code@DynamicHotstrings" . Commands(""), _HMR_Text(Read("failed")), "the row says why the code does not run")
	AssertExact("`n[x] own.code@dyn.code — menu.hotstrings.user_code.problem_missing@dyn.code@DynamicHotstrings" . Commands(" (grey)"), _HMR_Text(Read("missing")), "a file that is not there cannot be opened")
}
Test("hotstring menu rows: the user's code says why it does not run (hotstring-menu-rows)", _HMR_Code)
