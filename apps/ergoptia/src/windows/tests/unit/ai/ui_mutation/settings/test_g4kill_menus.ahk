; tests/unit/ai/ui_mutation/test_g4kill_menus.ahk

; ==============================================================================
; MODULE: AI Settings Submenu Wiring Mutation Tests
; DESCRIPTION:
; What the built settings submenus of ai/ui/menu/settings.ahk wire: injected
; owners, row readiness, row providers and the generation templates.
; ==============================================================================

#Requires AutoHotkey v2.0


; Whether the row at a zero-based position of a native menu is greyed.
_G4K_IsGreyed(TargetMenu, Position) {
	static MF_BYPOSITION := 0x400, MF_GRAYED_OR_DISABLED := 0x3
	State := DllCall("GetMenuState", "ptr", TargetMenu.Handle, "uint", Position,
		"uint", MF_BYPOSITION, "uint")
	Assert(State != 0xFFFFFFFF, "GetMenuState must find row " . Position)
	return (State & MF_GRAYED_OR_DISABLED) != 0
}

; How many rows of a native menu start with the caption of Key.
_G4K_CountRows(Built, Key) {
	Label := t(Key)
	Label := InStr(Label, "%") ? SubStr(Label, 1, InStr(Label, "%") - 1) : Label
	Count := 0
	Loop TrayMenuItemCount(Built)
		if InStr(_CTC_LabelAt(Built, A_Index - 1), Label) == 1
			Count += 1
	return Count
}

_G4K_TriggerMenu() {
	_SET_WithSource(_Body)
	_Body(Fx) {
		Calls := [], Defaults := []
		_SET_Stubs([LLM_Menu_SetWhileHotstringTooltip, (Self, Value) => Defaults.Push(Value)], _Check)
		_Check() {
			Built := LLM_Menu_BuildTriggerMenu(, , , (Value) => (Calls.Push(Value), true))
			try {
				Child := _SET_Child(Built, _SET_Position(Built, "menu.llm.while_hotstring_tooltip"))
				_LMT_InfoBarCallback(Child, 1).Call()
				AssertEqual(1, Calls.Length, "the injected owner of the hotstring tooltip choice is called")
				AssertEqual("both", Calls[1])
				AssertEqual(0, Defaults.Length, "and not the production one")
				; Each block of rows is drawn once, in its own place.
				AssertEqual(1, _G4K_CountRows(Built, "menu.llm.debounce_label"))
				AssertEqual(1, _G4K_CountRows(Built, "menu.llm.exclude_from_ai"))
				AssertEqual(TrayMenuItemCount(Built) - 2, _SET_Position(Built, "menu.llm.disable_password_fields"),
					"only the app picker follows the privacy checks")
				for Key in ["menu.llm.instant_on_word_end", "menu.llm.after_hotstring",
						"menu.llm.while_hotstring_tooltip", "menu.llm.disable_url_bars", "menu.llm.disable_password_fields"]
					AssertFalse(_G4K_IsGreyed(Built, _SET_Position(Built, Key)), "usable while the AI is on: " . Key)
			} finally _CTC_ReleaseMenu(Built)
			Fx.Menu["enabled"] := false
			Fx.Match()
			Off := LLM_Menu_BuildTriggerMenu()
			try {
				for Key in ["menu.llm.instant_on_word_end", "menu.llm.after_hotstring"]
					AssertTrue(_G4K_IsGreyed(Off, _SET_Position(Off, Key)), "greyed while the AI is off: " . Key)
			} finally _CTC_ReleaseMenu(Off)
		}
	}
}
Test("g4kill menus: the trigger submenu calls its given owner and greys rows only when off", _G4K_TriggerMenu)

_G4K_GenerationMenu() {
	_SET_WithMenu(_Body)
	_Body(Menu_) {
		Given := (*) => [Map("label", "G4K context row", "action", (*) => 0)]
		Built := LLM_Menu_BuildGenerationMenu(, , Given)
		try {
			Last := TrayMenuItemCount(Built) - 1
			AssertEqual("G4K context row", _CTC_LabelAt(Built, Last), "the injected context provider fills the group")
			AssertEqual(0, _G4K_CountRows(Built, "menu.llm.context_length_label"), "not the production one")
		} finally _CTC_ReleaseMenu(Built)
		Count := _LLM_Menu_GenerationRows()[1]
		AssertEqual(_SET_Caption("menu.llm.num_predictions_label", "3"), Count["label"])
		AssertFalse(Count.Get("disabled", false), "the suggestion count can be opened")
	}
}
Test("g4kill menus: the generation submenu takes its context provider and offers the count", _G4K_GenerationMenu)

_G4K_DisplayMenu() {
	_SET_WithSource(_Body)
	_Body(Fx) {
		_SET_WithLog(_Check)
		_Check(Lines) {
			Built := LLM_Menu_BuildDisplayMenu()
			try {
				AssertFalse(_G4K_IsGreyed(Built, _SET_Position(Built, "menu.llm.show_info_bar")),
					"an agreeing menu, engine and file admit the Info Bar row")
				AssertEqual(0, _SET_Lines(Lines, "No provider for list item"), "every declared list has its provider")
			} finally _CTC_ReleaseMenu(Built)
		}
	}
}
Test("g4kill menus: the display submenu provides every list and admits the Info Bar", _G4K_DisplayMenu)

_G4K_NavProviderRaises() {
	_SET_WithLog(_Body)
	_Body(Lines) {
		_SET_Stubs([_LLM_Menu_NavRows, (*) => _G4K_Raise("rows gone")], _Check)
		_Check() {
			Built := LLM_Menu_BuildNavMenu()
			try AssertEqual(0, TrayMenuItemCount(Built))
			finally _CTC_ReleaseMenu(Built)
		}
		AssertEqual(1, _SET_Lines(Lines, "List 'llm_menu.llm_navigation' provider threw (rows gone)"),
			"the failure names the menu and the list it came from")
	}
}
_G4K_Raise(Message) {
	throw Error(Message)
}
Test("g4kill menus: a failing navigation provider is reported under its menu", _G4K_NavProviderRaises)

_G4K_DebounceResetTarget() {
	_SET_WithMenu(_Body)
	_Body(Menu_) {
		global LLM_Defaults
		LLM_Defaults["llm_debounce_ms"] := 640
		Log := []
		_SET_Stubs([LLM_Menu_CommitMutation, _SET_Commit.Bind(Log)], _Check)
		_Check() {
			Rows := _LLM_Menu_TriggerRows("leading")
			AssertEqual(_SET_Caption("menu.llm.reset_label", "640"), Rows[3]["label"])
			Rows[3]["action"].Call()
			AssertEqual(640, _SET_Mutated(Log[1], Menu_)["debounce_ms"], "the reset writes the shared default")
		}
	}
}
Test("g4kill menus: the debounce reset writes the value it shows", _G4K_DebounceResetTarget)

_G4K_RefusedResetRow() {
	_SET_WithMenu(_Body)
	_Body(Menu_) {
		Rows := ["kept"], Seen := [""]
		_SET_Stubs([MenuRenderer_TemplateRows, (*) => false], _Refused)
		_Refused() {
			try _LLM_MaybeResetRow(Rows, 6, 5, (*) => 0)
			catch Error as Err
				Seen[1] := Err.Message
		}
		AssertEqual("Declared numeric reset control was refused.", Seen[1])
		AssertEqual(1, Rows.Length)
	}
}
Test("g4kill menus: a refused reset declaration names itself", _G4K_RefusedResetRow)
