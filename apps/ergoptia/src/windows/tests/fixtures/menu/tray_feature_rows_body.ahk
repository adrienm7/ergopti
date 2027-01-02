; tests/fixtures/menu/tray_feature_rows_body.ahk

; ==============================================================================
; MODULE: Tray Feature Rows Child
; DESCRIPTION:
; Runs menu/ui/builder/engine.ahk in a process where the renderer, the manifest,
; the settings and the hotstring owners are recorded doubles: what a row shows,
; what the letter picker offers and what a click writes, in which order.
; Writes one line per case to the file named on the command line.
; ==============================================================================

#Requires AutoHotkey v2.0
#NoTrayIcon
#SingleInstance Off
#Warn All, Off

#Include ../../../menu/ui/builder/engine.ahk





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

class MenuPopulation {
	Create(Rows, ListId, Depth) {
		Called("deferred", ListId, Depth, Rows.Length)
		return Menu()
	}
}

global Features := Map(), States := Map(), Entries := Map(), Labels := Map(), Letters := Map(), Counts := Map()
global Packs := [], Groups := Map(), MasterNode := Map(), _MenuPopulationBuilding := false
global _V1CatToV2CatMap := Map("Rolls", "rolls", "MagicKey", "magic_key")

t(Key) => Key = "menu.shortcuts.accented_layout_default_letter" ? "Layout ({1})" : Key
LoggerWarn(Area, Message, Args*) => Called("warn", Area, Format(Message, Args*))
LoggerDebug(Area, Message, Args*) => Called("debug", Area, Format(Message, Args*))
LoggerInfo(Area, Message, Args*) => Called("info", Area, Format(Message, Args*))
LoggerError(Area, Message, Args*) => Called("error", Area, Format(Message, Args*))
FeatureLocateV2(FeatureMap, Path) => InStr(Path, "gone") ? false : Map()
ReadFeatureStateV2(Path) => States.Get(Path, Map())
MenuLabelFromManifestEntry(Entry) => Entry["label"]
TryMenuLabelFromManifestEntry(Entry) => IsObject(Entry) ? Entry["label"] : ""
ManifestFindEntryByPath(Path) => (Called("find", Path), Entries.Get(Path, false))
LayoutSupersededReason(Entry) => ""
_MR_ReplayIdentity(Kind, Path) => Kind . Path
MenuRenderer_AppendRows(Parent, MenuKey, ListId, Rows) => Called("append", MenuKey, ListId, Rows.Length)
_MR_RenderRows(Target, Rows, ListId, Depth, Owner) => Called("render", ListId, Depth, Owner, Rows.Length, Rows[1]["label"])
AccentedShortcutTargetLetter(Id) => Letters.Get(Id, "")
AccentedShortcutEmulatedLayoutLetter(Id) => Letters.Get("layout " . Id, "")
CountTomlSection(Category, Section) => Counts.Get(Category . "." . Section, 0)
CountDynamicSection(Section) => Counts.Get("dynamic." . Section, 0)
_DateLongFr() => "the long date"
HotstringsIsLanguageGroup(Group) => Group == "french_rolls"
TypographyLayer_ToggleFeature(Path) => Called("typography", Path)
HotstringsLanguagePacks() => Packs
_MG_LoadSubCategories() => Groups
IsCategoryGated(Category) => Called("gate", Category)
NotifyPausedRefusal(What) => Called("paused", What)
NotifyFeature(Label, Enabled) => Called("notify", Label, Enabled)
RebuildHotstringsLive() => Called("rebuild")
UserHotstringsSetEnabled(Enabled) => Called("own", Enabled)
WriteFeatureV2(FeatureMap, Path, Value) => Called("write", Path, Value)
WriteFeatureBatchV2(FeatureMap, Batch) {
	Text := ""
	for Change in Batch
		Text .= (A_Index > 1 ? ", " : "") . Change["path"] . "=" . Change["value"]
	Called("batch", Text)
	return Child.answers.Get("batch-count", Batch.Length)
}
FeatureDesiredLocateV2(FeatureMap, Path) => MasterNode is Map ? Map("v2_node", MasterNode, "key", "enabled") : false

; The outcome of a live toggle, as "handled ok paused".
Outcome(Result) => Result.handled . " " . Result.ok . (Result.HasOwnProp("paused") && Result.paused ? " paused" : "")

