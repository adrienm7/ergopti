; tests/unit/layouts/test_layout_menu_defaults_behaviour.ahk

; ==============================================================================
; MODULE: Layout Menu Defaults Behavior Tests
; DESCRIPTION:
; layouts/ui/menu/layout.ahk as the tray builds it, with no port given: what a
; click really calls, which message a refusal shows, and what the menu does when
; the shared menu manifest lacks a row or the stored choice cannot be read. Each
; function reached outside this file is watched in its place, then given back.
; ==============================================================================

#Requires AutoHotkey v2.0





; ==========================
; ==========================
; ======= 1/ Helpers =======
; ==========================
; ==========================

; Runs Body(Log) with each function of Answers noting its call in Log, as
; « name:arguments », and answering what its value answers.
_LMDB_Watching(Answers, Body) {
	Log := [], Replaced := []
	Watch(Name, Answer) {
		return (This, Args*) => (Log.Push(Name . ":" . _LMDB_Spell(Args)), Answer.Call(Args*))
	}
	try {
		for Name, Answer in Answers {
			%Name%.DefineProp("Call", { call: Watch(Name, Answer) })
			Replaced.Push(%Name%)
		}
		Body.Call(Log)
	} finally {
		for Fn in Replaced
			Fn.DeleteProp("Call")
	}
}

_LMDB_Spell(Args) {
	Out := ""
	for Arg in Args
		Out .= (A_Index > 1 ? "," : "") . (!IsSet(Arg) ? "" : IsObject(Arg) ? Type(Arg) : Arg)
	return Out
}

_LMDB_Take(Log) {
	Out := ""
	for Line in Log
		Out .= (A_Index > 1 ? "|" : "") . Line
	Log.Length := 0
	return Out
}

; Runs Body() on a menu manifest where Key holds Rows, or lacks it when unset.
_LMDB_WithManifest(Key, Body, Rows := unset) {
	Root := _MR_GetManifestRoot(), Saved := Root[Key]
	if IsSet(Rows)
		Root[Key] := Rows
	else
		Root.Delete(Key)
	try Body.Call()
	finally Root[Key] := Saved
}

_LMDB_Index() => Map("layouts", [Map("id", "bepo", "name", "B")])
_LMDB_Features(Current) => Map("layout", Map("emulated_layout", Current, "ergopti_variant", "none", "emulated_layout_recents", []))





; ============================
; ============================
; ======= 2/ Emulation =======
; ============================
; ============================

_LMDB_EmulationDefaults() {
	global _ConfigDir
	LocalDir := LayoutRegistry_LocalDir(_ConfigDir)
	Picked := []
	_LMDB_Watching(Map(
		"LayoutCatalogue_Install", (Id, Dir, OnDone) => OnDone.Call(false, "offline", "no network"),
		"Ui_MsgBox", (*) => "OK",
		"EmulationPicker_Open", (ChoicesFn, ChooseFn) => Picked.Push(ChoicesFn, ChooseFn),
		"SourceStore_Saved", (*) => [Map("file", "m.toml", "name", "Mine", "emulable", true, "reason", "", "composed", false)],
		"_LAY_EmulateSaved", (*) => true), Body)
	Body(Log) {
		; A layout only the disk knows is offered under its own name.
		Items := _LAY_EmulationChoiceRows(_LMDB_Features("gone"), (Id) => true, _LMDB_Index(),
			Map("mine", Map("name", "Mine here")))[1]["items"]
		Items[Items.Length]["action"].Call()
		AssertEqual(2, Picked.Length, "« Others… » opens the picker")
		_LMDB_Take(Log)
		Names := ""
		for Row in Picked[1].Call()
			Names .= Row["id"] . "=" . Row["label"] . " "
		AssertContains(Names, "mine=Mine here ")
		AssertContains(Names, "saved:m.toml=", "with the layouts saved from the editor, read as it opens")
		AssertContains(_LMDB_Take(Log), "SourceStore_Saved:")
		Picked[2].Call("saved:m.toml")
		AssertContains(_LMDB_Take(Log), "_LAY_EmulateSaved:m.toml,", "a saved layout is emulated from its file")
		Picked[2].Call("bepo")
		Calls := _LMDB_Take(Log)
		AssertContains(Calls, "LayoutCatalogue_Install:bepo," . LocalDir . ",", "a missing layout is installed in the user's folder")
		AssertContains(Calls, "|Ui_MsgBox:")
		AssertContains(Calls, "," . t("common.error_title") . ",Icon!", "and a refused installation is shown as an error")
	}
}
Test("layout menu defaults: a click installs, emulates and tells through the real owners", _LMDB_EmulationDefaults)

