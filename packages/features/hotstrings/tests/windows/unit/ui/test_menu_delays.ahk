; tests/unit/hotstrings/ui/test_menu_delays.ahk

; ==============================================================================
; MODULE: Hotstring Menu Delays And Delimiters Tests
; DESCRIPTION:
; The delays of the Hotstrings menu: what each row shows, what its prompt
; proposes, and what an answer changes. A blank answer gives the inherited value
; back, a refused one changes nothing, and the hotstrings are rebuilt only after
; a change was saved. The same for the delimiters of the user.
; ==============================================================================

#Requires AutoHotkey v2.0





; =========================
; =========================
; ======= 1/ Labels =======
; =========================
; =========================

_HMD_Labels() {
	global GLOBAL_DEFAULT_DELAY
	Saved := GLOBAL_DEFAULT_DELAY
	Base := 0.75, Resolved := { HasOverride: false, Delay: 0.5 }
	Asked := []
	Body() {
		AssertEqual(LabelValue("menu.hotstrings.tooltip_default", "750 ms") . "menu.settings.default_indicator", _HS_DefaultDelayLabel())
		Base := 0.25
		AssertEqual(LabelValue("caption", "250 ms"), _HS_DefaultDelayLabel("caption"), "a delay of the user's own is no default")
		Base := 0
		AssertEqual(LabelValue("caption", "menu.hotstrings.infinite"), _HS_DefaultDelayLabel("caption"), "zero waits without limit")
		AssertEqual(LabelValue("k", "500 ms") . "menu.settings.default_indicator", _HS_CategoryDelayLabel("rolls", "k"))
		AssertEqual("rolls|", Asked[1], "the category's own delay")
		AssertEqual(LabelValue("k", "1500 ms") . "menu.settings.default_indicator", _HS_CategoryDelayLabel("rolls", "k", 1.5), "a category with a default of its own")
		Resolved := { HasOverride: true, Delay: 0.3 }
		AssertEqual(LabelValue("k", "300 ms"), _HS_CategoryDelayLabel("rolls", "k", 1.5), "the user's change first")
		Resolved.Delay := 0
		AssertEqual(LabelValue("k", "menu.hotstrings.infinite"), _HS_CategoryDelayLabel("rolls", "k"))
	}
	GLOBAL_DEFAULT_DELAY := 0.75
	try _HUI_With([[t, (Key) => Key], [HotstringsBaseDelay, () => Base], [HotstringsResolve, (Args*) => (Asked.Push(_HUI_Join(Args)), Resolved)]], Body)
	finally GLOBAL_DEFAULT_DELAY := Saved
}
Test("hotstring menu delays: a row shows the delay in use and whether it is the default (hotstring-menu-delays)", _HMD_Labels)





; ==========================
; ==========================
; ======= 2/ Prompts =======
; ==========================
; ==========================

; What every prompt and store of the delays does, noted in Calls.
_HMD_Fakes(Calls, Answers) {
	return [[t, (Key) => Key], [Ui_InputBox, (Args*) => (Calls.Push("ask " . _HUI_Join(Args)), Answers.Answer)], [HotstringsBaseDelay, () => 0.75],
		[HotstringsResolve, (Name, Section) => Section == "" ? Answers.Resolved : 0], [ValueCheckShowRefusal, (Key, Typed, Text) => Calls.Push("refuse " . Key . "|" . Text)],
		[HotstringsSetBaseDelay, _HUI_Note(Calls, "base", Answers.Stored)], [HotstringsSetOverride, _HUI_Note(Calls, "set", Answers.Stored)],
		[HotstringsClearOverride, _HUI_Note(Calls, "clear", Answers.Stored)], [RebuildHotstringsLive, _HUI_Note(Calls, "rebuild", Answers.Rebuilt)],
		[LoggerError, (*) => Calls.Push("error")]]
}

