; tests/unit/menu/builder/test_menu_init_stages.ahk

; ==============================================================================
; MODULE: Tray Root Row Stages
; DESCRIPTION:
; The top-level rows menu/ui/builder/menu_init.ahk stages: which builder runs,
; where separators fall, and the label, submenu, tick and greying each stage
; records before the root is published.
;
; FEATURES & RATIONALE:
; 1. Every row is read back from the staged records, so no tray is touched.
; ==============================================================================

#Requires AutoHotkey v2.0





; =============================
; =============================
; ======= 1/ Harness ==========
; =============================
; =============================

; Runs Body inside an empty staging and returns the records it staged.
_TMIS_Staged(Body) {
	global _TrayMenuStage
	Saved := _TrayMenuStage
	try {
		_TrayMenuStage := false
		TrayMenuStage_Begin()
		Body.Call()
		return _TrayMenuStage
	} finally _TrayMenuStage := Saved
}

; "kind:label" of every record, a separator read as "-".
_TMIS_Shape(Records) {
	Text := ""
	for Record in Records
		Text .= (A_Index > 1 ? "|" : "") . (Record["label"] == "" ? "-" : Record["kind"] . ":" . Record["label"])
	return Text
}

_TMIS_Stage(Name) {
	TrayMenuStage_Add(Name)
}

_TMIS_Row(Id, Extra*) {
	Entry := Map("id", Id, "platforms", ["ahk"])
	loop Extra.Length // 2
		Entry[Extra[A_Index * 2 - 1]] := Extra[A_Index * 2]
	return Entry
}





; =============================================
; =============================================
; ======= 2/ Order and separators =============
; =============================================
; =============================================

_TMIS_Separators() {
	Builders := Map("a", _TMIS_Stage.Bind("a"), "b", _TMIS_Stage.Bind("b"), "hidden", _TMIS_Stage.Bind("hidden"),
		"empty", (*) => 0, "c", _TMIS_Stage.Bind("c"), "skipped", _TMIS_Stage.Bind("skipped"))
	Rows := [_TMIS_Row("---"), _TMIS_Row("a"), _TMIS_Row("---"), _TMIS_Row("---"),
		Map("id", "hidden", "platforms", ["hs"]), "not a row", Map("platforms", ["ahk"]), _TMIS_Row("b"),
		_TMIS_Row("---"), _TMIS_Row("skipped"), _TMIS_Row("c"),
		_TMIS_Row("---")]
	Count := 0
	Records := _TMIS_Staged(() => Count := _MI_StageTopLevel(Rows, Builders, (Entry) => Entry["id"] != "skipped"))
	AssertEqual("submenu:a|-|submenu:b|-|submenu:c", _TMIS_Shape(Records),
		"one separator between staged rows, none at either end, none for a row left out")
	AssertEqual(3, Count, "only the staged builders are counted")
	Leading := _TMIS_Staged(() => _MI_StageTopLevel([_TMIS_Row("empty"), _TMIS_Row("---"), _TMIS_Row("a")], Builders))
	AssertEqual("submenu:a", _TMIS_Shape(Leading), "a builder that staged nothing does not let a separator open the root")
}
Test("root stages: separators only between staged rows, in declared order", _TMIS_Separators)

; A row that stages nothing between two separators (the keyboard core status)
; left both on each side of its place, or one ending the menu.
_TMIS_EmptyRowBetweenSeparators() {
	Builders := Map("a", () => TrayMenuStage_Add("a", 1), "b", () => TrayMenuStage_Add("b", 1), "empty", () => 0)
	Middle := _TMIS_Staged(() => _MI_StageTopLevel([_TMIS_Row("a"), _TMIS_Row("---"), _TMIS_Row("empty"),
		_TMIS_Row("---"), _TMIS_Row("b")], Builders))
	AssertEqual("submenu:a|-|submenu:b", _TMIS_Shape(Middle))
	Last := _TMIS_Staged(() => _MI_StageTopLevel([_TMIS_Row("a"), _TMIS_Row("---"), _TMIS_Row("empty")], Builders))
	AssertEqual("submenu:a", _TMIS_Shape(Last))
}
Test("root stages: a row that stages nothing leaves no separator behind (root-empty-row-separator)",
	_TMIS_EmptyRowBetweenSeparators)

