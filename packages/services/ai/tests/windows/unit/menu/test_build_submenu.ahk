; tests/unit/ai/menu/test_build_submenu.ahk

; ==============================================================================
; MODULE: LLM Menu Inline Submenu Build Tests
; DESCRIPTION:
; The deferred boot IA population re-ran the entire initMenu (~109-156 ms
; wall on real boots) just to attach a 13-item submenu whose rows cost ~0 ms
; to construct. LLM_Menu_BuildSubmenu owns row construction alone (no
; publish, no root rebuild): initMenu builds IA inline at boot, and the boot
; projections arm only when the handle is still empty. The runtime
; RequestBuild path keeps its staged replacement and fail-closed contract.
; ==============================================================================

#Requires AutoHotkey v2.0

_LBMS_Fixture() {
	global _LLM_Menu
	Saved := _LLM_Menu
	_LLM_Menu := Map("enabled", true, "backend", "api", "model", "stale-tag",
		"profile_id", "basic", "n_predictions", 3, "auto_profile_for_model", true,
		"min_words", 3, "max_words", 15, "language", "fr", "debounce_ms", 500, "min_request_interval_ms", 300,
		"ctx_chars", 500, "temperature", "0.10", "instant_on_word_end", true,
		"after_hotstring", true, "reset_on_nav", true, "disable_url_bars", true,
		"disable_password_fields", true, "disabled_apps", [], "show_info_bar", true,
		"streaming", true, "show_all_at_once", true, "pred_indent", 0,
		"auto_raise_temp", true, "nav_modifiers", "", "val_modifiers", "alt",
		"inline_autotype", false,
		"ollama_port", 11435, "user_profiles", [], "api_entry_id", "e1",
		"api_entries", [Map("Id", "e1", "Name", "Cerebras",
			"Provider", "cerebras", "BaseUrl", "https://b.invalid/v1",
			"Token", "sekret", "Model", "qwen-3.8-27b")])
	return Saved
}

; The extractor exists and builds rows without publish side effects: the
; global handle keeps its identity and InTray is untouched.
_LBMS_BuildSubmenuBehavior() {
	global _LLM_Menu, _LLM_Menu_Handle, _LLM_Menu_InTray
	SavedMenu := _LBMS_Fixture()
	SavedHandle := (IsSet(_LLM_Menu_Handle) && IsObject(_LLM_Menu_Handle)) ? _LLM_Menu_Handle : ""
	SavedInTray := IsSet(_LLM_Menu_InTray) ? _LLM_Menu_InTray : false
	_LLM_Menu_Handle := Menu()
	Before := _LLM_Menu_Handle
	try {
		Sub := LLM_Menu_BuildSubmenu()
		Assert(Sub is Menu, "the builder must return the staged submenu")
		Assert(ObjPtr(_LLM_Menu_Handle) == ObjPtr(Before),
			"the builder must not repoint the global handle")
		NowInTray := IsSet(_LLM_Menu_InTray) ? _LLM_Menu_InTray : false
		Assert(NowInTray == SavedInTray,
			"the builder must not touch InTray")
		N := DllCall("GetMenuItemCount", "ptr", Sub.Handle, "int")
		Assert(N >= 10, "toggle+settings+about must stage, got " . N)
		Again := LLM_Menu_BuildSubmenu()
		Assert(DllCall("GetMenuItemCount", "ptr", Again.Handle, "int") == N,
			"row construction must be deterministic")
	} finally {
		_LLM_Menu := SavedMenu
		if (SavedHandle != "")
			_LLM_Menu_Handle := SavedHandle
		_LLM_Menu_InTray := SavedInTray
	}
}
Test("llm menu: submenu builder has no publish side effects (llm-menu-build-submenu)",
	_LBMS_BuildSubmenuBehavior)

; llm-menu-built-at-first-open-2026-11-11: every root build, the boot's and each
; full rebuild a toggle asks for, constructed the whole IA submenu although most
; never show it. The root now publishes a one-row placeholder whose rows are
; built into that same child when it opens, so the handle a narrow IA repaint
; swaps is still the published one.
_LBMS_SubmenuBuiltAtFirstOpen() {
	global _LLM_Menu, _LLM_Menu_Handle
	Init := _DriverFuncBody("LLM_Menu_Init")
	Assert(Init != "", "LLM_Menu_Init must exist")
	Assert(InStr(Init, 'MenuDeferOrBuild(LLM_Menu_BuildSubmenu, "llm_menu")'),
		"the root publishes the IA submenu through the first-open population")
	Assert(!InStr(Init, "_IaSub := LLM_Menu_BuildSubmenu()"),
		"the root must not construct the IA rows itself")
	SavedMenu := _LBMS_Fixture()
	SavedHandle := (IsSet(_LLM_Menu_Handle) && IsObject(_LLM_Menu_Handle)) ? _LLM_Menu_Handle : ""
	Child := 0
	try {
		Child := MenuDeferred_Create(LLM_Menu_BuildSubmenu, "llm_menu")
		_LLM_Menu_Handle := Child
		AssertEqual(1, DllCall("GetMenuItemCount", "ptr", Child.Handle, "int"),
			"before its first open the IA submenu holds only its placeholder")
		AssertTrue(MenuDeferred_Build(Child.Handle, "test"), "the first open builds the rows")
		Labels := _LBMS_Labels(Child)
		AssertTrue(Labels.Length >= 10, "the opened child holds the full IA rows, got " . Labels.Length)
		; The switch may carry the backend's availability after its label.
		AssertEqual(1, InStr(Labels[1], t("menu.llm.enable")), "the rows land in the published child, switch first")
		AssertTrue(ObjPtr(_LLM_Menu_Handle) == ObjPtr(Child),
			"the published child stays the IA handle a repaint swaps")
		AssertFalse(MenuDeferred_Build(Child.Handle, "test"), "a second open builds nothing again")
	} finally {
		_LLM_Menu := SavedMenu
		if (SavedHandle != "")
			_LLM_Menu_Handle := SavedHandle
	}
}
Test("llm menu: the IA submenu is built at its first open (llm-menu-built-at-first-open)",
	_LBMS_SubmenuBuiltAtFirstOpen)

