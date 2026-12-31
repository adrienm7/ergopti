; tests/unit/ai/ui_mutation/test_settings_rows.ahk

; ==============================================================================
; MODULE: AI Settings Rows Mutation Tests
; DESCRIPTION:
; The row builders, captions and row commands of ai/ui/menu/settings.ahk.
; ==============================================================================

#Requires AutoHotkey v2.0


_SET_CountRows() {
	_SET_WithMenu(_Body)
	_Body(Menu_) {
		global LLM_MENU_N_OPTIONS
		AssertEqual(10, LLM_MENU_N_OPTIONS.Length)
		Rows := _LLM_Menu_NRows()
		AssertEqual(10, Rows.Length)
		Log := []
		_SET_Stubs([LLM_Menu_CommitMutation, _SET_Commit.Bind(Log)], _Check)
		_Check() {
			for Index, Row in Rows {
				AssertEqual(Index, LLM_MENU_N_OPTIONS[Index])
				Key := Index == 1 ? "menu.llm.prediction_count_label_one" : "menu.llm.prediction_count_label_other"
				Assert(t(Key) != Key, "the plural form is translated")
				AssertEqual(StrReplace(t(Key), "%d", Index), Row["label"])
				AssertEqual(Index == 3, Row["checked"], "only the active count is ticked " . Index)
				Row["action"].Call("", Index, 0)
				AssertEqual(Index, _SET_Mutated(Log[Index], Menu_)["n_predictions"])
			}
		}
	}
}
Test("settings rows: the count rows are numbered, ticked and set their own count", _SET_CountRows)

_SET_DefaultFor() {
	global LLM_Defaults
	_SET_WithMenu(_Body)
	_Body(Menu_) {
		global LLM_Defaults
		AssertEqual(500, _LLM_DefaultFor("llm_debounce_ms", 9))
		AssertEqual(9, _LLM_DefaultFor("absent", 9))
		AssertEqual("", _LLM_DefaultFor("absent"))
		LLM_Defaults := [1]
		AssertEqual(9, _LLM_DefaultFor("llm_debounce_ms", 9), "only a Map owns defaults")
		LLM_Defaults := unset
		AssertEqual(9, _LLM_DefaultFor("llm_debounce_ms", 9))
	}
}
Test("settings rows: a shared default wins over the per-call fallback", _SET_DefaultFor)

_SET_ResetRow() {
	_SET_WithMenu(_Body)
	_Body(Menu_) {
		Clicks := []
		Rows := ["kept"]
		_LLM_MaybeResetRow(Rows, 5, 5, (*) => Clicks.Push(1))
		AssertEqual(1, Rows.Length, "a default value offers no reset")
		_LLM_MaybeResetRow(Rows, 6, 5, (*) => Clicks.Push(1))
		AssertEqual(2, Rows.Length)
		AssertEqual(_SET_Caption("menu.llm.reset_label", "5"), Rows[2]["label"])
		Rows[2]["action"].Call()
		AssertEqual(1, Clicks.Length)
		Threw := false
		_SET_Stubs([MenuRenderer_TemplateRows, (*) => false], _Refused)
		_Refused() {
			try _LLM_MaybeResetRow(Rows, 6, 5, (*) => 0)
			catch Error
				Threw := true
		}
		AssertTrue(Threw, "a refused declaration fails loudly")
		AssertEqual(2, Rows.Length)
	}
}
Test("settings rows: the reset row appears only for a customized value", _SET_ResetRow)

_SET_AssignAndRebuild() {
	_SET_WithMenu(_Body)
	_Body(Menu_) {
		Log := []
		_SET_Stubs([LLM_Menu_CommitMutation, _SET_Commit.Bind(Log)], _Check)
		_Check() {
			AssertEqual("committed", _LLM_AssignAndRebuild("ctx_chars", 42))
			AssertEqual("the LLM 'ctx_chars' reset", Log[1].Context)
			AssertTrue(Log[1].Apply == _LLM_Menu_ApplyStandardCommitted)
			AssertEqual(42, _SET_Mutated(Log[1], Menu_)["ctx_chars"])
		}
	}
}
Test("settings rows: a reset commits its own key and value", _SET_AssignAndRebuild)