_HMD_Prompts() {
	Run(Text, Ask, Result := "OK", Override := false, Stored := 1, Rebuilt := 1) {
		Calls := []
		Fakes := _HMD_Fakes(Calls, { Answer: { Result: Result, Value: Text }, Resolved: { HasOverride: Override, Delay: 0.5 }, Stored: Stored, Rebuilt: Rebuilt })
		Answer := _HUI_With(Fakes, Ask)
		return _HUI_Join(Calls, ";") . " = " . Answer
	}
	Box(Title, Shown) => "ask menu.hotstrings.delay_prompt|" . Title . "|w340 h140|" . Shown
	Default := Box("menu.hotstrings.tooltip_default", 750)
	AssertEqual(Default . ";base:0.25;rebuild: = 1", Run("250", _HS_PromptDefaultDelay))
	AssertEqual(Default . " = ", Run("250", _HS_PromptDefaultDelay, "Cancel"))
	AssertEqual(Default . ";refuse " . ConfigKey.HOTSTRINGS_EXPANSION_DELAY . "|abc = ", Run("abc", _HS_PromptDefaultDelay))
	AssertEqual(Default . ";base:" . ManifestDefaultFor(ConfigKey.HOTSTRINGS_EXPANSION_DELAY) . ";rebuild: = 1", Run("", _HS_PromptDefaultDelay), "a blank answer is the default")
	Rolls := () => _HS_PromptCategoryDelay("rolls", "title")
	AssertEqual(Box("title", 500) . ";set:rolls||delay|0.25;rebuild: = 1", Run("250", Rolls))
	AssertEqual(Box("title", 500) . " = ", Run("250", Rolls, "Cancel"))
	AssertEqual(Box("title", 500) . ";clear:rolls||delay;rebuild: = 1", Run("", Rolls), "a blank answer gives the inherited delay back")
	AssertEqual(Box("title", 500) . ";refuse hotstrings_config.*.delay|abc = 0", Run("abc", Rolls))
	Own := () => _HS_PromptCategoryDelay("rolls", "title", 1.5)
	AssertEqual(Box("title", 1500) . ";set:rolls||delay|0.0;rebuild: = 1", Run("0", Own))
	AssertEqual(Box("title", 500) . " = ", Run("", Own, "Cancel", true), "the user's change is proposed first")
	for Row in [["250", _HS_PromptDefaultDelay, Default . ";base:0.25"], ["", Rolls, Box("title", 500) . ";clear:rolls||delay"], ["250", Rolls, Box("title", 500) . ";set:rolls||delay|0.25"]] {
		for Stored in [0, "1", 2]
			AssertEqual(Row[3] . " = 0", Run(Row[1], Row[2], , , Stored), "a delay not saved rebuilds nothing")
		for Rebuilt in [0, "1", 2]
			AssertEqual(Row[3] . ";rebuild:;error = 0", Run(Row[1], Row[2], , , , Rebuilt), "a rebuild that failed is no success")
	}
}
Test("hotstring menu delays: an answer is saved, then applied (hotstring-menu-delays)", _HMD_Prompts)

_HMD_Seams() {
	Calls := []
	Fails(*) {
		throw Error("busy")
	}
	Store := (Args*) => (Calls.Push(_HUI_Join(Args) . " critical " . (A_IsCritical ? 1 : 0)), 1), Rebuild := _HUI_Note(Calls, "rebuild", 1)
	Body() {
		for Row in [[(Fn, Then) => _HS_CommitBaseDelay(0.25, Fn, Then), "0.25"], [(Fn, Then) => _HS_ClearDelayOverride("rolls", Fn, Then), "rolls||delay"],
				[(Fn, Then) => _HS_CommitDelayOverride("rolls", 0.25, Fn, Then), "rolls||delay|0.25"],
				[(Fn, Then) => _HS_CategoryDelayAnswer("rolls", "250", Fn, 0, Then), "rolls||delay|0.25"],
				[(Fn, Then) => _HS_CategoryDelayAnswer("rolls", "", 0, Fn, Then), "rolls||delay"]] {
			Calls.Length := 0
			AssertTrue(Row[1](Store, Rebuild) == true)
			AssertEqual(Row[2] . " critical 0;rebuild:", _HUI_Join(Calls, ";"))
			Calls.Length := 0
			AssertTrue(Row[1](Fails, Rebuild) == false)
			AssertEqual("error", _HUI_Join(Calls), "a store that fails is logged and nothing is rebuilt")
			Calls.Length := 0
			AssertTrue(Row[1](Store, Fails) == false)
			AssertEqual(Row[2] . " critical 0;error", _HUI_Join(Calls, ";"))
			; Called while the driver holds its threads, the file work is not held.
			Calls.Length := 0
			PreviousCritical := Critical("On")
			try {
				AssertTrue(Row[1](Store, Rebuild) == true)
				AssertTrue(A_IsCritical, "the hold is given back")
			} finally Critical(PreviousCritical)
			AssertEqual(Row[2] . " critical 0;rebuild:", _HUI_Join(Calls, ";"))
		}
	}
	_HUI_With([[LoggerError, (*) => Calls.Push("error")]], Body)
}
Test("hotstring menu delays: a failed store or rebuild says so (hotstring-menu-delays)", _HMD_Seams)