_LMDB_OthersMissing() {
	Rows() => _LAY_EmulationChoiceRows(_LMDB_Features("bepo"), (Id) => true, _LMDB_Index(), Map())
	AssertEqual(1, Rows().Length, "control: the manifest declares the row")
	_LMDB_WithManifest("layout_emulation_others_commands", () => AssertEqual(
		"The menu manifest refused layout_emulation_others_commands.", _EKT_Thrown(Rows).Message))
}
Test("layout menu defaults: a manifest without the « Others » row is refused by name", _LMDB_OthersMissing)

_LMDB_SavedDefault() {
	global _ConfigDir
	SavedDir := _ConfigDir, Dir := _LMH_TempDir(), Payloads := []
	try {
		_ConfigDir := Dir
		_LMDB_Watching(Map("SourceStore_SavedPayload", (*) => Map("text", "a = 1"),
			"LayoutComposer_Handle", _LMDB_Composes, "_LayMgrWeb_Push", (*) => 0), Body)
	} finally {
		_ConfigDir := SavedDir
		DirDelete(Dir, true)
	}
	Body(Log) {
		AssertTrue(_LAY_EmulateSaved("m.toml", (Message) => Log.Push("tell")), "the emulation started")
		Calls := _LMDB_Take(Log)
		AssertContains(Calls, "LayoutComposer_Handle:", "the composer checks and emulates it")
		AssertContains(Calls, "_LayMgrWeb_Push:progress,half", "what is not its result goes to the layout manager page")
		AssertFalse(InStr(Calls, "tell"), "and nothing is told as refused")
	}
}
_LMDB_Composes(Action, Payload, Deps, *) {
	Deps["push"].Call("progress", "half")
	Deps["push"].Call("composerResult", Map("ok", LayMgrJsonBool(true)))
	return true
}
Test("layout menu defaults: a saved layout is emulated by the composer, whose other news reach its page", _LMDB_SavedDefault)





; ================================
; ================================
; ======= 3/ Input sources =======
; ================================
; ================================

_LMDB_Sources() {
	Listed := [Map("id", "0000040c", "label", "French"), Map("id", "00000409", "label", "US")]
	_LMDB_Watching(Map("KLS_Choices", (*) => Listed, "KLS_ActiveId", () => "0000040c", "KLS_Select", (*) => false,
		"KLS_OpenSettings", (*) => true, "Ui_MsgBox", (*) => "OK"), Body)
	Body(Log) {
		Rows := _LAY_ActiveLayoutRows()
		_LMDB_Take(Log)
		for Row in Rows
			if !Row.Get("checked", false) && Row.Has("action") {
				Row["action"].Call()
				break
			}
		Calls := _LMDB_Take(Log)
		AssertContains(Calls, "KLS_Select:00000409", "the clicked source is the one asked for")
		AssertContains(Calls, "," . t("common.error_title") . ",Icon!", "and Windows' refusal is shown")
		Listed := []
		Rows := _LAY_ActiveLayoutRows()
		_LMDB_Take(Log)
		for Row in Rows
			if Row.Has("action")
				Row["action"].Call()
		AssertEqual("KLS_OpenSettings:", _LMDB_Take(Log), "with no source to list, the row opens Windows' settings")
	}
}
Test("layout menu defaults: the input sources are Windows' own, and a refusal is shown", _LMDB_Sources)





; =============================
; =============================
; ======= 4/ Number row =======
; =============================
; =============================