_SET_TriggerRows() {
	_SET_WithMenu(_Body)
	_Body(Menu_) {
		Log := [], Asked := []
		_SET_Stubs([LLM_Menu_CommitMutation, _SET_Commit.Bind(Log),
			LLM_Menu_PromptDebounce, (*) => Asked.Push("debounce"),
			LLM_Menu_PromptMinRequestInterval, (*) => Asked.Push("interval"),
			LLM_Menu_OpenAppPicker, (*) => Asked.Push("picker")], _Check)
		_Check() {
			Leading := _LLM_Menu_TriggerRows("leading")
			Remaining := _LLM_Menu_TriggerRows("remaining")
			All := _LLM_Menu_TriggerRows()
			AssertEqual(5, Leading.Length, "two controls, two resets, one boundary")
			AssertEqual(1, Remaining.Length)
			AssertEqual(6, All.Length)
			AssertEqual(_SET_Caption("menu.llm.debounce_label", "700 ms"), Leading[1]["label"])
			AssertEqual(_SET_Caption("menu.llm.min_interval_label", "450 ms"), Leading[2]["label"])
			AssertEqual(_SET_Caption("menu.llm.reset_label", "500"), Leading[3]["label"])
			AssertEqual(_SET_Caption("menu.llm.reset_label", "300"), Leading[4]["label"])
			AssertTrue(Leading[5]["separator"])
			AssertEqual(t("menu.llm.exclude_from_ai"), Remaining[1]["label"])
			AssertEqual(Remaining[1]["label"], All[6]["label"])
			Leading[1]["action"].Call()
			Leading[2]["action"].Call()
			Remaining[1]["action"].Call()
			AssertEqual("debounce,interval,picker", Asked[1] . "," . Asked[2] . "," . Asked[3])
			Leading[3]["action"].Call()
			Leading[4]["action"].Call()
			AssertEqual(500, _SET_Mutated(Log[1], Menu_)["debounce_ms"])
			AssertEqual(300, _SET_Mutated(Log[2], Menu_)["min_request_interval_ms"])
			Menu_["debounce_ms"] := 500
			Menu_["min_request_interval_ms"] := 300
			AssertEqual(3, _LLM_Menu_TriggerRows("leading").Length, "defaults offer no reset")
			for Count in [1, 2] {
				Menu_["disabled_apps"] := Count == 1 ? ["a"] : ["a", "b"]
				Expected := StrReplace(StrReplace(t("menu.llm.disabled_in_label"), "%d", Count), "%s", Count > 1 ? "s" : "")
				AssertEqual(Expected, _LLM_Menu_TriggerRows("remaining")[1]["label"])
			}
		}
	}
}
Test("settings rows: the trigger rows show values, resets and the app count", _SET_TriggerRows)

_SET_TriggerFallbacks() {
	_SET_WithMenu(_Body)
	_Body(Menu_) {
		global LLM_Defaults
		LLM_Defaults := Map()
		Menu_["debounce_ms"] := 500
		Log := []
		_SET_Stubs([LLM_Menu_CommitMutation, _SET_Commit.Bind(Log)], _Check)
		_Check() {
			Rows := _LLM_Menu_TriggerRows("leading")
			; 500 is the debounce fallback; the interval has none, so it is offered.
			AssertEqual(4, Rows.Length)
			Menu_["debounce_ms"] := 501
			Rows := _LLM_Menu_TriggerRows("leading")
			AssertEqual(5, Rows.Length)
			Rows[3]["action"].Call()
			AssertEqual(500, _SET_Mutated(Log[1], Menu_)["debounce_ms"])
		}
	}
}
Test("settings rows: the debounce reset falls back to its shipped value", _SET_TriggerFallbacks)

_SET_DebounceCaption() {
	AssertEqual(t("menu.settings.never"), _LLM_Menu_DebounceCaption(-1))
	AssertEqual("0 ms", _LLM_Menu_DebounceCaption(0))
	AssertEqual("12 ms", _LLM_Menu_DebounceCaption(12))
}
Test("settings rows: a negative debounce reads never", _SET_DebounceCaption)

; Refuses one declared template, leaving every other one to the renderer.
_SET_Refuse(Refused, Self, Key, Commands, Getters, Children) {
	return Key == Refused ? false : _MR_TemplateRows(Key, Commands, Getters, Children, Map())
}

