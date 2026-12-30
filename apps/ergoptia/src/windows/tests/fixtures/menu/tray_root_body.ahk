; tests/fixtures/menu/tray_root_body.ahk

; ==============================================================================
; MODULE: Tray Root Child
; DESCRIPTION:
; Runs menu/ui/builder/menu_init.ahk in a process where the renderer, the
; stage, the boot profile and every command are recorded doubles: what each
; top-level row hands to its neighbors, which command and state each row of a
; submenu reaches, and what a refused parent does.
; Writes one line per case to the file named on the command line.
;
; FEATURES & RATIONALE:
; 1. The renderer's double keeps the tables a submenu is built from, so a case
;    calls each provider, command and state by the id the manifest gives it.
; ==============================================================================

#Requires AutoHotkey v2.0
#NoTrayIcon
#SingleInstance Off
#Warn All, Off

#Include ../../../menu/ui/builder/menu_init.ahk





; ==========================
; ==========================
; ======= 1/ Doubles =======
; ==========================
; ==========================

class Child {
	static calls := []
	static answers := Map()
}

; Records a call as "name argument argument" and answers what the case asked for, 1 by default.
Called(Name, Args*) {
	Text := Name
	for Value in Args
		Text .= " " . (IsObject(Value) ? Type(Value) : Value)
	Child.calls.Push(Text)
	Answer := Child.answers.Get(Name, 1)
	return HasMethod(Answer, "Call") ? Answer.Call(Args*) : Answer
}

Expect(Wanted, Got, What) {
	if Wanted !== Got
		throw Error(What . ": expected <" . Wanted . ">, got <" . Got . ">")
}

Calls() {
	Text := ""
	for Call in Child.calls
		Text .= (A_Index > 1 ? " | " : "") . Call
	return Text
}

class Tray {
	static staged := 0
}

global Built := Map(), TopLevel := [], Rows := Map(), Parents := Map()
global Features := Map("gestures", Map("enabled", "gestures state")), MetricsShortcuts := {enabled: true}, _IniCache := Map()
global UPDATER_CHANNEL := "dev", UPDATER_CHECK_INTERVAL := 60, UPDATER_LATEST_RELEASE := 0, LOGGER_MIN_LEVEL := "INFO"
global _ConfigDir := "C:\Config", SubMenus := Map(), _DriverReady := false, _DriverInputInitPending := false