_TMIS_DisabledAndMissing() {
	Built := []
	Builders := Map("off", (*) => Built.Push("off"), "a", _TMIS_Stage.Bind("a"))
	Rows := [_TMIS_Row("off", "disabled", true, "i18n", "menu.global.language", "reason_key", "menu.category_off_reason"),
		_TMIS_Row("unknown_row"), _TMIS_Row("a")]
	Lines := ""
	Record(Line) => Lines .= Line . "`n"
	LoggerSetTestSink(Record)
	try Records := _TMIS_Staged(() => _MI_StageTopLevel(Rows, Builders))
	finally LoggerClearTestSink()
	AssertEqual(0, Built.Length, "a declared greyed row runs no builder")
	AssertEqual(t("menu.global.language") . " — " . _MR_ReasonHead(t("menu.category_off_reason")),
		Records[1]["label"])
	AssertEqual("a", Records[Records.Length]["label"], "a row without builder does not stop the root")
	AssertContains(Lines, "No builder for top-level row 'unknown_row'")
}
Test("root stages: a greyed row shows its reason, a row without builder is reported", _TMIS_DisabledAndMissing)

_TMIS_Failure() {
	Boom(*) {
		throw Error("boom")
	}
	Said := ""
	try _TMIS_Staged(() => _MI_StageTopLevel([_TMIS_Row("x")], Map("x", Boom)))
	catch as Err
		Said := Err.Message
	AssertEqual("boom", Said, "a failed row is not swallowed: the root is not published half built")
}
Test("root stages: a failing builder fails the stage", _TMIS_Failure)

_TMIS_Builders() {
	Builders := _MI_TopLevelBuilders()
	for Id, Owner in Map("keyboard_layout", _MI_StageLayout,
			MenuCommand.KEYBOARD_CORE_STATUS, _MI_StageKeyboardCoreStatus,
			MenuCommand.ERGOPTI_STUDIO, _MI_StageErgoptiStudio, MenuCommand.TYPING_TRAINER, _MI_StageTypingTrainer,
			MenuCommand.KEYBOARD_MAP, _MI_StageKeyboardMap, "hotstrings", _MI_StageHotstrings, "llm", _MI_StageLlm,
			"agent", _MI_StageAgent, "metrics", _MI_StageMetrics, "widgets", _MI_StageWidgets, "shortcuts", _MI_StageShortcuts,
			ConfigLeaf.TAP_HOLDS, _MI_StageTapHolds, "gestures", _MI_StageGestures, "apps", _MI_StageApps,
			"configuration", _MI_StageConfiguration, "language", _MI_StageLanguage, "about", _MI_StageAbout,
			"suspend", _MI_StageSuspend, "reload", _MI_StageReload, "quit", _MI_StageQuit, "debug", _MI_StageDebug)
		AssertTrue(Builders[Id] == Owner, "row " . Id . " is staged by its own builder")
	AssertEqual(21, Builders.Count)
}
Test("root stages: each top-level id has its own builder", _TMIS_Builders)





; ===============================
; ===============================
; ======= 3/ Command rows =======
; ===============================
; ===============================

; The window rows are clicked with the webview host replaced, so a row bound to
; another window's command opens another application id.
_TMIS_Commands() {
	Original := WebViewHost.GetOwnPropDesc("TryOpen")
	Opened := []
	try {
		WebViewHost.DefineProp("TryOpen", {Call: (Self, AppId, *) => (Opened.Push(AppId), "")})
		for Stage, Spec in Map(_MI_StageErgoptiStudio, [MenuCommand.ERGOPTI_STUDIO, "layout_editor_window"],
				_MI_StageTypingTrainer, [MenuCommand.TYPING_TRAINER, TYPING_TRAINER_APP_ID],
				_MI_StageKeyboardMap, [MenuCommand.KEYBOARD_MAP, KEYBOARD_MAP_APP_ID]) {
			Item := _MR_FindItemById("top_level", Spec[1])
			Records := _TMIS_Staged(Stage)
			AssertEqual(1, Records.Length, Spec[1] . ": one live row")
			AssertEqual(t(Item["i18n"]), Records[1]["label"])
			Opened.Length := 0
			Records[1]["target"].Call()
			AssertEqual(1, Opened.Length, Spec[1] . " opens one window")
			AssertEqual(Spec[2], Opened[1], Spec[1] . " opens its own window")
			_TMIS_Greyed(Stage, Item, Spec[1])
		}
	} finally WebViewHost.DefineProp("TryOpen", Original)
}
Test("root stages: the window rows open their own window and grey when refused", _TMIS_Commands)

