; tests/unit/keyboard/engine/tap_hold/test_menu_taphold_rows.ahk

; ==============================================================================
; MODULE: What the tap-hold menu shows (Windows)
; DESCRIPTION:
; The captions of the submenu state what is in force: the global delay, what each
; key taps and holds, whether its delay is its own, and what each tap-dance slot
; does. Every list is asked through the provider the renderer calls.
; ==============================================================================

#Requires AutoHotkey v2.0





; ==========================
; ==========================
; ======= 1/ Helpers =======
; ==========================
; ==========================

; Runs Body(Seams, Lines, TargetPath) on a private tap_hold.toml path and a fresh
; live map. Seams replaces a driver function for the time of the run, Lines
; receives the log.
_THME_In(Body) {
	return _THHS_WithNativeFixture((TargetPath) =>
		_TXM_WithSeams((Seams, Lines) => _THME_InBody(Body, Seams, Lines, TargetPath)))
}
_THME_InBody(Body, Seams, Lines, TargetPath) {
	global _THME_Unsaved := []
	Seams.Stub(LoggerDebug, _TXM_LogTo.Bind(Lines, "DEBUG"))
	Seams.Stub(ConfigReportPersistenceFailure, (Change, *) => (_THME_Unsaved.Push(Change), false))
	Body.Call(Seams, Lines, TargetPath)
}

; Replaces Target by a recorder: each call is noted « Name(arg, arg) » in Calls
; with a mark when the caller still holds Critical, then answers Answer.
; @param Answer {Any} The answer, an Error to throw, or a function to call.
_THME_Record(Seams, Target, Calls, Name, Answer := 1) {
	Seams.Stub(Target, _THME_Noted.Bind(Calls, Name, Answer))
}
_THME_Noted(Calls, Name, Answer, Args*) {
	Calls.Push(_THME_Spelled(Name, Args) . (A_IsCritical ? " while critical" : ""))
	if (Answer is Error)
		throw Answer
	return HasMethod(Answer, "Call") ? Answer.Call(Args*) : Answer
}
_THME_Spelled(Name, Args) {
	Text := ""
	for Index, Arg in Args
		Text .= (Index > 1 ? ", " : "") . (IsObject(Arg) ? Type(Arg) : String(Arg))
	return Name . "(" . Text . ")"
}
_THME_Joined(Calls) {
	Text := ""
	for Call in Calls
		Text .= (Text == "" ? "" : "; ") . Call
	return Text
}

; What Body answers when a hotkey thread that holds Critical runs it. Fails when
; the caller does not get its own state back.
_THME_Held(Body) {
	Previous := Critical("On")
	try {
		Result := Body.Call()
		Assert(A_IsCritical != 0, "the caller keeps its Critical state")
	} finally Critical(Previous)
	return Result
}

; The text of a locale key, which must have one.
_THME_Text(Key) {
	Text := t(Key)
	Assert(Text != "" && Text != Key, Key . " has a text")
	return Text
}

; The row of a key in the menu.
_THME_KeyRow(KeyId, Hand := "left") {
	for Row in _TH_KeyRows(Hand)
		if (InStr(Row["label"], KeyNameLabel(KeyId) . "  :  ", true) == 1)
			return Row
	throw Error("no row for " . KeyId)
}

; The rows of Items that show Part.
_THME_Showing(Items, Part) {
	Found := []
	for Item in Items
		if (Item is Map) && InStr(Item.Get("label", ""), Part, true)
			Found.Push(Item)
	return Found
}





; ==============================
; ==============================
; ======= 2/ The submenu =======
; ==============================
; ==============================

_THME_SubmenuBody(Seams, Lines, TargetPath) {
	global CategoryEnabled
	Seen := []
	Seams.Stub(MenuRenderer_Build, (Args*) => (Seen.Push(Args), "built"))
	AssertEqual("built", _BuildTapHoldsSubmenu())
	Args := Seen[1]
	AssertEqual("tap_holds_menu, TapHolds, , ", _THME_Joined([Args[1] . ", " . Args[2] . ", " . Args[3] . ", " . Args[4]]))
	Lists := Args[5]
	AssertEqual(5, Lists.Count)
	AssertContains(Lists["tap_hold_global_delay"].Call()[1]["label"], " ms")
	AssertContains(Lists["tap_hold_one_shot_delay"].Call()[1]["label"],
		StrSplit(_THME_Text("menu.tapholds.sticky_title"), "%s")[1])
	AssertContains(Lists["tap_hold_lone_tap"].Call()[1]["label"],
		StrSplit(_THME_Text("menu.tapholds.lone_tap_title"), "%s")[1])
	for Hand in ["left", "right"] {
		Keys := TapHoldKeyDefsOfHand(Hand)
		Rows := Lists["tap_hold_keys_" . Hand].Call()
		Assert(Keys.Length > 1, Hand . " has keys")
		AssertEqual(Keys.Length, Rows.Length, "one row for each key of the " . Hand . " hand")
		for Index, Key in Keys
			AssertContains(Rows[Index]["label"], t(Key["i18n"]) . "  :  ")
	}
	Saved := CategoryEnabled.Clone()
	try {
		for On in [true, false] {
			CategoryEnabled["TapHolds"] := On
			AssertEqual(On ? 1 : 0, Args[7]["tapholds_enabled"].Call() ? 1 : 0, "the tick follows the switch")
		}
	} finally CategoryEnabled := Saved
	Target := Menu()
	_BuildTapHoldsSubmenu(Target)
	AssertTrue(Seen[2][8] == Target, "an existing menu is filled in place")
}
Test("tap-hold menu: the submenu lists the delays and the keys of each hand", () => _THME_In(_THME_SubmenuBody))