_HMD_FileField() {
	Calls := [], Owner := {}
	Owner.DefineProp("Commit", { Call: (This, Args*) => (Calls.Push(_HUI_Join(Args)), "done") })
	Ask(Field, Text) {
		Calls.Length := 0
		Answer := _HUI_With([[ValueCheckShowRefusal, (Key, Typed, Given) => Calls.Push("refuse " . Key . "|" . Given)], [LoggerWarn, (Module, Text) => Calls.Push("log " . Module . " " . Text)],
				[t, (Key, *) => "[" . Key . "]"], [Ui_MsgBox, (Text, Title, Icon) => Calls.Push("told " . Text . " " . Title . " " . Icon)]],
			() => _HS_PersonalFileFieldAnswer(Owner, "s", Field, Text))
		return _HUI_Join(Calls, ";") . " = " . Answer
	}
	AssertEqual("s|delay|0.25 = done", Ask("delay", "250"))
	AssertEqual("s|delay| = done", Ask("delay", ""), "a blank answer gives the inherited value back")
	AssertEqual("s|priority|7 = done", Ask("priority", "7"))
	AssertEqual("s|priority| = done", Ask("priority", " "))
	AssertEqual("refuse hotstrings_config.*.priority|101 = 0", Ask("priority", "101"))
	AssertEqual("refuse hotstrings_config.*.delay|x = 0", Ask("delay", "x"))
	AssertEqual("s|color|#12abEF = done", Ask("color", " #12abEF "))
	AssertEqual("s|color|12abEF = done", Ask("color", "12abEF"))
	for Text in ["red", "#12345", "#1234567", "x#123456"]
		AssertEqual("log Hotstrings Typed color refused for a personal file.;told [dialog.value_check.not_color] [dialog.value_check.title] Iconx = 0", Ask("color", Text), "the user is told why")
	for Text in ["#123", "1234", "#12345678"]
		AssertEqual("s|color|" . Text . " = done", Ask("color", Text), "the short and transparent forms the file may hold")
	AssertEqual("s|color| = done", Ask("color", " "), "a blank answer gives the inherited color back")
}
Test("hotstring menu delays: a personal file takes the same answers (hotstring-menu-delays)", _HMD_FileField)





; =============================
; =============================
; ======= 3/ Delimiters =======
; =============================
; =============================

; Opens the « new delimiter » dialog; Answer.Call(Gui, Edit, Check, Button) is the user's.
_HMD_Dialog(Calls, Answer) {
	Controls := Map()
	Window := { Hwnd: 91, Closers: Map() }
	Add(This, Kind, Options, Text := "") {
		Calls.Push(Kind . " " . Options . " " . Text)
		Control := { Value: "" }
		Control.DefineProp("OnEvent", { Call: (Self, Name, Fn) => Self.%Name% := Fn })
		Controls[Kind] := Control
		return Control
	}
	Window.DefineProp("Add", { Call: Add })
	Window.DefineProp("OnEvent", { Call: (This, Name, Fn) => This.Closers[Name] := Fn })
	Window.DefineProp("Show", { Call: (This, Options) => Calls.Push("show " . Options) })
	Window.DefineProp("Destroy", { Call: (This) => Calls.Push("destroyed") })
	Fakes := [[t, (Key) => Key], [Gui_Create, (Options, Title) => (Calls.Push("window " . Options . "|" . Title), Window)],
		[Gui_SetFont, (Given, Args*) => Calls.Push("font " . _HUI_Join(Args))], [Ui_MsgBox, _HUI_Note(Calls, "message")], [WMPresentWindow, (Given) => Calls.Push("presented " . (Given == Window))],
		[WinWaitClose, (Title) => (Calls.Push("wait " . Title), Answer.Call(Window, Controls["Edit"], Controls["Checkbox"], Controls["Button"]))],
		[_HS_DelimAddRecordCommit, _HUI_Note(Calls, "add", "added")]]
	return _HUI_With(Fakes, _HS_DelimAddCustom)
}

