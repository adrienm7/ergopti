; tests/unit/ai/ui_mutation/test_settings_snapshots.ahk

; ==============================================================================
; MODULE: AI Settings Snapshot Mutation Tests
; DESCRIPTION:
; The admission snapshots and retained commands of ai/ui/menu/settings.ahk.
; ==============================================================================

#Requires AutoHotkey v2.0


; The canonical document matching _SET_Menu(), with one path overridden.
_SET_Document(Values) {
	Sections := Map(), Order := []
	for Path, Literal in Values {
		Dot := InStr(Path, ".", , -1)
		Section := SubStr(Path, 1, Dot - 1)
		if !Sections.Has(Section) {
			Sections[Section] := ""
			Order.Push(Section)
		}
		Sections[Section] .= SubStr(Path, Dot + 1) . " = " . Literal . "`n"
	}
	Text := ""
	for Section in Order
		Text .= "[" . Section . "]`n" . Sections[Section]
	return Text
}

_SET_Values() {
	return Map("llm.enabled", "true", "llm.models.selected", '"ollama"',
		"llm.profiles.num_predictions", "3", "llm.display.pred_indent", "2",
		"llm.display.streaming_multi", "true", "llm.display.show_info_bar", "true",
		"llm.trigger.url_bar_filter_enabled", "true", "llm.trigger.secure_filter_enabled", "false")
}

; Runs Body(Fx) over a private menu, a matching engine and a private file.
; Fx.Write(Values) rewrites the file, Fx.Match() restores the matching engine.
_SET_WithSource(Body) {
	global _LLM_Menu, _LLM_Engine, ConfigurationFile
	_SET_WithMenu(_Run)
	_Run(Menu_) {
		global _LLM_Engine, ConfigurationFile
		SavedEngine := _LLM_Engine
		SavedPath := ConfigurationFile
		Path := A_Temp . "\ergopti-set-source-" . DllCall("GetCurrentProcessId", "uint") . "-" . A_TickCount . ".toml"
		Fx := { Menu: Menu_, Path: Path }
		Fx.DefineProp("Write", { Call: (Self, Values) => _SET_WriteSource(Path, _SET_Document(Values)) })
		Fx.DefineProp("Match", { Call: (Self) => _SET_MatchEngine() })
		try {
			ConfigurationFile := Path
			Fx.Write(_SET_Values())
			Fx.Match()
			_SET_Stubs([LLM_AuxGeneration, (*) => 7], () => Body.Call(Fx))
		} finally {
			ConfigurationFile := SavedPath
			_LLM_Engine := SavedEngine
			if FileExist(Path)
				FileDelete(Path)
		}
	}
}

_SET_WriteSource(Path, Text) {
	if FileExist(Path)
		FileDelete(Path)
	FileAppend(Text, Path, "UTF-8-RAW")
}

_SET_MatchEngine() {
	global _LLM_Menu, _LLM_Engine
	_LLM_Engine := _LLM_Menu.Clone()
}

; Asserts the snapshot blocks for every divergence of the engine on Keys.
_SET_EngineBlocks(Snapshot, Keys) {
	global _LLM_Engine
	for Key, Other in Keys {
		_SET_MatchEngine()
		_LLM_Engine.Delete(Key)
		AssertTrue(Snapshot.Call()["blocked"], "engine without " . Key)
		_SET_MatchEngine()
		_LLM_Engine[Key] := Other
		AssertTrue(Snapshot.Call()["blocked"], "engine disagrees on " . Key)
	}
	_LLM_Engine := []
	AssertTrue(Snapshot.Call()["blocked"], "a non-map engine")
	_LLM_Engine := unset
	AssertTrue(Snapshot.Call()["blocked"], "no engine")
	_SET_MatchEngine()
	AssertFalse(Snapshot.Call()["blocked"], "the restored engine admits")
}

; Asserts every file divergence in Vectors (path, literal or "" to drop) blocks.
_SET_FileBlocks(Fx, Snapshot, Vectors) {
	for Vector in Vectors {
		Values := _SET_Values()
		Values[Vector[1]] := Vector[2]
		Fx.Write(Values)
		AssertTrue(Snapshot.Call()["blocked"], "file " . Vector[1] . " = " . Vector[2])
	}
	Fx.Write(_SET_Values())
	AssertFalse(Snapshot.Call()["blocked"])
}