_SET_RefusedTemplates() {
	_SET_WithMenu(_Body)
	_Body(Menu_) {
		for Vector in [["llm_trigger_debounce_control", _LLM_Menu_TriggerRows],
			["llm_trigger_provider_boundary", _LLM_Menu_TriggerRows],
			["llm_generation_count_control", _LLM_Menu_GenerationRows],
			["llm_generation_word_controls", _LLM_Menu_GenerationRows],
			["llm_generation_temperature_controls", _LLM_Menu_GenerationRows],
			["llm_generation_context_controls", _LLM_Menu_GenerationContextRows],
			["llm_display_inline_control", _LLM_Menu_DisplayRows],
			["llm_display_provider_boundary", _LLM_Menu_DisplayRows]] {
			Key := Vector[1], Builder := Vector[2]
			_SET_Stubs([MenuRenderer_TemplateRows, _SET_Refuse.Bind(Key)], () => _SET_AssertNoRows(Builder, Key))
		}
	}
}
_SET_AssertNoRows(Builder, Key) {
	Rows := Builder.Call()
	Assert(Rows is Array, Key)
	AssertEqual(0, Rows.Length, "a refused declaration yields no partial submenu: " . Key)
}
Test("settings rows: a refused template leaves the submenu empty", _SET_RefusedTemplates)

_SET_GenerationRows() {
	_SET_WithMenu(_Body)
	_Body(Menu_) {
		Log := [], Asked := []
		_SET_Stubs([LLM_Menu_CommitMutation, _SET_Commit.Bind(Log),
			LLM_Menu_PromptMinWords, (*) => Asked.Push("min"),
			LLM_Menu_PromptMaxWords, (*) => Asked.Push("max"),
			LLM_Menu_PromptTemperature, (*) => Asked.Push("temperature"),
			LLM_Menu_PromptCtxChars, (*) => Asked.Push("context"),
			LLM_Menu_ToggleBool, (Self, Key) => Asked.Push(Key)], _Check)
		_Check() {
			Rows := _LLM_Menu_GenerationRows()
			AssertEqual(8, Rows.Length)
			AssertEqual(_SET_Caption("menu.llm.num_predictions_label", "3"), Rows[1]["label"])
			Child := Rows[1].Has("items") ? Rows[1]["items"] : 0
			Assert(Child is Array, "the count choices hang below the first row")
			AssertEqual(10, Child.Length)
			for Index, Expected in Map(2, ["reset_label", "5"], 3, ["min_words_label", "4"], 4, ["reset_label", "2"],
				5, ["max_words_label", "20"], 6, ["reset_label", "12"], 7, ["temperature_label", "0.50"], 8, ["reset_label", "0.30"])
				AssertEqual(_SET_Caption("menu.llm." . Expected[1], Expected[2]), Rows[Index]["label"])
			for Index in [3, 5, 7]
				Rows[Index]["action"].Call()
			AssertEqual("min,max,temperature", Asked[1] . "," . Asked[2] . "," . Asked[3])
			for Index in [2, 4, 6, 8]
				Rows[Index]["action"].Call()
			AssertEqual(4, Log.Length)
			AssertEqual(5, _SET_Mutated(Log[1], Menu_)["n_predictions"])
			AssertEqual(2, _SET_Mutated(Log[2], Menu_)["min_words"])
			AssertEqual(12, _SET_Mutated(Log[3], Menu_)["max_words"])
			AssertEqual("0.30", _SET_Mutated(Log[4], Menu_)["temperature"])

			Context := _LLM_Menu_GenerationContextRows()
			AssertEqual(3, Context.Length)
			AssertEqual(_SET_Caption("menu.llm.context_length_label", "800"), Context[1]["label"])
			AssertEqual(_SET_Caption("menu.llm.reset_label", "600"), Context[2]["label"])
			AssertTrue(Context[3]["checked"])
			Context[1]["action"].Call()
			Context[2]["action"].Call()
			Context[3]["action"].Call()
			AssertEqual("context", Asked[4])
			AssertEqual("reset_on_nav", Asked[5])
			AssertEqual(600, _SET_Mutated(Log[5], Menu_)["ctx_chars"])

			; At the shared defaults every reset row is absent.
			Menu_["n_predictions"] := 5
			Menu_["min_words"] := 2
			Menu_["max_words"] := 12
			Menu_["temperature"] := "0.30"
			Menu_["ctx_chars"] := 600
			Menu_["reset_on_nav"] := false
			AssertEqual(4, _LLM_Menu_GenerationRows().Length)
			Context := _LLM_Menu_GenerationContextRows()
			AssertEqual(2, Context.Length)
			AssertFalse(Context[2]["checked"])
			; Zero is the unlimited sentinel.
			Menu_["max_words"] := 0
			Rows := _LLM_Menu_GenerationRows()
			Assert(t("menu.llm.unlimited") != "menu.llm.unlimited")
			AssertEqual(_SET_Caption("menu.llm.max_words_label", t("menu.llm.unlimited")), Rows[3]["label"])
		}
	}
}
Test("settings rows: the generation rows show values and run their own command", _SET_GenerationRows)

