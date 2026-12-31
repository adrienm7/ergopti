; tests/unit/shortcuts/engine/test_gesture_ui_catalog_outcomes.ahk

; ==============================================================================
; MODULE: Gesture Windows and Action Picker (Windows)
; DESCRIPTION:
; How a window action opens, raises and closes its window, what the picker
; lists and grays out, the modifier chords read from the shared catalog, and
; the state the gestures start from. No window is created or touched.
; ==============================================================================

#Requires AutoHotkey v2.0

; The window tracker as the driver loads it, before any gesture runs.
global _A4TrackerAtLoad := [_GestureWinOrder.Length, _GestureCycling, _GestureWinHook,
	_GestureSelfActivated.Count, _GestureMirrorPriorTopology]

_A4UiLoadState() {
	global GESTURE_SELF_ACTIVATE_TTL_MS, GESTURE_WIN_ORDER_MAX, GestureAssignments, GESTURE_FACTORY_DEFAULTS
	AssertEqual(0, _A4TrackerAtLoad[1], "no window is remembered")
	AssertTrue(_A4TrackerAtLoad[2] == false, "no cycle is running")
	AssertEqual(0, _A4TrackerAtLoad[3], "no hook is installed")
	AssertEqual(0, _A4TrackerAtLoad[4])
	AssertEqual(0, _A4TrackerAtLoad[5], "no topology is remembered")
	AssertEqual(500, GESTURE_SELF_ACTIVATE_TTL_MS)
	AssertEqual(64, GESTURE_WIN_ORDER_MAX)
	AssertEqual(GestureRecommendedActions().Count, GESTURE_FACTORY_DEFAULTS.Count)
	for Slot in GestureSlotIds()
		AssertTrue(GestureAssignments.Has(Slot), Slot . " starts assigned")
}
Test("gesture catalog: the gestures start neutral (gesture-catalog)", _A4UiLoadState)

_A4UiCase(Body) {
	try Body.Call(_A4Logs())
	finally _A4Unstub()
}

_A4UiToggle(Records) {
	Trace := [], World := {Hwnd: 0, Exists: true, Focused: 0, Activated: true}
	Get := () => World.Hwnd
	_A4Stub(WMExists, (Title) => (Trace.Push("exists " . Title), World.Exists))
	_A4Stub(WinGetID, (Title) => Title == "A" ? World.Focused : 0)
	_A4Stub(WMActivate, (Title) => (Trace.Push("activate " . Title), World.Activated))
	Open := () => Trace.Push("open")
	Close := () => Trace.Push("close")
	AssertTrue(GestureGenericToggleUI(Get, Open, Close) == true)
	AssertEqual("open", Trace[1], "no window: it is opened")
	World.Hwnd := 7, World.Exists := false, Trace.Length := 0
	AssertTrue(GestureGenericToggleUI(Get, Open, Close))
	AssertEqual("exists ahk_id 7", Trace[1])
	AssertEqual("open", Trace[2], "a window that is gone is opened again")
	World.Exists := true, World.Focused := 7, Trace.Length := 0
	AssertTrue(GestureGenericToggleUI(Get, Open, Close) == true)
	AssertEqual("close", Trace[2], "the focused window closes")
	AssertEqual(2, Trace.Length)
	World.Focused := 8, Trace.Length := 0
	AssertTrue(GestureGenericToggleUI(Get, Open, Close) == true)
	AssertEqual("activate ahk_id 7", Trace[2], "a window behind is raised")
	AssertEqual(2, Trace.Length)
	World.Activated := false, Trace.Length := 0
	AssertTrue(GestureGenericToggleUI(Get, Open, Close) == false, "a live window that refuses is not doubled")
	AssertEqual(3, Trace.Length)
	AssertContains(_A4LogText(Records), "error gestures GestureGenericToggleUI dispatch failed: Existing UI window")
	Closing := [true, false]
	_A4Stub(WMExists, (*) => Closing.RemoveAt(1))
	Trace.Length := 0
	AssertTrue(GestureGenericToggleUI(Get, Open, Close) == true)
	AssertEqual("open", Trace[Trace.Length], "one that closed meanwhile is opened again")
}
Test("gesture catalog: a window action opens, raises or closes (gesture-catalog)",
	_A4UiCase.Bind(_A4UiToggle))