; Doubles that only record their name and arguments.
_HS_InvalidateCaches(Args*) => Called("_HS_InvalidateCaches", Args*)
MenuManifest_InvalidateCache(Args*) => Called("MenuManifest_InvalidateCache", Args*)
TrayMenuStage_Abort(Args*) => Called("TrayMenuStage_Abort", Args*)
TrayMenuStage_Begin(Args*) => Called("TrayMenuStage_Begin", Args*)
_LAY_NumberRowRows(Args*) => Called("_LAY_NumberRowRows", Args*)
_LAY_EmulationChoiceRows(Args*) => Called("_LAY_EmulationChoiceRows", Args*)
_LAY_LayoutFeatureBaseRows(Args*) => Called("_LAY_LayoutFeatureBaseRows", Args*)
_LAY_LayoutFeatureAltGrRows(Args*) => Called("_LAY_LayoutFeatureAltGrRows", Args*)
PauseLayoutSwitch_MenuRows(Args*) => Called("PauseLayoutSwitch_MenuRows", Args*)
_LAY_ActiveLayoutRows(Args*) => Called("_LAY_ActiveLayoutRows", Args*)
_LAY_GameKeysRows(Args*) => Called("_LAY_GameKeysRows", Args*)
ShortcutLayout_Choose(Args*) => Called("ShortcutLayout_Choose", Args*)
ShortcutLayout_Choice(Args*) => Called("ShortcutLayout_Choice", Args*)
LayoutManager_Open(Args*) => Called("LayoutManager_Open", Args*)
LayoutEditorWindow_Open(Args*) => Called("LayoutEditorWindow_Open", Args*)
TypingTrainer_Open(Args*) => Called("TypingTrainer_Open", Args*)
KeyboardMap_Open(Args*) => Called("KeyboardMap_Open", Args*)
ToggleRepeatKeyEnabled(Args*) => Called("ToggleRepeatKeyEnabled", Args*)
ToggleHotstringsMagicKeySpace(Args*) => Called("ToggleHotstringsMagicKeySpace", Args*)
ToggleHotstringsTypedSums(Args*) => Called("ToggleHotstringsTypedSums", Args*)
ToggleHotstringsBackspaceRestore(Args*) => Called("ToggleHotstringsBackspaceRestore", Args*)
SetHotstringsBackspaceRestoreWindowMs(Args*) => Called("SetHotstringsBackspaceRestoreWindowMs", Args*)
PromptHotstringsBackspaceRestoreWindowMs(Args*) => Called("PromptHotstringsBackspaceRestoreWindowMs", Args*)
SetHotstringsIdleResetSeconds(Args*) => Called("SetHotstringsIdleResetSeconds", Args*)
PromptHotstringsIdleResetSeconds(Args*) => Called("PromptHotstringsIdleResetSeconds", Args*)
SetHotstringsCascadeMaxArrows(Args*) => Called("SetHotstringsCascadeMaxArrows", Args*)
SetHotstringsReminderMode(Args*) => Called("SetHotstringsReminderMode", Args*)
ToggleHotstringsClickResetsWord(Args*) => Called("ToggleHotstringsClickResetsWord", Args*)
ToggleHotstringsWordResetFlag(Args*) => Called("ToggleHotstringsWordResetFlag", Args*)
HSE_MagicKeySpaceEnabledCurrent(Args*) => Called("HSE_MagicKeySpaceEnabledCurrent", Args*)
HSE_TypedSumsEnabledCurrent(Args*) => Called("HSE_TypedSumsEnabledCurrent", Args*)
HSE_BackspaceRestoreEnabledCurrent(Args*) => Called("HSE_BackspaceRestoreEnabledCurrent", Args*)
HSE_BackspaceRestoreWindowMsCurrent(Args*) => Called("HSE_BackspaceRestoreWindowMsCurrent", Args*)
HSE_IdleResetSecondsCurrent(Args*) => Called("HSE_IdleResetSecondsCurrent", Args*)
HSE_CascadeMaxArrowsCurrent(Args*) => Called("HSE_CascadeMaxArrowsCurrent", Args*)
HSE_ReminderModeCurrent(Args*) => Called("HSE_ReminderModeCurrent", Args*)
HSE_ClickResetsWordCurrent(Args*) => Called("HSE_ClickResetsWordCurrent", Args*)
HSE_WordResetFlagCurrent(Args*) => Called("HSE_WordResetFlagCurrent", Args*)
_HS_WordExpanderRows(Args*) => Called("_HS_WordExpanderRows", Args*)
_HS_MagicKeyRows(Args*) => Called("_HS_MagicKeyRows", Args*)
_HS_DelaysColorsRows(Args*) => Called("_HS_DelaysColorsRows", Args*)
_HS_PreviewBubbleRows(Args*) => Called("_HS_PreviewBubbleRows", Args*)
_HS_TypedLanguageRows(Args*) => Called("_HS_TypedLanguageRows", Args*)
_HS_DisabledEntryRows(Args*) => Called("_HS_DisabledEntryRows", Args*)
_HS_DisabledAppRows(Args*) => Called("_HS_DisabledAppRows", Args*)
_HS_PersonalOnlyAppRows(Args*) => Called("_HS_PersonalOnlyAppRows", Args*)
DictionaryMenuRows(Args*) => Called("DictionaryMenuRows", Args*)
TypographyMenuRows(Args*) => Called("TypographyMenuRows", Args*)
_HS_CategoryRowsStandard(Args*) => Called("_HS_CategoryRowsStandard", Args*)
_HS_CategoryRowsDynamic(Args*) => Called("_HS_CategoryRowsDynamic", Args*)
_HS_LanguageRows(Args*) => Called("_HS_LanguageRows", Args*)
_HS_PersonalRows(Args*) => Called("_HS_PersonalRows", Args*)
_HS_ExtensionRows(Args*) => Called("_HS_ExtensionRows", Args*)
HotstringPalette_Open(Args*) => Called("HotstringPalette_Open", Args*)
QuietTyping_IsOn(Args*) => Called("QuietTyping_IsOn", Args*)
QuietTyping_Toggle(Args*) => Called("QuietTyping_Toggle", Args*)
LearnedWords_OpenWindow(Args*) => Called("LearnedWords_OpenWindow", Args*)
GifSearch_OpenWindow(Args*) => Called("GifSearch_OpenWindow", Args*)
_HS_ComputeGrandTotal(Args*) => Called("_HS_ComputeGrandTotal", Args*)
_LLM_Menu_LoadAppProfileOverridesFromCache(Args*) => Called("_LLM_Menu_LoadAppProfileOverridesFromCache", Args*)
LLM_Menu_Init(Args*) => Called("LLM_Menu_Init", Args*)
ActivateReload(Args*) => Called("ActivateReload", Args*)
QuitConfirmation_FromTray(Args*) => Called("QuitConfirmation_FromTray", Args*)
ToggleSuspend(Args*) => Called("ToggleSuspend", Args*)
FilePathsEditor(Args*) => Called("FilePathsEditor", Args*)
Onboarding_ShowFromMenu(Args*) => Called("Onboarding_ShowFromMenu", Args*)
ProxyOverride_Command(Args*) => Called("ProxyOverride_Command", Args*)
Updater_OpenNetworkDocument(Args*) => Called("Updater_OpenNetworkDocument", Args*)
QuitConfirmation_IsEnabled(Args*) => Called("QuitConfirmation_IsEnabled", Args*)
QuitConfirmation_SetEnabled(Args*) => Called("QuitConfirmation_SetEnabled", Args*)
ToggleStartAtLogin(Args*) => Called("ToggleStartAtLogin", Args*)
StartAtLoginEnabled(Args*) => Called("StartAtLoginEnabled", Args*)
StartAtLoginCommandAvailable(Args*) => Called("StartAtLoginCommandAvailable", Args*)
Updater_ShowChangelog(Args*) => Called("Updater_ShowChangelog", Args*)
Updater_OpenReleasesPage(Args*) => Called("Updater_OpenReleasesPage", Args*)
ShowUninstallErgopti(Args*) => Called("ShowUninstallErgopti", Args*)
Updater_OpenCurrentRelease(Args*) => Called("Updater_OpenCurrentRelease", Args*)
Updater_OneClickUpdate(Args*) => Called("Updater_OneClickUpdate", Args*)
Updater_SetCheckInterval(Args*) => Called("Updater_SetCheckInterval", Args*)
Updater_SetChannel(Args*) => Called("Updater_SetChannel", Args*)
WindowSpy(Args*) => Called("WindowSpy", Args*)
ActivateListVars(Args*) => Called("ActivateListVars", Args*)
ActivateKeyHistory(Args*) => Called("ActivateKeyHistory", Args*)
OpenLogsFolder(Args*) => Called("OpenLogsFolder", Args*)
OpenTodayLog(Args*) => Called("OpenTodayLog", Args*)
OpenErrorLog(Args*) => Called("OpenErrorLog", Args*)
LogExport_Command(Args*) => Called("LogExport_Command", Args*)
ShowHealthCheck(Args*) => Called("ShowHealthCheck", Args*)
MenuStartupDiagnosticsReady(Args*) => Called("MenuStartupDiagnosticsReady", Args*)
InputProbe_SendComparisonCommand(Args*) => Called("InputProbe_SendComparisonCommand", Args*)
InputProbe_HookOrderCommand(Args*) => Called("InputProbe_HookOrderCommand", Args*)
ComposerCheck_Command(Args*) => Called("ComposerCheck_Command", Args*)
NetworkCheck_Command(Args*) => Called("NetworkCheck_Command", Args*)
FieldReport_Command(Args*) => Called("FieldReport_Command", Args*)
HealthCheck_ReportBug(Args*) => Called("HealthCheck_ReportBug", Args*)
HealthCheck_SuggestFeature(Args*) => Called("HealthCheck_SuggestFeature", Args*)
ErrorDialog_SetEnabled(Args*) => Called("ErrorDialog_SetEnabled", Args*)
ErrorDialog_IsEnabled(Args*) => Called("ErrorDialog_IsEnabled", Args*)
LoggerSetLevel(Args*) => Called("LoggerSetLevel", Args*)
TouchpadRegistryRestore(Args*) => Called("TouchpadRegistryRestore", Args*)
_MI_StageApps(Args*) => Called("_MI_StageApps", Args*)
MenuDispatcher_PruneMenu(Args*) => Called("MenuDispatcher_PruneMenu", Args*)
I18nBuildLanguageMenu(Args*) => Called("I18nBuildLanguageMenu", Args*)
MenuStartupLifecycleDispatch(Args*) => Called("MenuStartupLifecycleDispatch", Args*)
WIThreadInMenuMode() => Child.answers.Get("open", false)
TimerArmOneShotMs(Fn, Delay) => Called("later", Fn.Name, Delay)
TimingsGet(Section, Key) => Section . "." . Key
MenuDeferred_Rearm(Args*) => Called("MenuDeferred_Rearm", Args*)
Ui_MsgBox(Args*) => Called("Ui_MsgBox", Args*)
IsCategoryGated(Args*) => Called("IsCategoryGated", Args*)