; A declared row whose readiness is refused is staged greyed.
_TMIS_Greyed(Stage, Item, Id) {
	Had := Item.Has("disabled_when"), Old := Item.Get("disabled_when", [])
	try {
		Item["disabled_when"] := ["no_such_state"]
		Records := _TMIS_Staged(Stage)
		AssertEqual("disable:" . t(Item["i18n"]), _TMIS_Shape([Records[2]]), Id . " is greyed when refused")
	} finally {
		if Had
			Item["disabled_when"] := Old
		else
			Item.Delete("disabled_when")
	}
}

_TMIS_CoreStatus() {
	Saved := KS_LedgerFailure()
	try {
		KS_LedgerFailure("")
		AssertEqual(0, _TMIS_Staged(_MI_StageKeyboardCoreStatus).Length, "a healthy core has no row")
		KS_LedgerFailure("no ledger")
		Records := _TMIS_Staged(_MI_StageKeyboardCoreStatus)
		AssertEqual(1, Records.Length)
		AssertContains(Records[1]["label"], MenuManifest_HealthDot("unreachable") . " ")
		AssertContains(Records[1]["label"], t("menu.keyboard_core.degraded"))
		Said := []
		TestMsgBoxResponder((Text, *) => Said.Push(Text))
		Records[1]["target"].Call()
		AssertEqual(1, Said.Length, "the row explains the problem")
		AssertEqual(StrReplace(t("menu.keyboard_core.degraded_body"), "{1}",
			t("menu.debug.title") . " › " . t("menu.debug.report_bug")), Said[1], "and where to report it")
	} finally {
		TestMsgBoxResponder("")
		KS_LedgerFailure(Saved)
	}
}
Test("root stages: the degraded keyboard core row explains itself", _TMIS_CoreStatus)





; =================================
; =================================
; ======= 4/ Submenu rows =========
; =================================
; =================================

_TMIS_Plain() {
	for Stage, Key in Map(_MI_StageConfiguration, "menu.configuration.title", _MI_StageDebug, "menu.debug.title",
			_MI_StageAbout, "menu.about.title") {
		Records := _TMIS_Staged(Stage)
		AssertEqual(1, Records.Length, Key)
		AssertEqual(t(Key), Records[1]["label"])
		Assert(TrayMenuItemCount(Records[1]["target"]) > 2, Key . " carries its rows")
		_CTC_ReleaseMenu(Records[1]["target"])
	}
}
Test("root stages: Configuration, Debug and About carry their submenus", _TMIS_Plain)

_TMIS_Metrics() {
	global MetricsShortcuts
	Saved := MetricsShortcuts.enabled
	try {
		for Enabled in [false, true] {
			MetricsShortcuts.enabled := Enabled
			Records := _TMIS_Staged(_MI_StageMetrics)
			Expected := "submenu:" . t("menu.metrics.title")
			if Enabled
				Expected .= "|check:" . t("menu.metrics.title")
			AssertEqual(Expected, _TMIS_Shape(Records), "the row is ticked while the metrics run")
			Assert(Records[1]["target"] is Menu)
		}
	} finally MetricsShortcuts.enabled := Saved
}
Test("root stages: the metrics row is ticked while they run", _TMIS_Metrics)