_A4UiPages(Records) {
	global _HsEdWeb_Gui, _PathsEdWeb_Gui, _HCWWeb_Gui, _LayMgrWeb_Gui, _LLM_MBW_Gui, _CLW_Gui, _HC_Gui
	Held := KLWV.windows, Instances := WebViewHost._Instances
	; A window never opened may have no value yet: it is given back as it was.
	Saved := Map(), Absent := []
	for Name in ["_HsEdWeb_Gui", "_PathsEdWeb_Gui", "_HCWWeb_Gui", "_LayMgrWeb_Gui", "_LLM_MBW_Gui",
		"_CLW_Gui", "_HC_Gui"] {
		if IsSet(%Name%)
			Saved[Name] := %Name%
		else
			Absent.Push(Name)
	}
	try _A4UiPageTable(Records)
	finally {
		for Name, Value in Saved
			%Name% := Value
		for Name in Absent
			%Name% := unset
		KLWV.windows := Held, WebViewHost._Instances := Instances
	}
}

_A4UiPageTable(Records) {
	global _HsEdWeb_Gui, _PathsEdWeb_Gui, _HCWWeb_Gui, _LayMgrWeb_Gui, _LLM_MBW_Gui, _CLW_Gui, _HC_Gui
	KLWV.windows := Map(), WebViewHost._Instances := Map()
	_HsEdWeb_Gui := 0, _PathsEdWeb_Gui := 0, _HCWWeb_Gui := 0, _LayMgrWeb_Gui := 0
	_LLM_MBW_Gui := 0, _CLW_Gui := 0, _HC_Gui := 0
	Pages := ["metrics_typing", "metrics_apps", "hotstrings_editor", "paths_editor", "hotstrings_settings",
		MenuCommand.LAYOUT_MANAGER, "studio_nav", MenuCommand.TYPING_TRAINER, MenuCommand.KEYBOARD_MAP,
		"model_browser", "changelog", MenuCommand.HEALTHCHECK]
	for Page in Pages
		AssertEqual(0, _GestureToggleUIPage(Page).Hwnd.Call(), Page . " is closed")
	KLWV.windows := Map("typing", Map("gui", {Hwnd: 11}), "apps", Map("gui", {Hwnd: 12}))
	_HsEdWeb_Gui := {Hwnd: 13}, _PathsEdWeb_Gui := {Hwnd: 14}, _HCWWeb_Gui := {Hwnd: 15}
	_LayMgrWeb_Gui := {Hwnd: 16}, _LLM_MBW_Gui := {Hwnd: 20}, _CLW_Gui := {Hwnd: 21}, _HC_Gui := {Hwnd: 22}
	WebViewHost._Instances := Map("layout_editor_window", {Gui: {Hwnd: 17}},
		TYPING_TRAINER_APP_ID, {Gui: {Hwnd: 18}}, KEYBOARD_MAP_APP_ID, {Gui: {Hwnd: 19}})
	for Index, Page in Pages
		AssertEqual(10 + Index, _GestureToggleUIPage(Page).Hwnd.Call(), Page . " names its own window")
	Trace := []
	_A4Stub(KLWV_Close, (Name) => Trace.Push("close " . Name))
	_GestureToggleUIPage("metrics_typing").Close.Call()
	_GestureToggleUIPage("metrics_apps").Close.Call()
	AssertEqual("close typing", Trace[Trace.Length - 1])
	AssertEqual("close apps", Trace[Trace.Length])
	KLWV.windows := Map()
	Count := Trace.Length
	AssertEqual(0, _GestureToggleUIPage("metrics_typing").Close.Call())
	AssertEqual(0, _GestureToggleUIPage("metrics_apps").Close.Call())
	AssertEqual(Count, Trace.Length, "a closed page is not closed")
	AssertEqual("", _GestureToggleUIPage("unknown"))
	_LLM_MBW_Gui := unset, _CLW_Gui := unset, _HC_Gui := unset
	for Page in ["model_browser", "changelog", MenuCommand.HEALTHCHECK]
		AssertEqual(0, _GestureToggleUIPage(Page).Hwnd.Call(), Page . " was never opened")
}

_A4UiOpened(Trace, Page, *) {
	Trace.Push(Page)
}
Test("gesture catalog: each page has its own window and opener (gesture-catalog)", _A4UiCase.Bind(_A4UiPages))