LoggerError(Area, Message, Args*) => Called("error", Area, Format(Message, Args*))
LoggerDetailedToggleTarget(Level) => "not " . Level
LoggerIsDetailed(Level) => Called("detailed", Level)
ErrorNet_Describe(Err) => "described " . Err.Message
BootProfile_Mark(Text) => Called("mark", Text)
BootProfile_StageBegin(Text) => Called("begin", Text)
BootProfile_StageEnd(Text) => Called("end", Text)
BootProfile_StageAbort(Text, Why) => Called("abort", Text, Why)
MenuStartupSafeCommand(Action) => (Called("safe"), Action)
MenuStartupReloadCommand(Action) => (Called("reload-safe"), Action)
MenuStartupUiCommand(Action, ReadyFn) => Action
MenuFeatureRowChecked(Path) => Path == "on"
PersonalShortcutScopePaths() => ["on", "off", "on"]
MenuRowWithLabel(Path, Label, Category) => InStr(Path, "gone") ? "" : Map("label", Path . "|" . Label . "|" . Category)
MenuRenderer_StatusRows(Parts*) => (Called("status", Parts*), [])
ReadFeatureStateV2(Path) => (Called("state", Path), Child.answers.Get("feature", Map()))
MenuManifest_LoadTopLevel() => TopLevel
MenuManifest_HealthDot(State) => (Called("dot", State), Child.answers.Get("glyph", "!"))
_MR_IsForAhk(Entry) => true
KS_LedgerFailure() => Child.answers.Get("ledger", "")
BuildGesturesMenu() => Child.answers["gestures menu"] := Menu()
BuildMetricsMenu() => Menu()
LLM_Agent_MenuBuild() => Menu()
LLM_Agent_Setting(Leaf) => Child.answers.Get("agent", "off")
LLM_Menu_BuildSavedOpts(Cache) => Map("options", "saved")
LLM_Menu_TrayTitle() => "AI"
_HS_ScopeCommands() => Map("scope", 1)
DictionaryMenuCommands() => Map("dictionary", "commands")
DictionaryMenuGetters() => Map("dictionary", "getters")
ConfigScopeMenuCommands(Scope, Extra, Options) => Map("scope", Scope)
MenuRenderer_CategoryGateCommand(Category) => "gate of " . Category
UpdateSchedule_ModeChoice(Interval) => "mode " . Interval
UpdateSchedule_IntervalForMode(Choice, Interval) => Choice . " " . Interval
UpdateSchedule_SnapInterval(Interval) => {Seconds: "snapped " . Interval}
Updater_IsLocalSource() => Child.answers.Get("local", false)
Updater_BuildIdentity() => Map("kind", "k", "version", "v", "commit", "c")
Updater_VersionRowLabel(Kind, Version, Commit) => Kind . Version . Commit
Updater_PendingVersionLabel(Label, Pending) => Label . "+" . Pending
Updater_GetUpdateMenuLabel() => "update"
Updater_GetUpdateState() => Child.answers.Get("update", "idle")
Updater_LastCheckRowLabel(When) => "checked " . When
Updater_MenuLastCheckLabel() => "last check"
TrayMenuItemCount(MenuObj) => Child.answers.Get("test rows", 1)
MenuRenderer_TemplateRows(Id, Parts*) => Rows.Has(Id) ? Rows[Id] : [Map("label", Id)]
MenuRenderer_ChoiceRow(MenuKey, Id, Commands, Getters) => Map("label", MenuKey, "id", Id, "command", Commands[Id], "getters", Getters)
MenuRenderer_CommandRow(MenuKey, Id, Commands, Getters := 0) => Rows.Has(Id) ? Rows[Id]
	: Map("label", MenuKey . "/" . Id, "action", Commands[Id], "getters", Getters)
ConfigGlobalScopeApply(Mode, Options) => Called("apply", Mode, Options.Get("layers_config_dir", "-"),
	HasMethod(Options.Get("touchpad_restore", 0), "Call") ? Options["touchpad_restore"].Name : "-")

; The declared parent of a feature row: it keeps what it is given and answers the row to stage.
MenuRenderer_GroupReceiver(MenuKey, Id) {
	if Child.answers.Get("receiver", "") == "refused"
		return false
	return Receive
	Receive(Submenu, Getters) {
		Parents[Id] := Getters
		return Child.answers.Has("parent") ? Child.answers["parent"] : Map("label", MenuKey . "/" . Id, "submenu", Submenu)
	}
}