; A missing file or one changing under the read blocks.
_SET_SourceBlocks(Fx, Snapshot) {
	FileDelete(Fx.Path)
	Missing := Snapshot.Call()
	AssertTrue(Missing["blocked"], "a missing file")
	Fx.Write(_SET_Values())
	Reads := [0]
	_SET_Stubs([_LLM_Menu_EnableReadSource, (*) => (Reads[1] += 1,
		Map("path", Fx.Path, "bytes", Buffer(1, Reads[1])))],
		() => AssertTrue(Snapshot.Call()["blocked"], "a file changing under the read"))
	_SET_Stubs([_LLM_Menu_EnableReadSource, (*) => _SET_DiskGone()],
		() => AssertTrue(Snapshot.Call()["blocked"], "an unreadable source"))
}

_SET_DiskGone() {
	throw Error("disk gone")
}

; A table replaced by a scalar cannot be read, whatever the default says.
_SET_BlockedRead(Fx, Snapshot, Field, Path) {
	Fx.Menu[Field] := ManifestDefaultFor(Path)
	Fx.Match()
	Values := _SET_Values()
	Values.Delete("llm.models.selected")
	Values["llm.models"] := '"scalar"'
	Fx.Write(Values)
	AssertTrue(Snapshot.Call()["blocked"], "an unreadable table")
}

_SET_PrivacySnapshot() {
	_SET_WithSource(_Body)
	_Body(Fx) {
		global _LLM_Engine
		for Key, Value in Map("disable_url_bars", true, "disable_password_fields", false) {
			S := _LLM_Menu_PrivacySnapshot(Key)
			AssertTrue(S["owner"] == Fx.Menu)
			AssertEqual(7, S["generation"])
			AssertEqual("ollama", S["backend"])
			AssertEqual(Value, S["value"])
			AssertTrue(S["enabled"])
			AssertFalse(S["paused"])
			AssertFalse(S["blocked"], Key)
			AssertEqual(Fx.Path, S["source"]["path"])
		}
		Snap := _LLM_Menu_PrivacySnapshot.Bind("disable_url_bars")
		Suspend(true)
		AssertTrue(Snap.Call()["paused"])
		Suspend(false)
		Other := _LLM_Menu_PrivacySnapshot("streaming")
		AssertTrue(Other["blocked"])
		AssertEqual(0, Other["source"], "only privacy keys read the file")
		AssertEqual(true, Other["value"])
		AssertEqual("", _LLM_Menu_PrivacySnapshot("unknown")["value"])
		_SET_EngineBlocks(Snap, Map("enabled", false, "backend", "Ollama", "disable_url_bars", false))
		_LLM_Engine["backend"] := 3
		AssertTrue(Snap.Call()["blocked"])
		Fx.Match()
		_SET_FileBlocks(Fx, Snap, [["llm.enabled", "false"], ["llm.enabled", "1"],
			["llm.models.selected", '"Ollama"'], ["llm.models.selected", "3"],
			["llm.trigger.url_bar_filter_enabled", "false"], ["llm.trigger.url_bar_filter_enabled", "1"]])
		_SET_SourceBlocks(Fx, Snap)
		Warnings := []
		_SET_Stubs([_LLM_Menu_EnableReadSource, (*) => _SET_DiskGone(),
			LoggerWarn, (Self, Args*) => Warnings.Push(Args)], () => AssertTrue(Snap.Call()["blocked"]))
		AssertEqual(1, Warnings.Length, "an unreadable source is reported")
		AssertEqual("Privacy row source is unavailable: {1}.", Warnings[1][2])
		AssertEqual("disk gone", Warnings[1][3])
		_SET_BlockedRead(Fx, Snap, "backend", "llm.models.selected")
	}
}
Test("settings snapshots: a privacy row is admitted only when menu, engine and file agree", _SET_PrivacySnapshot)