_THME_ScopeCommandsBody(Seams, Lines, TargetPath) {
	global _ConfigDir
	Calls := []
	Folder := ""
	Apply(Scope, Options) {
		Calls.Push(Scope . " in " . Options["layers_config_dir"])
		return 1
	}
	Seams.Stub(TapHoldScopeApply, Apply)
	Seams.Stub(MenuRenderer_CategoryGateCommand, (Category) => "gate of " . Category)
	Seams.Stub(HomeRowWindow_Open, () => "home row")
	Commands := _TH_ScopeCommands()
	Commands[MenuCommand.SCOPE_RESTORE].Call("name", 1, "menu")
	Commands[MenuCommand.SCOPE_CLEAR].Call("name", 1, "menu")
	AssertEqual("recommended in " . _ConfigDir . "; clear in " . _ConfigDir, _THME_Joined(Calls))
	AssertEqual("gate of TapHolds", Commands[MenuCommand.TAPHOLDS_TOGGLE])
	AssertEqual("home row", Commands[MenuCommand.HOME_ROW_OPEN].Call("name", 1, "menu"))
	AssertTrue(Commands[MenuCommand.EDIT_NAV_LAYER] == LayoutEditorWindow_OpenOnNav)
}
Test("tap-hold menu: the first rows restore, clear and switch the tap-holds", () => _THME_In(_THME_ScopeCommandsBody))





; ==================================
; ==================================
; ======= 3/ Taps and delays =======
; ==================================
; ==================================

_THME_GlobalDelayBody(Seams, Lines, TargetPath) {
	global TapHold
	TapHold["time_activation_seconds"] := 0.9
	Calls := []
	_THME_Record(Seams, _TH_PromptGlobalDelay, Calls, "ask")
	Row := _TH_GlobalDelayRows()[1]
	AssertEqual(StrReplace(_THME_Text("menu.tapholds.tap_hold_title"), "%s", "900 ms"), Row["label"])
	AssertContains(Row["label"], "900 ms")
	Row["action"].Call("name", 1, "menu")
	AssertEqual("ask(0, 0, 0)", _THME_Joined(Calls), "the click asks for a new one")
}
Test("tap-hold menu: the global delay row shows the delay in force", () => _THME_In(_THME_GlobalDelayBody))

_THME_KeyCaptionsBody(Seams, Lines, TargetPath) {
	global TapHold
	NoTap := _THME_Text("tap_hold.tap.none"), NoHold := _THME_Text("tap_hold.hold.none")
	Copy := GestureActionDisplayLabel("copy"), Ctrl := KeyNameLabel("ctrl")
	Head := KeyNameLabel("caps_lock") . "  :  "
	for Row in [
		[Map("tap_action", "copy", "hold_modifier", "ctrl"), Copy . "  /  " . Ctrl, 1],
		[Map("tap_action", "copy"), Copy . "  /  " . NoHold, 1],
		[Map("hold_modifier", "ctrl"), NoTap . "  /  " . Ctrl, 1],
		[Map(), "—", 0],
	] {
		TapHold := Map("keys", Map("caps_lock", Row[1]))
		Shown := _THME_KeyRow("caps_lock")
		AssertEqual(Head . Row[2], Shown["label"])
		AssertEqual(Row[3], Shown["checked"] ? 1 : 0, "a key that does something is ticked: " . Row[2])
	}
}
Test("tap-hold menu: a key's row shows its tap and its hold", () => _THME_In(_THME_KeyCaptionsBody))