; What the renderer is asked to build, and the tables it is given, kept by menu.
MenuRenderer_Build(Id, Category, Handlers, Groups := "none", Lists := "none", Commands := "none", Getters := "none", Target := "none") {
	Text := ""
	for Table in [Handlers, Groups, Lists]
		Text .= " " . (Table is Map ? "Map" : Table == "" ? "-" : Table)
	Built[Id] := {groups: Groups, lists: Lists, commands: Commands, getters: Getters}
	Called("build", Id, Category . Text, Target)
	return Id . " menu"
}

; A deferred submenu is a real, empty one; what fills it is kept by name.
MenuDeferOrBuild(Build, Name) {
	Built["deferred " . Name] := Build
	return Menu()
}

TrayMenuStage_Length() => Tray.staged
TrayMenuStage_Add(Label := "-", Target := 0) => (Tray.staged += 1, Called("add", Label))
TrayMenuStage_AddAction(Label, Action) => (Tray.staged += 1, Built["action"] := Action, Called("action", Label))
TrayMenuStage_Check(Label) => Called("check", Label)
TrayMenuStage_Disable(Label) => Called("disable", Label)
TrayMenuStage_Publish(AuthorizeFn) => Called("publish")

; The parent of the language row: what the deferred build publishes through.
MenuRenderer_GroupReplacement(Root, MenuKey, Id, Previous) {
	Answer := Child.answers.Get("replacement", 0)
	Called("replace", MenuKey, Id)
	return HasMethod(Answer, "Call") ? Answer.Call() : Answer
}

; Every entry of a table: its id, then what calling it reaches.
Reaches(Table) {
	Kept := Child.calls, Text := ""
	for Id, Body in Table {
		if !HasMethod(Body, "Call")
			continue
		Child.calls := []
		Answer := Body.Call()
		Text .= (Text == "" ? "" : "`n") . Id . ": " . (Calls() == "" ? Answer : Calls())
	}
	Child.calls := Kept
	return Text
}

Thrown(Body) {
	try Body.Call()
	catch Error as Err
		return Err.Message
	return "nothing"
}

Settle() {
	global
	Built := Map(), Tray.staged := 0, TopLevel := [], Rows := Map(), Parents := Map(), SubMenus := Map()
	UPDATER_LATEST_RELEASE := 0, _DriverReady := false, _DriverInputInitPending := false, MetricsShortcuts := {enabled: true}
	_LLM_Menu_Loaded := true, _LLM_Menu_InTray := true, _LLM_Menu_Handle := 0, _LLM_Menu := Map("enabled", false)
	_LangMenuRef := "old language menu", _LangMenuBuildPending := true, _I18nLocale := "fr", _MI_LayoutDeferred := 0, _MI_HotstringsDeferred := 0
	_TrayTitleCache := "old", _FmtCountCache := "old", _I18nSortedLocalesCache := "old"
	; No translation is loaded: each text is its own key.
	_I18nCacheLoaded := true, _I18nCacheEnLoaded := true, _I18nCacheFrLoaded := true, _I18nMissWarned := unset
	Child.calls := [], Child.answers := Map()
}





; ====================================
; ====================================
; ======= 2/ Root and its rows =======
; ====================================
; ====================================

Case_Root() {
	global TopLevel := [Map("id", "a"), Map("id", "---"), Map("id", "b", "boot_deferred", true)]
	Expect(1, initMenu(), "the root is published")
	Expect("TrayMenuStage_Begin | _HS_InvalidateCaches | MenuManifest_InvalidateCache | mark MENU/initMenu: caches reset + tray staged"
		. " | error Menu No builder for top-level row 'a' — the entry is missing."
		. " | error Menu No builder for top-level row 'b' — the entry is missing."
		. " | mark MENU/initMenu: top level staged | publish", Calls(), "from fresh caches, with every declared row, deferred ones too")
	Expect("Map Map 0", Type(_TrayTitleCache) . " " . Type(_FmtCountCache) . " " . _I18nSortedLocalesCache,
		"titles, counts and the language order are read again")
}

Case_RootRow() {
	global TopLevel := [Map("id", "metrics")]
	initMenu()
	Expect("begin menu row metrics | add menu.metrics.title | check menu.metrics.title | mark MENU/initMenu: metrics menu"
		. " | end menu row metrics | mark MENU/initMenu: top level staged | publish", SubStr(Calls(), InStr(Calls(), "begin menu row")),
		"a row is timed under its id")
}

Case_RootFails() {
	global TopLevel := [Map("id", "gestures")]
	Child.answers["receiver"] := "refused"
	Expect("The declared gestures feature parent was refused before native construction.", Thrown(initMenu), "a failed row stops the root")
	Expect("abort menu row gestures described The declared gestures feature parent was refused before native construction."
		. " | TrayMenuStage_Abort", SubStr(Calls(), InStr(Calls(), "abort menu row")), "which is given up, not published half-built")
}

Case_RefusedParents() {
	Child.answers["receiver"] := "refused"
	for Name, Stage in Map("keyboard_layout", _MI_StageLayout, "hotstrings", _MI_StageHotstrings,
			"shortcuts", _MI_StageShortcuts, "tap_holds", _MI_StageTapHolds) {
		Child.calls := []
		Expect("The declared " . Name . " feature parent was refused before native construction.", Thrown(Stage), Name)
		Expect("", Calls(), Name . " builds nothing first")
	}
}

; A parent that does not carry the submenu it was given: the submenu is dropped, not leaked.
Case_ChangedParent() {
	for Parent in ["no row", Map("label", "x"), Map("label", "x", "submenu", Menu())] {
		Child.answers["parent"] := Parent
		for Name, Stage in Map("layout", _MI_StageLayout, "hotstrings", _MI_StageHotstrings, "gestures", _MI_StageGestures) {
			Child.calls := []
			Expect("The canonical feature parent changed during native construction.", Thrown(Stage), Name . " " . A_Index)
			Expect(1, InStr(Calls(), "MenuDispatcher_PruneMenu Menu") > 0 ? 1 : 0, Name . ": its clicks are forgotten")
		}
	}
}