_HMD_AddDelimiter() {
	global _HS_DelimAddGui
	Opened := "window |dialog.hotstrings.new_delimiter_title;font s10|Segoe UI;Text xm y10 w300 dialog.hotstrings.new_delimiter_prompt;Edit xm y+6 w60 Limit2 `;"
		. "Checkbox xm y+10 w300 dialog.hotstrings.consume_checkbox;Text xm y+14 w300 h1 0x10 `;Button xm y+10 w80 Default button.ok;show Center AutoSize;wait ahk_id 91"
	Fill(Text, Checked) => (Window, Edit, Check, Button) => (Edit.Value := Text, Check.Value := Checked, Button.Click.Call())
	Calls := []
	AssertEqual("added", _HMD_Dialog(Calls, Fill("¤", 1)))
	AssertEqual(Opened . ";destroyed;add:¤|1", _HUI_Join(Calls, ";"))
	AssertTrue(_HS_DelimAddGui == "", "the dialog may open again")
	Calls := []
	AssertEqual("added", _HMD_Dialog(Calls, Fill("¤", 0)))
	AssertEqual("add:¤|0", Calls[Calls.Length])
	Calls := []
	AssertTrue(_HMD_Dialog(Calls, Fill("", 0)) == false)
	AssertEqual(Opened . ";message:dialog.hotstrings.invalid_body|dialog.hotstrings.invalid_title|Icon!", _HUI_Join(Calls, ";"), "the dialog stays on a wrong character")
	for Way in ["Close", "Escape"] {
		Calls := [], Closer := Way
		AssertTrue(_HMD_Dialog(Calls, (Window, *) => Window.Closers[Closer].Call()) == false)
		AssertEqual(Opened . ";destroyed", _HUI_Join(Calls, ";"))
	}
	; Asked again while it is open: the same dialog comes forward.
	Calls := []
	Again := (Window, *) => AssertEqual("", _HS_DelimAddCustom())
	AssertTrue(_HMD_Dialog(Calls, Again) == false)
	AssertEqual(Opened . ";presented 1", _HUI_Join(Calls, ";"))
}
Test("hotstring menu delimiters: the dialog adds one character, kept or swallowed (hotstring-menu-delays)", _HMD_AddDelimiter)

_HMD_Records() {
	Calls := [], Current := true
	Edit(Change, Options := "none") {
		Text := ""
		for Name, Value in Change
			Text .= Name . "=" . (IsObject(Value) ? (Value is Map ? "{" . Value["key"] . "," . Value["char"] . "," . Value["label"] . "," . _HUI_Join([Value["consume"]]) . "}" : "row") : Value) . " "
		Calls.Push(Text . Options)
		return Map("status", "pending")
	}
	Admission := { Key: "custom_A4" }
	Body() {
		AssertEqual("pending", _HS_DelimAddRecordCommit("¤", 1)["status"])
		AssertEqual("pending", _HS_DelimAddRecordCommit("¤", 0, "options")["status"])
		Label := LabelValue("¤", "menu.hotstrings.custom_label")
		AssertEqual("mode=add record={custom_A4,¤," . Label . "," . _HUI_Join([TOML_Bool(1)]) . "} none", Calls[1])
		AssertEqual("mode=add record={custom_A4,¤," . Label . "," . _HUI_Join([TOML_Bool(0)]) . "} options", Calls[2])
		for Row in [["", 1], ["ab", 1], ["¤", 2], ["¤", "1"], ["¤", -1]]
			AssertTrue(_HS_DelimAddRecordCommit(Row[1], Row[2]) == false)
		AssertEqual(2, Calls.Length)
		AssertEqual("pending", _HS_DelimRecordState(Admission, 0)["status"])
		AssertEqual("admission=row enabled=0 key=custom_A4 mode=state none", Calls[3])
		Current := false
		AssertTrue(_HS_DelimRecordState(Admission, 1) == false, "a row of an older menu changes nothing")
		AssertEqual(3, Calls.Length)
	}
	_HUI_With([[t, (Key) => Key], [HotstringsTerminatorRecordsEdit, Edit], [HotstringsTerminatorRecordCurrent, (Given) => Current && Given == Admission]], Body)
}
Test("hotstring menu delimiters: a character becomes a record of its own (hotstring-menu-delays)", _HMD_Records)

_HMD_Notice() {
	global _HotstringsTerminatorRecords
	Saved := _HotstringsTerminatorRecords
	Calls := []
	try {
		for Enabled in [1, 0] {
			_HotstringsTerminatorRecords := { Builtin: Map("comma", { Enabled: Enabled, Consume: 0 }) }
			_HUI_With([[t, (Key) => Key . " %s"], [NotifyFeature, _HUI_Note(Calls, "notice")]], () => _HS_DelimEntryNotice("comma", "Comma", "send"))
		}
	} finally _HotstringsTerminatorRecords := Saved
	AssertEqual("notice:notify.word_expander_prefix Comma|1|send;notice:notify.word_expander_prefix Comma|0|send", _HUI_Join(Calls, ";"))
}
Test("hotstring menu delimiters: the notice names the delimiter and its state (hotstring-menu-delays)", _HMD_Notice)
