; tests/unit/layouts/test_layout_menu_behaviour.ahk

; ==============================================================================
; MODULE: Layout Menu Behaviour Tests (Windows)
; DESCRIPTION:
; What a choice of layouts/ui/menu/layout.ahk does and tells: installing a
; missing layout before it is emulated, repairing the chosen one, emulating a
; saved source through the composer, switching the input source, and asking for
; a game's chat keys. Every effect goes to a recording port.
; ==============================================================================

#Requires AutoHotkey v2.0





; ==========================
; ==========================
; ======= 1/ Helpers =======
; ==========================
; ==========================

_LNB_Raise(Message) {
	throw Error(Message)
}





; ============================
; ============================
; ======= 2/ Emulation =======
; ============================
; ============================

_LNB_Choose() {
	Log := []
	Tell := (Message) => Log.Push("tell " . Message)
	Select(Answer) => (Id) => (Log.Push("select " . Id), Answer)
	Play(Fn) {
		Log.Length := 0
		Result := Fn.Call()
		return (Result ? 1 : 0) . ":" . _LCC_Join(Log)
	}
	NotSaved := t("menu.layout.emulation_not_saved"), NotInstalled := t("menu.layout.install_failed")
	Assert(NotSaved != NotInstalled, "the two refusals are worded apart")
	AssertEqual("1:select ergol", Play(() => _LAY_ChooseEmulation("ergol", Select(true), Tell)))
	AssertEqual("0:select ergol|tell " . NotSaved, Play(() => _LAY_ChooseEmulation("ergol", Select(false), Tell)))
	; A missing layout is selected only once its install succeeded.
	Install(Ok) => (Id, OnDone) => (Log.Push("install " . Id), OnDone.Call(Ok, "detail"))
	AssertEqual("1:install ergol|select ergol", Play(() => _LAY_ChooseEmulation("ergol", Select(true), Tell, Install(true))))
	AssertEqual("1:install ergol|tell " . NotInstalled,
		Play(() => _LAY_ChooseEmulation("ergol", Select(true), Tell, Install(false))))
	; The chosen layout is repaired: its emulation is reloaded, not selected again.
	After(Ok) => (Id, Action, OnDone) => (Log.Push("after " . Id . " " . Action), OnDone.Call(Ok))
	AssertEqual("1:install ergol|after ergol install",
		Play(() => _LAY_ChooseEmulation("ergol", Select(true), Tell, Install(true), After(true))))
	AssertEqual("1:install ergol|after ergol install|tell " . NotInstalled,
		Play(() => _LAY_ChooseEmulation("ergol", Select(true), Tell, Install(true), After(false))))
}
Test("layout menu behaviour: a missing layout is installed before it is emulated and each refusal is told", _LNB_Choose)

; Which choices install first: a missing copy, and the chosen one the boot found unusable.
_LNB_InstallFirst() {
	Index := Map("layouts", [Map("id", "bepo", "name", "BÉPO"), Map("id", "ergol", "name", "Ergo-L")])
	Composer := LayoutRegistry_Composer()["id"]
	Pick(Current, Id, Installed, FailedId := "") {
		Log := [], Opened := []
		Features := Map("layout", Map("emulated_layout", Current, "ergopti_variant", "none", "emulated_layout_recents", []))
		Rows := _LAY_EmulationChoiceRows(Features, (Chosen) => (Log.Push("select " . Chosen), true), Index, Installed,
			(Message) => Log.Push("tell"), (Chosen, OnDone) => (Log.Push("install " . Chosen), OnDone.Call(true)), FailedId,
			(Chosen, Action, OnDone) => Log.Push("after " . Chosen), (ChoicesFn, ChooseFn) => Opened.Push(ChooseFn), () => [],
			(File) => Log.Push("saved " . File))
		Items := Rows[1]["items"]
		Items[Items.Length]["action"].Call()
		Opened[1].Call(Id)
		return _LCC_Join(Log)
	}
	Both := Map("bepo", Map("name", "BÉPO"), "ergol", Map("name", "Ergo-L"))
	AssertEqual("select ergol", Pick("bepo", "ergol", Both))
	AssertEqual("install ergol|select ergol", Pick("bepo", "ergol", Map("bepo", Map("name", "BÉPO"))))
	AssertEqual("install bepo|after bepo", Pick("bepo", "bepo", Both, "bepo"), "choosing the unusable one again repairs it")
	AssertEqual("select bepo", Pick("bepo", "bepo", Both))
	for Builtin in [ERGOPTI_LAYOUT_ID, _LWB_PlusId(), "", Composer]
		AssertEqual("select " . Builtin, Pick("bepo", Builtin, Map(), Builtin), "nothing to install for <" . Builtin . ">")
	AssertEqual("saved mine.toml", Pick("bepo", "saved:mine.toml", Both))
}
Test("layout menu behaviour: only a registry layout without a usable copy is installed by its choice", _LNB_InstallFirst)