; Each opener is looked up in its own case: some of these windows are defined
; only where a full suite load provides them.
_A4UiOpens(Page, Opener, Records) {
	Trace := []
	_A4Stub(Opener.Call(), _A4UiOpened.Bind(Trace, Page))
	_GestureToggleUIPage(Page).Open.Call()
	AssertEqual(Page, Trace[1], "its own window is opened")
}
for _A4Page, _A4Opener in Map("metrics_typing", () => KLUI_ToggleTyping, "metrics_apps", () => KLUI_ToggleApps,
	"hotstrings_editor", () => OpenPersonalEditor, "paths_editor", () => FilePathsEditor,
	"hotstrings_settings", () => OpenHotstringsConfigWindow, MenuCommand.LAYOUT_MANAGER, () => LayoutManager_Open,
	"studio_nav", () => LayoutEditorWindow_OpenOnNav, MenuCommand.TYPING_TRAINER, () => TypingTrainer_Open,
	MenuCommand.KEYBOARD_MAP, () => KeyboardMap_Open, "model_browser", () => LLM_ModelBrowser_Show,
	"changelog", () => Updater_ShowChangelog, MenuCommand.HEALTHCHECK, () => ShowHealthCheck)
	Test("gesture catalog: the " . _A4Page . " action opens its window (gesture-catalog)",
		_A4UiCase.Bind(_A4UiOpens.Bind(_A4Page, _A4Opener)))

_A4UiDispatch(Records) {
	Given := [], Requested := []
	_A4Stub(_GestureToggleUIPage, (Which) => Which == "own" ? {Hwnd: () => 3, Open: () => "o", Close: () => "c"}
		: (Which == "plain" ? {Hwnd: () => 5, Open: () => "o"} : ""))
	_A4Stub(GestureGenericToggleUI, (Get, Open, Close) => (Given.Push([Get, Open, Close]), "toggled"))
	_A4Stub(WMRequestClose, (Hwnd) => Requested.Push(Hwnd))
	AssertEqual("toggled", GestureToggleOrFocusUI("own"))
	AssertEqual("c", Given[1][3].Call())
	AssertEqual(3, Given[1][1].Call())
	AssertEqual("o", Given[1][2].Call())
	GestureToggleOrFocusUI("plain")
	Given[2][3].Call()
	AssertEqual(5, Requested[1], "a page with no closer is asked to close")
	AssertTrue(GestureToggleOrFocusUI("nothing") == false)
	AssertEqual(2, Given.Length)
	AssertContains(_A4LogText(Records), "error gestures GestureToggleOrFocusUI: unknown window 'nothing'.")
}
Test("gesture catalog: an unknown window is refused (gesture-catalog)", _A4UiCase.Bind(_A4UiDispatch))

class _A4DeadGui {
	Hwnd {
		get {
			throw Error("destroyed")
		}
	}
}

_A4UiHwnd() {
	AssertEqual(4, _GestureGuiHwnd({Hwnd: 4}))
	for Gone in [0, "", _A4DeadGui()]
		AssertEqual(0, _GestureGuiHwnd(Gone), "a closed window has no handle")
}
Test("gesture catalog: a closed or destroyed window has no handle (gesture-catalog)", _A4UiHwnd)

; Opening asks whether the named file exists, whatever its name.
_A4UiRelativeFile(Ran) {
	Folder := A_Temp . "\ergopti_a4_open_" . A_ScriptHwnd . "_" . A_TickCount
	Previous := A_WorkingDir
	DirCreate(Folder)
	try {
		FileAppend("x", Folder . "\mutated", "UTF-8")
		SetWorkingDir(Folder)
		GestureOpenIfExists("mutated")
		AssertEqual(ShellRunner_SystemProgramCommand("notepad.exe", '"mutated"'), Ran.Pop())
	} finally {
		SetWorkingDir(Previous)
		DirDelete(Folder, true)
	}
}

_A4UiFiles(Records) {
	global ScriptInformation
	Ran := [], Reports := [], Ensured := [true], Failing := [false], Asked := []
	_A4Stub(Run, (Target) => Failing[1] ? _A4Raise("no editor") : Ran.Push(Target))
	GestureOpenIfExists("")
	GestureOpenIfExists(A_Temp . "\a4_missing_file")
	AssertEqual(0, Ran.Length)
	GestureOpenIfExists(A_ScriptFullPath)
	AssertEqual(ShellRunner_SystemProgramCommand("notepad.exe", '"' . A_ScriptFullPath . '"'), Ran[1])
	_A4UiRelativeFile(Ran)
	Saved := ScriptInformation
	ScriptInformation := Saved.Clone()
	ScriptInformation["PersonalAhkPath"] := "C:\a4\personal.ahk"
	try {
		_A4Stub(EnsurePersonalShortcutsFile, (Path, Reload) => (Asked.Push([Path, Reload]), Ensured[1]))
		_A4Stub(ConfigReportPersistenceFailure, (What) => Reports.Push(What))
		AssertTrue(GestureEditPersonalShortcuts() == true)
		AssertEqual("C:\a4\personal.ahk", Asked[1][1])
		AssertTrue(Asked[1][2] == false, "opening the file never restarts the driver")
		AssertEqual(ShellRunner_SystemProgramCommand("notepad.exe", '"C:\a4\personal.ahk"'), Ran[2])
		Failing[1] := true
		AssertTrue(GestureEditPersonalShortcuts() == false)
		AssertContains(_A4LogText(Records),
			"error Gestures Could not open personal shortcuts at 'C:\a4\personal.ahk': no editor.")
		Ensured[1] := false, Failing[1] := false
		AssertTrue(GestureEditPersonalShortcuts() == false)
		AssertEqual("the personal shortcuts bootstrap", Reports[1])
		AssertEqual(2, Ran.Length, "a file that could not be created is not opened")
	} finally ScriptInformation := Saved
}
Test("gesture catalog: a user file opens only when it is there (gesture-catalog)", _A4UiCase.Bind(_A4UiFiles))