; With the AI off its settings arrive gray from this driver: each still says why.
_LBMS_OffRowsNameTheReason() {
	global _LLM_Menu
	SavedMenu := _LBMS_Fixture()
	try {
		_LLM_Menu["enabled"] := false
		Head := _MR_ReasonHead(t("menu.category_off_reason"))
		for Key in ["menu.llm.trigger_menu_title", "menu.llm.generation_menu_title", "menu.llm.display_menu_title",
			"menu.llm.nav_menu_title", "menu.llm.ollama_runtime.title"] {
			Found := ""
			for Label in _LBMS_Labels(LLM_Menu_BuildSubmenu()) {
				if InStr(Label, t(Key)) == 1
					Found := Label
			}
			AssertEqual(t(Key) . " — " . Head, Found, "a grayed AI row names the reason")
		}
	} finally {
		_LLM_Menu := SavedMenu
	}
}
Test("llm menu: with the AI off, each grayed setting says why (category-off-rule)", _LBMS_OffRowsNameTheReason)

; The text of every row of a native menu, top to bottom.
_LBMS_Labels(TargetMenu) {
	static MF_BYPOSITION := 0x400
	Labels := []
	Count := DllCall("GetMenuItemCount", "ptr", TargetMenu.Handle, "int")
	Assert(Count > 0, "the staged submenu must have rows to read")
	Loop Count {
		Position := A_Index - 1
		Length := DllCall("GetMenuStringW", "ptr", TargetMenu.Handle, "uint", Position,
			"ptr", 0, "int", 0, "uint", MF_BYPOSITION, "int")
		Text := Buffer((Max(Length, 0) + 1) * 2, 0)
		DllCall("GetMenuStringW", "ptr", TargetMenu.Handle, "uint", Position,
			"ptr", Text, "int", Max(Length, 0) + 1, "uint", MF_BYPOSITION, "int")
		Labels.Push(StrGet(Text, "UTF-16"))
	}
	return Labels
}

; Refuses a separator that leads, trails or follows another one. A separator
; reads as an empty label.
_LBMS_AssertCleanSeparators(Labels, State) {
	AssertTrue(Labels[1] != "", State . ": no leading separator")
	AssertTrue(Labels[Labels.Length] != "", State . ": no trailing separator")
	for Position, Label in Labels
		AssertFalse(Position > 1 && Label == "" && Labels[Position - 1] == "", State . ": two separators in a row at " . Position)
}

; ai-test-prediction-row: model, profile and test are one block in every AI
; state, closed by one separator, then the settings header over the trigger
; group.
_LBMS_AiBlock(State, Prepare) {
	global _LLM_Menu, _LLM_Menu_Handle
	SavedMenu := _LBMS_Fixture()
	HadHandle := IsSet(_LLM_Menu_Handle), PriorHandle := HadHandle ? _LLM_Menu_Handle : 0
	_LLM_Menu_Handle := Menu()
	try {
		Prepare.Call()
		Built := LLM_Menu_BuildSubmenu()
		try {
			Labels := _LBMS_Labels(Built)
			_LBMS_AssertCleanSeparators(Labels, State)
			; With the AI off every row but its switch is grayed with the category-off
			; reason, and a grayed group opens nothing (category-off rule).
			Off := State == "off"
			TestRow := _LBMS_RowPosition(Labels, t("menu.llm.test_prediction"), Off)
			Trigger := _LBMS_RowPosition(Labels, t("menu.llm.trigger_menu_title"), Off)
			AssertTrue(TestRow > 0, State . ": the test row is drawn")
			if Off {
				MF_BYPOSITION := 0x400, MF_GRAYED := 0x1
				AssertTrue(DllCall("GetMenuState", "ptr", Built.Handle, "uint", TestRow, "uint", MF_BYPOSITION, "uint") & MF_GRAYED,
					State . ": the test row is grayed")
			} else
				AssertTrue(DllCall("GetSubMenu", "ptr", Built.Handle, "int", TestRow - 1, "ptr") != 0,
					State . ": the test row follows the profile parent")
			AssertEqual("", Labels[TestRow + 2], State . ": one separator closes the block")
			; The settings header, already grayed, keeps its exact title when the AI is off.
			AssertEqual(MenuSectionTitle(t("menu.llm.header_settings")), Labels[TestRow + 3],
				State . ": the settings header follows that separator")
			MF_BYPOSITION := 0x400, MF_GRAYED := 0x1
			AssertTrue(DllCall("GetMenuState", "ptr", Built.Handle, "uint", TestRow + 2, "uint", MF_BYPOSITION, "uint") & MF_GRAYED,
				State . ": the settings header is inert")
			AssertEqual(TestRow + 3, Trigger, State . ": the trigger group follows the settings header")
			AssertTrue(Labels[TestRow - 1] != "", State . ": no separator splits the block")
		} finally Built.Delete()
	} finally {
		_LBMS_LeaveBackend()
		_LLM_Menu := SavedMenu
		_LLM_Menu_Handle := HadHandle ? PriorHandle : unset
	}
}
_LBMS_AiOff() {
	global _LLM_Menu
	_LLM_Menu["enabled"] := false
}
_LBMS_NoModel() {
	global _LLM_Menu
	_LLM_Menu["api_entry_id"] := ""
	_LLM_Menu["api_entries"] := []
}
_LBMS_NoLocalModel() {
	global _LLM_Menu
	_LLM_Menu["backend"] := "ollama"
	_LLM_Menu["model"] := ""
}
; Drawing the menu on the Ollama backend fires the real health and tags probes.
; Restoring the fixture's backend without the driver's own transition boundary
; left both in flight, and their completion rebuilt the menu, launching two
; more, inside a later test that forbids every launch.
; Invalidating only asks the probes' curl children to stop: the fixture waits
; until they are retired, or one outlives the test under load.
_LBMS_LeaveBackend() {
	global TEST_NATIVE_SETTLE_TIMEOUT_MS
	LLM_AuxInvalidate("test fixture leaves its backend")
	Started := A_TickCount
	while !(Retired := LLM_AuxRetryCleanupDebt() && LLM_CurlRetryCleanupDebt())
			&& TickElapsed(Started) < TEST_NATIVE_SETTLE_TIMEOUT_MS
		Sleep(10)
	AssertTrue(Retired, "the probes the menu drew are retired")
}
Test("ai-test-prediction-row: the block stands with the AI on", _LBMS_AiBlock.Bind("on", (*) => 0))
Test("ai-test-prediction-row: the block stands with the AI off", _LBMS_AiBlock.Bind("off", _LBMS_AiOff))
Test("ai-test-prediction-row: the block stands with no API entry", _LBMS_AiBlock.Bind("no entry", _LBMS_NoModel))
Test("ai-test-prediction-row: the block stands with no local model", _LBMS_AiBlock.Bind("no local model", _LBMS_NoLocalModel))