Settle() {
	global
	States := Map(), Entries := Map(), Labels := Map(), Letters := Map(), Counts := Map(), Packs := [], Groups := Map()
	MasterNode := Map(), _MenuPopulationBuilding := false, _TrayTitleCache := Map()
	Child.calls := [], Child.answers := Map()
}





; ==================================
; ==================================
; ======= 2/ Rows and titles =======
; ==================================
; ==================================

Case_UnresolvedRows() {
	Parent := Menu()
	MenuAddItemFromManifest(Parent, Map("path", "x.gone", "label", "Gone"), "Layout")
	MenuAddItemWithLabel(Parent, "y.gone", "Gone", "Shortcuts")
	MenuAddLetterPicker(Parent, "z.gone", "Shortcuts")
	Expect("warn Menu MenuRowFromManifest: 'x.gone' does not resolve in Features — skipping."
		. " | warn Menu MenuRowWithLabel: 'y.gone' does not resolve in Features — skipping."
		. " | warn Menu MenuAddLetterPicker: 'z.gone' does not resolve in Features — skipping.", Calls(),
		"a feature that does not exist gets no row, and the log names it")
	Expect(0, DllCall("GetMenuItemCount", "ptr", Parent.Handle, "int"), "nor a submenu")
}

Case_ResolvedRows() {
	Parent := Menu()
	MenuAddItemFromManifest(Parent, Map("path", "x.y", "label", "Row"), "Layout")
	MenuAddItemWithLabel(Parent, "x.z", "Row", "Shortcuts")
	Expect("append features x.y 1 | append features x.z 1", Calls(), "a feature that does gets its one row")
}

; A feature the settings do not hold yet is off: its row has no tick, now or when it is read again.
Case_Ticks() {
	Entry := Map("path", "x.y", "label", "Row")
	for Stored, Wanted in Map("nothing", false, "off", false, "on", true) {
		if (Stored != "nothing")
			States["x.y"] := Map("enabled", Wanted)
		else if States.Has("x.y")
			States.Delete("x.y")
		Expect(Wanted, MenuRowFromManifest(Entry, "Layout")["checked"], "the tick of a row whose switch is " . Stored)
		Expect(Wanted, MenuRowWithLabel("x.y", "Row", "Layout")["checked"], "of a labeled one")
		Expect(Wanted, MenuFeatureRowChecked("x.y"), "and of the one read again")
	}
}

; The picker's first row names the layout's own letter while a layout is emulated.
Case_LetterPicker() {
	global _MenuPopulationBuilding
	Entries["shortcuts.e_grave"] := Map("label", "Key ", "default", Map("letter", ""))
	Letters["layout e_grave"] := "x"
	MenuAddLetterPicker(Menu(), "shortcuts.e_grave", "Shortcuts")
	Expect("find shortcuts.e_grave | render shortcuts.e_grave 1 0 28 Layout (X)", Calls(),
		"the layout's row, a separator and 26 letters are drawn at the first level")
	Child.calls := []
	_MenuPopulationBuilding := MenuPopulation()
	MenuAddLetterPicker(Menu(), "shortcuts.e_grave", "Shortcuts")
	Expect("deferred shortcuts.e_grave 1 28", Calls(), "during a root build they wait for the first opening")
	Child.calls := []
	Letters.Delete("layout e_grave"), _MenuPopulationBuilding := false
	MenuAddLetterPicker(Menu(), "shortcuts.e_grave", "Shortcuts")
	Expect("render shortcuts.e_grave 1 0 28 menu.shortcuts.accented_layout_default", Calls(),
		"without an emulated layout the first row names no letter")
}

Case_LetterTitle() {
	Entries["shortcuts.e_grave"] := Map("label", "Key ", "default", Map("letter", ""))
	Letters["layout e_grave"] := "x", Letters["e_grave"] := "b"
	Expect("Key B", GetMenuTitleByPath("shortcuts.e_grave"), "a picked letter is shown, not the layout's")
	Letters["e_grave"] := "", MenuTitlesForget()
	Expect("Key X", GetMenuTitleByPath("shortcuts.e_grave"), "the layout's letter is when none is picked")
	Letters["other"] := "b"
	Entries["shortcuts.other"] := Map("label", "Other", "default", Map())
	Expect("Other", GetMenuTitleByPath("shortcuts.other"), "a feature without a letter shows none")
}