_TMIS_Language() {
	global _DriverReady, _LangMenuRef, _LangMenuBuildPending, _DriverInputInitPending
	SavedReady := IsSet(_DriverReady) ? _DriverReady : unset
	SavedRef := IsSet(_LangMenuRef) ? _LangMenuRef : unset
	SavedPending := IsSet(_LangMenuBuildPending) ? _LangMenuBuildPending : unset
	SavedInit := IsSet(_DriverInputInitPending) ? _DriverInputInitPending : unset
	Title := t("menu.global.language")
	try {
		for Setup in [[false, false, true], [true, false, false], [false, true, false]] {
			_DriverReady := Setup[1], _DriverInputInitPending := Setup[2], _LangMenuBuildPending := false
			Records := _TMIS_Staged(_MI_StageLanguage)
			Assert(Records[1]["target"] == _LangMenuRef, "the staged child is the one later filled")
			AssertEqual(Setup[3], _LangMenuBuildPending)
			if Setup[3] {
				AssertEqual("submenu:" . Title . "|disable:" . Title, _TMIS_Shape(Records),
					"until the deferred build the row is greyed")
				AssertEqual(0, TrayMenuItemCount(_LangMenuRef))
			} else {
				AssertEqual("submenu:" . Title, _TMIS_Shape(Records))
				Assert(TrayMenuItemCount(_LangMenuRef) > 1, "the languages are listed at once")
			}
		}
	} finally {
		_DriverReady := IsSet(SavedReady) ? SavedReady : unset
		_LangMenuRef := IsSet(SavedRef) ? SavedRef : unset
		_LangMenuBuildPending := IsSet(SavedPending) ? SavedPending : unset
		_DriverInputInitPending := IsSet(SavedInit) ? SavedInit : unset
	}
}
Test("root stages: the language menu is deferred only on the boot pass", _TMIS_Language)

_TMIS_DeferredLanguage() {
	global _LangMenuRef, _LangMenuBuildPending
	SavedRef := IsSet(_LangMenuRef) ? _LangMenuRef : unset
	SavedPending := IsSet(_LangMenuBuildPending) ? _LangMenuBuildPending : unset
	Title := t("menu.global.language")
	Placeholder := Menu()
	Lines := ""
	Record(Line) => Lines .= Line . "`n"
	try {
		_LangMenuRef := Placeholder, _LangMenuBuildPending := false
		AssertFalse(BuildLanguageMenuDeferred(), "nothing pending, nothing built")
		AssertEqual(Placeholder, _LangMenuRef)
		_LangMenuBuildPending := true
		LoggerSetTestSink(Record)
		AssertFalse(BuildLanguageMenuDeferred(), "without a Language row in the tray it refuses")
		AssertContains(Lines, "Deferred language-menu build failed")
		AssertTrue(_LangMenuBuildPending, "a refused build stays pending")
		A_TrayMenu.Add(Title, Placeholder)
		A_TrayMenu.Disable(Title)
		try {
			AssertTrue(BuildLanguageMenuDeferred())
			AssertFalse(_LangMenuBuildPending)
			Assert(_LangMenuRef != Placeholder && TrayMenuItemCount(_LangMenuRef) > 1, "the filled menu replaces it")
		} finally A_TrayMenu.Delete(Title)
	} finally {
		LoggerClearTestSink()
		_LangMenuRef := IsSet(SavedRef) ? SavedRef : unset
		_LangMenuBuildPending := IsSet(SavedPending) ? SavedPending : unset
	}
}
Test("root stages: the deferred language build fills the tray's Language row", _TMIS_DeferredLanguage)

_TMIS_Suspend() {
	global MenuSuspend
	Saved := MenuSuspend
	try {
		for Paused in [false, true] {
			Suspend(Paused)
			try Records := _TMIS_Staged(_MI_StageSuspend)
			finally Suspend(false)
			Title := ScriptShortcutTrayLabel(t("menu.global.suspend"), "script_pause_toggle")
			AssertEqual(Title, MenuSuspend, "the icon update finds the row by this caption")
			AssertEqual(Paused ? "action:" . Title . "|check:" . Title : "action:" . Title, _TMIS_Shape(Records),
				"a paused driver draws the row ticked")
			AssertTrue(Records[1]["target"] is MenuStartupSafeCommand, "pausing is admitted before input readiness")
		}
	} finally MenuSuspend := Saved
}
Test("root stages: the Suspend row is ticked while paused", _TMIS_Suspend)