_SET_GenerationFallbacks() {
	_SET_WithMenu(_Body)
	_Body(Menu_) {
		global LLM_Defaults
		LLM_Defaults := Map("llm_num_predictions", 3)
		Menu_["ctx_chars"] := 500
		Menu_["min_words"] := 3
		Menu_["max_words"] := 15
		Menu_["temperature"] := "0.10"
		AssertEqual(4, _LLM_Menu_GenerationRows().Length, "the shipped fallbacks offer no reset")
		AssertEqual(2, _LLM_Menu_GenerationContextRows().Length)
		Menu_["ctx_chars"] := 501
		Menu_["min_words"] := 4
		Menu_["max_words"] := 16
		Menu_["temperature"] := "0.11"
		Log := []
		_SET_Stubs([LLM_Menu_CommitMutation, _SET_Commit.Bind(Log)], _Check)
		_Check() {
			Rows := _LLM_Menu_GenerationRows()
			AssertEqual(7, Rows.Length)
			AssertEqual(_SET_Caption("menu.llm.reset_label", "3"), Rows[3]["label"])
			AssertEqual(_SET_Caption("menu.llm.reset_label", "15"), Rows[5]["label"])
			AssertEqual(_SET_Caption("menu.llm.reset_label", "0.10"), Rows[7]["label"])
			for Index in [3, 5, 7]
				Rows[Index]["action"].Call()
			AssertEqual(3, _SET_Mutated(Log[1], Menu_)["min_words"])
			AssertEqual(15, _SET_Mutated(Log[2], Menu_)["max_words"])
			AssertEqual("0.10", _SET_Mutated(Log[3], Menu_)["temperature"])
			Context := _LLM_Menu_GenerationContextRows()
			AssertEqual(_SET_Caption("menu.llm.reset_label", "500"), Context[2]["label"])
			Context[2]["action"].Call()
			AssertEqual(500, _SET_Mutated(Log[4], Menu_)["ctx_chars"])
		}
	}
}
Test("settings rows: generation resets fall back to the shipped values", _SET_GenerationFallbacks)

_SET_Readiness() {
	_SET_WithMenu(_Body)
	_Body(Menu_) {
		for Count, Ready in Map(1, false, 2, true, 3, true) {
			Menu_["n_predictions"] := Count
			AssertEqual(Ready, _LLM_Menu_AutoRaiseReady(), "auto raise " . Count)
			AssertEqual(Ready, _LLM_Menu_ShowAllReady(), "show all " . Count)
		}
		Menu_["enabled"] := false
		AssertFalse(_LLM_Menu_ShowAllReady())
		AssertFalse(_LLM_Menu_TriggerReady())
		Menu_["enabled"] := true
		AssertTrue(_LLM_Menu_TriggerReady())
	}
}
Test("settings rows: readiness follows the count and the master switch", _SET_Readiness)

_SET_DisplayRows() {
	_SET_WithMenu(_Body)
	_Body(Menu_) {
		global LLM_MENU_INDENT_OPTIONS
		AssertEqual(15, LLM_MENU_INDENT_OPTIONS.Length)
		AssertEqual(-7, LLM_MENU_INDENT_OPTIONS[1])
		AssertEqual(7, LLM_MENU_INDENT_OPTIONS[15])
		Log := [], Asked := []
		_SET_Stubs([LLM_Menu_CommitMutation, _SET_Commit.Bind(Log),
			LLM_Menu_ToggleBool, (Self, Key) => Asked.Push(Key)], _Check)
		_Check() {
			Leading := _LLM_Menu_DisplayRows("remaining")
			Trailing := _LLM_Menu_DisplayRows("trailing")
			All := _LLM_Menu_DisplayRows()
			AssertEqual(2, Leading.Length)
			AssertEqual(1, Trailing.Length)
			AssertEqual(3, All.Length)
			AssertFalse(Leading[1]["checked"])
			AssertTrue(Leading[2]["separator"])
			AssertEqual(_SET_Caption("menu.llm.reset_label", "1"), Trailing[1]["label"])
			AssertEqual(Trailing[1]["label"], All[3]["label"])
			Leading[1]["action"].Call()
			AssertEqual("inline_autotype", Asked[1])
			Trailing[1]["action"].Call()
			AssertEqual(1, _SET_Mutated(Log[1], Menu_)["pred_indent"])
			Menu_["inline_autotype"] := true
			Menu_["pred_indent"] := 1
			AssertTrue(_LLM_Menu_DisplayRows("remaining")[1]["checked"])
			AssertEqual(0, _LLM_Menu_DisplayRows("trailing").Length)
			Menu_.Delete("n_predictions")
			AssertEqual(2, _LLM_Menu_DisplayRows().Length, "the display rows do not depend on the number of predictions")
		}
	}
}
Test("settings rows: the display rows carry the inline check and the indent reset", _SET_DisplayRows)