_THME_KeyDelaysBody(Seams, Lines, TargetPath) {
	global TapHold
	Inherited := StrReplace(_THME_Text("menu.tapholds.key_tap_delay_inherited"), "%s", "900 ms")
	TapHold := Map("time_activation_seconds", 0.9, "keys", Map("caps_lock", Map("tap_action", "copy"),
		"tab", Map("tap_action", "copy", "time_activation_seconds", 0.8)))
	Following := _THME_KeyRow("caps_lock")["items"], Own := _THME_KeyRow("tab")["items"]
	; Found by its own words: « use the global delay » names the same delay below it.
	Caption := StrSplit(_THME_Text("menu.tapholds.key_tap_delay"), ["{1}", "%s"])[1]
	Shown := _THME_Showing(Following, Caption)[1]["label"]
	AssertContains(Shown, Inherited, "a key without a delay follows the global one")
	Shown := _THME_Showing(Own, Caption)[1]["label"]
	AssertContains(Shown, "800 ms", "a key with a delay shows it")
	AssertFalse(InStr(Shown, Inherited), "and does not claim to follow the global one")
	for Pair in [[Following, 1], [Own, 0]] {
		UseGlobal := _THME_Showing(Pair[1], "900 ms")[-1]
		AssertEqual(Pair[2], UseGlobal.Get("checked", false) ? 1 : 0, "« use the global delay » is ticked while it is so")
	}
}
Test("tap-hold menu: a key's delay is told as its own or the global one", () => _THME_In(_THME_KeyDelaysBody))

_THME_CopilotTailBody(Seams, Lines, TargetPath) {
	Seams.Stub(MenuRenderer_TemplateRows, (Section, *) => Section == "tap_hold_copilot_key_tail" ? 0 : [])
	AssertEqual("The Copilot key's tail rows are not declared.", _THMG_Refusal(_TH_KeyRows.Bind("right")))
}
Test("tap-hold menu: the Copilot key's note must be declared", () => _THME_In(_THME_CopilotTailBody))





; ======================================
; ======================================
; ======= 4/ The tap-dance slots =======
; ======================================
; ======================================

_THME_DanceCaptionsBody(Seams, Lines, TargetPath) {
	global TapHold
	Copy := GestureActionDisplayLabel("copy")
	TapHold := Map("keys", Map("tab", Map("tap_action_2", " copy ", "tap_action_3", 3, "tap_action_4", "  ",
		"hold_after_taps_1", "ctrl")))
	for Row in [["tab", "tap_action_2", Copy], ["tab", "tap_action_3", "—"], ["tab", "tap_action_4", "—"],
			["tab", "tap_action_5", "—"], ["tab", "hold_after_taps_1", "ctrl"], ["caps_lock", "tap_action_2", "—"]]
		AssertEqual(Row[3], _TH_DanceSlotLabel(Row[1], Row[2]), Row[1] . "." . Row[2])
	Asked := []
	Seams.Stub(GestureActionDisplayLabel, (Action, Binding) => (Asked.Push(Action . " of " . Binding), "label"))
	AssertEqual("label", _TH_DanceSlotLabel("tab", "tap_action_2"))
	AssertEqual("copy of " . GestureBindingId("tap_hold", "tab"), _THME_Joined(Asked), "the key's own parameter is shown")
	TapHold := 0
	AssertEqual("—", _TH_DanceSlotLabel("tab", "tap_action_2"), "nothing is configured yet")
	TapHold := unset
	AssertEqual("—", _TH_DanceSlotLabel("tab", "tap_action_2"), "nothing is loaded yet")
	TapHold := Map("keys", Map())
}
Test("tap-hold menu: a dance slot shows its action, or that it is empty", () => _THME_In(_THME_DanceCaptionsBody))

_THME_DanceRowsBody(Seams, Lines, TargetPath) {
	global TapHold
	TapHold := Map("keys", Map())
	Shown := []
	Row(Section, Command, Commands, Captions) {
		Shown.Push(Section . " " . Command . " " . Captions["tap_hold_dance_taps"].Call())
		return Map("action", Commands[Command])
	}
	Opened := []
	Seams.Stub(ShowActionPicker, (Title, Args*) => (Opened.Push(Title), 1))
	Seams.Stub(MenuRenderer_CommandRow, Row)
	Rows := _TH_DanceSlotRows("tab", "Tab key")
	Expected := []
	Loop TapDanceMaxCount() - 1
		Expected.Push("tap_hold_dance_slot_rows tap_hold_dance_tap " . (A_Index + 1))
	Loop TapDanceMaxCount() - 1
		Expected.Push("tap_hold_dance_slot_rows tap_hold_dance_hold " . A_Index)
	AssertEqual(_THME_Joined(Expected), _THME_Joined(Shown), "taps from two, holds after one")
	AssertEqual(Expected.Length, Rows.Length)
	Rows[1]["action"].Call("name", 1, "menu")
	AssertEqual(t("tap_hold.picker.title_prefix") . "Tab key", Opened[1], "a click opens the picker of the key")
	Seams.Stub(MenuRenderer_CommandRow, (*) => 0)
	AssertEqual("The tap-dance slot rows are not declared.", _THMG_Refusal(_TH_DanceSlotRows.Bind("tab", "Tab key")))
}
Test("tap-hold menu: a dance row for each number of taps", () => _THME_In(_THME_DanceRowsBody))