; Absent leaves read as their shipped values.
_SET_SparseSnapshots() {
	_SET_WithSource(_Body)
	_Body(Fx) {
		for Field, Path in Map("enabled", "llm.enabled", "backend", "llm.models.selected",
			"n_predictions", "llm.profiles.num_predictions", "pred_indent", "llm.display.pred_indent",
			"show_info_bar", "llm.display.show_info_bar", "disable_url_bars", "llm.trigger.url_bar_filter_enabled",
			"disable_password_fields", "llm.trigger.secure_filter_enabled")
			Fx.Menu[Field] := ManifestDefaultFor(Path)
		Fx.Menu["show_all_at_once"] := LLM_DisplayShowAll(ManifestDefaultFor("llm.display.streaming_multi"))
		Fx.Menu["enabled"] := true
		Fx.Match()
		Fx.Write(Map("llm.enabled", "true"))
		AssertFalse(_LLM_Menu_PrivacySnapshot("disable_url_bars")["blocked"])
		AssertFalse(_LLM_Menu_PrivacySnapshot("disable_password_fields")["blocked"])
		AssertFalse(_LLM_Menu_InfoBarSnapshot()["blocked"])
		AssertFalse(_LLM_Menu_IndentSnapshot()["blocked"])
	}
}
Test("settings snapshots: a sparse file reads its shipped values", _SET_SparseSnapshots)

_SET_InfoBarSnapshot() {
	_SET_WithSource(_Body)
	_Body(Fx) {
		S := _LLM_Menu_InfoBarSnapshot()
		AssertTrue(S["owner"] == Fx.Menu)
		AssertEqual(7, S["generation"])
		AssertEqual("ollama", S["backend"])
		AssertEqual(true, S["info_bar"])
		AssertTrue(S["enabled"])
		AssertFalse(S["paused"])
		AssertFalse(S["blocked"])
		Suspend(true)
		AssertTrue(_LLM_Menu_InfoBarSnapshot()["paused"])
		Suspend(false)
		_SET_EngineBlocks(_LLM_Menu_InfoBarSnapshot, Map("enabled", false, "backend", "api", "show_info_bar", false))
		_SET_FileBlocks(Fx, _LLM_Menu_InfoBarSnapshot, [["llm.enabled", "false"], ["llm.enabled", "1"],
			["llm.display.show_info_bar", "false"], ["llm.display.show_info_bar", "1"], ["llm.models.selected", '"api"']])
		_SET_SourceBlocks(Fx, _LLM_Menu_InfoBarSnapshot)
		_SET_BlockedRead(Fx, _LLM_Menu_InfoBarSnapshot, "backend", "llm.models.selected")
	}
}
Test("settings snapshots: the Info Bar row is admitted only when menu, engine and file agree", _SET_InfoBarSnapshot)

_SET_IndentSnapshot() {
	_SET_WithSource(_Body)
	_Body(Fx) {
		S := _LLM_Menu_IndentSnapshot()
		AssertTrue(S["owner"] == Fx.Menu)
		AssertEqual(7, S["generation"])
		AssertEqual("ollama", S["backend"])
		AssertEqual(2, S["indentation"])
		AssertEqual(true, S["progressive"])
		AssertEqual(3, S["count"])
		AssertTrue(S["enabled"])
		AssertFalse(S["paused"])
		AssertFalse(S["blocked"])
		Suspend(true)
		AssertTrue(_LLM_Menu_IndentSnapshot()["paused"])
		Suspend(false)
		_SET_EngineBlocks(_LLM_Menu_IndentSnapshot, Map("enabled", false, "backend", "api", "pred_indent", 3,
			"n_predictions", 4, "show_all_at_once", true))
		_SET_FileBlocks(Fx, _LLM_Menu_IndentSnapshot, [["llm.enabled", "false"], ["llm.enabled", "1"],
			["llm.profiles.num_predictions", "4"], ["llm.profiles.num_predictions", "3.5"],
			["llm.display.pred_indent", "3"], ["llm.display.streaming_multi", "false"],
			["llm.display.streaming_multi", "1"], ["llm.models.selected", '"api"']])
		; A whole float is the same count or offset.
		Values := _SET_Values()
		Values["llm.profiles.num_predictions"] := "3.0"
		Values["llm.display.pred_indent"] := "2.0"
		Fx.Write(Values)
		AssertFalse(_LLM_Menu_IndentSnapshot()["blocked"])
		Fx.Write(_SET_Values())
		_SET_SourceBlocks(Fx, _LLM_Menu_IndentSnapshot)
		_SET_BlockedRead(Fx, _LLM_Menu_IndentSnapshot, "backend", "llm.models.selected")
	}
}
Test("settings snapshots: an indent row is admitted only when menu, engine and file agree", _SET_IndentSnapshot)