; The position of the first label starting like a translated caption.
_LBMS_CaptionPosition(Labels, Key) {
	Caption := t(Key)
	Marker := InStr(Caption, "%")
	Head := Marker ? SubStr(Caption, 1, Marker - 1) : Caption
	for Position, Label in Labels
		if InStr(Label, Head, true) == 1
			return Position
	return 0
}

; ai-generation-groups: the count and the words, one separator, then everything
; about the context down to the last row, in every state.
_LBMS_GenerationGroups(State, Prepare) {
	global _LLM_Menu, _LLM_Menu_Handle
	SavedMenu := _LBMS_Fixture()
	HadHandle := IsSet(_LLM_Menu_Handle), PriorHandle := HadHandle ? _LLM_Menu_Handle : 0
	_LLM_Menu_Handle := Menu()
	try {
		Prepare.Call()
		Built := LLM_Menu_BuildSubmenu()
		try {
			Parent := _LBMS_CaptionPosition(_LBMS_Labels(Built), "menu.llm.generation_menu_title")
			AssertTrue(Parent > 0, State . ": the generation parent is drawn")
			Child := DllCall("GetSubMenu", "ptr", Built.Handle, "int", Parent - 1, "ptr")
			AssertTrue(Child != 0, State . ": it opens a submenu")
			Labels := _LBMS_Labels({Handle: Child})
			_LBMS_AssertCleanSeparators(Labels, State)
			Separators := []
			for Position, Label in Labels
				if Label == ""
					Separators.Push(Position)
			AssertEqual(1, Separators.Length, State . ": exactly one separator")
			Count := _LBMS_CaptionPosition(Labels, "menu.llm.num_predictions_label")
			MinWords := _LBMS_CaptionPosition(Labels, "menu.llm.min_words_label")
			MaxWords := _LBMS_CaptionPosition(Labels, "menu.llm.max_words_label")
			Context := _LBMS_CaptionPosition(Labels, "menu.llm.context_length_label")
			Clear := _LBMS_CaptionPosition(Labels, "menu.llm.reset_on_nav")
			AssertEqual(1, Count, State . ": the count comes first")
			AssertTrue(Count < MinWords && MinWords < MaxWords && MaxWords < Separators[1],
				State . ": the words follow, above the separator")
			AssertTrue(Separators[1] < Context && Context < Clear, State . ": the context rows follow the separator")
			AssertEqual(Labels.Length, Clear, State . ": clearing the context closes the submenu")
		} finally Built.Delete()
	} finally {
		_LBMS_LeaveBackend()
		_LLM_Menu := SavedMenu
		_LLM_Menu_Handle := HadHandle ? PriorHandle : unset
	}
}
_LBMS_ChangedSettings() {
	global _LLM_Menu
	_LLM_Menu["n_predictions"] := 7
	_LLM_Menu["ctx_chars"] := 321
	_LLM_Menu["min_words"] := 2
	_LLM_Menu["max_words"] := 9
	_LLM_Menu["temperature"] := "0.70"
}
Test("ai-generation-groups: one separator with the AI on", _LBMS_GenerationGroups.Bind("on", (*) => 0))
Test("ai-generation-groups: one separator with the AI off", _LBMS_GenerationGroups.Bind("off", _LBMS_AiOff))
Test("ai-generation-groups: one separator with every reset row drawn", _LBMS_GenerationGroups.Bind("resets", _LBMS_ChangedSettings))
Test("ai-generation-groups: one separator with no local model", _LBMS_GenerationGroups.Bind("no local model", _LBMS_NoLocalModel))