_LMDB_NumberRowUnread() {
	global ConfigurationFile, Features
	Fresh := _LAY_NumberRowSnapshot()
	AssertFalse(Fresh["blocked"], "control: a fresh configuration can be changed")
	; A live owner that cannot be read.
	_LMDB_Watching(Map("NumberRowForegroundLayout", _LMDB_Fails), (Log) => AssertEqual("1|",
		_LAY_NumberRowRuntime()["blocked"] . "|" . _LAY_NumberRowRuntime()["mode"], "no choice is offered on a guess"))
	; A configuration that cannot be read, or that holds something else than a switch.
	_LMDB_Watching(Map("FSReadUtf8Exact", (*) => 0), (Log) => AssertTrue(_LAY_NumberRowSnapshot()["blocked"], "an unreadable file blocks the choice"))
	FileAppend("[layout]`n" . 'ergopti_base = "yes"' . "`n", ConfigurationFile, "UTF-8-RAW")
	AssertTrue(_LAY_NumberRowSnapshot()["blocked"], "a switch stored as text blocks the choice")
}
_LMDB_Fails(*) {
	throw Error("the owner is not ready")
}
Test("layout menu defaults: the number-row order cannot be changed while its state is unread", () => _LMCB_Run(_LMDB_NumberRowUnread))

_LMDB_NumberRowPublished() {
	Expected := _LAY_NumberRowSnapshot()
	Other := Expected["mode"] == "digits" ? "native" : "digits"
	_LMDB_Watching(Map("WriteFeatureV2", _LMDB_Fails, "RebuildTrayMenu", (*) => true), (Log) => (
		AssertFalse(_LAY_NumberRowCommit(Expected, Other), "a failing write is not reported as done"),
		AssertFalse(InStr(_LMDB_Take(Log), "RebuildTrayMenu"), "and the menu is not redrawn")))
	_LMDB_Watching(Map("RebuildTrayMenu", (*) => true), (Log) => (
		AssertTrue(_LAY_NumberRowCommit(Expected, Other)),
		AssertEqual("RebuildTrayMenu:", _LMDB_Take(Log), "a stored order redraws the tray menu"),
		AssertTrue(_LAY_NumberRowEdgesToggle(true, 0)),
		AssertEqual("RebuildTrayMenu:", _LMDB_Take(Log), "and so do the edge keys")))
	AssertContains(_LMCB_Stored(), "number_row_reorder_edges = true")
	_LMDB_Watching(Map("WriteFeatureV2", (*) => false, "RebuildTrayMenu", (*) => true), (Log) => (
		AssertFalse(_LAY_NumberRowEdgesToggle(false, 0), "a refused write is not reported as done"),
		AssertFalse(InStr(_LMDB_Take(Log), "RebuildTrayMenu"))))
}
Test("layout menu defaults: a stored number-row choice redraws the menu, a refused one does not",
	() => _LMCB_Run(_LMDB_NumberRowPublished))

; The rows come from the shared menu manifest; one that disagrees with the
; driver shows no row, never a choice that would store something else.
_LMDB_NumberRowManifest() {
	Key := "number_row_policy_rows"
	Declared := _MR_GetManifestRoot()[Key]
	AssertEqual(2, _LAY_NumberRowRows().Length, "control: the order and the edge keys")
	Rows() => _LAY_NumberRowRows().Length
	_LMDB_WithManifest(Key, () => AssertEqual(0, Rows(), "no declaration"))
	_LMDB_WithManifest(Key, () => AssertEqual(0, Rows(), "only the order declared"), [Declared[1]])
	Choices := Declared[1]["choices"]
	Swapped := Declared[1].Clone(), Swapped["choices"] := [Choices[2], Choices[1], Choices[3]]
	_LMDB_WithManifest(Key, () => AssertEqual(0, Rows(), "the choices in another order"), [Swapped, Declared[2]])
}
Test("layout menu defaults: a number-row declaration the driver does not know shows no row",
	() => _LMCB_Run(_LMDB_NumberRowManifest))

_LMDB_SymbolsUnavailable() {
	_LMDB_Watching(Map("NumberRowSymbolsCapable", (*) => false, "NumberRowAvailability", (*) => Map("digits", "", "symbols", "")), Body)
	Body(Log) {
		Items := _LAY_NumberRowRows()[1]["items"]
		AssertTrue(Items[3].Get("disabled", false), "« symbols first » is grayed")
		AssertEqual("platform_reason.number_row_source_unavailable", Items[3]["disabled_reason_key"])
		AssertFalse(Items[2].Get("disabled", false), "« digits first » stays offered")
	}
}
Test("layout menu defaults: symbols first says why the layout in force cannot do it", () => _LMCB_Run(_LMDB_SymbolsUnavailable))