_SET_NavRows() {
	_SET_WithMenu(_Body)
	_Body(Menu_) {
		Asked := []
		_SET_Stubs([LLM_Menu_PromptNavModifiers, (*) => Asked.Push("nav"),
			LLM_Menu_PromptValModifiers, (*) => Asked.Push("val")], _Check)
		_Check() {
			Rows := _LLM_Menu_NavRows()
			AssertEqual(2, Rows.Length)
			AssertEqual(t("menu.llm.nav_label") . " — " . t("menu.llm.arrows_only"), Rows[1]["label"])
			AssertEqual(StrReplace(t("menu.llm.val_label"), "%s", "1-3") . " — " . KeyNameComboLabel("alt"), Rows[2]["label"])
			AssertFalse(Rows[1]["disabled"])
			AssertFalse(Rows[2]["disabled"])
			Rows[1]["action"].Call()
			Rows[2]["action"].Call()
			AssertEqual("nav,val", Asked[1] . "," . Asked[2])
			Menu_["nav_modifiers"] := "ctrl+alt"
			Menu_["val_modifiers"] := ""
			for Count, Range in Map(1, "1-1", 2, "1-2", 9, "1-9", 10, "1-0") {
				Menu_["n_predictions"] := Count
				Rows := _LLM_Menu_NavRows()
				AssertEqual(t("menu.llm.nav_label") . " — " . KeyNameComboLabel("ctrl+alt"), Rows[1]["label"])
				AssertEqual(StrReplace(t("menu.llm.val_label"), "%s", Range) . " — " . t("menu.llm.digits_only"), Rows[2]["label"])
				AssertEqual(Count < 2, Rows[1]["disabled"], "nav " . Count)
				AssertEqual(Count < 2, Rows[2]["disabled"], "val " . Count)
			}
		}
		Built := LLM_Menu_BuildNavMenu()
		try {
			AssertEqual(2, TrayMenuItemCount(Built))
			AssertEqual(_LLM_Menu_NavRows()[1]["label"], _CTC_LabelAt(Built, 0))
		} finally _CTC_ReleaseMenu(Built)
	}
}
Test("settings rows: the navigation rows name their chords and digit range", _SET_NavRows)

_SET_NavDeclarations() {
	_SET_WithMenu(_Body)
	_Body(Menu_) {
		Definitions := _MR_GetMenuDef("llm_navigation_rows")
		Saved := Definitions.Clone()
		try {
			Definitions.Push("junk")
			Definitions.Push(Map("type", "command", "id", "llm_nav_modifiers", "i18n", "menu.llm.nav_label"))
			Definitions.Push(Map("id", "llm_val_modifiers", "i18n", "menu.llm.val_label"))
			Definitions.Push(Map("type", "list", "id", "llm_nav_modifiers"))
			Definitions.Push(Map("type", "list", "id", "llm_nav_modifiers", "i18n", ""))
			Definitions.Push(Map("type", "list", "id", "llm_val_modifiers", "i18n", 7))
			Definitions.Push(Map("type", "list", "id", "other", "i18n", "menu.llm.nav_label"))
			AssertEqual(2, _LLM_Menu_NavRows().Length, "only declared navigation list rows are drawn")
		} finally {
			while Definitions.Length > Saved.Length
				Definitions.Pop()
		}
	}
}
Test("settings rows: malformed navigation declarations draw nothing", _SET_NavDeclarations)