Case_TitleSource() {
	Entries["shortcuts.wrap.enabled"] := Map("label", "Wrap", "default", true)
	Expect("Wrap", GetMenuTitleByPath("shortcuts.wrap"), "a switch names its section")
	Expect("find shortcuts.wrap | find shortcuts.wrap.enabled", Calls(), "looked up in that order")
	Child.calls := []
	Expect("shortcuts.none", GetMenuTitleByPath("shortcuts.none"), "an unknown path is its own title")
	Expect("find shortcuts.none | find shortcuts.none.enabled | find shortcuts.none.letter", Calls(), "after its three places")
	Entries["hotstrings.rolls.sc"] := Map("label", "Sc", "default", true)
	Counts["rolls.sc"] := 1, Counts["dynamic.phone"] := 1, Counts["rolls.empty"] := 5
	Expect("Sc (1)", GetMenuTitleByPath("hotstrings.rolls.sc"), "a section of one roll says so")
	Expect("Phone (1)", _ApplyMenuLabelDynamicSubstitutions("Phone", "hotstrings.dynamic.phone"), "so does a dynamic one")
	Counts["french_rolls.sc"] := 1
	Expect("Sc (1)", _ApplyMenuLabelDynamicSubstitutions("Sc", "hotstrings.french_rolls.sc"), "so does a language's")
	Entries["hotstrings.rolls.empty"] := Map("label", "", "default", true)
	Expect("hotstrings.rolls.empty", GetMenuTitleByPath("hotstrings.rolls.empty"), "an empty label is no title, even with a count")
}

; Each date hotstring shows today's date the way it types it.
Case_Dates() {
	loop {
		Day := A_YYYY . A_MM . A_DD
		Short := _ApplyMenuLabelDynamicSubstitutions("D {date}", "hotstrings.dynamic.date_fr")
		Long := _ApplyMenuLabelDynamicSubstitutions("D {date}", "hotstrings.dynamic.date_long_fr")
		Sorted := _ApplyMenuLabelDynamicSubstitutions("D {date}", "hotstrings.dynamic.date")
	} until Day == A_YYYY . A_MM . A_DD
	Expect("D " . SubStr(Day, 7) . "/" . SubStr(Day, 5, 2) . "/" . SubStr(Day, 1, 4), Short, "day first")
	Expect("D the long date", Long, "in full")
	Expect("D " . SubStr(Day, 1, 4) . "_" . SubStr(Day, 5, 2) . "_" . SubStr(Day, 7), Sorted, "year first")
}

Case_UnknownGroupCount() {
	Counts["stray.sc"] := 3
	Expect("Sc", _ApplyMenuLabelDynamicSubstitutions("Sc", "hotstrings.stray.sc"), "a group of no language shows no count")
}

Case_NeutralTitles() {
	for Category, Key in Map("DistancesReduction", "category.distances_reduction", "SFBsReduction", "category.sfbs_reduction",
		"Rolls", "category.rolls", "Autocorrection", "category.autocorrection", "MagicKey", "category.magic_key",
		"DynamicHotstrings", "category.dynamic_hotstrings", "Personal", "category.personal",
		"Shortcuts", "menu.shortcuts.title", "TapHolds", "menu.tapholds.title", "Gestures", "menu.gestures.title")
		Expect(Key, GetCategoryTitle(Category), "the title of " . Category)
	Expect("", Calls(), "none of them is told as unnamed")
}

Case_LetterSibling() {
	Expect(false, _ManifestEntryHasLetter(Map("default", true, "section", "")), "an entry of no section has no letter")
	Expect("", Calls(), "and none is looked up")
	Expect(false, _ManifestEntryHasLetter(Map("default", true, "section", "shortcuts.wrap")), "nor has one without a letter beside it")
	Entries["shortcuts.search.letter"] := Map("default", "s")
	Expect(true, _ManifestEntryHasLetter(Map("default", true, "section", "shortcuts.search")), "a letter beside the switch counts")
}