; ============================
; ============================
; ======= 5/ Game keys =======
; ============================
; ============================

_LMDB_GameFeatures(App, Listed := true) {
	Tree := ManifestBuildFeaturesMap()
	if Listed
		Tree["layout"]["game_keys_apps"] := GameKeys_AppsWith(GameKeys_Resolve(Tree), "windows", App, GameKeys_Choices()[2])
	return Tree
}
_LMDB_GameRows(Tree, Vision := 0) => _LAY_GameKeysRows(Tree, (*) => true, "game.exe", GameKeysName.Mode.SYSTEM, "", 0, true, Vision)

_LMDB_GameManifest() {
	Tree := _LMDB_GameFeatures("game.exe")
	Vision := Map("hwnd", 0, "refused", "region_too_large", "capture", (*) => 0, "remove", (*) => 0)
	AssertEqual(1, _LMDB_GameRows(Tree, Vision).Length, "control: every row is declared")
	for Key in ["game_chat_no_qwerty_frame", "game_chat_app_keys_controls", "game_chat_vision_refused_frame",
		"game_chat_vision_capture_controls"]
		_LMDB_GameManifestLacks(Key, _LMDB_GameRows.Bind(Tree, Vision))
}
_LMDB_GameManifestLacks(Key, Rows) => _LMDB_WithManifest(Key, () => AssertEqual("The menu manifest refused " . Key . ".",
	_EKT_Thrown(Rows).Message))
Test("layout menu defaults: a manifest without a game keys row is refused by name", _LMDB_GameManifest)

; The chat box of a listed game, detected by the live loop.
_LMDB_GameVision() {
	Tree := _LMDB_GameFeatures("game.exe")
	_LMDB_Watching(Map("GameChatMode_LastGame", (*) => Map("app", "game.exe", "hwnd", 4242), "GameChatVisionLoop_Refused", (*) => "",
		"GameChatVisionLoop_BeginCapture", (*) => true, "GameChatVisionLoop_Remove", (*) => true), Body)
	Body(Log) {
		Click(Detected) {
			for Row in _LAY_GameChatVisionRows(Tree, "game.exe", (*) => true)
				if Row.Has("action") && !Row.Get("disabled", false)
					Row["action"].Call()
			return _LMDB_Take(Log)
		}
		AssertContains(Click(false), "GameChatVisionLoop_BeginCapture:game.exe,4242,",
			"a game without a reference offers to capture its own window")
		Tree["layout"]["game_chat_vision"] := Map("game.exe", _GCVB_Ref())
		AssertContains(Click(true), "GameChatVisionLoop_Remove:game.exe,", "one with a reference offers to forget it")
		_LMDB_WithManifest("game_chat_vision_remove_controls", () => AssertEqual(
			"The menu manifest refused game_chat_vision_remove_controls.", _EKT_Thrown(() => Click(true)).Message))
	}
}
Test("layout menu defaults: a game's chat box is captured or forgotten through the live detection", _LMDB_GameVision)

_LMDB_GameChatPrompt() {
	Written := []
	_LMDB_Watching(Map("Ui_InputBox", (*) => { Result: "OK", Value: "" }), (Log) => (
		AssertTrue(_LAY_GameChatEditKeys(GameChat_Resolve(_LMDB_GameFeatures("game.exe")), "game.exe",
			(Path, Value) => (Written.Push(Path), true))),
		AssertContains(_LMDB_Take(Log), "," . t("menu.layout.game_chat_keys") . ",w420 h170,", "the keys are asked in the driver's own box")))
	AssertEqual(1, Written.Length, "an empty answer gives the game the default keys again")
}
Test("layout menu defaults: a game's chat keys are asked in a dialog", _LMDB_GameChatPrompt)

_LMDB_GameWriteRefused() {
	_LMDB_Watching(Map("WriteFeatureV2", (*) => false, "RebuildTrayMenu", (*) => true), (Log) => (
		AssertFalse(_LAY_GameKeysWrite("layout.game_keys", "layout"), "a refused write is not reported as done"),
		AssertFalse(InStr(_LMDB_Take(Log), "RebuildTrayMenu"), "and the menu keeps showing what is stored")))
}
Test("layout menu defaults: a game keys choice that is not stored does not redraw the menu", _LMDB_GameWriteRefused)