_SET_StreamingSnapshot() {
	_SET_WithSource(_Body)
	_Body(Fx) {
		global _LLM_Engine
		S := _LLM_Menu_StreamingSnapshot()
		AssertTrue(S["owner"] == Fx.Menu)
		AssertEqual(0, S["generation"])
		AssertEqual("ahk", S["platform"])
		AssertEqual("ollama", S["backend"])
		AssertEqual(true, S["streaming"])
		AssertEqual(true, S["progressive"])
		AssertTrue(S["enabled"])
		AssertFalse(S["paused"])
		AssertFalse(S["blocked"])
		Fx.Menu["streaming"] := false
		Fx.Menu["show_all_at_once"] := true
		S := _LLM_Menu_StreamingSnapshot()
		AssertEqual(false, S["streaming"])
		AssertEqual(false, S["progressive"])
		Suspend(true)
		AssertTrue(_LLM_Menu_StreamingSnapshot()["paused"])
		Suspend(false)
		_SET_EngineBlocks(_LLM_Menu_StreamingSnapshot, Map("enabled", false, "backend", "api"))
		Fx.Menu["backend"] := "api"
		Fx.Match()
		AssertTrue(_LLM_Menu_StreamingSnapshot()["blocked"], "a buffered backend cannot stream")
	}
}
Test("settings snapshots: streaming is admitted only for an agreeing streaming backend", _SET_StreamingSnapshot)

_SET_Acknowledge(Calls, Answer, Args*) {
	Calls.Push(Args)
	return Answer
}

_SET_PrivacyCommand() {
	_SET_WithSource(_Body)
	_Body(Fx) {
		Calls := []
		Expected := _LLM_Menu_PrivacySnapshot("disable_url_bars")
		AssertEqual(true, _LLM_Menu_PrivacyCommand(Expected, "disable_url_bars", _SET_Acknowledge.Bind(Calls, 1)))
		AssertEqual("disable_url_bars", Calls[1][1])
		AssertEqual(false, Calls[1][2], "the check is flipped")
		AssertTrue(Calls[1][3] == Expected)
		for Refusal in [false, "", "done", Map()]
			AssertEqual(false, _LLM_Menu_PrivacyCommand(Expected, "disable_url_bars", _SET_Acknowledge.Bind(Calls, Refusal)))
		AssertEqual(5, Calls.Length)
		Set_ := []
		_SET_Stubs([LLM_Menu_SetPrivacy, (Self, Args*) => (Set_.Push(Args), Set_.Length == 1)], _Default)
		_Default() {
			AssertEqual(true, _LLM_Menu_PrivacyCommand(Expected, "disable_url_bars"))
			AssertEqual(false, _LLM_Menu_PrivacyCommand(Expected, "disable_url_bars"))
		}
		AssertEqual("disable_url_bars", Set_[1][1])
		AssertEqual(false, Set_[1][2])
		AssertTrue(Set_[1][3] == Expected)
		FileAppend("# foreign`n", Fx.Path, "UTF-8-RAW")
		AssertEqual(false, _LLM_Menu_PrivacyCommand(Expected, "disable_url_bars", _SET_Acknowledge.Bind(Calls, 1)))
		Fx.Write(_SET_Values())
		Fx.Menu["enabled"] := false
		Fx.Match()
		AssertEqual(false, _LLM_Menu_PrivacyCommand(Expected, "disable_url_bars", _SET_Acknowledge.Bind(Calls, 1)))
		AssertEqual(5, Calls.Length, "a stale row reaches no owner")
	}
}
Test("settings snapshots: a privacy command needs the same source and an acknowledgement", _SET_PrivacyCommand)

