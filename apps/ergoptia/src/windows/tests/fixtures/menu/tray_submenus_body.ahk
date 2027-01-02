; tests/fixtures/menu/tray_submenus_body.ahk

; ==============================================================================
; MODULE: Tray Submenus Child
; DESCRIPTION:
; Runs menu/ui/builder/submenus.ahk in a process where the category files, the
; manifest, the renderer and the boot profile are recorded doubles: which
; submenus a rebuild assembles, which rows each one is given and what is counted.
; Writes one line per case to the file named on the command line.
; ==============================================================================

#Requires AutoHotkey v2.0
#NoTrayIcon
#SingleInstance Off
#Warn All, Off

#Include ../../../_generated/config_keys.ahk
#Include ../../../menu/ui/builder/submenus.ahk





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

; A submenu that waits for its first opening: what fills it, and its name.
class Deferred {
	__New(Build, Name) => (this.Build := Build, this.Name := Name)
}

global Orders := Map(), Sections := Map(), Bound := Map(), Entries := Map(), Languages := [], Counts := Map(), Gates := Map()
global Boundary := [Map("separator", true)], Frames := Map(), Said := 0

t(Key) => Key
PersonalInformationEditor(*) => 0
LoggerWarn(Area, Message, Args*) => Called("warn", Area, Format(Message, Args*))
BootProfile_Mark(Text) => Called("mark", Text)
PerfStage_Begin() => Called("begin") ? "clock" : 0
PerfStage_End(Name, Clock, Count := unset) => Called("end", Name, Clock, IsSet(Count) ? Count : "-")
MenuDeferOrBuild(Build, Name) => Deferred(Build, Name)
_HS_PreScanPersonal() => Called("prescan")
HotstringsBundledTomlPath(Category) => Category . ".toml"
ManifestFeaturesForSection(Section) => Sections.Get(Section, [])
ReadTomlSectionsOrder(Category, Path) => (Called("order", Category, Path), Orders.Get(Category, []))
HotstringsBoundSections(Category) => Bound.Get(Category, Map())
MenuRowFromManifest(Entry, Category) => InStr(Entry["path"], "gone") ? "" : Map("label", Entry["path"], "category", Category)
MenuRowEntry_Switch(Row, Id) => (Row["entry"] := Id, Row)
MenuRowEntry_Mark(Row, Id) => (Row["entry"] := Id, Row)
_HS_ProgrammableHotstringRows() => [Map("label", "user code")]
ManifestFindEntryByPath(Path) => Entries.Get(Path, false)
MenuManifest_LoadHotstringGroups() => {standard: ["Rolls"], ergopti: ["Extra"], all: []}
_MG_LoadSubCategories() => Map("Extra", "extra")
HotstringsLanguageCategories() => Languages
HotstringsLanguageName(Locale, *) => "name-" . Locale
I18nFlagMenuIcon(Locale, *) => "flag-" . Locale
IsCategoryGated(Category) => Gates.Get(Category, true)
_HS_GatedCount(Gated, Count) => Gated ? Count : 0
HS_FamilyChecked(Gated, Total) => Gated && Total > 0
FmtCount(Count) => "n" . Count
GetCategoryTitle(Category) => "title-" . Category
CountTomlSection(Category, Section) => Counts.Get(Category . "." . Section, 0)
ToggleDynamicAllSections(Enabled, Options) => Called("toggle", Enabled, Options.Get("name", "none"))
_HS_SelectionNotice(Title, Enabled, Result) => Called("notice", Title, Enabled, Result)
_HS_LanguageSwitchRow(Pack) => Child.answers.Get("switch " . Pack["id"], Map("label", "switch " . Pack["id"]))
_BuildShortcutsSubmenu(Target) => Called("shortcuts", Target)
_BuildTapHoldsSubmenu(Target) => Called("tapholds", Target)