_A4UiSave(Records) {
	Front := Map("class", "Notepad", "exe", "notepad.exe"), Trace := [], Failing := [false]
	_A4Stub(WinGetClass, (Title) => Failing[1] ? _A4Raise("no window") : (Title == "A" ? Front["class"] : ""))
	_A4Stub(WinGetProcessName, (Title) => Title == "A" ? Front["exe"] : "")
	_A4Stub(TextPressKey, (Key, Mods) => Trace.Push("press " . Key . " " . Mods[1]))
	_A4Stub(Sleep, (Delay) => Trace.Push("sleep " . Delay))
	_A4Stub(ReloadPreservingSuspend, (*) => Trace.Push("reload"))
	AssertTrue(_GestureIsTerminalForeground() == false)
	GestureSaveAndReload()
	AssertEqual("press s Ctrl", Trace[1])
	AssertEqual("sleep " . TimingsGet("gestures", "action_settle_ms"), Trace[2])
	AssertEqual("reload", Trace[3])
	for Class in ["ConsoleWindowClass", "CASCADIA_HOSTING_WINDOW_CLASS", "PseudoConsoleWindow"] {
		Front["class"] := Class, Trace.Length := 0
		AssertTrue(_GestureIsTerminalForeground() == true, Class)
		GestureSaveAndReload()
		AssertEqual(1, Trace.Length, "no Ctrl+S in " . Class)
	}
	Front["class"] := "x"
	for Exe in ["WindowsTerminal.exe", "wt.exe", "pwsh.exe", "powershell.exe", "cmd.exe"] {
		Front["exe"] := Exe
		AssertTrue(_GestureIsTerminalForeground(), Exe)
	}
	Failing[1] := true
	AssertTrue(_GestureIsTerminalForeground() == false, "an unreadable window is no terminal")
}
Test("gesture catalog: save and reload spares a terminal (gesture-catalog)", _A4UiCase.Bind(_A4UiSave))

_A4UiPicker(Records) {
	global GESTURE_ACTION_CATALOGUE, GESTURE_MODIFIER_ACTION_GROUPS
	Saved := [GESTURE_ACTION_CATALOGUE, GESTURE_MODIFIER_ACTION_GROUPS]
	try _A4UiPickerBody(Records)
	finally GESTURE_ACTION_CATALOGUE := Saved[1], GESTURE_MODIFIER_ACTION_GROUPS := Saved[2]
}