Case_ParentTick() {
	for Checked in ["none", true, false] {
		Settle()
		Submenu := Menu()
		Row := Map("label", "Row", "submenu", Submenu)
		if Checked != "none"
			Row["checked"] := Checked
		Expect(true, _MI_StageDeclaredFeature((*) => Row, Submenu, Map()), "row " . A_Index . " is staged")
		Expect(Checked == 1 ? "add Row | check Row" : "add Row", Calls(), "row " . A_Index . " is ticked only when it says so")
	}
}





; ===============================
; ===============================
; ======= 3/ Feature rows =======
; ===============================
; ===============================

Case_Layout() {
	_MI_StageLayout()
	Expect("add top_level/keyboard_layout | mark MENU/initMenu: layout built+added", Calls(), "the Layout row is staged")
	Expect("layout_enabled: IsCategoryGated Layout", Reaches(Parents["keyboard_layout"]), "its tick reads the Layout switch")
	Child.calls := []
	Built["deferred layout_menu"].Call("target")
	Expect("build layout_menu Layout - Map Map target", Calls(), "its first opening builds it")
	Expect("active_layouts: _LAY_ActiveLayoutRows`nlayout_emulation: _LAY_EmulationChoiceRows"
		. "`nlayout_features_altgr: _LAY_LayoutFeatureAltGrRows`nlayout_features_base: _LAY_LayoutFeatureBaseRows"
		. "`nlayout_game_keys: _LAY_GameKeysRows`nlayout_switching: PauseLayoutSwitch_MenuRows`nnumber_row_policy: _LAY_NumberRowRows",
		Reaches(Built["layout_menu"].lists), "each of its lists has its rows")
	Expect("layout.shortcut_layout: ShortcutLayout_Choice`nlayout_enabled: IsCategoryGated Layout",
		Reaches(Built["layout_menu"].getters), "and each choice its state")
	Child.calls := []
	Built["layout_menu"].groups["layout_emulated_rows"].Call()
	Expect("build layout_emulated_rows_group Layout - - - none", Calls(), "the emulated rows are a group of their own")
	Expect("layout_enabled: IsCategoryGated Layout", Reaches(Built["layout_emulated_rows_group"].getters), "which reads the same switch")
	Child.calls := []
	Expect(1, _MI_LayoutRearmForPause(), "a pause builds the live submenu again")
	Expect("MenuDeferred_Rearm Menu Closure layout_menu", Calls(), "the one just staged")
	Expect("The layout_game_keys rows are provided by the Layout menu build alone.",
		Thrown(() => _LAY_BuildLayoutMenu("t", Map(), Map("layout_game_keys", 1))), "the game keys have one owner")
}

Case_LayoutBeforeTheTray() {
	Expect(false, _MI_LayoutRearmForPause(), "without a live submenu a pause builds none")
	Expect("", Calls(), "and asks nothing")
}

Case_Hotstrings() {
	_MI_StageHotstrings()
	Expect("IsCategoryGated Hotstrings | mark MENU/initMenu: pre-hotstrings render | mark MENU/initMenu: hotstrings menu rendered"
		. " | _HS_ComputeGrandTotal | add top_level/hotstrings | mark MENU/initMenu: hotstrings grandtotal+added", Calls(),
		"the Hotstrings row is staged with its total")
	Expect("hotstrings_enabled: 1`nhotstrings_parent_count_present: 1`nhotstrings_parent_total: 1",
		Reaches(Parents["hotstrings"]), "its tick and its count")
	Child.calls := []
	Built["deferred hotstrings_menu"].Call("target")
	Expect("build hotstrings_menu Hotstrings Map Map Map target", Calls(), "its first opening builds it")
	Menus := Built["hotstrings_menu"]
	Expect("hotstrings_enabled: IsCategoryGated Hotstrings`nleave_text_alone_on: QuietTyping_IsOn", Reaches(Menus.getters),
		"its switch reads the Hotstrings one, and the text left alone its own")
	Expect("gate of Hotstrings", Menus.commands[MenuCommand.HOTSTRINGS_TOGGLE], "and changes it")
	Expect("gif_search_open: GifSearch_OpenWindow`nhotstring_palette_open: HotstringPalette_Open"
		. "`nlearned_words_open: LearnedWords_OpenWindow`nleave_text_alone: QuietTyping_Toggle", Reaches(Menus.commands),
		"the windows of the group open, and the text is left alone")
	Expect("delays_colors: _HS_DelaysColorsRows`nhotstring_categories_dynamic: _HS_CategoryRowsDynamic"
		. "`nhotstring_categories_standard: _HS_CategoryRowsStandard`nhotstring_dictionary_languages: DictionaryMenuRows"
		. "`nhotstring_disabled_apps: _HS_DisabledAppRows`nhotstring_disabled_entries: _HS_DisabledEntryRows"
		. "`nhotstring_extensions: _HS_ExtensionRows`nhotstring_languages: _HS_LanguageRows`nhotstring_personal: _HS_PersonalRows"
		. "`nhotstring_personal_only_apps: _HS_PersonalOnlyAppRows`nhotstring_typed_languages: _HS_TypedLanguageRows"
		. "`nhotstring_typography_language: TypographyMenuRows`nmagic_key_config: _HS_MagicKeyRows"
		. "`npreview_bubbles: _HS_PreviewBubbleRows`nword_expanders: _HS_WordExpanderRows", Reaches(Menus.lists), "each list has its rows")
}

Case_HotstringsAgain() {
	_MI_HotstringsStale()
	Expect("", Calls(), "before the tray nothing is built again")
	_MI_StageHotstrings()
	Child.calls := []
	Child.answers["open"] := true
	_MI_HotstringsStale()
	Expect("later _MI_HotstringsStale ui.menu_badge_close_poll_ms", Calls(), "an open menu keeps its rows until it closes")
	Child.calls := []
	Child.answers["open"] := false
	_MI_HotstringsStale()
	Expect("MenuDeferred_Rearm Menu Closure hotstrings_menu", Calls(), "a closed one is built again at its next open")
}