; The rows handed to a category menu, as text; what else the case needs is kept in Said.
_HS_CategoryMenu(Category, Path, Rows, ApplyFn := 0, Target := "none") {
	global Said := {rows: Rows, apply: ApplyFn}
	return Called("menu", Category, Path == "" ? "-" : Path, RowsText(Rows), Target)
}

MenuRenderer_TemplateRows(Id, Commands, Getters, Lists) {
	if Id == "hotstrings_parameter_boundary"
		return Boundary
	if Frames.Has(Id)
		return Frames[Id]
	if Id == "hotstring_language_frame"
		return [Lists["hotstring_language_switch"].Call(), Lists["hotstring_language_categories"].Call()]
	return [Map("label", Getters["hotstring_language_name"].Call() . " (" . Getters["hotstring_language_count"].Call() . ")",
		"icon", Getters["hotstring_language_icon"].Call(), "items", Lists["hotstring_language_children"])]
}

RowsText(Rows) {
	Text := ""
	for Row in Rows
		Text .= (A_Index > 1 ? "," : "") . (Row.Get("separator", false) ? "-" : Row["label"] . "@" . Row.Get("entry", ""))
	return Text == "" ? "empty" : Text
}

; What is said while a body runs, without the marks and clocks of the boot profile.
Menus() {
	Text := ""
	for Call in Child.calls
		if SubStr(Call, 1, 5) == "menu "
			Text .= (Text == "" ? "" : " | ") . Call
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
	Orders := Map(), Sections := Map(), Bound := Map(), Entries := Map(), Languages := [], Counts := Map(), Gates := Map()
	Boundary := [Map("separator", true)], Frames := Map(), Said := 0, SubMenus := Map(), Features := Map("hotstrings", Map())
	_FLAT_HOTSTRING_V1_CATS := ["Rolls"], _V1CatToV2CatMap := Map("Rolls", "rolls", "Extra", "extra")
	_LegacyTopCategoryMap := Map("Rolls", "hotstrings.rolls")
	_LegacyDynamicHotstringsKeyMap := Map("Phone", "phone", "Gone", "gone", "NoEntry", "nothing",
		"Code", ConfigLeaf.USER_CODE, "TextExpansionPersonalInformation", "personal")
	_DYNAMIC_HOTSTRINGS_ORDER := ["Phone"]
	Child.calls := [], Child.answers := Map()
}

Paths(Names*) {
	List := []
	for Name in Names
		List.Push(Map("path", Name))
	return List
}





; ===========================
; ===========================
; ======= 2/ Assembly =======
; ===========================
; ===========================

Case_Assembly() {
	InitSubMenus()
	Expect("prescan | mark MENU/InitSub: prescan personal | begin | end Menu.register_language_categories clock -"
		. " | mark MENU/InitSub: flat cat Rolls | mark MENU/InitSub: flat hotstring submenus | mark MENU/InitSub: dynamic submenu"
		. " | mark MENU/InitSub: shortcuts submenu | mark MENU/InitSub: tapholds submenu", Calls(),
		"each step is marked in the boot profile, and no submenu is filled yet")
	Names := ""
	for Key, Waiting in SubMenus
		Names .= Key . "=" . Waiting.Name . " "
	Expect("DynamicHotstrings=dynamic_hotstrings Rolls=hotstring_category Shortcuts=shortcuts_menu TapHolds=tap_holds_menu ",
		Names, "the four submenus are ready to open")
	Child.calls := []
	Entries["hotstrings.dynamic.phone"] := Map("path", "phone path")
	SubMenus["DynamicHotstrings"].Build.Call("target")
	Expect("menu DynamicHotstrings - phone path@phone target", Calls(), "each one fills the menu it is opened in")
	Child.calls := []
	SubMenus["Shortcuts"].Build.Call("target"), SubMenus["TapHolds"].Build.Call("target")
	Expect("shortcuts target | tapholds target", Calls(), "so do the last two")
}

