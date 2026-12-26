; tests/unit/shortcuts/ui/test_menu_shortcuts_wrap.ahk

; ==============================================================================
; MODULE: Surrounding-Symbol Menu Rows (Windows)
; DESCRIPTION:
; The rows of « Symboles encadrant la sélection », what each click stores, when
; the tray is rebuilt, and the two questions that add a symbol.
; ==============================================================================

#Requires AutoHotkey v2.0

; Runs Body(Path) over an owned wrap_symbols.toml (« [ » off, custom a…b), with
; the given catalogue groups, a tray root that records rebuild requests instead
; of building, and everything restored afterwards.
_SMW_With(Groups, Body) {
	global _TrayRootActive, _TrayRootRequestedGeneration, _TrayRootPublishedGeneration
	global _TrayRootRetryGeneration, _TrayRootAutomaticRetryCount
	global _TrayRootLatestAuthorizeFn, _TrayRootLatestWorkerFn, _TrayRootLatestCallerLlm
	global _WS_BUILTIN_GROUPS, _WS_DEFAULT_OFF, _WS_SHOW_CODEPOINT
	Saved := [_TrayRootActive, _TrayRootRequestedGeneration, _TrayRootPublishedGeneration,
		_TrayRootRetryGeneration, _TrayRootAutomaticRetryCount, _TrayRootLatestAuthorizeFn,
		_TrayRootLatestWorkerFn, _TrayRootLatestCallerLlm, _WS_DEFAULT_OFF, _WS_SHOW_CODEPOINT]
	Owned(Root, Path, Source) {
		global _WS_BUILTIN_GROUPS, _WS_DEFAULT_OFF, _WS_SHOW_CODEPOINT, _TrayRootActive
		if Groups is Array
			_WS_BUILTIN_GROUPS := Groups
		; No symbol off by default: the states below come from the file and the clicks.
		_WS_DEFAULT_OFF := Map()
		_TrayRootActive := true
		Body.Call(Path)
	}
	try _WSSA_WithOwnedSource(Owned)
	finally {
		_TrayRootActive := Saved[1], _TrayRootRequestedGeneration := Saved[2]
		_TrayRootPublishedGeneration := Saved[3], _TrayRootRetryGeneration := Saved[4]
		_TrayRootAutomaticRetryCount := Saved[5], _TrayRootLatestAuthorizeFn := Saved[6]
		_TrayRootLatestWorkerFn := Saved[7], _TrayRootLatestCallerLlm := Saved[8]
		_WS_DEFAULT_OFF := Saved[9], _WS_SHOW_CODEPOINT := Saved[10]
	}
}

_SMW_Rebuilds() {
	global _TrayRootRequestedGeneration
	return _TrayRootRequestedGeneration
}

_SMW_Groups() => [
	Map("i18n", "", "pairs", [Map("left", "(", "right", ")"), Map("left", "@", "right", "@")]),
	Map("i18n", "menu.shortcuts.wrap_symbols_custom_header", "pairs", [Map("left", "[", "right", "]")])]

_SMW_GroupRows() {
	Body(Path) {
		global _WS_SHOW_CODEPOINT, _WS_BUILTIN_GROUPS
		_WS_SHOW_CODEPOINT := Map("@", true)
		Rows := _WS_BuildSymbolRows()
		Untitled := Rows[5], Titled := Rows[6]
		AssertEqual(WrapSymbols_GroupLabel(t("menu.shortcuts.wrap_symbols_title") . " (2)",
			_WS_BUILTIN_GROUPS[1]["pairs"]), Untitled["label"], "a family without a name uses the menu's")
		AssertEqual(WrapSymbols_GroupLabel(t("menu.shortcuts.wrap_symbols_custom_header") . " (0)",
			_WS_BUILTIN_GROUPS[2]["pairs"]), Titled["label"])
		AssertEqual(true, !!Untitled["checked"], "every symbol of the family is on")
		AssertEqual(false, !!Titled["checked"], "a family with a symbol off is not ticked")
		Items := Untitled["items"]
		AssertEqual(5, Items.Length, "check all, uncheck all, separator and the two symbols")
		AssertEqual("( … )", Items[4]["label"])
		AssertEqual("@  U+0040", Items[5]["label"], "a look-alike symbol shows its code point")
		AssertEqual(true, !!Items[4]["checked"])
		AssertEqual(false, !!Titled["items"][4]["checked"], "a symbol switched off is not ticked")
		Listed := _WS_BuildSymbolRows()
		AssertEqual(Rows.Length, Listed.Length)
		AssertEqual("a … b", Rows[9]["label"], "the user's pair follows the section title")
		AssertEqual(true, !!Rows[9]["checked"])
		AssertEqual(t("menu.shortcuts.wrap_symbols_add_custom"), Rows[Rows.Length]["label"])
		AssertEqual(10, Rows.Length)
	}
	_SMW_With(_SMW_Groups(), Body)
}
Test("wrap symbols menu: each family shows its count, its tick and its symbols", _SMW_GroupRows)

_SMW_SymmetricCustomRow() {
	Body(Path) {
		global _WS_Custom
		_WS_Custom := [Map("left", "§", "right", "§")]
		Rows := _WS_BuildSymbolRows()
		AssertEqual("§", Rows[9]["label"])
	}
	_SMW_With(_SMW_Groups(), Body)
}
Test("wrap symbols menu: a symmetric custom symbol is shown once", _SMW_SymmetricCustomRow)

_SMW_ClicksStore() {
	Body(Path) {
		global _WS_Disabled, _WS_Custom
		Before := _SMW_Rebuilds()
		Rows := _WS_BuildSymbolRows()
		AssertEqual(1, Rows[5]["items"][5]["action"].Call(), "a symbol row toggles its own symbol")
		AssertTrue(_WS_Disabled.Has("@") && !_WS_Disabled.Has("("))
		AssertContains(FSReadStrict(Path), 'char = "@"')
		AssertEqual(1, Rows[5]["items"][2]["action"].Call(), "uncheck the family")
		AssertFalse(WrapSymbols_IsEnabled("("))
		AssertFalse(WrapSymbols_IsEnabled("@"))
		AssertEqual(1, Rows[5]["items"][1]["action"].Call(), "check the family")
		AssertTrue(WrapSymbols_IsEnabled("(") && WrapSymbols_IsEnabled("@"))
		AssertFalse(WrapSymbols_IsEnabled("["), "another family is left as it was")
		AssertEqual(1, Rows[1]["action"].Call(), "check all")
		AssertTrue(WrapSymbols_IsEnabled("["))
		AssertEqual(1, Rows[2]["action"].Call(), "uncheck all")
		AssertFalse(WrapSymbols_IsEnabled("("))
		AssertFalse(WrapSymbols_IsEnabled("["))
		AssertEqual(1, _WS_Custom.Length, "the user's pairs have no off state")
		AssertEqual(1, Rows[9]["items"][1]["action"].Call(), "delete the user's pair")
		AssertEqual(0, _WS_Custom.Length)
		AssertEqual(1, Rows[3]["action"].Call(), "restore the recommended symbols")
		AssertTrue(WrapSymbols_IsEnabled("(") && WrapSymbols_IsEnabled("["))
		AssertEqual(Before + 7, _SMW_Rebuilds(), "each stored change asks for one tray rebuild")
	}
	_SMW_With(_SMW_Groups(), Body)
}
Test("wrap symbols menu: each row stores what it names and rebuilds the tray once", _SMW_ClicksStore)

_SMW_RebuildOnlyAfterCommit() {
	Calls := []
	Rebuild() {
		Calls.Push(A_IsCritical)
		return 1
	}
	for Committed in [0, "1", 2, ""]
		AssertEqual(false, _WS_MenuRebuildAfterCommit(Committed, Rebuild), "not acknowledged: " . String(Committed))
	AssertEqual(0, Calls.Length, "a refused commit leaves the tray as it is")
	AssertEqual(1, _WS_MenuRebuildAfterCommit(1, Rebuild))
	AssertEqual(1, Calls.Length)
	AssertEqual(false, _WS_MenuRebuildAfterCommit(1, () => 0), "a refused rebuild is reported")
	AssertEqual(false, _WS_MenuRebuildAfterCommit(1, () => "1"))
	Logged := []
	LoggerSetTestSink((Line) => Logged.Push(Line))
	try AssertEqual(false, _WS_MenuRebuildAfterCommit(1, _SMW_ThrowingRebuild))
	finally LoggerClearTestSink()
	Joined := ""
	for Line in Logged
		Joined .= Line . "`n"
	AssertContains(Joined, "tray broke")
	Previous := Critical("On")
	try {
		AssertEqual(1, _WS_MenuRebuildAfterCommit(1, Rebuild))
		AssertTrue(A_IsCritical != 0, "the caller's critical section is given back")
	} finally Critical(Previous)
	AssertEqual(0, Calls[Calls.Length], "the rebuild itself stays interruptible")
}
_SMW_ThrowingRebuild() {
	throw Error("tray broke")
}
Test("wrap symbols menu: the tray is rebuilt only after an acknowledged commit, outside Critical", _SMW_RebuildOnlyAfterCommit)

_SMW_ActionsUseTheirRebuild() {
	Body(Path) {
		global _WS_Disabled, _WS_Custom
		Rebuilds := 0
		Rebuild() {
			Rebuilds += 1
			return 1
		}
		AssertEqual(1, _WS_MenuToggle("(", 0, 0, 0, Rebuild))
		AssertTrue(_WS_Disabled.Has("("))
		AssertEqual(1, _WS_MenuSetAll(false, 0, 0, 0, Rebuild))
		AssertFalse(WrapSymbols_IsEnabled("@"))
		AssertEqual(1, _WS_MenuSetAll(true, 0, 0, 0, Rebuild))
		AssertTrue(WrapSymbols_IsEnabled("@"))
		AssertEqual(1, _WS_MenuSetGroup(["@"], false, 0, 0, 0, Rebuild))
		AssertFalse(WrapSymbols_IsEnabled("@"))
		AssertEqual(1, _WS_MenuRemoveCustom(1, 0, 0, 0, Rebuild))
		AssertEqual(0, _WS_Custom.Length)
		AssertEqual(1, _WS_MenuReset(0, 0, 0, Rebuild))
		AssertTrue(WrapSymbols_IsEnabled("@"))
		AssertEqual(6, Rebuilds)
		Refused(*) => false
		for Result in [_WS_MenuToggle("(", Refused, 0, 0, Rebuild), _WS_MenuSetAll(false, Refused, 0, 0, Rebuild),
			_WS_MenuSetAll(true, Refused, 0, 0, Rebuild), _WS_MenuSetGroup(["("], false, Refused, 0, 0, Rebuild),
			_WS_MenuReset(Refused, 0, 0, Rebuild)]
			AssertEqual(false, Result, "a refused write is reported")
		AssertEqual(6, Rebuilds, "and rebuilds nothing")
	}
	_SMW_With(_SMW_Groups(), Body)
}
Test("wrap symbols menu: each action writes, and only a written change rebuilds", _SMW_ActionsUseTheirRebuild)

; Runs the add path over scripted answers {Result, Value}.
_SMW_Add(Answers, AddStatus := 1) {
	Seen := { Prompts: [], Adds: [], Refusals: [] }
	Prompt(Text, Title, AllowEmpty) {
		Seen.Prompts.Push([Text, Title, AllowEmpty])
		return Answers[Seen.Prompts.Length]
	}
	Add(Left, Right) {
		Seen.Adds.Push([Left, Right])
		return AddStatus
	}
	Seen.Returned := _WS_MenuAddCustom(Prompt, Add, (Message, Title) => Seen.Refusals.Push([Message, Title]))
	return Seen
}

_SMW_AddQuestions() {
	Body(Path) {
		Before := _SMW_Rebuilds()
		Seen := _SMW_Add([{Result: "Cancel", Value: "("}])
		AssertEqual(1, Seen.Prompts.Length, "canceling the first question stops there")
		AssertEqual(0, Seen.Adds.Length)
		AssertEqual(t("dialog.shortcuts.wrap_symbol_prompt"), Seen.Prompts[1][1])
		AssertEqual(t("dialog.shortcuts.wrap_symbol_title"), Seen.Prompts[1][2])
		AssertEqual(false, !!Seen.Prompts[1][3], "an opening symbol is required")
		Seen := _SMW_Add([{Result: "OK", Value: "("}, {Result: "Cancel", Value: ")"}])
		AssertEqual(0, Seen.Adds.Length, "canceling the second question adds nothing")
		AssertEqual(t("dialog.shortcuts.wrap_symbol_close_prompt"), Seen.Prompts[2][1])
		AssertEqual(t("dialog.shortcuts.wrap_symbol_close_title"), Seen.Prompts[2][2])
		AssertEqual(true, !!Seen.Prompts[2][3], "the closing symbol may be empty")
		Seen := _SMW_Add([{Result: "OK", Value: ""}])
		AssertEqual(false, Seen.Returned)
		AssertEqual(t("dialog.shortcuts.wrap_symbol_invalid"), Seen.Refusals[1][1])
		AssertEqual(t("dialog.shortcuts.wrap_symbol_title"), Seen.Refusals[1][2])
		Seen := _SMW_Add([{Result: "OK", Value: "("}, {Result: "OK", Value: "ab"}])
		AssertEqual(false, Seen.Returned)
		AssertEqual(t("dialog.shortcuts.wrap_symbol_invalid"), Seen.Refusals[1][1])
		AssertEqual(t("dialog.shortcuts.wrap_symbol_close_title"), Seen.Refusals[1][2])
		AssertEqual(0, Seen.Adds.Length)
		AssertEqual(Before, _SMW_Rebuilds())
		Seen := _SMW_Add([{Result: "OK", Value: "<"}, {Result: "OK", Value: ">"}])
		AssertEqual(1, Seen.Returned)
		AssertEqual("<", Seen.Adds[1][1])
		AssertEqual(">", Seen.Adds[1][2])
		AssertEqual(Before + 1, _SMW_Rebuilds())
		Seen := _SMW_Add([{Result: "OK", Value: "<"}, {Result: "OK", Value: ""}], 0)
		AssertEqual(false, Seen.Returned, "a refused add is reported")
		AssertEqual("<", Seen.Adds[1][2])
		AssertEqual(Before + 1, _SMW_Rebuilds())
	}
	_SMW_With(_SMW_Groups(), Body)
}
Test("wrap symbols menu: the add row asks twice, stops on cancel and refuses with the question's title", _SMW_AddQuestions)

; Without seams the add path stores the pair and tells a refusal in a dialog.
_SMW_AddDefaults() {
	Body(Path) {
		global _WS_Custom
		Answers := [{Result: "OK", Value: "{"}, {Result: "OK", Value: "}"}]
		AssertEqual(1, _WS_MenuAddCustom((*) => Answers.RemoveAt(1)))
		AssertEqual("{", _WS_Custom[_WS_Custom.Length]["left"])
		AssertEqual("}", _WS_Custom[_WS_Custom.Length]["right"])
		AssertContains(FSReadStrict(Path), 'left  = "{"')
		Before := TestMsgBoxCount()
		_WS_MenuAddCustom((*) => {Result: "OK", Value: "ab"})
		AssertEqual(Before + 1, TestMsgBoxCount(), "the refusal is shown to the user")
	}
	_SMW_With(_SMW_Groups(), Body)
}
Test("wrap symbols menu: an added pair is stored, and a refused one is told", _SMW_AddDefaults)