; Runs Body with a fresh private configuration the session may write, so the
; persistence rows draw ready; Ready false keeps the harness's unwritable
; destination. Restores every global it replaces.
_LBMS_WithPersistence(Ready, Body) {
	global ConfigurationFile, _ConfigBootReadFailed, _ConfigBootRejectedOverrides
	Prior := Map("path", IsSet(ConfigurationFile), "read", IsSet(_ConfigBootReadFailed),
		"rejected", IsSet(_ConfigBootRejectedOverrides))
	if Prior["path"]
		Prior["path_value"] := ConfigurationFile
	if Prior["read"]
		Prior["read_value"] := _ConfigBootReadFailed
	if Prior["rejected"]
		Prior["rejected_value"] := _ConfigBootRejectedOverrides
	PriorSuspend := A_IsSuspended
	Path := A_Temp . "\ergopti_ai_menu_no_clear_" . DllCall("GetCurrentProcessId", "uint")
		. "_" . A_TickCount . "_" . Random(1, 1000000) . ".toml"
	try {
		Suspend(false)
		if Ready {
			AssertFalse(FileExist(Path), "the ready fixture starts from a fresh private destination")
			ConfigurationFile := Path
			_ConfigBootReadFailed := false
			_ConfigBootRejectedOverrides := 0
			AssertEqual("absent", ConfigMigrateBoot(Path)["status"], "the private destination is admitted as fresh absence")
			AssertTrue(ConfigFullStateCanPersist(), "the ready fixture lets the session save its configuration")
		} else
			AssertFalse(ConfigFullStateCanPersist(), "the harness destination cannot be saved")
		return Body.Call()
	} finally {
		try FileDelete(Path)
		ConfigurationFile := Prior["path"] ? Prior["path_value"] : unset
		_ConfigBootReadFailed := Prior["read"] ? Prior["read_value"] : unset
		_ConfigBootRejectedOverrides := Prior["rejected"] ? Prior["rejected_value"] : unset
		Suspend(PriorSuspend)
	}
}

; Whether a drawn label is Caption itself or Caption grayed with its cause.
_LBMS_IsCaption(Label, Caption) {
	return Label == Caption || InStr(Label, Caption . " — ", true) == 1
}

; ai-menu-no-clear. The drawn AI submenu keeps « Restaurer les valeurs
; conseillées » under its switch and no longer shows « Tout effacer
; (comportement du système) », whose row the maintainer retired. The restore
; is drawn ready on a configuration the session can save and grayed, with its
; cause, on one it cannot: the clear row is absent in both shapes.
_LBMS_NoClearRow(Ready) {
	static MF_BYPOSITION := 0x400, MF_GRAYED := 0x1, MF_DISABLED := 0x2
	global _LLM_Menu, _LLM_Menu_Handle
	SavedMenu := _LBMS_Fixture()
	SavedHandle := (IsSet(_LLM_Menu_Handle) && IsObject(_LLM_Menu_Handle)) ? _LLM_Menu_Handle : ""
	_LLM_Menu_Handle := Menu()
	try {
		Sub := LLM_Menu_BuildSubmenu()
		Labels := _LBMS_Labels(Sub)
		Restores := 0
		for Label in Labels {
			AssertFalse(_LBMS_IsCaption(Label, t("common.clear_to_system")), "the AI submenu draws no clear row")
			if _LBMS_IsCaption(Label, t("common.restore_recommended"))
				Restores += 1
		}
		AssertEqual(1, Restores, "the AI submenu keeps its restore row")
		AssertTrue(_LBMS_IsCaption(Labels[2], t("common.restore_recommended")), "the restore row follows the switch")
		Flags := DllCall("GetMenuState", "ptr", Sub.Handle, "uint", 1, "uint", MF_BYPOSITION, "uint")
		AssertFalse(Flags == 0xFFFFFFFF, "the restore row has a native state")
		AssertEqual(!Ready, (Flags & (MF_GRAYED | MF_DISABLED)) != 0, "the restore row is grayed exactly when the configuration cannot be saved")
		if Ready
			AssertEqual(t("common.restore_recommended"), Labels[2], "a ready restore row reads its caption alone")
		else
			AssertTrue(Labels[2] != t("common.restore_recommended"), "a grayed restore row names its cause")
		AssertEqual("", Labels[3], "a separator closes the switch's group")
	} finally {
		_LLM_Menu := SavedMenu
		if (SavedHandle != "")
			_LLM_Menu_Handle := SavedHandle
	}
}
Test("ai-menu-no-clear: the drawn AI submenu has a restore row and no clear row",
	_LBMS_WithPersistence.Bind(true, _LBMS_NoClearRow.Bind(true)))
Test("ai-menu-no-clear: an unsavable configuration grays the restore row and still draws no clear row",
	_LBMS_WithPersistence.Bind(false, _LBMS_NoClearRow.Bind(false)))


; LLM_Menu_Build must construct rows through the extractor — one row
; construction site, not two drifting copies.
_LBMS_BuildCallsExtractor() {
	Body := _StripFullLineComments(_DriverFuncBody("LLM_Menu_Build"))
	Assert(Body != "", "LLM_Menu_Build must remain source-visible")
	Assert(InStr(Body, "LLM_Menu_BuildSubmenu(") > 0,
		"LLM_Menu_Build must construct rows through the extractor")
}
Test("llm menu: build reuses the submenu extractor (llm-menu-build-submenu)",
	_LBMS_BuildCallsExtractor)