; A rebuild starts from no submenu: one of a category that is gone is not kept.
Case_AssemblyStartsAgain() {
	global SubMenus := Map("Retired", 1)
	_V1CatToV2CatMap.Delete("Extra")
	InitSubMenus()
	Expect(true, SubMenus.Has("Extra"), "a group registered by this rebuild has its submenu")
	Expect(false, SubMenus.Has("Retired"), "a retired submenu is forgotten")
}

Case_Registration() {
	global _FLAT_HOTSTRING_V1_CATS, _V1CatToV2CatMap, _LegacyTopCategoryMap, Languages
	_V1CatToV2CatMap := Map("Rolls", "rolls")
	Languages := [Map("id", "fr", "categories", [Map("v1", "FrRolls", "v2", "fr_rolls"), Map("v1", "Rolls", "v2", "other")])]
	_HS_RegisterLanguageMenuCategories()
	_HS_RegisterLanguageMenuCategories()
	Text := ""
	for Category in _FLAT_HOTSTRING_V1_CATS
		Text .= Category . "=" . _V1CatToV2CatMap[Category] . "=" . _LegacyTopCategoryMap[Category] . " "
	Expect("Rolls=rolls=hotstrings.rolls Extra=extra=hotstrings.extra FrRolls=fr_rolls=hotstrings.fr_rolls ", Text,
		"an extension's group and a language's category join once, and one already known keeps its section")
}





; ==================================
; ==================================
; ======= 3/ A flat category =======
; ==================================
; ==================================

; Fills the submenu of one category as its first opening does.
OpenCategory(Category) {
	InitSubMenus()
	Child.calls := []
	SubMenus[Category].Build.Call("target")
}

Case_CategoryInFileOrder() {
	Sections["hotstrings.rolls"] := Paths("hotstrings.rolls.alpha", "hotstrings.rolls.B", "hotstrings.rolls.gone",
		"hotstrings.rolls.owned", "hotstrings.rolls.z")
	Orders["Rolls"] := ["-", "B", "-", "-", "gone", "Owned", "unknown", "alpha", "-", "owned", "-"]
	Bound["Rolls"] := Map("owned", 1)
	OpenCategory("Rolls")
	Expect("begin | begin | order Rolls Rolls.toml | end Menu.cat.sections_order clock 11 | end Menu.cat.rows clock 3 | begin"
		. " | menu Rolls Rolls.toml hotstrings.rolls.B@b,-,hotstrings.rolls.alpha@alpha target | end Menu.cat.render clock 3",
		Calls(), "the file's order, one boundary between two sections, none at either end")
}

Case_CategoryOfOneOrderedSection() {
	Sections["hotstrings.rolls"] := Paths("hotstrings.rolls.alpha", "hotstrings.rolls.b")
	Orders["Rolls"] := ["b"]
	OpenCategory("Rolls")
	Expect("menu Rolls Rolls.toml hotstrings.rolls.b@b target", Menus(), "a file that orders one section draws that one")
}

; A row that is not drawn does not use up the boundary before the next one.
Case_CategoryBoundaryAfterAGap() {
	Sections["hotstrings.rolls"] := Paths("hotstrings.rolls.alpha", "hotstrings.rolls.gone", "hotstrings.rolls.b")
	Orders["Rolls"] := ["alpha", "-", "gone", "-", "b"]
	OpenCategory("Rolls")
	Expect("menu Rolls Rolls.toml hotstrings.rolls.alpha@alpha,-,hotstrings.rolls.b@b target", Menus(), "one boundary is drawn, not two")
}

Case_CategoryWithoutOrder() {
	Sections["hotstrings.rolls"] := Paths("hotstrings.rolls.A", "hotstrings.rolls.gone", "hotstrings.rolls.Owned", "hotstrings.rolls.c")
	Bound["Rolls"] := Map("owned", 1)
	OpenCategory("Rolls")
	Expect("menu Rolls Rolls.toml hotstrings.rolls.A@a,hotstrings.rolls.c@c target", Menus(), "without an order, the manifest's")
	Settle()
	_LegacyTopCategoryMap.Delete("Rolls")
	OpenCategory("Rolls")
	Expect("begin | end Menu.cat.rows clock 0 | begin | menu Rolls Rolls.toml empty target | end Menu.cat.render clock 0",
		Calls(), "a category of no section reads no file and has no row")
}