Case_HotstringGroups() {
	_MI_StageHotstrings()
	Built["deferred hotstrings_menu"].Call("target")
	Expect("hotstrings_dictionary: build hotstrings_dictionary_group Hotstrings Map - Map none"
		. "`nhotstrings_params: build hotstrings_params_group Hotstrings Map - Map none"
		. "`nhotstrings_typography: build hotstrings_typography_group Hotstrings Map - Map none",
		Reaches(Built["hotstrings_menu"].groups), "the three groups of the submenu")
	Expect("commands getters", Built["hotstrings_dictionary_group"].commands["dictionary"] . " "
		. Built["hotstrings_dictionary_group"].getters["dictionary"], "the choices of the dictionary come from its rows")
	Expect("hotstrings.backspace_restore_window_ms: HSE_BackspaceRestoreWindowMsCurrent"
		. "`nhotstrings.cascade_max_arrows: HSE_CascadeMaxArrowsCurrent`nhotstrings.idle_reset_seconds: HSE_IdleResetSecondsCurrent"
		. "`nhotstrings.reminder_mode: HSE_ReminderModeCurrent`nhotstrings_arrow_resets_word: HSE_WordResetFlagCurrent arrow_resets_word"
		. "`nhotstrings_backspace_restore_enabled: HSE_BackspaceRestoreEnabledCurrent"
		. "`nhotstrings_click_resets_word: HSE_ClickResetsWordCurrent`nhotstrings_magic_key_space_enabled: HSE_MagicKeySpaceEnabledCurrent"
		. "`nhotstrings_repeat_enabled: state hotstrings.repeat_key_enabled"
		. "`nhotstrings_shortcut_resets_word: HSE_WordResetFlagCurrent shortcut_resets_word"
		. "`nhotstrings_tap_hold_resets_word: HSE_WordResetFlagCurrent tap_hold_resets_word"
		. "`nhotstrings_typed_sums_enabled: HSE_TypedSumsEnabledCurrent", Reaches(Built["hotstrings_params_group"].getters),
		"each setting shows its own state")
	Expect(false, Built["hotstrings_params_group"].getters["hotstrings_repeat_enabled"].Call(), "a repeat key never set is off")
	Child.answers["feature"] := Map("enabled", true)
	Expect(true, Built["hotstrings_params_group"].getters["hotstrings_repeat_enabled"].Call(), "one switched on is on")
}

Case_Ai() {
	global _LLM_Menu_Loaded, _DriverInputInitPending
	_MI_StageLlm()
	Expect("LLM_Menu_Init Map 1 | mark MENU/initMenu: LLM tray init", Calls(), "a rebuild asks the AI menu for its row, without options")
	Expect(false, _LLM_Menu_InTray, "a menu built for the old root is not taken for the new one")
	Settle(), _LLM_Menu_Loaded := false, _DriverInputInitPending := true
	_MI_StageLlm()
	Expect("_LLM_Menu_LoadAppProfileOverridesFromCache Map Map | LLM_Menu_Init Map 0 | mark MENU/initMenu: LLM tray init", Calls(),
		"the first build restores the saved options, and starts nothing before the driver is ready")
	Settle(), _DriverInputInitPending := unset
	_MI_StageLlm()
	Expect("LLM_Menu_Init Map 1 | mark MENU/initMenu: LLM tray init", Calls(), "a driver that says nothing about it is ready")
}

Case_LentAiMenu() {
	global _LLM_Menu_Handle := Menu(), _LLM_Menu := Map("enabled", true)
	_MI_StagePrebuiltLlm(_LLM_Menu_Handle)
	Expect("add AI | check AI | mark MENU/initMenu: caller-owned LLM tray projection", Calls(), "a lent AI menu is staged as it is")
	Expect("The caller-owned AI submenu was withdrawn before root staging.", Thrown(() => _MI_StagePrebuiltLlm(Menu())),
		"another one is refused")
}

Case_Agent() {
	Child.answers["agent"] := "ask"
	_MI_StageAgent()
	Expect("add menu.agent.title | check menu.agent.title | mark MENU/initMenu: agent menu", Calls(), "the agent row is ticked unless off")
}





; ===============================
; ===============================
; ======= 4/ Command rows =======
; ===============================
; ===============================

Case_KeyboardCore() {
	_MI_StageKeyboardCoreStatus()
	Expect("", Calls(), "a keyboard core that runs has no row")
	Child.answers["ledger"] := "failed"
	_MI_StageKeyboardCoreStatus()
	Expect("dot unreachable | action ! top_level/keyboard_core_status", Calls(), "one that does not is said with its dot")
	Child.calls := [], Child.answers["glyph"] := ""
	_MI_StageKeyboardCoreStatus()
	Expect("dot unreachable | action top_level/keyboard_core_status", Calls(), "or without one")
	Child.calls := []
	Built["action"].Call()
	Expect("Ui_MsgBox menu.keyboard_core.degraded_body menu.keyboard_core.degraded Icon!", Calls(), "a click explains it")
	for Refused in [0, Map("label", "x")] {
		Rows[MenuCommand.KEYBOARD_CORE_STATUS] := Refused, Child.calls := []
		_MI_StageKeyboardCoreStatus()
		Expect("", Calls(), "refused row " . A_Index . " is not staged")
	}
}

Case_WindowRows() {
	for Id, Stage in Map(MenuCommand.ERGOPTI_STUDIO, _MI_StageErgoptiStudio, MenuCommand.TYPING_TRAINER, _MI_StageTypingTrainer,
			MenuCommand.KEYBOARD_MAP, _MI_StageKeyboardMap) {
		for Refused in [0, Map("label", "x")] {
			RowsOf(Id, Refused)
			Expect(1, RegExMatch(Thrown(Stage), "^The declared .+ row was refused before native construction\.$"), Id . " says which row")
			Expect("", Calls(), Id . " stages nothing")
		}
	}
}