_LNB_ShownTitle() {
	Index := Map("layouts", [Map("id", "bepo", "name", "BÉPO")])
	Title(Current, FailedId := "") {
		Features := Map("layout", Map("emulated_layout", Current, "ergopti_variant", "none"))
		return _LAY_EmulationChoiceRows(Features, (Id) => true, Index, Map(), (Message) => 0, 0, FailedId)[1]["label"]
	}
	Label := t("menu.layout.emulated_layout")
	AssertEqual(LabelValue(Label, "BÉPO"), Title("bepo"))
	AssertEqual(LabelValue(Label, "BÉPO — " . t("menu.layout.emulation_failed")), Title("bepo", "bepo"))
	AssertEqual(LabelValue(Label, "BÉPO"), Title("bepo", "ergol"), "another layout's failure is not its own")
	AssertEqual(LabelValue(Label, t("onboarding.layout.emulated_none")), Title(""))
	AssertEqual(LabelValue(Label, "gone_layout"), Title("gone_layout"), "a layout no catalogue lists stays named")
}
Test("layout menu behaviour: the row names the stored layout and says when it cannot be emulated", _LNB_ShownTitle)

_LNB_PickerRows() {
	Choices := [["", "None"], ["ergopti", "E"], ["plus", "P"], ["bepo", "B", false], ["paid", "Paid", true], ["composed", "composed"]]
	Saved(Emulable, Composed) => [Map("file", "m.toml", "name", "Mine", "emulable", Emulable, "reason", Emulable ? "" : "refused",
		"composed", Composed)]
	Show(Current, Fallback, Sources) {
		Text := ""
		for Row in _LAY_PickerChoices(Choices, Current, "composed", Fallback, Sources)
			Text .= Row["id"] . (Row["current"] ? "*" : "") . (Row.Get("disabled", false) ? "!" : "") . " "
		return RTrim(Text)
	}
	AssertEqual("ergopti plus saved:m.toml* bepo paid!", Show("composed", true, Saved(true, true)),
		"the composed layout in force is named by its saved source alone")
	AssertEqual("ergopti plus saved:m.toml bepo paid! composed*", Show("composed", true, Saved(true, false)),
		"a composed layout no saved source holds keeps its own row")
	AssertEqual("ergopti plus saved:m.toml! bepo paid! composed*", Show("composed", true, Saved(false, true)))
	AssertEqual("ergopti plus saved:m.toml* bepo paid! composed", Show("composed", false, Saved(true, true)),
		"listed by the catalogue, it stays listed but is marked once")
	AssertEqual("ergopti plus saved:m.toml bepo* paid! composed", Show("bepo", false, Saved(true, true)))
	AssertEqual("ergopti plus bepo paid! composed", Show("paid", false, []), "a layout to install first is not in force")
	Refused := _LAY_PickerChoices(Choices, "bepo", "composed", false, Saved(false, false))[3]
	AssertEqual(t("emulation_picker.reason.refused"), Refused["reason"])
}
Test("layout menu behaviour: the picker marks one layout in force and greys the ones Windows cannot emulate", _LNB_PickerRows)

_LNB_EmulateSaved() {
	global _ConfigDir
	SavedDir := _ConfigDir
	Dir := _LMH_TempDir()
	try {
		_ConfigDir := Dir
		AssertEqual("", _LAY_ComposedText(Dir), "nothing in the composer's slot")
		_LCB_Write(LayoutRegistry_ComposerDir(Dir) . "layout_source.toml", "a = 1`n")
		AssertEqual("a = 1`n", _LAY_ComposedText(Dir))
		Told := [], Handled := []
		Emulate(Answer, Results*) {
			Told.Length := 0
			Handled.Length := 0
			Handle(Action, Payload, Deps) {
				Handled.Push(Action . " " . Payload["source"] . " " . Payload["keylayout"])
				for Result in Results
					Deps["push"].Call("composerResult", Result)
				Handled.Push(Deps)
				return Answer
			}
			return _LAY_EmulateSaved("mine.toml", (Message) => Told.Push(Message), Handle)
		}
		Refusal := Map("ok", LayMgrJsonBool_Of(false), "code", "emulate_failed", "detail", "d")
		AssertFalse(Emulate(true), "a source that was never saved")
		AssertEqual(0, Handled.Length)
		AssertTrue(SourceStore_Save(SourceStore_SharedSettings(), Dir, Map("filename", "mine.toml", "text", "s",
			"compiled", Map("keylayout", "k")))["ok"])
		AssertTrue(Emulate(true, Map("ok", LayMgrJsonBool_Of(true))))
		AssertEqual("composer_emulate s k", Handled[1])
		AssertFalse(Emulate(false), "a payload the composer refused")
		AssertFalse(Emulate(true, Refusal), "a refusal before the selection returns is the picker's answer")
		AssertEqual(0, Told.Length, "so the menu does not tell it twice")
		AssertTrue(Emulate(true))
		Handled[2]["push"].Call("composerResult", Refusal)
		AssertEqual(t("menu.layout.emulation_not_saved"), _LCC_Join(Told), "a later refusal is told by the menu")
	} finally {
		_ConfigDir := SavedDir
		DirDelete(Dir, true)
	}
}
Test("layout menu behaviour: a saved source is emulated through the composer and a refusal is told once", _LNB_EmulateSaved)