; =====================================
; =====================================
; ======= 4/ Dynamic hotstrings =======
; =====================================
; =====================================

Case_DynamicRows() {
	global _DYNAMIC_HOTSTRINGS_ORDER := ["Phone", "-", "Unnamed", "NoEntry", "Gone", "Code", "TextExpansionPersonalInformation"]
	Entries["hotstrings.dynamic.phone"] := Map("path", "phone path"), Entries["hotstrings.dynamic.gone"] := Map("path", "gone")
	Entries["hotstrings.dynamic.personal"] := Map("path", "personal path")
	_BuildDynamicHotstringsSubmenu()
	Expect("warn Menu DynamicHotstrings: no v2 id for 'Unnamed' — skipped."
		. " | warn Menu DynamicHotstrings: no manifest entry for 'NoEntry' — skipped."
		. " | menu DynamicHotstrings - phone path@phone,-,user code@,personal path@personal,menu.shortcuts.edit_personal_info@ none",
		Calls(), "each row in the curated order, the editor after its expansion")
	Expect("DynamicHotstrings", Said.rows[1]["category"], "a row belongs to this menu's category")
	Expect("PersonalInformationEditor", Said.rows[Said.rows.Length]["action"].Name, "the last row opens the editor")
	Child.calls := []
	Said.apply.Call("ignored", true)
	Expect("toggle 1 none | notice title-DynamicHotstrings 1 1", Calls(), "the whole-menu command switches every family and says so")
	_BuildDynamicHotstringsSubmenu(Map("name", "given"))
	Child.calls := []
	Said.apply.Call("ignored", false)
	Expect("toggle 0 given | notice title-DynamicHotstrings 0 1", Calls(), "with the options it was built with")
}

Case_DynamicBootModel() {
	global _DYNAMIC_HOTSTRINGS_ORDER, _LegacyDynamicHotstringsKeyMap
	Refusal := "Dynamic hotstring menu requires its initialized tray boot model."
	Order := _DYNAMIC_HOTSTRINGS_ORDER, Keys := _LegacyDynamicHotstringsKeyMap
	_DYNAMIC_HOTSTRINGS_ORDER := unset
	Expect(Refusal, Thrown(_BuildDynamicHotstringsSubmenu), "no order yet")
	_DYNAMIC_HOTSTRINGS_ORDER := "Phone"
	Expect(Refusal, Thrown(_BuildDynamicHotstringsSubmenu), "an order that is no list")
	_DYNAMIC_HOTSTRINGS_ORDER := Order, _LegacyDynamicHotstringsKeyMap := unset
	Expect(Refusal, Thrown(_BuildDynamicHotstringsSubmenu), "no names yet")
	_LegacyDynamicHotstringsKeyMap := []
	Expect(Refusal, Thrown(_BuildDynamicHotstringsSubmenu), "names that are no table")
	Expect("", Calls(), "nothing is drawn from a half-loaded tray")
}

Case_Boundary() {
	global Boundary
	Expect(true, _HS_DeclaredSectionBoundary() == Boundary[1], "the declared boundary is handed over")
	for Bad in ["none", [], [Map("separator", true), Map("separator", true)], ["-"], [Map("label", "x")],
			[Map("separator", true, "action", 1)], [Map("separator", true, "submenu", 1)]] {
		Boundary := Bad
		Expect("Declared hotstring section boundary was refused.", Thrown(_HS_DeclaredSectionBoundary), "boundary " . A_Index)
	}
}





; =======================================
; =======================================
; ======= 5/ Languages and counts =======
; =======================================
; =======================================