Case_LifecycleRows() {
	for Id, Stage in Map("reload", _MI_StageReload, "quit", _MI_StageQuit) {
		Rows := Map(), Child.calls := []
		Stage.Call()
		Built["action"].Call()
		Expect((Id == "reload" ? "reload-safe" : "safe") . " | action top_level/" . Id . " | MenuStartupLifecycleDispatch " . Id . " Func", Calls(), Id . " goes through the startup admission")
		RowsOf(Id, Map("label", "Off", "action", (*) => 0, "disabled", true)), Child.calls := []
		Stage.Call()
		Expect((Id == "reload" ? "reload-safe" : "safe") . " | action Off | disable Off", Calls(), Id . " is grayed when its row is")
	}
	Child.calls := []
	_MI_StageSuspend()
	Built["action"].Call()
	Expect("safe | action menu.global.suspend | MenuStartupLifecycleDispatch suspend Func", Calls(), "so does the pause")
}

RowsOf(Id, Row) {
	global Rows := Map(Id, Row)
}





; ==============================================
; ==============================================
; ======= 5/ Configuration, About, Debug =======
; ==============================================
; ==============================================

Case_Configuration() {
	Expect("configuration_menu menu", _MI_BuildConfigurationMenu(), "the Configuration submenu is built")
	Expect("build configuration_menu Configuration - - - none", Calls(), "from its commands and states alone")
	_MI_GlobalScopeCommands()[MenuCommand.SCOPE_CLEAR].Call()
	Expect("apply clear C:\Config TouchpadRegistryRestore", Child.calls[Child.calls.Length],
		"a clear knows the configuration folder and gives the touchpad back")
}

Case_About() {
	_MI_BuildAboutMenu()
	Expect("build about_menu About - - Map none", Calls(), "the About submenu is built")
	About := Built["about_menu"]
	Expect("about_updates", FirstKey(About.lists), "with the update block")
	Expect("installed_build: 1`nstart_at_login_enabled: StartAtLoginEnabled`nstartup_command_available: StartAtLoginCommandAvailable",
		Reaches(About.getters), "each state has its reader")
	Child.calls := []
	About.commands[MenuCommand.START_AT_LOGIN].Call()
	Expect("ToggleStartAtLogin", Calls(), "the startup row toggles the startup")
	_MI_BuildAboutMenu((*) => Called("given"), (*) => "given state")
	Child.calls := []
	Built["about_menu"].commands[MenuCommand.START_AT_LOGIN].Call()
	Expect("given given state", Calls() . " " . Built["about_menu"].getters["start_at_login_enabled"].Call(), "or what it was given")
}

FirstKey(Table) {
	for Key in Table
		return Key
}

Labels(List) {
	Text := ""
	for Row in List
		Text .= (A_Index > 1 ? " | " : "") . Row["label"] . (Row.Get("disabled", false) ? " (off)" : "")
	return Text
}

Case_UpdateRows() {
	Installed := "about_version_separator | about_update_channel_menu | update | about_update_mode_menu | about_update_frequency_menu | last check (off)"
	Expect("kvc+ | " . Installed, Labels(_MI_AboutUpdateRows()), "an installed version")
	Child.answers["update"] := "checking"
	Expect("kvc+ | " . StrReplace(Installed, "| update |", "| update (off) |"), Labels(_MI_AboutUpdateRows()), "one that is checking")
	Rows["about_version_separator"] := "refused"
	Refused := _MI_AboutUpdateRows()
	Expect("Array 0", Type(Refused) . " " . (Refused is Array ? Refused.Length : ""), "a refused separator draws no block")
}

Case_LocalUpdateRows() {
	Child.answers["local"] := true
	List := _MI_AboutUpdateRows()
	Expect("kvc (off) | about_version_separator | about_update_channel_menu | about_source_menu/about_source_check"
		. " | about_update_mode_menu | about_update_frequency_menu | checked 0 (off)", Labels(List), "a local version keeps every row")
	Expect(false, List[4]["action"].Call(), "its check does nothing")
	Expect("about_source_release_ready: 0", Reaches(List[4]["getters"]), "and says there is no release")
	Rows[MenuCommand.ABOUT_SOURCE_CHECK] := "refused"
	Expect("kvc (off) | about_version_separator | about_update_channel_menu | about_update_mode_menu | about_update_frequency_menu"
		. " | checked 0 (off)", Labels(_MI_AboutUpdateRows()), "a refused check row is left out")
}

Case_UpdateChoices() {
	Mode := _MI_UpdateModeRow(), Frequency := _MI_FrequencyPickerRow(), Channel := _MI_ChannelPickerRow((Id) => Called("channel", Id))
	Mode["command"].Call("weekly"), Frequency["command"].Call(5), Channel["command"].Call("beta")
	Expect("Updater_SetCheckInterval weekly 60 | Updater_SetCheckInterval 5 | channel beta", Calls(), "each choice reaches its setting")
	for Row in [Mode, Frequency, Channel]
		Expect(true, Row["getters"]["installed_build"].Call(), "row " . A_Index . " is live in an installed version")
	Child.answers["local"] := true
	for Row in [_MI_UpdateModeRow(), _MI_FrequencyPickerRow(), _MI_ChannelPickerRow((*) => 0)]
		Expect(false, Row["getters"]["installed_build"].Call(), "row " . A_Index . " is not in a local one")
}

Case_Debug() {
	Expect("debug_menu menu", _MI_BuildDebuggingMenu(), "the Debug submenu is built")
	Tests := Built["debug_menu"].groups["debug_tests"]
	Expect("debug_tests_menu menu", Tests.Call(), "with its Tests group, even of one row")
	Expect("build debug_menu Debug - Map Map none | build debug_tests_menu Debug - - Map none", Calls(), "each from its own tables")
	Child.answers["test rows"] := 0
	Expect(false, Tests.Call(), "a group without a row is not drawn")
}





; ===============================================
; ===============================================
; ======= 6/ Personal parts and languages =======
; ===============================================
; ===============================================