Case_LanguageTitles() {
	Groups["FrenchRolls"] := "fr_rolls", Groups["StrayRolls"] := "zz_rolls"
	Packs := [Map("id", "fr")]
	global Packs
	Expect("category.rolls", GetCategoryTitle("FrenchRolls"), "a language's category has its neutral title")
	Expect("", Calls(), "without a word")
	Expect("menu.hotstrings.unnamed_entry", GetCategoryTitle("StrayRolls"), "a group of no pack has no title of its own")
	Expect("error Menu Hotstring category 'StrayRolls' has no title; the tray names it as unnamed.", Calls(), "and the log names it")
}





; =========================
; =========================
; ======= 3/ Clicks =======
; =========================
; =========================

Case_SectionToggle() {
	States["hotstrings.rolls.sc"] := Map("enabled", true)
	Expect("1 1", Outcome(_HS_TryLiveToggleV2("hotstrings.rolls.sc")), "a section is switched live")
	Expect("write hotstrings.rolls.sc 0 | rebuild", Calls(), "off when it was on, then the hotstrings are rebuilt")
	Settle()
	Child.answers["write"] := 0
	Expect("1 0", Outcome(_HS_TryLiveToggleV2("hotstrings.rolls.sc")), "a refused write is handled, not done")
	Expect("write hotstrings.rolls.sc 1 | error Menu Live-toggle (v2) for 'hotstrings.rolls.sc' could not be persisted;"
		. " the live state and registration remain unchanged.", Calls(), "logged, and nothing is rebuilt")
	Settle()
	Expect("0 1", Outcome(_HS_TryLiveToggleV2("shortcuts.wrap")), "another switch is no failure, it goes another way")
	Expect("debug Menu Live-toggle (v2): 'shortcuts.wrap' is not a hotstring section → Reload.", Calls(), "the log says which")
}

; A settings key is its exact spelling: only the typography's own keys reach its layer.
Case_TypographySwitch() {
	_HS_TryLiveToggleV2("hotstrings.typography.dashes")
	Expect("typography hotstrings.typography.dashes", Calls(), "a typography switch goes to its layer")
	Settle()
	_HS_TryLiveToggleV2("hotstrings.Typography.dashes")
	Expect("write hotstrings.Typography.dashes 1 | rebuild", Calls(), "another key does not")
}

; A live switch whose state the settings no longer hold is told as off.
Case_ToggleNotice() {
	Expect(true, ToggleFeatureV2("hotstrings.rolls.sc", "Sc"), "the click succeeds")
	Expect("write hotstrings.rolls.sc 1 | rebuild | info Menu Feature 'hotstrings.rolls.sc' toggled live to disabled."
		. " | notify Sc 0", Calls(), "and the notice tells the state that is stored")
}

Case_DynamicFamily() {
	global MasterNode
	Expect(1, _HS_WriteHotstringFamily("hotstrings.dynamic.phone", true), "a family is switched on")
	Expect("batch hotstrings.dynamic.phone=1, hotstrings.dynamic.enabled=1", Calls(), "with the switch that lets it speak")
	Settle()
	Expect(1, _HS_WriteHotstringFamily("hotstrings.dynamic.phone", false), "or off")
	Expect("write hotstrings.dynamic.phone 0", Calls(), "alone")
	Settle()
	Expect(1, _HS_WriteHotstringFamily("hotstrings.dynamic.enabled", true), "the shared switch itself")
	Expect("write hotstrings.dynamic.enabled 1", Calls(), "is written once")
	Settle(), MasterNode["enabled"] := true
	Child.answers["write"] := "written"
	Expect("written", _HS_WriteHotstringFamily("hotstrings.dynamic.phone", true), "a family answers what its write did")
	Expect("write hotstrings.dynamic.phone 1", Calls(), "and leaves a shared switch that is on alone")
	Settle(), MasterNode := false
	_HS_WriteHotstringFamily("hotstrings.dynamic.phone", true)
	Expect("batch hotstrings.dynamic.phone=1, hotstrings.dynamic.enabled=1", Calls(), "one that is nowhere yet is written")
	Settle()
	_HS_WriteHotstringFamily("hotstrings.rolls.sc", true)
	Expect("write hotstrings.rolls.sc 1", Calls(), "another section never touches it")
}

PROGRAMMABLE := "hotstrings.dynamic.user_code"