Case_LanguageRows() {
	global Languages, SubMenus, Features
	Languages := [Map("id", "fr", "locale", "fr_FR", "categories",
		[Map("v1", "Absent", "v2", "absent"), Map("v1", "Rolls", "v2", "fr_rolls"), Map("v1", "Extra", "v2", "fr_extra")])]
	SubMenus := Map("Rolls", "rolls menu", "Extra", "extra menu")
	Features := Map("hotstrings", Map("rolls", Map("sc", Map("enabled", true)), "extra", Map("x", Map("enabled", true))))
	Counts["Rolls.sc"] := 3, Counts["Extra.x"] := 4
	Rows := _HS_LanguageRows()
	Expect("name-fr_FR (n7)@fr", RowsText(Rows), "a language carries its own name and the sum of its categories")
	Expect("flag-fr_FR", Rows[1]["icon"], "and its flag")
	Expect("switch fr@", RowsText(Rows[1]["items"][1]), "its first row switches the whole language")
	Categories := Rows[1]["items"][2]
	Expect("title-Rolls (n3)@fr_rolls,title-Extra (n4)@fr_extra", RowsText(Categories), "then each category that has a submenu")
	Expect("rolls menu 1", Categories[1]["submenu"] . " " . Categories[1]["checked"], "ticked, and opening it")
	Gates["Extra"] := false
	Rows := _HS_LanguageRows()
	Expect("name-fr_FR (n3)@fr", RowsText(Rows), "a category that is off counts nothing")
	Expect(0, Rows[1]["items"][2][2]["checked"], "and is not ticked")
	Gates["Extra"] := true, Gates["Hotstrings"] := false
	Expect("name-fr_FR (n0)@fr", RowsText(_HS_LanguageRows()), "nothing counts while every hotstring is off")
}

Case_LanguageRowsRefused() {
	global Languages := [Map("id", "fr", "locale", "fr_FR", "categories", []), Map("id", "de", "locale", "de_DE", "categories", [])]
	Child.answers["switch fr"] := ""
	Expect("name-de_DE (n0)@de", RowsText(_HS_LanguageRows()), "a language without its switch is left out, the next one stays")
	Settle(), Languages := [Map("id", "fr", "locale", "fr_FR", "categories", [])]
	Frames["hotstring_language_frame"] := false
	Expect("empty", RowsText(_HS_LanguageRows()), "a refused content draws no language")
	Settle(), Languages := [Map("id", "fr", "locale", "fr_FR", "categories", [])]
	Frames["hotstring_language_parent_windows"] := false
	Expect("empty", RowsText(_HS_LanguageRows()), "nor does a refused row")
}

Case_Counts() {
	global Features := Map("hotstrings", Map("rolls", Map("on", Map("enabled", true), "off", Map("enabled", false),
		"bare", Map(), "meta", "text", "more", Map("enabled", true))))
	Counts["Rolls.on"] := 2, Counts["Rolls.off"] := 10, Counts["Rolls.bare"] := 100, Counts["Rolls.meta"] := 1000, Counts["Rolls.more"] := 5
	Expect(7, _CountEnabledForCategory("Rolls"), "only the sections that are on count")
	Expect(0, _CountEnabledForCategory("Unknown"), "an unknown category counts nothing")
	Expect(0, _CountEnabledForCategory("Extra"), "nor does one the settings do not hold")
}





; ======================
; ======================
; ======= 6/ Run =======
; ======================
; ======================

Child_Main() {
	Report := ""
	for Body in [Case_Assembly, Case_AssemblyStartsAgain, Case_Registration, Case_CategoryInFileOrder,
		Case_CategoryOfOneOrderedSection, Case_CategoryBoundaryAfterAGap, Case_CategoryWithoutOrder,
		Case_DynamicRows, Case_DynamicBootModel, Case_Boundary, Case_LanguageRows,
		Case_LanguageRowsRefused, Case_Counts] {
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