_A4UiPickerBody(Records) {
	global GESTURE_ACTION_CATALOGUE, GESTURE_MODIFIER_ACTION_GROUPS
	Heading := {Kind: "heading", Level: 2, Key: "head"}
	GESTURE_ACTION_CATALOGUE := {
		SgItems: [Heading, {Kind: "action", Id: "none"}, {Kind: "action", Id: "plain"},
			{Kind: "action", Id: "needs"}, {Kind: "action", Id: "valued"},
			{Kind: "modifier_chords", Level: 3, GroupKey: "group"}],
		Actions: Map("plain", {LabelKey: "label.plain"}, "needs", {LabelKey: "label.needs", Requires: ["ai:on"]},
			"odd", {LabelKey: "label.odd", Requires: ["moon:full"]})}
	GESTURE_MODIFIER_ACTION_GROUPS := [{Modifiers: ["ctrl"], Actions: ["chord"]}]
	Ai := [false]
	_A4Stub(t, (Key) => Map("head", "## Title", "group", "With {1}", "dialog.action_picker.requires_ai", "needs AI",
		"label.plain", "Plain", "label.needs", "Needs").Get(Key, Key))
	_A4Stub(KeyNameModifiersLabel, (Modifiers) => "Control")
	_A4Stub(LLM_Menu_AiEnabled, (*) => Ai[1])
	_A4Stub(GestureActionParameterSpec, (Id) => Id == "valued" ? "text" : "")
	Ids := GestureActionPickerIds()
	AssertEqual("none,plain,needs,valued,chord", _A4UiJoin(Ids))
	Items := GestureActionPickerItems()
	AssertEqual(6, Items.Length)
	AssertEqual("heading", Items[1].Type)
	AssertEqual(2, Items[1].Level)
	AssertEqual(" Title", Items[1].Text, "the level is not spelled in the text")
	AssertEqual("action", Items[2].Type)
	AssertEqual("plain", Items[2].Id)
	AssertEqual("Plain", Items[2].Label)
	AssertFalse(Items[2].HasOwnProp("Disabled"))
	AssertTrue(Items[3].Disabled == true)
	AssertEqual("needs AI", Items[3].Hint)
	AssertEqual("heading", Items[5].Type)
	AssertEqual(3, Items[5].Level)
	AssertEqual("With Control", Items[5].Text)
	AssertEqual("chord", Items[6].Id)
	Choices := GestureHotstringActionChoices()
	AssertEqual(2, Choices.Length, "headings, grayed and valued actions are left out")
	AssertEqual("plain", Choices[1]["value"])
	AssertEqual("Plain", Choices[1]["label"])
	AssertEqual("chord", Choices[2]["value"])
	Ai[1] := true
	AssertFalse(GestureActionPickerItems()[3].HasOwnProp("Disabled"), "with the AI on it is offered")
	AssertEqual("", _GestureActionRequirementHint("unlisted"))
	AssertEqual("", _GestureActionRequirementHint("plain"))
	_A4UiRefusal(() => _GestureActionRequirementHint("odd"), "Unknown action requirement token 'moon:full'.")
	GESTURE_ACTION_CATALOGUE.SgItems := [{Kind: "strange"}]
	_A4UiRefusal(() => GestureActionPickerIds(), "Unknown action catalogue item kind 'strange'.")
	_A4UiRefusal(() => GestureActionPickerItems(), "Unknown action catalogue item kind 'strange'.")
	GESTURE_ACTION_CATALOGUE.SgItems := [Heading]
	_A4Stub(t, (*) => "#Title")
	AssertEqual("Title", GestureActionPickerItems()[1].Text, "one marker is one character")
}

_A4UiRefusal(Act, Message) {
	Refused := ""
	try Act.Call()
	catch ValueError as Err
		Refused := Err.Message
	AssertEqual(Message, Refused)
}

_A4UiJoin(Values) {
	Text := ""
	for Index, Value in Values
		Text .= (Index > 1 ? "," : "") . Value
	return Text
}
Test("gesture catalog: the picker lists, grays and offers actions (gesture-catalog)",
	_A4UiCase.Bind(_A4UiPicker))

_A4UiLabels(Records) {
	global GESTURE_ACTION_CATALOGUE, GESTURE_MODIFIER_ACTION_PARTS
	_A4Stub(t, (Key) => Map("sg_actions.other", "Other", "sg_actions.sticky_ctrl", "Hold {1}",
		"sg_actions.sticky_hyper", "Hyper {1}", "sg_actions.un_sticky_x", "Un {1}").Get(Key, Key))
	_A4Stub(StickyModifierNames, (Name) => Name)
	_A4Stub(KeyNameModifiersLabel, (Names) => "[" . Names . "]")
	_A4Stub(KeyNameFill, (Key, Value) => Key . "=" . Value)
	_A4Stub(KeyNameChordLabel, (Modifiers, KeyDef) => "chord " . Modifiers[1] . " " . KeyDef["id"])
	AssertEqual("chord ctrl a", _GestureActionLabel("ctrl_a"))
	AssertEqual("Other", _GestureActionLabel("other"))
	AssertEqual("unknown_name", _GestureActionLabel("unknown_name"), "a missing translation shows the id")
	AssertEqual("sg_actions.sticky_ctrl=[sticky_ctrl]", _GestureActionLabel("sticky_ctrl"))
	AssertEqual("Hyper {1}", _GestureActionLabel("sticky_hyper"))
	AssertEqual("Un {1}", _GestureActionLabel("un_sticky_x"), "only a sticky action is filled")
}
Test("gesture catalog: an action is named in the active language (gesture-catalog)",
	_A4UiCase.Bind(_A4UiLabels))

_A4UiJoinParts() {
	AssertEqual("", _GestureJoin([], "_"))
	AssertEqual("a", _GestureJoin(["a"], "_"))
	AssertEqual("a_b_c", _GestureJoin(["a", "b", "c"], "_"))
}
Test("gesture catalog: chord ids are joined in order (gesture-catalog)", _A4UiJoinParts)