; ===================================
; ===================================
; ======= 5/ Feature parents ========
; ===================================
; ===================================

_TMIS_Parents() {
	global SubMenus, CategoryEnabled
	SavedMenus := IsSet(SubMenus) ? SubMenus : unset
	SavedGates := CategoryEnabled
	Lines := ""
	Record(Line) => Lines .= Line . "`n"
	try {
		for Stage, Spec in Map(_MI_StageShortcuts, ["Shortcuts", "Shortcuts", "The Shortcuts submenu was not built"],
				_MI_StageTapHolds, ["TapHolds", "TapHolds", "The Tap-Holds submenu was not built"]) {
			SubMenus := Map()
			Lines := ""
			LoggerSetTestSink(Record)
			try AssertEqual(0, _TMIS_Staged(Stage).Length, "no submenu, no row")
			finally LoggerClearTestSink()
			AssertContains(Lines, Spec[3])
			Child := Menu()
			Child.Add("row", (*) => 0)
			SubMenus := Map(Spec[1], Child)
			for Gate in [false, true] {
				CategoryEnabled := Map(Spec[2], Gate)
				Records := _TMIS_Staged(Stage)
				Assert(Records[1]["target"] == Child, Spec[1] . " hangs its own submenu")
				AssertEqual(Gate ? 2 : 1, Records.Length, Spec[1] . " is ticked exactly while its category is on")
			}
		}
	} finally {
		SubMenus := IsSet(SavedMenus) ? SavedMenus : unset
		CategoryEnabled := SavedGates
	}
}
Test("root stages: Shortcuts and Tap-Holds hang their submenu, ticked while on", _TMIS_Parents)

_TMIS_Declared() {
	Child := Menu()
	Child.Add("row", (*) => 0)
	Other := Menu()
	Refused := false
	try _TMIS_Staged(() => _MI_StageDeclaredFeature((*) => Map("label", "x", "submenu", Other), Child, Map(), true))
	catch Error
		Refused := true
	AssertTrue(Refused, "a parent that answers another child is refused")
	AssertEqual(0, TrayMenuItemCount(Child), "the refused child this call owns is disposed")
	Kept := Menu()
	Kept.Add("row", (*) => 0)
	Refused := false
	try _TMIS_Staged(() => _MI_StageDeclaredFeature((*) => false, Kept, Map()))
	catch Error
		Refused := true
	AssertTrue(Refused)
	AssertEqual(1, TrayMenuItemCount(Kept), "a child owned by someone else is left alone")
	Answered := false
	Records := _TMIS_Staged(() => Answered := _MI_StageDeclaredFeature(
		(Sub, *) => Map("label", "Parent", "submenu", Sub, "checked", true), Kept, Map(), true))
	AssertTrue(Answered)
	AssertEqual("submenu:Parent|check:Parent", _TMIS_Shape(Records))
	AssertEqual(1, TrayMenuItemCount(Kept), "a published child is kept")
}
Test("root stages: a feature parent is published only with its own child", _TMIS_Declared)