Case_PersonalParts() {
	global _PersonalShortcutsRegistry := Map("__Order", ["one"], "one", "")
	List := _PersonalShortcutRows()
	Expect("shortcuts.personal.one|one|Shortcuts", Labels(List), "one part without a description is named by its id")
	_PersonalShortcutsRegistry := Map("__Order", ["one", "gone", "two"], "one", "First", "gone", "x")
	Expect("shortcuts.personal.one|First|Shortcuts | shortcuts.personal.two|two|Shortcuts", Labels(_PersonalShortcutRows()),
		"each part by its description")
	Expect(2, PersonalShortcutEnabledCount(), "the parts that are on are counted")
}

; Runs the deferred language build. During runs inside the locale builder; OnReplace gives the publication.
Deferred(OnReplace, During := 0) {
	Child.answers["replacement"] := OnReplace
	if During
		Child.answers["I18nBuildLanguageMenu"] := During
	return BuildLanguageMenuDeferred()
}

; A function that answers Value: an arrow made in a loop would share its variable.
Answering(Value) => (*) => Value

global Published := 0
Publication(Submenu) {
	global Published := Submenu
	return Called("published")
}

LANGUAGE_FAILED := "error TrayMenu Deferred language-menu build failed: Declared deferred language parent was "

Case_LanguageMenu() {
	Expect(true, Deferred(() => Publication), "the languages are built after the boot")
	Expect("replace top_level language | I18nBuildLanguageMenu Menu | published", Calls(), "in a new menu, then published")
	Expect(true, _LangMenuRef == Published && !_LangMenuBuildPending, "which is the live one, with nothing pending")
	Child.calls := []
	Expect(false, Deferred(() => Publication), "it is built once")
	Expect("", Calls(), "and a second timer does nothing")
}

Case_LanguageMenuRefused() {
	Own := Publication.Bind()
	Own.DefineProp("Call", {call: (*) => Called("borrowed")})
	for Publish in [0, Own] {
		Settle()
		Expect(false, Deferred(Answering(Publish)), "publication " . A_Index . " is refused")
		Expect("replace top_level language | " . LANGUAGE_FAILED . "refused.", Calls(), "publication " . A_Index . " builds no language")
		Expect("old language menu 1", _LangMenuRef . " " . _LangMenuBuildPending, "and stays owed")
	}
}

; Something else took the place of an owner: its replacement is never called.
Case_LanguageOwnersReplaced() {
	for Owner in [MenuRenderer_GroupReplacement, I18nBuildLanguageMenu] {
		Settle()
		Owner.DefineProp("Call", {call: (*) => Called("borrowed")})
		try Answer := Deferred(() => Publication)
		finally Owner.DeleteProp("Call")
		Expect(false, Answer, "owner " . A_Index . " replaced: nothing is built")
		Expect("", Calls(), "owner " . A_Index . " is not called")
	}
	Settle()
	Take(*) {
		I18nBuildLanguageMenu.DefineProp("Call", {call: (*) => Called("borrowed")})
		return Publication
	}
	try Answer := Deferred(Take)
	finally I18nBuildLanguageMenu.DeleteProp("Call")
	Expect(false, Answer, "one replaced while the parent is asked is refused")
	Expect("replace top_level language | " . LANGUAGE_FAILED . "refused.", Calls(), "before any language is built")
}

; The tray changed while the languages were built: the result is dropped.
Case_LanguageMenuWithdrawn() {
	Handed := Publication.Bind()
	NewerMenu(*) {
		global _LangMenuRef := "newer"
	}
	NothingPending(*) {
		global _LangMenuBuildPending := false
	}
	AnotherLocale(*) {
		global _I18nLocale := "de"
	}
	Moves := [(*) => I18nBuildLanguageMenu.DefineProp("Call", {call: (*) => 1}), NewerMenu, NothingPending, AnotherLocale,
		(*) => Handed.DefineProp("Call", {call: (*) => Called("borrowed")}), (*) => Child.answers["published"] := 0]
	for Move in Moves {
		Settle(), Published := 0
		Handed := Publication.Bind()
		try Answer := Deferred(Answering(Handed), Move)
		finally if I18nBuildLanguageMenu.HasOwnProp("Call")
			I18nBuildLanguageMenu.DeleteProp("Call")
		Expect(false, Answer, "change " . A_Index . " withdraws the build")
		Expect("replace top_level language | I18nBuildLanguageMenu Menu | " . (A_Index == Moves.Length ? "published | " : "")
			. LANGUAGE_FAILED . "withdrawn.", Calls(), "change " . A_Index . " publishes nothing more")
		Expect(A_Index == 2 ? "newer" : "old language menu", _LangMenuRef, "change " . A_Index . " leaves the live menu")
	}
}





; ======================
; ======================
; ======= 7/ Run =======
; ======================
; ======================

Child_Main() {
	Report := ""
	for Body in [Case_Root, Case_RootRow, Case_RootFails, Case_RefusedParents, Case_ChangedParent,
		Case_ParentTick, Case_Layout, Case_LayoutBeforeTheTray, Case_Hotstrings, Case_HotstringsAgain, Case_HotstringGroups,
		Case_Ai, Case_LentAiMenu, Case_Agent, Case_KeyboardCore, Case_WindowRows, Case_LifecycleRows,
		Case_Configuration, Case_About, Case_UpdateRows, Case_LocalUpdateRows, Case_UpdateChoices,
		Case_Debug, Case_PersonalParts, Case_LanguageMenu, Case_LanguageMenuRefused,
		Case_LanguageOwnersReplaced, Case_LanguageMenuWithdrawn] {
		Settle()
		try {
			Body.Call()
			Report .= "pass " . Body.Name . "`n"
		} catch Any as Failure
			Report .= "FAIL " . Body.Name . ": " . (Failure is Error ? Failure.Message . " [" . Failure.Line . "]" : "") . "`n"
	}
	FileAppend(Report . "end`n", A_Args[1], "UTF-8-RAW")
}

; A child that a change makes endless must not hold the suite
SetTimer(() => ExitApp(3), -10000)
Child_Main()
ExitApp(0)