; =============================
; =============================
; ======= 3/ Other rows =======
; =============================
; =============================

_LNB_InputSource() {
	Told := []
	Switch_(Answer) => _LAY_SelectActiveLayout("A000040C", (Klid) => Answer, (Message) => Told.Push(Message))
	AssertEqual(1, Switch_(1))
	AssertEqual(0, Told.Length)
	for Answer in [0, "", 2, "refused"]
		AssertEqual(0, Switch_(Answer), "anything but 1 is a refusal")
	AssertEqual(4, Told.Length)
	AssertEqual(t("menu.layout.select_failed"), Told[1])
	AssertThrows(() => _LAY_FeatureRows("layout.no_such_feature"), "an undeclared feature has no row")
}
Test("layout menu behaviour: a refused input source is told", _LNB_InputSource)

_LNB_ChatKeys() {
	Settings := GameChat_Resolve(Map("layout", Map()))
	Defaults := GameChat_Format(Settings["default_keys"])
	Ask(Answers, Written := true) {
		Prompts := [], Writes := []
		Prompt(Text, Title, Default) {
			Prompts.Push(Text . "|" . Default)
			AssertEqual(t("menu.layout.game_chat_keys"), Title)
			return Answers.RemoveAt(1)
		}
		Stored := _LAY_GameChatEditKeys(Settings, "game.EXE", (Path, Value) => (Writes.Push(Path), Written), Prompt)
		return {Stored: Stored, Prompts: Prompts, Writes: Writes}
	}
	First := Format(t("menu.layout.game_chat_prompt"), "game", Defaults)
	Cancelled := Ask([{Result: "Cancel", Value: Defaults}])
	AssertEqual(0, Cancelled.Stored)
	AssertEqual(0, Cancelled.Writes.Length)
	AssertEqual(First . "|", Cancelled.Prompts[1], "the application is named without its extension")
	Emptied := Ask([{Result: "OK", Value: "  "}])
	AssertEqual(1, Emptied.Stored)
	AssertEqual("layout.game_chat_keys", _LCC_Join(Emptied.Writes))
	Retried := Ask([{Result: "OK", Value: "no such key"}, {Result: "OK", Value: Defaults}])
	AssertEqual(1, Retried.Stored)
	AssertEqual(1, Retried.Writes.Length, "a refused answer stores nothing")
	Bad := GameChat_Parse("no such key")["bad"]
	AssertEqual(Format(t("menu.layout.game_chat_invalid"), Bad) . "`n`n" . First . "|no such key", Retried.Prompts[2],
		"asked again with the reason and what was typed")
	for Answer in [false, "", 2]
		AssertEqual(0, Ask([{Result: "OK", Value: ""}], Answer).Stored, "a write that is not confirmed stored nothing")
}
Test("layout menu behaviour: a game's chat keys are asked again until they are keys", _LNB_ChatKeys)

_LNB_EdgeRow() {
	Good := Map("type", "check", "id", MenuCommand.NUMBER_ROW_EDGES, "path", ConfigKey.LAYOUT_NUMBER_ROW_REORDER_EDGES,
		"i18n", "menu.layout.title")
	Expected := Map("hkl", 0, "caps", false)
	AssertEqual("", _LAY_NumberRowEdgesRow("x", Expected))
	for Field, Value in Map("type", "action", "id", "other", "path", "layout.other", "i18n", "") {
		Broken := Good.Clone()
		Broken[Field] := Value
		AssertEqual("", _LAY_NumberRowEdgesRow(Broken, Expected), "a declaration with another " . Field)
	}
	global Features
	Saved := Features
	try {
		Features := Map("layout", Map())
		AssertEqual(0, _LAY_NumberRowEdgesRow(Good, Expected)["checked"])
	} finally Features := Saved
}
Test("layout menu behaviour: the edge-keys row follows its declaration", _LNB_EdgeRow)