_TMIS_PrebuiltLlm() {
	global _LLM_Menu_Handle, _LLM_Menu
	SavedHandle := IsSet(_LLM_Menu_Handle) ? _LLM_Menu_Handle : unset
	SavedMenu := IsSet(_LLM_Menu) ? _LLM_Menu : unset
	Child := Menu()
	try {
		_LLM_Menu_Handle := Child
		for Enabled in [false, true] {
			_LLM_Menu := Map("enabled", Enabled)
			Records := _TMIS_Staged(_MI_StagePrebuiltLlm.Bind(Child))
			Assert(Records[1]["target"] == Child)
			AssertEqual(LLM_Menu_TrayTitle(), Records[1]["label"])
			AssertEqual(Enabled ? 2 : 1, Records.Length, "ticked while the AI is on")
		}
		for Bad in [Menu(), "child"]
			AssertThrows(_TMIS_Staged.Bind(_MI_StagePrebuiltLlm.Bind(Bad)), "a withdrawn child is refused")
		_LLM_Menu := 0
		AssertThrows(() => _TMIS_Staged(_MI_StagePrebuiltLlm.Bind(Child)), "no AI state, no row")
		_LLM_Menu := Map("enabled", true)
		AssertThrows(() => initMenu(0, true, Child), "a globals-only pass takes no caller child")
		AssertThrows(() => initMenu(0, false, Menu()), "another menu is not the live AI submenu")
		AssertThrows(() => initMenu(0, false, "x"))
		global _TrayMenuStage
		AssertFalse(IsObject(_TrayMenuStage), "a refused root leaves no stage behind")
	} finally {
		_LLM_Menu_Handle := IsSet(SavedHandle) ? SavedHandle : unset
		_LLM_Menu := IsSet(SavedMenu) ? SavedMenu : unset
	}
}
Test("root stages: a caller's AI submenu enters only while it is the live one", _TMIS_PrebuiltLlm)

_TMIS_PersonalCount() {
	global _PersonalShortcutsRegistry, Features
	SavedRegistry := IsSet(_PersonalShortcutsRegistry) ? _PersonalShortcutsRegistry : unset
	SavedFeatures := Features
	try {
		_PersonalShortcutsRegistry := Map("__Order", ["a", "b", "c"], "a", "", "b", "", "c", "")
		Features := Map("shortcuts", Map("personal", Map("a", Map("enabled", true), "b", Map("enabled", false),
			"c", Map("enabled", true))))
		AssertEqual(2, PersonalShortcutEnabledCount(), "only the ticked parts are counted")
		Features["shortcuts"]["personal"]["a"]["enabled"] := false
		AssertEqual(1, PersonalShortcutEnabledCount())
		_PersonalShortcutsRegistry := Map("__Order", [])
		AssertEqual(0, PersonalShortcutEnabledCount())
	} finally {
		_PersonalShortcutsRegistry := IsSet(SavedRegistry) ? SavedRegistry : unset
		Features := SavedFeatures
	}
}
Test("root stages: the personal shortcuts count is the ticked parts", _TMIS_PersonalCount)

; The boot shell stages the global rows alone; a refused ticket publishes none.
; The ticket reads the staged root at the moment it would be published.
_TMIS_BootShell() {
	global _TrayMenuStage, _TrayTitleCache, _LangMenuRef, _LangMenuBuildPending, MenuSuspend, _DriverReady
	SavedReady := IsSet(_DriverReady) ? _DriverReady : unset
	SavedRef := IsSet(_LangMenuRef) ? _LangMenuRef : unset
	SavedPending := IsSet(_LangMenuBuildPending) ? _LangMenuBuildPending : unset
	SavedSuspend := MenuSuspend
	Labels := Map()
	Ticket() {
		for Record in _TrayMenuStage
			Labels[Record["label"]] := true
		return 0
	}
	try {
		_DriverReady := false
		_TrayTitleCache := Map("stale", "stale")
		AssertEqual(false, initMenu(Ticket, true), "a refused ticket publishes nothing")
		AssertFalse(IsObject(_TrayMenuStage), "and leaves no stage")
		AssertEqual(0, _TrayTitleCache.Count, "a rebuild reads the titles again")
		for Key in ["menu.configuration.title", "menu.about.title", "menu.debug.title", "menu.global.language"]
			Assert(Labels.Has(t(Key)), "the shell carries " . Key)
		for Key in ["menu.hotstrings.title", "menu.layout.title", "menu.shortcuts.title", "menu.gestures.title"]
			for Label in Labels
				AssertFalse(InStr(Label, t(Key)) == 1, "a feature row waits for the full root: " . Key)
	} finally {
		_LangMenuRef := IsSet(SavedRef) ? SavedRef : unset
		_LangMenuBuildPending := IsSet(SavedPending) ? SavedPending : unset
		MenuSuspend := SavedSuspend
		_DriverReady := IsSet(SavedReady) ? SavedReady : unset
	}
}
Test("root stages: the boot shell stages the global rows only", _TMIS_BootShell)