_SET_RetainedCommands() {
	_SET_WithSource(_Body)
	_Body(Fx) {
		Calls := []
		Info := _LLM_Menu_InfoBarSnapshot()
		Indent := _LLM_Menu_IndentSnapshot()
		Stream := _LLM_Menu_StreamingSnapshot()
		AssertEqual(true, _LLM_Menu_InfoBarCommand(Info, _SET_Acknowledge.Bind(Calls, 1)))
		AssertEqual(false, Calls[1][1])
		AssertTrue(Calls[1][2] == Info)
		AssertEqual(true, _LLM_Menu_IndentCommand(Indent, -3, _SET_Acknowledge.Bind(Calls, 1)))
		AssertEqual(-3, Calls[2][1])
		AssertTrue(Calls[2][2] == Indent)
		AssertEqual(true, _LLM_Menu_StreamingCommand(Stream, _SET_Acknowledge.Bind(Calls, 1)))
		AssertEqual(0, Calls[3].Length)
		AssertEqual(false, _LLM_Menu_InfoBarCommand(Info, _SET_Acknowledge.Bind(Calls, "done")))
		AssertEqual(false, _LLM_Menu_IndentCommand(Indent, -3, _SET_Acknowledge.Bind(Calls, "done")))
		AssertEqual(false, _LLM_Menu_StreamingCommand(Stream, _SET_Acknowledge.Bind(Calls, "done")))
		AssertEqual(6, Calls.Length)
		AssertEqual(false, _LLM_Menu_IndentCommand(Indent, 8, _SET_Acknowledge.Bind(Calls, 1)), "outside the choices")
		FileAppend("# foreign`n", Fx.Path, "UTF-8-RAW")
		AssertEqual(false, _LLM_Menu_InfoBarCommand(Info, _SET_Acknowledge.Bind(Calls, 1)), "the file changed")
		AssertEqual(false, _LLM_Menu_IndentCommand(Indent, -3, _SET_Acknowledge.Bind(Calls, 1)), "the file changed")
		Fx.Write(_SET_Values())
		Fx.Menu["enabled"] := false
		Fx.Match()
		AssertEqual(false, _LLM_Menu_InfoBarCommand(Info, _SET_Acknowledge.Bind(Calls, 1)))
		AssertEqual(false, _LLM_Menu_IndentCommand(Indent, -3, _SET_Acknowledge.Bind(Calls, 1)))
		AssertEqual(false, _LLM_Menu_StreamingCommand(Stream, _SET_Acknowledge.Bind(Calls, 1)))
		AssertEqual(6, Calls.Length, "a stale row reaches no owner")
	}
}
Test("settings snapshots: retained rows pass their value on only while still current", _SET_RetainedCommands)

; Returns the position of the row whose caption starts with the label of Key.
_SET_Position(Built, Key) {
	Label := t(Key)
	Label := InStr(Label, "%") ? SubStr(Label, 1, InStr(Label, "%") - 1) : Label
	Loop TrayMenuItemCount(Built)
		if InStr(_CTC_LabelAt(Built, A_Index - 1), Label) == 1
			return A_Index - 1
	throw Error("The menu omitted " . Key)
}

_SET_Child(Built, Position) {
	Handle := DllCall("GetSubMenu", "ptr", Built.Handle, "int", Position, "ptr")
	Assert(Handle, "the row opens a submenu")
	return MenuFromHandle(Handle)
}

_SET_TriggerMenuDefaults() {
	_SET_WithSource(_Body)
	_Body(Fx) {
		Calls := []
		_SET_Stubs([LLM_Menu_OnInstantToggle, (*) => Calls.Push("instant"),
			LLM_Menu_ToggleBool, (Self, Key) => Calls.Push(Key),
			LLM_Menu_SetWhileHotstringTooltip, (Self, Value) => Calls.Push("while " . Value),
			LLM_Menu_SetPrivacy, (Self, Key, Value, Expected) => Calls.Push(Key . " " . Value)], _Check)
		_Check() {
			Built := LLM_Menu_BuildTriggerMenu()
			try {
				Last := TrayMenuItemCount(Built) - 1
				AssertEqual(t("menu.llm.exclude_from_ai"), _CTC_LabelAt(Built, Last), "the app picker closes the submenu")
				AssertEqual(0, _SET_Position(Built, "menu.llm.debounce_label"), "the debounce opens it")
				Instant := _SET_Position(Built, "menu.llm.instant_on_word_end")
				After := _SET_Position(Built, "menu.llm.after_hotstring")
				Url := _SET_Position(Built, "menu.llm.disable_url_bars")
				Secure := _SET_Position(Built, "menu.llm.disable_password_fields")
				AssertTrue(_CTC_IsChecked(Built, Instant))
				AssertFalse(_CTC_IsChecked(Built, After))
				AssertTrue(_CTC_IsChecked(Built, Url))
				AssertFalse(_CTC_IsChecked(Built, Secure))
				Child := _SET_Child(Built, _SET_Position(Built, "menu.llm.while_hotstring_tooltip"))
				Choose := _LMT_InfoBarCallback(Child, 1)
				Toggle := _LMT_InfoBarCallback(Built, Instant)
				Toggle.Call()
				_LMT_InfoBarCallback(Built, After).Call()
				Choose.Call()
				_LMT_InfoBarCallback(Built, Url).Call()
				_LMT_InfoBarCallback(Built, Secure).Call()
				AssertEqual(5, Calls.Length)
				AssertEqual("instant", Calls[1])
				AssertEqual("after_hotstring", Calls[2])
				AssertEqual("while both", Calls[3])
				AssertEqual("disable_url_bars 0", Calls[4])
				AssertEqual("disable_password_fields 1", Calls[5])
				; The master switch off: every retained trigger command is inert.
				Fx.Menu["enabled"] := false
				Toggle.Call()
				_LMT_InfoBarCallback(Built, After).Call()
				Choose.Call()
				AssertEqual(5, Calls.Length)
			} finally _CTC_ReleaseMenu(Built)
		}
	}
}
Test("settings menus: the trigger submenu wires its default owners", _SET_TriggerMenuDefaults)