Case_ProgrammableSwitch() {
	global MasterNode
	MasterNode["enabled"] := true
	Expect("1 1", Outcome(_HS_TryLiveToggleV2(PROGRAMMABLE)), "the programmable hotstrings are switched on")
	Expect("gate Hotstrings | own 0 | write " . PROGRAMMABLE . " 1 | gate Hotstrings | own 1", Calls(),
		"stopped first, then stored, then started")
	Settle(), MasterNode["enabled"] := true
	States[PROGRAMMABLE] := Map("enabled", true)
	Expect("1 1", Outcome(_HS_TryLiveToggleV2(PROGRAMMABLE)), "and off")
	Expect("gate Hotstrings | own 0 | write " . PROGRAMMABLE . " 0 | own 0", Calls(), "without starting them again")
	Settle(), States[PROGRAMMABLE] := Map("enabled", false)
	Child.answers["batch-count"] := 0
	Expect("1 0", Outcome(_HS_TryLiveToggleV2(PROGRAMMABLE)), "a refused write while they were off")
	Expect("gate Hotstrings | own 0 | batch " . PROGRAMMABLE . "=1, hotstrings.dynamic.enabled=1 | own 0", Calls(),
		"leaves them off")
}

Case_ProgrammableRefusals() {
	Child.answers["gate"] := 0
	Expect("1 0", Outcome(_HS_TryLiveToggleV2(PROGRAMMABLE)), "while every hotstring is off, the switch is refused")
	Expect("gate Hotstrings", Calls(), "and nothing is touched")
	Settle(), Child.answers["own"] := 0
	Expect("1 0", Outcome(_HS_TryLiveToggleV2(PROGRAMMABLE)), "so it is when the running code does not stop")
	Expect("gate Hotstrings | own 0", Calls(), "and nothing is stored")
	Settle(), States[PROGRAMMABLE] := Map("enabled", true), Child.answers["write"] := 0
	Expect("1 0", Outcome(_HS_TryLiveToggleV2(PROGRAMMABLE)), "or when the settings refuse")
	Expect("gate Hotstrings | own 0 | write " . PROGRAMMABLE . " 0 | gate Hotstrings | own 1", Calls(), "and they run again")
}

; The gate closed while the click was served: the code stays stopped.
Case_ProgrammableGateCloses() {
	Asked := 0
	OpenOnce(*) => (Asked += 1) == 1
	Child.answers["gate"] := OpenOnce
	_HS_TryLiveToggleV2(PROGRAMMABLE)
	Expect("gate Hotstrings | own 0 | batch " . PROGRAMMABLE . "=1, hotstrings.dynamic.enabled=1 | gate Hotstrings | own 0",
		Calls(), "a stored switch starts nothing")
	Settle(), Asked := 0, Child.answers["gate"] := OpenOnce, Child.answers["write"] := 0
	States[PROGRAMMABLE] := Map("enabled", true)
	_HS_TryLiveToggleV2(PROGRAMMABLE)
	Expect("gate Hotstrings | own 0 | write " . PROGRAMMABLE . " 0 | gate Hotstrings | own 0", Calls(), "nor does a refused one")
}

Case_ProgrammablePaused() {
	Suspend(true)
	try Answer := Outcome(_HS_TryLiveToggleV2(PROGRAMMABLE))
	finally Suspend(false)
	Expect("1 0 paused", Answer, "a paused driver refuses the switch as paused")
	Expect("paused The programmable hotstrings switch", Calls(), "and tells the user which one")
}





; ======================
; ======================
; ======= 4/ Run =======
; ======================
; ======================

Child_Main() {
	Report := ""
	for Body in [Case_UnresolvedRows, Case_ResolvedRows, Case_Ticks, Case_LetterPicker, Case_LetterTitle, Case_TitleSource,
		Case_Dates, Case_UnknownGroupCount, Case_NeutralTitles, Case_LetterSibling, Case_LanguageTitles, Case_SectionToggle, Case_TypographySwitch,
		Case_ToggleNotice, Case_DynamicFamily, Case_ProgrammableSwitch, Case_ProgrammableRefusals,
		Case_ProgrammableGateCloses, Case_ProgrammablePaused] {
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
SetTimer(() => ExitApp(3), -EnvGet("ERGOPTI_TEST_SETTLE_MS"))
Child_Main()
ExitApp(0)