; LLM_Menu_Init (initMenu's LLM phase) publishes IA through the extractor,
; built at its first open, instead of leaving an empty parent for a second full
; pass; on failure the empty parent stays staged and the boot projections
; recover it.
_LBMS_InitMenuBuildsInline() {
	Body := _StripFullLineComments(_DriverFuncBody("LLM_Menu_Init"))
	Assert(Body != "", "LLM_Menu_Init must remain source-visible")
	Assert(InStr(Body, "MenuDeferOrBuild(LLM_Menu_BuildSubmenu,") > 0,
		"LLM_Menu_Init must publish the IA submenu through the extractor in initMenu's LLM phase")
}
Test("llm menu: initMenu publishes IA through the extractor (llm-menu-build-submenu)",
	_LBMS_InitMenuBuildsInline)

; The boot projections arm only when the handle is still empty: an inline
; success skips the whole second initMenu, an inline failure still gets
; today's deferred recovery.
_LBMS_BootPredicate() {
	global _LLM_Menu_Handle
	SavedHandle := (IsSet(_LLM_Menu_Handle) && IsObject(_LLM_Menu_Handle)) ? _LLM_Menu_Handle : ""
	try {
		_LLM_Menu_Handle := Menu()
		AssertTrue(_TrayRootBootIaPopulationNeeded(),
			"an empty handle still needs the deferred population")
		_LLM_Menu_Handle.Add("probe", (*) => 0)
		AssertFalse(_TrayRootBootIaPopulationNeeded(),
			"a populated handle skips the second pass")
	} finally {
		if (SavedHandle != "")
			_LLM_Menu_Handle := SavedHandle
	}
	Worker := _StripFullLineComments(_DriverFuncBody("_TrayRootBuildBoot"))
	Assert(Worker != "", "_TrayRootBuildBoot must remain source-visible")
	Assert(InStr(Worker, "_TrayRootBootIaPopulationNeeded()") > 0,
		"the boot worker must consult the population predicate before arming")
}
Test("llm menu: boot projections skip a populated handle (llm-menu-build-submenu)",
	_LBMS_BootPredicate)

; This fixture invokes the actual main builder and existing child constructors.
_LBMS_GroupDeclaration(Rows, Id) {
	for Row in Rows
		if Row is Map && _MR_Get(Row, "id") == Id
			return Row
	throw Error("A genuine group declaration is missing: " . Id)
}
; Zero-based position of a row. With Suffixed, the row may carry the category-off
; reason; one already grayed for its own cause keeps its plain caption.
_LBMS_RowPosition(Labels, Label, Suffixed) {
	for Position, Present in Labels
		if Present == Label || (Suffixed && InStr(Present, Label . " — ") == 1)
			return Position - 1
	return -1
}
_LBMS_ParentPosition(Labels, Label) {
	for Position, Present in Labels
		if Present == Label
			return Position - 1
	return -1
}
_LBMS_ActualGroupParents() {
	global _LLM_Menu, _LLM_Menu_Handle
	Root := _MR_GetManifestRoot(), SavedRows := Root["llm_menu"]
	SavedMenu := _LBMS_Fixture()
	; The test publishes its own owner instead of inheriting one from an
	; earlier test, and restores the exact prior presence.
	HadHandle := IsSet(_LLM_Menu_Handle), PriorHandle := HadHandle ? _LLM_Menu_Handle : 0
	SavedHandle := Menu(), _LLM_Menu_Handle := SavedHandle
	try {
		for Id, Key in Map("llm_trigger", "menu.llm.trigger_menu_title",
				"llm_display", "menu.llm.display_menu_title", "llm_navigation", "menu.llm.nav_menu_title") {
			Declaration := _LBMS_GroupDeclaration(SavedRows, Id)
			AssertEqual("group", Declaration["type"], "the real declaration owns a submenu parent")
			OriginalKey := Declaration["i18n"]
			try {
				Declaration["i18n"] := "button.cancel"
				Built := LLM_Menu_BuildSubmenu()
				try {
					Labels := _LBMS_Labels(Built)
					Position := _LBMS_ParentPosition(Labels, t("button.cancel"))
					AssertTrue(Position >= 0, "the current declaration reaches the actual native main menu")
					AssertEqual(-1, _LBMS_ParentPosition(Labels, t(Key)), "no old literal constructs a second parent")
					Child := DllCall("GetSubMenu", "ptr", Built.Handle, "int", Position, "ptr")
					AssertTrue(Child != 0, "the real parent retains an actual native submenu handle")
					AssertTrue(DllCall("GetMenuItemCount", "ptr", Child, "int") > 0)
				} finally Built.Delete()
			} finally Declaration["i18n"] := OriginalKey
		}
		AssertTrue(ObjPtr(_LLM_Menu_Handle) == ObjPtr(SavedHandle), "staging leaves the published native owner intact")
	} finally {
		Root["llm_menu"] := SavedRows
		_LLM_Menu := SavedMenu
		_LLM_Menu_Handle := HadHandle ? PriorHandle : unset
	}
}
Test("llm fixed parents: actual main builder reads current shared captions and real children", _LBMS_ActualGroupParents)

_LBMS_GroupMenuReturn(NativeMenu) {
	return NativeMenu
}
_LBMS_GroupLeaf(Observed) {
	Observed["calls"] += 1
	return "genuine native action"
}
_LBMS_GroupHandleAndFlags() {
	Root := _MR_GetManifestRoot(), SavedRows := Root["llm_menu"]
	Declarations := []
	for Id in ["llm_trigger", "llm_display", "llm_navigation"]
		Declarations.Push(_LBMS_GroupDeclaration(SavedRows, Id))
	Root["llm_menu"] := Declarations
	Observed := Map("calls", 0)
	Action := _LBMS_GroupLeaf.Bind(Observed)
	Children := [], Destination := Menu()
	Loop 3 {
		NativeChild := Menu()
		NativeChild.Add("Genuine checked leaf", Action)
		NativeChild.Check("Genuine checked leaf")
		NativeChild.Add("Genuine disabled leaf", Action)
		NativeChild.Disable("Genuine disabled leaf")
		Children.Push(NativeChild)
	}
	try {
		Builders := Map()
		Disabled := Map("llm_trigger", false, "llm_display", true, "llm_navigation", false)
		for Index, Declaration in Declarations
			Builders[Declaration["id"]] := _LBMS_GroupMenuReturn.Bind(Children[Index])
		Returned := MenuRenderer_Build("llm_menu", "LLM", Map(), Builders,
			"", "", "", Destination, Disabled)
		AssertTrue(ObjPtr(Returned) == ObjPtr(Destination), "the renderer populates the exact detached native destination")
		AssertEqual(3, DllCall("GetMenuItemCount", "ptr", Destination.Handle, "int"))
		for Position in [0, 1, 2] {
			AssertEqual(Children[Position + 1].Handle, DllCall("GetSubMenu", "ptr", Destination.Handle, "int", Position, "ptr"),
				"every actual parent keeps the original child Menu identity")
			Flags := DllCall("GetMenuState", "ptr", Destination.Handle, "uint", Position, "uint", 0x400, "uint")
			AssertFalse(Flags == 0xFFFFFFFF, "native flags require a genuine Win32 receipt")
			AssertEqual(Position == 1, (Flags & 3) != 0, "resolved native parent graying is retained exactly")
		}
		AssertTrue((DllCall("GetMenuState", "ptr", Children[1].Handle, "uint", 0, "uint", 0x400, "uint") & 8) != 0)
		AssertTrue((DllCall("GetMenuState", "ptr", Children[1].Handle, "uint", 1, "uint", 0x400, "uint") & 3) != 0)
		AssertEqual(0, Observed["calls"], "building does not invoke native child commands")
		AssertEqual("genuine native action", Action.Call())
		AssertEqual(1, Observed["calls"])
	} finally {
		Destination.Delete()
		for NativeChild in Children
			NativeChild.Delete()
		Root["llm_menu"] := SavedRows
	}
}
Test("llm fixed parents: actual native handles ticks graying and callback lifetime survive", _LBMS_GroupHandleAndFlags)

_LBMS_GroupRefusedChild() {
	return false
}
_LBMS_GroupEmptyAndRefusal() {
	Root := _MR_GetManifestRoot(), SavedRows := Root["llm_menu"]
	Row := _LBMS_GroupDeclaration(SavedRows, "llm_navigation")
	Root["llm_menu"] := [Row]
	Child := Menu(), Destination := Menu(), Refused := Menu()
	try {
		MenuRenderer_Build("llm_menu", "LLM", Map(),
			Map("llm_navigation", _LBMS_GroupMenuReturn.Bind(Child)), "", "", "", Destination,
			Map("llm_navigation", false))
		AssertEqual(1, DllCall("GetMenuItemCount", "ptr", Destination.Handle, "int"))
		AssertEqual(Child.Handle, DllCall("GetSubMenu", "ptr", Destination.Handle, "int", 0, "ptr"))
		AssertEqual(0, DllCall("GetMenuItemCount", "ptr", Child.Handle, "int"), "proper native empty navigation remains valid")
		Called := false, Refusal := ""
		try MenuRenderer_Build("llm_menu", "LLM", Map(),
			Map("llm_navigation", _LBMS_GroupRefusedChild), "", "", "", Refused,
			Map("llm_navigation", false))
		catch as ErrorInfo {
			Called := true
			Refusal := ErrorInfo.Message
		}
		AssertTrue(Called)
		AssertTrue(InStr(Refusal, "Declared native group 'llm_navigation' was refused.") > 0)
		AssertEqual(0, DllCall("GetMenuItemCount", "ptr", Refused.Handle, "int"), "an invalid child never publishes a fallback parent")
	} finally {
		Destination.Delete()
		Refused.Delete()
		Child.Delete()
		Root["llm_menu"] := SavedRows
	}
}
Test("llm fixed parents: valid empty native navigation and missing-child refusal remain distinct", _LBMS_GroupEmptyAndRefusal)

_LBMS_ActualOffGroupsAndSourceWithdrawal() {
	global _LLM_Menu, _LLM_Menu_Handle
	Root := _MR_GetManifestRoot(), SavedRows := Root["llm_menu"]
	SavedMenu := _LBMS_Fixture()
	OffReason := " — " . _MR_ReasonHead(t("menu.category_off_reason"))
	HadHandle := IsSet(_LLM_Menu_Handle), PriorHandle := HadHandle ? _LLM_Menu_Handle : 0
	SavedHandle := Menu(), _LLM_Menu_Handle := SavedHandle
	try {
		_LLM_Menu["enabled"] := false
		Built := LLM_Menu_BuildSubmenu()
		try {
			Labels := _LBMS_Labels(Built)
			for Key in ["menu.llm.trigger_menu_title", "menu.llm.display_menu_title", "menu.llm.nav_menu_title"] {
				Position := _LBMS_ParentPosition(Labels, t(Key) . OffReason)
				AssertTrue(Position >= 0)
				Flags := DllCall("GetMenuState", "ptr", Built.Handle, "uint", Position, "uint", 0x400, "uint")
				AssertFalse(Flags == 0xFFFFFFFF)
				AssertTrue((Flags & 3) != 0, "off keeps the native parent grayed")
				AssertTrue(DllCall("GetSubMenu", "ptr", Built.Handle, "int", Position, "ptr") != 0)
			}
			ToggleFlags := DllCall("GetMenuState", "ptr", Built.Handle, "uint", 0, "uint", 0x400, "uint")
			AssertFalse((ToggleFlags & 8) != 0, "the category checkbox keeps exact user intent while off")
		} finally Built.Delete()
		Withdrawn := []
		for Row in SavedRows
			if _MR_Get(Row, "id") != "llm_navigation"
				Withdrawn.Push(Row)
		Root["llm_menu"] := Withdrawn
		Built := LLM_Menu_BuildSubmenu()
		try {
			Labels := _LBMS_Labels(Built)
			AssertEqual(-1, _LBMS_ParentPosition(Labels, t("menu.llm.nav_menu_title") . OffReason), "a missing group declaration is genuine absence")
			AssertTrue(_LBMS_ParentPosition(Labels, t("menu.llm.trigger_menu_title") . OffReason) >= 0, "unrelated actual group remains published")
		} finally Built.Delete()
		Root["llm_menu"] := SavedRows
		Built := LLM_Menu_BuildSubmenu()
		try AssertTrue(_LBMS_ParentPosition(_LBMS_Labels(Built), t("menu.llm.nav_menu_title") . OffReason) >= 0,
			"the same real declaration restores its existing native child constructor")
		finally Built.Delete()
		AssertTrue(ObjPtr(_LLM_Menu_Handle) == ObjPtr(SavedHandle))
	} finally {
		Root["llm_menu"] := SavedRows
		_LLM_Menu := SavedMenu
		_LLM_Menu_Handle := HadHandle ? PriorHandle : unset
	}
}
Test("llm fixed parents: real off-state and withdrawal retain unrelated native owners", _LBMS_ActualOffGroupsAndSourceWithdrawal)

_LBMS_ActualWarningAnchor() {
	global _LLM_Menu, _LLM_Menu_Handle
	SavedMenu := _LBMS_Fixture()
	HadHandle := IsSet(_LLM_Menu_Handle), SavedHandle := HadHandle ? _LLM_Menu_Handle : 0
	Destination := Menu()
	_LLM_Menu_Handle := Destination
	try {
		WarningRows := [Map("label", t("menu.llm.warning_install_ollama"),
			"action", _LLM_Menu_OnWarningInstallClick)]
		; The captured emitter returns its rows; MenuRenderer_Build draws them.
		MenuRenderer_AppendRows(Destination, "llm_menu", "llm_model", _LLM_Menu_EmitCapturedRow(_LLM_Menu_Handle,
			"llm_model", false, WarningRows, Destination, "LLM"))
		Labels := _LBMS_Labels(Destination)
		AssertEqual(t("menu.llm.warning_install_ollama"), Labels[1],
			"the retained native warning precedes the model selector button it concerns")
		AssertEqual(1, InStr(Labels[2], LLM_BackendEmoji(_LLM_Menu["backend"]) . " "),
			"the selector button follows the warning and starts with the backend emoji: " . Labels[2])
		AssertEqual(0, DllCall("GetSubMenu", "ptr", Destination.Handle, "int", 1, "ptr"),
			"the selector is one button that opens the page, never a submenu")
		AssertTrue(ObjPtr(_LLM_Menu_Handle) == ObjPtr(Destination),
			"the warning dispatch remains inside its detached native owner")
	} finally {
		Destination.Delete()
		_LLM_Menu := SavedMenu
		_LLM_Menu_Handle := HadHandle ? SavedHandle : unset
	}
}
Test("llm fixed parents: retained native warning heads the model selector button", _LBMS_ActualWarningAnchor)



; Native targets remain local when actual configuration reads interrupt construction.

_LBMS_ReadWithNestedConstruction(State, Owner, Key) {
	global _LLM_Menu_Handle
	if !State["entered"] && Key == State["key"] {
		State["entered"] := true
		Successor := LLM_Menu_BuildSubmenu()
		State["successor"] := Successor
		State["labels"] := _LBMS_Labels(Successor)
		_LLM_Menu_Handle := Successor
	}
	return Map.Prototype.Get.Call(Owner, Key)
}

_LBMS_InterruptedBuilder(Key) {
	global _LLM_Menu, _LLM_Menu_Handle
	SavedMenu := _LBMS_Fixture(), HadHandle := IsSet(_LLM_Menu_Handle)
	SavedHandle := HadHandle ? _LLM_Menu_Handle : 0
	Before := Menu(), _LLM_Menu_Handle := Before
	State := Map("entered", false, "key", Key), Candidate := 0, Failure := 0
	OwnedOptions := _LLM_Menu
	OwnedOptions.DefineProp("__Item", {Get: _LBMS_ReadWithNestedConstruction.Bind(State)})
	try {
		try Candidate := LLM_Menu_BuildSubmenu()
		catch as Err
			Failure := Err
		AssertTrue(State["entered"], "the actual original builder must encounter the controlled state read")
		AssertTrue(State.Has("successor"), "the nested actual constructor must complete its genuine Menu")
		AssertTrue(!IsObject(Failure), IsObject(Failure) ? "interrupted original menu must finish: " . Failure.Message : "no constructor failure")
		AssertTrue(Candidate is Menu, "the interrupted invocation returns its own genuine Menu")
		AssertTrue(ObjPtr(Candidate) != ObjPtr(State["successor"]), "the nested and interrupted menus retain distinct native owners")
		AssertTrue(_LBMS_Labels(Candidate).Length >= 10, "the interrupted menu keeps every actual row family")
		AssertTrue(_LLM_Menu_Handle == State["successor"], "an older staging invocation cannot restore away the published successor")
		ActualLabels := _LBMS_Labels(State["successor"])
		AssertEqual(State["labels"].Length, ActualLabels.Length, "interrupted rows cannot append to their successor")
		for Index, Label in State["labels"]
			AssertEqual(Label, ActualLabels[Index], "the nested genuine native row order remains unchanged")
	} finally {
		OwnedOptions.DeleteProp("__Item")
		_LLM_Menu := SavedMenu
		_LLM_Menu_Handle := HadHandle ? SavedHandle : unset
		try Before.Delete()
		finally MenuDispatcher_PruneMenu(Before)
		if Candidate is Menu {
			try _CTC_ReleaseMenu(Candidate)
			finally MenuDispatcher_PruneMenu(Candidate)
		}
		if State.Has("successor") {
			try _CTC_ReleaseMenu(State["successor"])
			finally MenuDispatcher_PruneMenu(State["successor"])
		}
	}
}
Test("llm native local owner: enabled reentry preserves the published successor", _LBMS_InterruptedBuilder.Bind("enabled"))
Test("llm native local owner: api_entry_id reentry preserves the published successor", _LBMS_InterruptedBuilder.Bind("api_entry_id"))
Test("llm native local owner: profile_id reentry preserves the published successor", _LBMS_InterruptedBuilder.Bind("profile_id"))

; Captured callbacks retain the same strict native identity refusal after reentry.

_LBMS_CapturedTargetRefusal() {
	Owner := Menu(), Foreign := Menu()
	try {
		Cases := [{Owner: Map(), Target: Owner}, {Owner: Owner, Target: Foreign},
			{Owner: Owner, Target: Map()}]
		for Subject in Cases {
			Callback := _LLM_Menu_EmitCapturedRow.Bind(Subject.Owner, "llm_model", false, [])
			Failure := ""
			try Callback.Call(Subject.Target, "LLM")
			catch as Err
				Failure := Err.Message
			AssertEqual("An LLM row cannot leave its detached native menu owner.", Failure,
				"a bound callback rejects an invalid owner or foreign native target before constructing a child")
			AssertEqual(0, TrayMenuItemCount(Owner), "refusal cannot append a row to the captured owner")
			AssertEqual(0, TrayMenuItemCount(Foreign), "refusal cannot append a row to the foreign native menu")
		}
	} finally {
		try Owner.Delete()
		finally MenuDispatcher_PruneMenu(Owner)
		try Foreign.Delete()
		finally MenuDispatcher_PruneMenu(Foreign)
	}
}
Test("llm native local owner: bound callbacks reject invalid or foreign native targets", _LBMS_CapturedTargetRefusal)


; llm-menu-disabled-greyed: with the AI off the submenu still opens on its
; switch, which a pause only grays while it would turn the AI on (EDD-1) and a
; configuration that cannot be saved grays always.
_LBMS_OffSwitchStaysReachable() {
	global _LLM_Menu, _LLM_Menu_Handle
	SavedMenu := _LBMS_Fixture()
	HadHandle := IsSet(_LLM_Menu_Handle), PriorHandle := HadHandle ? _LLM_Menu_Handle : 0
	_LLM_Menu_Handle := Menu()
	WasSuspended := A_IsSuspended
	try {
		_LLM_Menu["enabled"] := false
		Built := LLM_Menu_BuildSubmenu()
		try {
			Labels := _LBMS_Labels(Built)
			AssertEqual(1, InStr(Labels[1], t("menu.llm.enable")), "the IA switch heads the submenu while the AI is off")
			Flags := DllCall("GetMenuState", "ptr", Built.Handle, "uint", 0, "uint", 0x400, "uint")
			AssertEqual(ConfigFullStateCanPersist() ? 0 : 1, (Flags & 3) ? 1 : 0,
				"the switch is clickable whenever the configuration can be saved")
			AssertTrue(DllCall("GetSubMenu", "ptr", Built.Handle, "int", 0, "ptr") == 0, "the switch is a row, not a group")
		} finally Built.Delete()
		Ready := _LLM_Menu_StateGetters()["llm_toggle_ready"]
		Persist := ConfigFullStateCanPersist()
		AssertEqual(Persist, Ready(), "an off switch turns the AI on while running")
		Suspend(true)
		AssertFalse(Ready(), "turning the AI on waits for the resume")
		_LLM_Menu["enabled"] := true
		AssertEqual(Persist, Ready(), "turning it off runs while paused")
	} finally {
		Suspend(WasSuspended)
		_LBMS_LeaveBackend()
		_LLM_Menu := SavedMenu
		_LLM_Menu_Handle := HadHandle ? PriorHandle : unset
	}
}
Test("llm menu: the off submenu opens on its reachable switch (llm-menu-disabled-greyed)",
	_LBMS_OffSwitchStaysReachable)