_SET_DisplayMenuDefaults() {
	_SET_WithSource(_Body)
	_Body(Fx) {
		Calls := []
		_SET_Stubs([LLM_Menu_SetInfoBar, (Self, Value, Expected) => (Calls.Push("info " . Value), true),
			LLM_Menu_ToggleBool, (Self, Key) => (Calls.Push(Key), true),
			LLM_Menu_SetIndent, (Self, Value, Expected := 0) => (Calls.Push("indent " . Value), true)], _Check)
		_Check() {
			Built := LLM_Menu_BuildDisplayMenu()
			try {
				Info := _SET_Position(Built, "menu.llm.show_info_bar")
				Stream := _SET_Position(Built, "menu.llm.show_streaming")
				ShowAll := _SET_Position(Built, "menu.llm.show_all_at_once")
				AssertTrue(_CTC_IsChecked(Built, Info))
				AssertTrue(_CTC_IsChecked(Built, Stream))
				AssertFalse(_CTC_IsChecked(Built, ShowAll))
				AssertTrue(_SET_Position(Built, "menu.llm.inline_autotype") > Info, "the remaining rows follow the Info Bar")
				IndentAt := _SET_Position(Built, "menu.llm.indent_label")
				AssertEqual(TrayMenuItemCount(Built) - 2, IndentAt, "the reset row trails the indent choice")
				AssertEqual(_SET_Caption("menu.llm.reset_label", "1"), _CTC_LabelAt(Built, IndentAt + 1))
				Fx.Menu["show_all_at_once"] := true
				Fx.Match()
				Flipped := LLM_Menu_BuildDisplayMenu()
				try AssertTrue(_CTC_IsChecked(Flipped, _SET_Position(Flipped, "menu.llm.show_all_at_once")))
				finally _CTC_ReleaseMenu(Flipped)
				Fx.Menu["show_all_at_once"] := false
				Fx.Match()
				_LMT_InfoBarCallback(Built, Info).Call()
				_LMT_InfoBarCallback(Built, Stream).Call()
				_LMT_InfoBarCallback(Built, ShowAll).Call()
				_LMT_InfoBarCallback(_SET_Child(Built, IndentAt), 0).Call()
				AssertEqual(4, Calls.Length)
				AssertEqual("info 0", Calls[1])
				AssertEqual("streaming", Calls[2])
				AssertEqual("show_all_at_once", Calls[3])
				AssertEqual("indent -7", Calls[4])
			} finally _CTC_ReleaseMenu(Built)
		}
	}
}
Test("settings menus: the display submenu wires its default owners", _SET_DisplayMenuDefaults)

_SET_GenerationMenuDefaults() {
	_SET_WithMenu(_Body)
	_Body(Menu_) {
		Calls := []
		_SET_Stubs([LLM_Menu_ToggleBool, (Self, Key) => (Calls.Push(Key), true)], _Check)
		_Check() {
			Built := LLM_Menu_BuildGenerationMenu()
			try {
				AssertEqual(0, _SET_Position(Built, "menu.llm.num_predictions_label"))
				Auto := _SET_Position(Built, "menu.llm.auto_raise_temp")
				AssertTrue(_SET_Position(Built, "menu.llm.context_length_label") > Auto, "the context group follows")
				AssertFalse(_CTC_IsChecked(Built, Auto))
				AssertEqual(true, _LMT_InfoBarCallback(Built, Auto).Call())
				AssertEqual("auto_raise_temp", Calls[1])
			} finally _CTC_ReleaseMenu(Built)
		}
	}
}
Test("settings menus: the generation submenu wires its default owners", _SET_GenerationMenuDefaults)
